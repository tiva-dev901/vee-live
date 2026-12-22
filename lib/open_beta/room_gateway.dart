import 'package:vee_live/native_room/room_session.dart';

/// Offline fixture actions. No service transport is configured.
class OpenBetaRoomGateway implements NativeRoomGateway {
  OpenBetaRoomGateway(this.memberId, this.rpc);
  final String memberId;
  final Future<Object?> Function(String, Map<String, Object?>) rpc;
  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
  Map<String, Object?> _key(String room, String lease) => {
    'room_key': room,
    'session_key': lease,
  };

  @override
  Future<String?> enter(String roomId) async {
    final id = await rpc('fixture_enter', {'room_key': roomId});
    return id is String && _uuid.hasMatch(id) ? id : null;
  }

  @override
  Future<bool> renew(String roomId, String lease) async =>
      await rpc('fixture_refresh', _key(roomId, lease)) == true;

  @override
  Future<RoomSnapshot?> load(String roomId, String lease) async {
    final state = await rpc('fixture_voice_roster', _key(roomId, lease));
    if (state is! Map ||
        state['members'] is! List ||
        state['seat_count'] is! int) {
      return null;
    }
    final people = state['members'] as List;
    if (people.isEmpty || people.length > 50) return null;
    var self = 0;
    final rows = <RoomMemberState>[];
    for (final item in people) {
      if (item is! Map) return null;
      final alias = item['alias'], label = item['display_name'];
      final seat = item['seat'], mic = item['requested_mic'];
      if (alias is! String ||
          !_uuid.hasMatch(alias) ||
          alias == memberId ||
          label is! String ||
          label.trim().isEmpty ||
          label.length > 32 ||
          item['is_self'] is! bool ||
          (seat != null && seat is! int) ||
          mic is! bool ||
          (mic && seat == null)) {
        return null;
      }
      final local = item['is_self'] == true;
      if (local) self++;
      // Restore the caller's local ID for the room controller only. Peers
      // retain their opaque per-membership aliases; no other real ID leaves SQL.
      rows.add(
        RoomMemberState(
          id: local ? memberId : alias,
          label: label,
          seat: seat as int?,
          requestedMic: mic,
        ),
      );
    }
    if (self != 1) return null;
    try {
      return RoomSnapshot(
        seatCount: state['seat_count'] as int,
        roster: rows,
        messages: const [],
      );
    } on FormatException {
      return null;
    }
  }

  @override
  Future<bool> claim(String roomId, String lease, int? seat) async =>
      await rpc('fixture_claim_seat', {
        ..._key(roomId, lease),
        'seat_choice': seat,
      }) ==
      true;
  @override
  Future<bool> setLayout(String roomId, String lease, int seats) async => false;
  @override
  Future<bool> requestMicrophone(
    String roomId,
    String lease,
    bool open,
  ) async =>
      await rpc('fixture_set_mic', {
        ..._key(roomId, lease),
        'open_requested': open,
      }) ==
      true;
  @override
  Future<String?> send(
    String roomId,
    String lease,
    String requestId,
    String message,
  ) async => null;
  @override
  Future<void> leave(String roomId, String lease) async {
    await rpc('fixture_leave', _key(roomId, lease));
  }
}
