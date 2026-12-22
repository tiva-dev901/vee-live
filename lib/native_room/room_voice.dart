import 'dart:async';

import 'package:flutter/foundation.dart';

import 'room_session.dart';

/// Interface-level voice proof only. No vendor SDK, recording, microphone,
/// or networking is bound to this staged controller.
class ScopedRoomVoiceGrant {
  const ScopedRoomVoiceGrant({
    required this.channel,
    required this.participant,
    required this.mayListen,
    required this.mayPublishAudio,
    this.providerAppId,
    this.providerToken,
    this.expiresAtUtc,
    this.monotonicDeadlineMs,
  });
  final String channel, participant;
  final bool mayListen, mayPublishAudio;
  final String? providerAppId, providerToken;
  final DateTime? expiresAtUtc;
  final int? monotonicDeadlineMs;
}

typedef ResolveRoomVoiceGrant = Future<ScopedRoomVoiceGrant?> Function({
  required bool publishAudio,
});

abstract interface class LocalVoiceCapture {
  Future<bool> requestPermissionForExplicitMicTap();
  Future<bool> joinListening(ScopedRoomVoiceGrant grant);
  Future<bool> beginPublishingAudio(ScopedRoomVoiceGrant grant);
  Future<void> stopLocalMicrophone();
  Future<void> leaveAudio();
}

abstract interface class SeparateSpeakerVoiceCapture
    implements LocalVoiceCapture {
  bool get usesSeparateSpeaker;
  Future<bool> beginSeparateSpeaker(ScopedRoomVoiceGrant receiver);
}

/// Everyone admitted in the room can receive audio. Host ownership is not an
/// audio rule: any current member with a seat can explicitly request to speak.
class NativeRoomVoice extends ChangeNotifier {
  NativeRoomVoice({
    required this.room,
    required this.capture,
    required this.resolveGrant,
  }) {
    room.addListener(_roomChanged);
  }
  final NativeRoomSession room;
  final LocalVoiceCapture capture;
  final ResolveRoomVoiceGrant resolveGrant;
  ScopedRoomVoiceGrant? _listener;
  bool _microphoneOpen = false,
      _opening = false,
      _joining = false,
      _disposed = false;
  int _revision = 0;
  int? _splitSeat;
  bool _foreground = true, _inputFocused = true, _awaitingPermission = false;
  Completer<bool>? _resumeInput;

  void _completeInputWait(bool ready) {
    final waiting = _resumeInput;
    _resumeInput = null;
    if (waiting != null) waiting.complete(ready);
  }

  Future<bool> _permissionWithFocus() async {
    _awaitingPermission = true;
    try {
      if (!await capture.requestPermissionForExplicitMicTap() ||
          _disposed ||
          !_foreground) {
        return false;
      }
      if (_inputFocused) return true;
      // Android may deliver the permission callback just before window focus
      // returns. Wait only for the original tap while still visible.
      final waiting = _resumeInput = Completer<bool>();
      try {
        return await waiting.future.timeout(
          const Duration(seconds: 3),
          onTimeout: () => false,
        );
      } finally {
        if (identical(_resumeInput, waiting)) _resumeInput = null;
      }
    } finally {
      _awaitingPermission = false;
    }
  }

  bool get listening => _listener != null;
  bool get microphoneOpen => _microphoneOpen;
  bool get _inside =>
      _foreground && room.phase == RoomPhase.active && room.me != null;
  bool _unchanged(int v) => !_disposed && _revision == v;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  bool _validListener(ScopedRoomVoiceGrant? reply) =>
      reply != null &&
      reply.mayListen &&
      !reply.mayPublishAudio &&
      reply.channel.isNotEmpty &&
      reply.participant.isNotEmpty &&
      !reply.channel.contains('*') &&
      !reply.participant.contains('*');

  Future<void> _localStop() async {
    try {
      await capture.stopLocalMicrophone();
    } catch (_) {
      // An uncertain stop tears down the transport rather than showing false success.
      _listener = null;
      _changed();
      try {
        await capture.leaveAudio();
      } catch (_) {}
    }
  }

  Future<void> _localLeave() async {
    await _localStop();
    try {
      await capture.leaveAudio();
    } catch (_) {}
  }

  Future<bool> joinListening() async {
    if (_disposed || !_inside || _joining) return false;
    if (listening) return true;
    final v = _revision;
    _joining = true;
    try {
      final grant = await resolveGrant(publishAudio: false);
      if (!_unchanged(v) || !_inside || !_validListener(grant)) return false;
      final received = await capture.joinListening(grant!);
      if (!_unchanged(v) || !_inside) {
        if (received) await _localLeave();
        return false;
      }
      if (!received) return false;
      _listener = grant;
      _changed();
      return true;
    } catch (_) {
      return false;
    } finally {
      _joining = false;
    }
  }

  Future<bool> openMicrophone() async {
    final listener = _listener;
    if (_disposed ||
        _opening ||
        !_inputFocused ||
        listener == null ||
        !_inside ||
        room.me?.seat == null) {
      return false;
    }
    if (_microphoneOpen) return true;
    _opening = true;
    final v = ++_revision;
    var attempted = false, published = false;
    try {
      final permitted = await _permissionWithFocus();
      if (!permitted ||
          !_inputFocused ||
          !_unchanged(v) ||
          !_inside ||
          room.me?.seat == null) {
        return false;
      }
      attempted = true;
      final requested = await room.setMicRequested(true);
      if (!requested || !_unchanged(v) || !_inside || room.me?.seat == null) {
        return false;
      }
      final audio = capture;
      final bool received;
      if (audio is SeparateSpeakerVoiceCapture && audio.usesSeparateSpeaker) {
        // A split configuration never asks the combined transport for
        // publisher rights, even if the separate API is unavailable.
        _splitSeat = room.me?.seat;
        received = await audio.beginSeparateSpeaker(listener);
      } else {
        final grant = await resolveGrant(publishAudio: true);
        if (!_unchanged(v) ||
            !_inside ||
            room.me?.seat == null ||
            grant == null ||
            !grant.mayListen ||
            !grant.mayPublishAudio ||
            grant.channel != listener.channel ||
            grant.participant != listener.participant) {
          return false;
        }
        received = await capture.beginPublishingAudio(grant);
      }
      if (!_unchanged(v) || !_inside || room.me?.seat == null) return false;
      published = received;
      if (published) {
        _microphoneOpen = true;
        _changed();
      }
      return published;
    } catch (_) {
      return false;
    } finally {
      if (!published && attempted) {
        _splitSeat = null;
        await _localStop();
        if (_inside && room.me?.requestedMic == true) {
          await room.setMicRequested(false);
        }
      }
      _opening = false;
    }
  }

  Future<void> closeMicrophone() async {
    if (_disposed) return;
    _revision++;
    _completeInputWait(false);
    _splitSeat = null;
    _microphoneOpen = false;
    final stopped = _localStop();
    _changed();
    await stopped;
    if (_inside && room.me?.requestedMic == true) {
      await room.setMicRequested(false);
    }
  }

  void _roomChanged() {
    if (_disposed) return;
    if (!_inside) {
      if (_listener != null || _joining || _opening) {
        _revision++;
        _listener = null;
        _splitSeat = null;
        _microphoneOpen = false;
        unawaited(_localLeave());
        _changed();
      }
      return;
    }
    final splitSeat = _splitSeat;
    if (splitSeat != null && room.me?.seat != splitSeat) {
      unawaited(closeMicrophone());
      return;
    }
    if (_microphoneOpen &&
        (room.me?.seat == null || room.me?.requestedMic != true)) {
      unawaited(closeMicrophone());
    }
  }

  /// A visible permission dialog can take window focus without backgrounding.
  /// Never start capture unfocused; only admit the already explicit permission
  /// tap when focus returns. Stop active/arming speech without leaving receive.
  void pauseInput() {
    if (_disposed || !_foreground || !_inputFocused) return;
    _inputFocused = false;
    if (_microphoneOpen || (_opening && !_awaitingPermission)) {
      unawaited(closeMicrophone());
    }
  }

  /// Foreground-only audio: stop the capture path before any network leave.
  /// Resuming only permits a new explicit join and mic tap.
  void suspend() {
    if (_disposed || !_foreground) return;
    _foreground = false;
    _inputFocused = false;
    _completeInputWait(false);
    _revision++;
    _listener = null;
    _splitSeat = null;
    _microphoneOpen = false;
    unawaited(_localLeave());
    _changed();
  }

  void resume() {
    if (_disposed) return;
    _foreground = true;
    _inputFocused = true;
    _completeInputWait(true);
  }

  /// An independently closed speaker must not hide or stop the receiver.
  void speakerTransportLost() {
    if (_disposed || (!_microphoneOpen && !_opening)) return;
    _revision++;
    _splitSeat = null;
    _microphoneOpen = false;
    _changed();
    if (_inside && room.me?.requestedMic == true) {
      unawaited(room.setMicRequested(false));
    }
  }

  /// A provider transport failure cannot keep the UI showing that the mic
  /// is active. Explicit re-entry is needed; this never restarts capture.
  void transportLost() {
    if (_disposed) return;
    _revision++;
    _listener = null;
    _splitSeat = null;
    _microphoneOpen = false;
    _changed();
    if (_inside && room.me?.requestedMic == true) {
      unawaited(room.setMicRequested(false));
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _completeInputWait(false);
    _revision++;
    room.removeListener(_roomChanged);
    _listener = null;
    _microphoneOpen = false;
    unawaited(_localLeave());
    super.dispose();
  }
}
