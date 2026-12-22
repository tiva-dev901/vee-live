import 'dart:async';

import 'package:flutter/foundation.dart';

/// A staged native room controller. Not connected to the distributed APK.
/// Neither the controller nor the data source implies an audio stream exists.
enum RoomPhase { outside, joining, active, interrupted, left }

final _roomMonotonicClock = Stopwatch()..start();
int roomMonotonicMilliseconds() => _roomMonotonicClock.elapsedMilliseconds;

@immutable
class RoomMemberState {
  const RoomMemberState({
    required this.id,
    required this.label,
    this.seat,
    this.requestedMic = false,
  });
  final String id, label;
  final int? seat;
  final bool requestedMic;
}

@immutable
class RoomChatMessage {
  const RoomChatMessage({
    required this.id,
    required this.senderLabel,
    required this.body,
    this.expiresAtTickMs,
  });
  final String id, senderLabel, body;
  final int? expiresAtTickMs;
}

@immutable
class RoomSnapshot {
  RoomSnapshot({
    required this.seatCount,
    required List<RoomMemberState> roster,
    required List<RoomChatMessage> messages,
  }) : roster = List.unmodifiable(roster),
       messages = List.unmodifiable(messages) {
    if (![9, 15, 20].contains(seatCount)) {
      throw const FormatException('Unknown seat count');
    }
    if (roster.map((m) => m.id).toSet().length != roster.length) {
      throw const FormatException('Repeated room member');
    }
    final occupied = roster
        .where((m) => m.seat != null)
        .map((m) => m.seat!)
        .toList();
    if (occupied.any((seat) => seat < 1 || seat > seatCount) ||
        occupied.toSet().length != occupied.length) {
      throw const FormatException('Invalid room seats');
    }
  }
  final int seatCount;
  final List<RoomMemberState> roster;
  final List<RoomChatMessage> messages;
}

abstract interface class NativeRoomGateway {
  Future<String?> enter(String roomId);
  Future<bool> renew(String roomId, String lease);
  Future<RoomSnapshot?> load(String roomId, String lease);
  Future<bool> claim(String roomId, String lease, int? seat);
  Future<bool> setLayout(String roomId, String lease, int seats);
  Future<bool> requestMicrophone(String roomId, String lease, bool open);
  Future<String?> send(
    String roomId,
    String lease,
    String requestId,
    String message,
  );
  Future<void> leave(String roomId, String lease);
}

class NativeRoomSession extends ChangeNotifier {
  NativeRoomSession({
    required this.roomId,
    required this.accountId,
    required this.gateway,
    this.nowMs = roomMonotonicMilliseconds,
  });
  final String roomId, accountId;
  final NativeRoomGateway gateway;
  final int Function() nowMs;
  Timer? _chatExpiry;
  RoomPhase _phase = RoomPhase.outside;
  RoomSnapshot? _snapshot;
  String? _lease;
  bool _pending = false, _disposed = false;
  int _generation = 0;

  RoomPhase get phase => _phase;
  RoomSnapshot? get snapshot {
    if (_phase != RoomPhase.active) return null;
    _pruneChat();
    return _snapshot;
  }

  void _pruneChat() {
    final current = _snapshot;
    if (current == null) return;
    final now = nowMs();
    final alive = current.messages
        .where((m) => m.expiresAtTickMs == null || m.expiresAtTickMs! > now)
        .toList(growable: false);
    if (alive.length != current.messages.length) {
      _snapshot = RoomSnapshot(
        seatCount: current.seatCount,
        roster: current.roster,
        messages: alive,
      );
    }
  }

  void _scheduleChatExpiry() {
    _chatExpiry?.cancel();
    _chatExpiry = null;
    _pruneChat();
    int? earliest;
    for (final message in _snapshot?.messages ?? const <RoomChatMessage>[]) {
      final deadline = message.expiresAtTickMs;
      if (deadline != null && (earliest == null || deadline < earliest)) {
        earliest = deadline;
      }
    }
    if (earliest != null) {
      final delay = earliest - nowMs();
      _chatExpiry = Timer(Duration(milliseconds: delay < 1 ? 1 : delay), () {
        _scheduleChatExpiry();
        _changed();
      });
    }
  }

  void _clearSnapshot() {
    _chatExpiry?.cancel();
    _chatExpiry = null;
    _snapshot = null;
  }

  bool get pending => _pending;
  bool get hasSession => _lease != null;
  RoomMemberState? get me {
    for (final member in snapshot?.roster ?? const <RoomMemberState>[]) {
      if (member.id == accountId) return member;
    }
    return null;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  bool _current(int v) => !_disposed && v == _generation;
  Future<void> _release(String lease) async {
    try {
      await gateway.leave(roomId, lease);
    } catch (_) {
      // Transport errors cannot keep the local screen active; server TTL is the backup.
    }
  }

  Future<bool> enter() async {
    if (_disposed || _pending || _lease != null || _phase == RoomPhase.active) {
      return false;
    }
    final v = ++_generation;
    _pending = true;
    _phase = RoomPhase.joining;
    _changed();
    try {
      final lease = await gateway.enter(roomId);
      if (!_current(v)) {
        if (lease != null) await _release(lease);
        return false;
      }
      if (lease == null) {
        _phase = RoomPhase.outside;
        return false;
      }
      _lease = lease;
      return await _replaceSnapshot(v, lease);
    } catch (_) {
      if (_current(v)) _phase = RoomPhase.interrupted;
      return false;
    } finally {
      if (_current(v)) {
        _pending = false;
        _changed();
      }
    }
  }

  Future<bool> _replaceSnapshot(int v, String lease) async {
    final next = await gateway.load(roomId, lease);
    if (!_current(v)) return false;
    if (next == null || !next.roster.any((m) => m.id == accountId)) {
      _lease = null;
      _clearSnapshot();
      _phase = RoomPhase.left;
      await _release(lease);
      return false;
    }
    _snapshot = next;
    _phase = RoomPhase.active;
    _scheduleChatExpiry();
    return true;
  }

  Future<bool> _withSession(
    Future<bool> Function(String lease) action, {
    bool canRecover = false,
    bool rejectionCloses = false,
  }) async {
    final lease = _lease;
    if (_disposed ||
        lease == null ||
        _pending ||
        (_phase != RoomPhase.active &&
            !(canRecover && _phase == RoomPhase.interrupted))) {
      return false;
    }
    final v = _generation;
    _pending = true;
    _changed();
    try {
      final applied = await action(lease);
      if (!_current(v)) return false;
      if (!applied && rejectionCloses) {
        _lease = null;
        _clearSnapshot();
        _phase = RoomPhase.left;
        await _release(lease);
        return false;
      }
      final visible = await _replaceSnapshot(v, lease);
      return applied && visible;
    } catch (_) {
      if (_current(v)) {
        _phase = RoomPhase.interrupted;
        _clearSnapshot();
      }
      return false;
    } finally {
      if (_current(v)) {
        _pending = false;
        _changed();
      }
    }
  }

  Future<bool> refresh() => _withSession(
    (lease) => gateway.renew(roomId, lease),
    canRecover: true,
    rejectionCloses: true,
  );
  Future<bool> setSeat(int? seat) =>
      _withSession((lease) => gateway.claim(roomId, lease, seat));
  Future<bool> changeSeatLayout(int seats) =>
      _withSession((lease) => gateway.setLayout(roomId, lease, seats));
  Future<bool> setMicRequested(bool open) =>
      _withSession((lease) => gateway.requestMicrophone(roomId, lease, open));
  Future<bool> send(String requestId, String message) async {
    final text = message.trim();
    if (text.isEmpty || text.runes.length > 500 || requestId.isEmpty) {
      return false;
    }
    return _withSession(
      (lease) async =>
          await gateway.send(roomId, lease, requestId, text) != null,
    );
  }

  /// Allows a token adapter to forward only the current lease. Recheck the
  /// generation and seat after the await instead of caching credentials.
  Future<T?> withCurrentVoiceLease<T>({
    required bool publishAudio,
    required Future<T?> Function(String roomId, String leaseId) resolve,
  }) async {
    final lease = _lease;
    final generation = _generation;
    bool eligible() =>
        _current(generation) &&
        phase == RoomPhase.active &&
        _lease == lease &&
        me != null &&
        (!publishAudio || (me?.seat != null && me?.requestedMic == true));
    if (lease == null || !eligible()) return null;
    final result = await resolve(roomId, lease);
    return eligible() ? result : null;
  }

  Future<void> leave() async {
    final v = ++_generation;
    final lease = _lease;
    _lease = null;
    _clearSnapshot();
    _phase = RoomPhase.left;
    _pending = lease != null;
    _changed();
    if (lease != null) await _release(lease);
    if (_current(v)) {
      _pending = false;
      _changed();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    final lease = _lease;
    _lease = null;
    _clearSnapshot();
    if (lease != null) unawaited(_release(lease));
    super.dispose();
  }
}
