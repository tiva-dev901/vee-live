import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:vee_live/native_room/native_room_screen.dart';
import 'package:vee_live/native_room/room_audio_controls.dart';
import 'package:vee_live/native_room/room_session.dart';

import 'room_gateway.dart';
import 'operator_queue.dart';
import 'verification_notice.dart';

typedef BetaRpc = Future<Object?> Function(
  String name,
  Map<String, Object?> params,
);
const _operatorUi = bool.fromEnvironment('VEE_OPEN_BETA_OPERATOR_UI');
typedef BuildBetaAudio = NativeRoomAudioBinding Function(
  NativeRoomSession room,
);

/// Candidate for the separate connected environment. Never falls back to the
/// private app or fabricates an account or a room when the server denies entry.
class OpenBetaLobby extends StatefulWidget {
  const OpenBetaLobby({
    super.key,
    required this.actor,
    required this.rpc,
    required this.onSignOut,
    this.audio,
    this.materialOperatorActions = false,
    this.eraseCase,
    this.requireApprovedNotice = false,
  });
  final String actor;
  final BetaRpc rpc;
  final Future<void> Function() onSignOut;
  final BuildBetaAudio? audio;
  final bool materialOperatorActions, requireApprovedNotice;
  final Future<bool> Function(String)? eraseCase;
  @override
  State<OpenBetaLobby> createState() => _OpenBetaLobbyState();
}

class _OpenBetaLobbyState extends State<OpenBetaLobby> {
  static final uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
  final nickname = TextEditingController();
  Map? notice;
  List<Map>? rooms;
  bool loading = false, accepted = false, hasProfile = false;
  bool noticeConfirmed = false;
  bool openingRoom = false;
  bool operatorAvailable = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    nickname.dispose();
    super.dispose();
  }

  Future<void> _perform(Future<void> Function() f) async {
    if (loading || !mounted) return;
    setState(() {
      loading = true;
      problem = null;
    });
    try {
      await f();
    } catch (_) {
      if (mounted) {
        setState(() {
          problem = 'الخدمة مش متاحة دلوقتي.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> _read() async {
    if (_operatorUi) {
      try {
        final x = await widget.rpc('fixture_operator_queues', {});
        if (mounted) {
          setState(
            () => operatorAvailable =
                x is Map &&
                x['report_queue'] is List &&
                x['removal_queue'] is List,
          );
        }
      } catch (_) {
        if (mounted) setState(() => operatorAvailable = false);
      }
    }
    final n = await widget.rpc('fixture_my_notice', {});
    final valid =
        n is Map &&
        n['version'] is String &&
        n['generation'] is int &&
        n['minimum_age'] == 18 &&
        (!widget.requireApprovedNotice ||
            (n['version'] == veeNoticeVersion &&
                n['body_ar'] == veeBeforeRoomsNotice)) &&
        n['body_ar'] is String &&
        (n['body_ar'] as String).length <= 15000 &&
        n['accepted'] is bool;
    final profile = valid && n['accepted'] == true
        ? await widget.rpc('fixture_my_profile', {})
        : null;
    final l = profile is Map
        ? await widget.rpc('fixture_list_rooms', {})
        : null;
    if (!mounted) return;
    setState(() {
      if (!valid ||
          n['version'] != notice?['version'] ||
          n['generation'] != notice?['generation'] ||
          n['body_ar'] != notice?['body_ar']) {
        noticeConfirmed = false;
      }
      notice = valid ? n : null;
      accepted = valid && n['accepted'] == true;
      hasProfile = profile is Map;
      rooms = l is List
          ? l
                .take(30)
                .whereType<Map>()
                .where(
                  (r) =>
                      r['id'] is String &&
                      uuid.hasMatch(r['id'] as String) &&
                      r['title'] is String,
                )
                .toList()
          : null;
    });
  }

  Future<void> _load() => _perform(_read);
  Future<void> _requestRemoval() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('طلب حذف الحساب'),
        content: const Text(
          'ده هيوقف دخولك للتجربة ويقدّم طلب لحذف حسابك. إرسال الطلب مش معناه إن الحذف اكتمل.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('إرسال طلب الحذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _perform(() async {
      if (await widget.rpc('fixture_request_account_removal', {}) != true) {
        throw StateError('Request rejected');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اتسجل طلب الحذف. الحساب هيخرج دلوقتي.')),
      );
      await widget.onSignOut();
    });
  }

  Future<void> _consent() => _perform(() async {
    final n = notice;
    if (n == null || !noticeConfirmed || n['minimum_age'] != 18) return;
    final ok = await widget.rpc('fixture_accept_notice', {
      'observed_version': n['version'],
      'observed_generation': n['generation'],
      'minimum_age_asserted': n['minimum_age'],
      'agreed': noticeConfirmed,
    });
    await _read();
    if (ok != true && mounted) {
      setState(() {
        problem = 'الشروط اتغيرت أو التسجيل مقفول.';
      });
    }
  });
  Future<void> _saveName() => _perform(() async {
    final value = nickname.text.trim();
    if (value.isEmpty || value.length > 32) return;
    final saved = await widget.rpc('fixture_set_display_name', {
      'nickname': value,
    });
    if (saved != true) throw StateError('Name denied');
    await _read();
  });
  Future<void> _createRoom() async {
    if (loading || openingRoom || !hasProfile || rooms == null) return;
    var titleInput = '';
    var listed = false;
    final choice = await showDialog<({String title, bool listed})>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialog) => AlertDialog(
          title: const Text('افتح روم'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                onChanged: (v) => titleInput = v,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'اسم الروم'),
              ),
              CheckboxListTile(
                value: listed,
                onChanged: (v) => setDialog(() => listed = v ?? false),
                title: const Text('اظهرها في قائمة الرومات'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () {
                final title = titleInput.trim();
                if (title.isNotEmpty && title.length <= 60) {
                  Navigator.pop(c, (title: title, listed: listed));
                }
              },
              child: const Text('افتح الروم'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    String? created;
    await _perform(() async {
      final result = await widget.rpc('fixture_create_room', {
        'title': choice.title,
        'public_room': choice.listed,
      });
      if (result is! String || !uuid.hasMatch(result)) {
        throw StateError('Room was not admitted');
      }
      created = result;
    });
    if (!mounted || created == null) return;
    await _enter({'id': created, 'title': choice.title});
    if (mounted) await _load();
  }

  Future<void> _enter(Map r) async {
    if (openingRoom || !mounted) return;
    setState(() => openingRoom = true);
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _BetaRoom(
            id: r['id'] as String,
            title: r['title'] as String,
            member: widget.actor,
            rpc: widget.rpc,
            audio: widget.audio,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => openingRoom = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Vee room fixture'),
      actions: [
        if (operatorAvailable)
          IconButton(
            tooltip: 'مراجعة أمان Vee',
            icon: const Icon(Icons.shield_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OpenBetaOperatorQueue(
                    load: () => widget.rpc('fixture_operator_queues', {}),
                    erase: widget.eraseCase,
                    removeFromRoom: widget.materialOperatorActions
                        ? (id) async =>
                              await widget.rpc(
                                'fixture_operator_remove_report_subject',
                                {'report_case': id},
                              ) ==
                              true
                        : null,
                    mark: (id) async =>
                        await widget.rpc('fixture_operator_mark_report', {
                          'report_case': id,
                        }) ==
                        true,
                  ),
                ),
              );
            },
          ),
        IconButton(
          key: const ValueKey('beta-removal'),
          tooltip: 'طلب حذف الحساب',
          onPressed: loading ? null : () => unawaited(_requestRemoval()),
          icon: const Icon(Icons.manage_accounts_outlined),
        ),
        TextButton(
          onPressed: loading
              ? null
              : () => unawaited(_perform(widget.onSignOut)),
          child: const Text('خروج'),
        ),
      ],
    ),
    body: Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (problem != null) Text(problem!),
          if (!loading && notice == null)
            const Text('الدخول مش متاح للحساب ده دلوقتي.'),
          if (notice != null && !accepted) ...[
            Text(notice!['body_ar'] as String),
            CheckboxListTile(
              key: const ValueKey('beta-consent-check'),
              title: const Text(veeRoomAcknowledgementLabel),
              value: noticeConfirmed,
              onChanged: loading
                  ? null
                  : (v) => setState(() => noticeConfirmed = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            TextButton(
              key: const ValueKey('beta-consent-accept'),
              onPressed: loading || !noticeConfirmed
                  ? null
                  : () => unawaited(_consent()),
              child: const Text(veeRoomContinueLabel),
            ),
            TextButton(
              key: const ValueKey('beta-consent-decline'),
              onPressed: loading
                  ? null
                  : () => unawaited(_perform(widget.onSignOut)),
              child: const Text('مش موافق'),
            ),
          ],
          if (accepted && !hasProfile) ...[
            TextField(
              controller: nickname,
              maxLength: 32,
              decoration: const InputDecoration(labelText: 'اسم العرض'),
            ),
            TextButton(
              onPressed: loading ? null : () => unawaited(_saveName()),
              child: const Text('حفظ الاسم'),
            ),
          ],
          if (hasProfile && rooms == null) const Text('الرومات مقفولة دلوقتي.'),
          if (hasProfile && rooms != null) ...[
            TextButton(
              onPressed: loading ? null : () => unawaited(_createRoom()),
              child: const Text('افتح روم'),
            ),
            if (rooms!.isEmpty) const Text('مفيش رومات متاحة دلوقتي.'),
            for (final r in rooms!)
              ListTile(
                title: Text(r['title'] as String),
                subtitle: widget.audio == null
                    ? null
                    : const Text('الدخول للاستماع · المايك مقفول'),
                onTap: loading || openingRoom
                    ? null
                    : () => unawaited(_enter(r)),
              ),
            TextButton(
              onPressed: loading ? null : () => unawaited(_load()),
              child: const Text('تحديث الرومات'),
            ),
          ],
        ],
      ),
    ),
  );
}

class _BetaRoom extends StatefulWidget {
  const _BetaRoom({
    required this.id,
    required this.title,
    required this.member,
    required this.rpc,
    this.audio,
  });
  final String id, title, member;
  final BetaRpc rpc;
  final BuildBetaAudio? audio;
  @override
  State<_BetaRoom> createState() => _BetaRoomState();
}

class _BetaRoomState extends State<_BetaRoom> with WidgetsBindingObserver {
  late final NativeRoomSession room;
  NativeRoomAudioBinding? binding;
  Timer? heartbeat;
  @override
  void initState() {
    super.initState();
    room = NativeRoomSession(
      roomId: widget.id,
      accountId: widget.member,
      gateway: OpenBetaRoomGateway(widget.member, widget.rpc),
    );
    binding = widget.audio?.call(room);
    WidgetsBinding.instance.addObserver(this);
    _watch();
    unawaited(_enterAndListen());
  }

  Future<void> _enterAndListen() async {
    final admitted = await room.enter();
    if (!mounted || !admitted || room.phase != RoomPhase.active) return;
    // Tapping the directory row is explicit listening, not microphone permission.
    await binding?.voice.joinListening();
  }

  void _watch() {
    heartbeat?.cancel();
    heartbeat = Timer.periodic(const Duration(seconds: 10), (_) {
      if (room.phase == RoomPhase.active ||
          room.phase == RoomPhase.interrupted) {
        unawaited(room.refresh());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      binding?.voice.resume();
      _watch(); // This does not re-enter, listen or restart an old microphone.
    } else if (state == AppLifecycleState.inactive) {
      // Permission UI and window-focus changes need not end the room. Focus is
      // still required for capture; genuine hidden/paused states leave below.
      binding?.voice.pauseInput();
    } else {
      heartbeat?.cancel();
      binding?.voice.suspend(); // Stop local audio before the network call.
      unawaited(room.leave());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    heartbeat?.cancel();
    binding?.dispose();
    room.dispose();
    super.dispose();
  }

  Future<void> _roomSafety() async {
    final list = (room.snapshot?.roster ?? const <RoomMemberState>[])
        .where((p) => p.id != room.accountId)
        .toList();
    if (room.phase != RoomPhase.active || list.isEmpty) return;
    final peer = await showModalBottomSheet<RoomMemberState>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('الأمان في الروم')),
            for (final item in list)
              ListTile(
                title: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(c, item),
              ),
          ],
        ),
      ),
    );
    if (!mounted || peer == null) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('احظر واخرج من الروم'),
              onTap: () => Navigator.pop(c, 'block'),
            ),
            for (final cat in const {
              'harassment': 'إبلاغ: مضايقة',
              'explicit-content': 'إبلاغ: محتوى غير لائق',
              'spam': 'إبلاغ: إزعاج',
              'safety': 'إبلاغ: أمان',
              'other': 'إبلاغ: سبب آخر',
            }.entries)
              ListTile(
                title: Text(cat.value),
                onTap: () => Navigator.pop(c, cat.key),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final isBlock = action == 'block';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(isBlock ? 'تأكيد الحظر' : 'إرسال الإبلاغ'),
        content: Text(peer.label),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    var ok = false;
    try {
      ok =
          await room.withCurrentVoiceLease(
            publishAudio: false,
            resolve: (id, lease) async =>
                await widget.rpc('fixture_safety_action', {
                  'room_key': id,
                  'session_key': lease,
                  'peer_alias': peer.id,
                  'action': isBlock ? 'block' : 'report',
                  'reason': isBlock ? null : action,
                }) ==
                true,
          ) ==
          true;
    } catch (_) {
      /* Never report a pending or rejected action as successful. */
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (isBlock ? 'اتسجل الحظر.' : 'اتسجل الإبلاغ.')
              : 'الإجراء ما اكتملش.',
        ),
      ),
    );
    if (ok && isBlock) {
      await room.leave();
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => NativeRoomScreen(
    session: room,
    title: widget.title,
    newMessageId: () => '',
    onExit: () => Navigator.of(context).pop(),
    chatEnabled: false,
    safetyActions: IconButton(
      tooltip: 'الأمان في الروم',
      onPressed: () => unawaited(_roomSafety()),
      icon: const Icon(Icons.shield_outlined),
    ),
    microphone: binding == null
        ? null
        : VeeMicrophoneControl(voice: binding!.voice),
    roomSound: binding == null ? null : VeeRoomJoinAudio(audio: binding!),
  );
}
