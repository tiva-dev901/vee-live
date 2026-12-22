import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'mic_seat_geometry.dart';
import 'room_session.dart';

const _black = Color(0xff10141c),
    _panel = Color(0xff1b222e),
    _line = Color(0xff354150),
    _dim = Color(0xffaeb8c4),
    _teal = Color(0xff67f1db);

/// Native room view for internal QA of the staged gateway. The route is not
/// present in the installed closed APK yet. Optional capabilities never add
/// decorative buttons: a mic must be supplied by a real voice controller.
class NativeRoomScreen extends StatefulWidget {
  const NativeRoomScreen({
    super.key,
    required this.session,
    required this.title,
    required this.newMessageId,
    required this.onExit,
    this.microphone,
    this.roomSound,
    this.safetyActions,
    this.showClosedMicState = false,
    this.avatarFor,
    this.hostId,
    this.hostMovementEnabled = false,
    this.chatEnabled = true,
    this.stageBackground,
  });
  final NativeRoomSession session;
  final String title;
  final String Function() newMessageId;
  final VoidCallback onExit;
  final Widget? microphone, roomSound, safetyActions;
  // A staged fixture may explicitly exercise this signal. A release must
  // not enable it until the roster reflects verified room audio state.
  final bool showClosedMicState, hostMovementEnabled, chatEnabled;
  final String? hostId;
  final ImageProvider<Object>? stageBackground;
  final ImageProvider<Object>? Function(RoomMemberState person)? avatarFor;
  @override
  State<NativeRoomScreen> createState() => _NativeRoomScreenState();
}

class _NativeRoomScreenState extends State<NativeRoomScreen> {
  final composer = TextEditingController();
  String? _requestId, _sentText;
  bool _leaving = false;
  bool get _isHost {
    final hostId = widget.hostId;
    return hostId == null
        ? widget.session.me?.seat == 1
        : widget.session.accountId == hostId;
  }

  @override
  void dispose() {
    composer.dispose();
    super.dispose();
  }

  void _feedback(String label) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(label)));
    }
  }

  Future<void> _send() async {
    final text = composer.text.trim();
    if (!widget.chatEnabled || text.isEmpty || widget.session.pending) return;
    if (text != _sentText || _requestId == null) {
      _requestId = widget.newMessageId();
      _sentText = text;
    }
    final sent = await widget.session.send(_requestId!, text);
    if (!mounted) return;
    if (sent && composer.text.trim() == text) {
      composer.clear();
      _sentText = null;
      _requestId = null;
    }
    if (!sent) _feedback('الرسالة ما اتبعتتش. جرّب تاني.');
  }

  Future<void> _exit() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    await widget.session.leave();
    if (!mounted) return;
    setState(() => _leaving = false);
    widget.onExit();
  }

  Future<void> _seat(int? n) async {
    final applied = await widget.session.setSeat(n);
    if (!applied) _feedback('المقعد مش متاح دلوقتي.');
  }

  Future<void> _layout(int seats) async {
    final changed = await widget.session.changeSeatLayout(seats);
    if (!changed) _feedback('عدد المقاعد ما اتغيّرش. جرّب تاني.');
  }

  Future<void> _chooseLayout(int current) async {
    final next = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('وضع المايك', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final n in [9, 15, 20])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Semantics(
                          selected: current == n,
                          button: true,
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(ctx).pop(n),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.fromLTRB(5, 10, 5, 9),
                              side: BorderSide(
                                color: current == n ? _teal : _line,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ExcludeSemantics(
                                  child: SizedBox(
                                    width: 67,
                                    height: 58,
                                    child: CustomPaint(
                                      painter: _LayoutMini(n, current == n),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '$n مقاعد',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || next == null || next == current) return;
    await _layout(next);
  }

  void _members(RoomSnapshot snapshot) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          shrinkWrap: true,
          children: [
            Text(
              'الموجودين في الروم',
              style: Theme.of(ctx).textTheme.titleLarge,
            ),
            for (final member in snapshot.roster)
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(member.label),
                subtitle: Text(
                  member.seat == 1
                      ? 'المضيف'
                      : member.seat == null
                      ? 'في الجمهور'
                      : 'مقعد ${member.seat}',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _seatTile(
    BuildContext context,
    int n,
    RoomMemberState? person, {
    bool host = false,
    double? gridPortrait,
  }) {
    final mine = person?.id == widget.session.accountId;
    final seatText = n.toString().padLeft(2, '0');
    final own = widget.session.me;
    final canMove =
        (!host || (_isHost && widget.hostMovementEnabled)) &&
        !_leaving &&
        !widget.session.pending &&
        own != null &&
        (!_isHost || widget.hostMovementEnabled) &&
        person == null;
    final avatar = person == null ? null : widget.avatarFor?.call(person);
    final closed =
        widget.showClosedMicState && person != null && !person.requestedMic;
    final diameter = gridPortrait ?? (host ? 70.0 : 54.0);
    final shape = SizedBox.square(
      dimension: diameter,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: host ? const Color(0xff233845) : _panel,
              border: Border.all(color: host || mine ? _teal : _line),
              image: avatar == null
                  ? null
                  : DecorationImage(image: avatar, fit: BoxFit.cover),
            ),
            child: avatar != null
                ? null
                : person == null
                ? const Center(
                    child: SizedBox.square(
                      dimension: 27,
                      child: CustomPaint(painter: _ChairGlyph()),
                    ),
                  )
                : Icon(
                    Icons.person_outline,
                    size: host ? 36 : 25,
                    color: _teal,
                  ),
          ),
          if (closed)
            PositionedDirectional(
              top: -4,
              end: -3,
              child: Semantics(
                label: 'المايك مقفول',
                child: DecoratedBox(
                  key: ValueKey('staged-seat-muted-$n'),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xff251c29),
                    border: Border.all(color: const Color(0xff965d71)),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(3),
                    child: Icon(
                      Icons.mic_off_outlined,
                      size: 14,
                      color: Color(0xffff8eaa),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return Semantics(
      label: host && person != null
          ? 'المضيف $seatText'
          : person == null
          ? 'مقعد $seatText فاضي'
          : 'المقعد $seatText ${person.label}',
      button: canMove,
      child: InkWell(
        key: ValueKey('staged-room-seat-$n'),
        onTap: canMove ? () => unawaited(_seat(n)) : null,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            shape,
            const SizedBox(height: 3),
            ExcludeSemantics(
              child: Text(
                person?.label ?? seatText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: person == null ? _dim : Colors.white),
              ),
            ),
            if (host && person != null && gridPortrait == null)
              const ExcludeSemantics(
                child: Text(
                  'المضيف 01',
                  style: TextStyle(color: _dim, fontSize: 10),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.session,
    builder: (context, _) {
      final stage = widget.session.phase;
      final snapshot = widget.session.snapshot;
      final geometry = MicSeatGeometry(snapshot?.seatCount ?? 9);
      final occupants = {
        for (final member in snapshot?.roster ?? const <RoomMemberState>[])
          if (member.seat != null) member.seat!: member,
      };
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_exit());
        },
        child: Scaffold(
          backgroundColor: _black,
          appBar: AppBar(
            backgroundColor: _black,
            automaticallyImplyLeading: false,
            title: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (snapshot != null && widget.safetyActions != null)
                widget.safetyActions!,
              if (snapshot != null && _isHost)
                IconButton(
                  tooltip: 'عدد المقاعد',
                  onPressed: _leaving || widget.session.pending
                      ? null
                      : () => unawaited(_chooseLayout(snapshot.seatCount)),
                  icon: const Icon(Icons.view_module_outlined),
                ),

              IconButton(
                tooltip: 'اخرج من الروم',
                onPressed: _leaving ? null : _exit,
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
          body: DecoratedBox(
            decoration: BoxDecoration(
              image: widget.stageBackground == null
                  ? null
                  : DecorationImage(
                      image: widget.stageBackground!,
                      fit: BoxFit.cover,
                      colorFilter: const ColorFilter.mode(
                        Color(0x66101829),
                        BlendMode.srcATop,
                      ),
                    ),
            ),
            child: SafeArea(
              child: snapshot == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (stage == RoomPhase.joining || _leaving)
                            const CircularProgressIndicator(),
                          if (stage == RoomPhase.interrupted) ...[
                            const Text('الاتصال بالروم اتقطع.'),
                            TextButton(
                              onPressed: widget.session.pending
                                  ? null
                                  : () async {
                                      if (widget.session.hasSession) {
                                        await widget.session.refresh();
                                      } else {
                                        await widget.session.enter();
                                      }
                                    },
                              child: const Text('حاول تاني'),
                            ),
                          ],
                          if (stage == RoomPhase.left && !_leaving)
                            const Text('خرجت من الروم.'),
                          if (stage == RoomPhase.outside && !_leaving)
                            const Text('الروم مش متاحة دلوقتي.'),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        Expanded(
                          child: ListView(
                            padding: EdgeInsets.fromLTRB(
                              geometry.separateFirstSeat ? 14 : 6.5,
                              18,
                              geometry.separateFirstSeat ? 14 : 6.5,
                              10,
                            ),
                            children: [
                              if (geometry.separateFirstSeat) ...[
                                Center(
                                  child: SizedBox(
                                    width: 130,
                                    child: _seatTile(
                                      context,
                                      1,
                                      occupants[1],
                                      host: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 13),
                              ],
                              LayoutBuilder(
                                builder: (context, limits) {
                                  final portrait = geometry.separateFirstSeat
                                      ? null
                                      : geometry.portraitDiameter(
                                          (limits.maxWidth - 15) /
                                              geometry.columns,
                                        );
                                  return GridView.count(
                                    crossAxisCount: geometry.columns,
                                    shrinkWrap: true,
                                    mainAxisExtent: portrait == null
                                        ? 76
                                        : portrait + 23,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    mainAxisSpacing: geometry.separateFirstSeat
                                        ? 7
                                        : 12,
                                    children: [
                                      for (
                                        var n = geometry.firstGridSeat;
                                        n <= snapshot.seatCount;
                                        n++
                                      )
                                        _seatTile(
                                          context,
                                          n,
                                          occupants[n],
                                          host: n == 1,
                                          gridPortrait: portrait,
                                        ),
                                    ],
                                  );
                                },
                              ),
                              if (!_isHost && widget.session.me?.seat != null)
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: TextButton(
                                    onPressed:
                                        _leaving || widget.session.pending
                                        ? null
                                        : () => unawaited(_seat(null)),
                                    child: const Text('انزل من المقعد'),
                                  ),
                                ),
                              const SizedBox(height: 12),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: _panel,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text(
                                    'الموجودين: ${snapshot.roster.length}',
                                    style: const TextStyle(color: _dim),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (!widget.chatEnabled)
                                const Text(
                                  'المحادثة مش متاحة في النسخة دي.',
                                  style: TextStyle(color: _dim),
                                ),
                              if (widget.chatEnabled &&
                                  snapshot.messages.isEmpty)
                                const Text(
                                  'مفيش رسائل في الروم لسه.',
                                  style: TextStyle(color: _dim),
                                ),
                              if (widget.chatEnabled)
                                for (final m in snapshot.messages)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 9),
                                    child: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: '${m.senderLabel}: ',
                                            style: const TextStyle(
                                              color: _teal,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          TextSpan(text: m.body),
                                        ],
                                      ),
                                    ),
                                  ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 5, 10, 7),
                          child: Row(
                            children: [
                              if (widget.chatEnabled)
                                Expanded(
                                  child: TextField(
                                    key: const ValueKey('staged-room-composer'),
                                    controller: composer,
                                    enabled:
                                        !_leaving && !widget.session.pending,
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => unawaited(_send()),
                                    decoration: InputDecoration(
                                      hintText: 'اكتب رسالة',
                                      isDense: true,
                                      filled: true,
                                      fillColor: _panel,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                    ),
                                  ),
                                ),
                              if (!widget.chatEnabled) const Spacer(),
                              const SizedBox(width: 4),
                              if (widget.microphone != null &&
                                  widget.session.me?.seat != null)
                                widget.microphone!,
                              if (widget.roomSound != null) widget.roomSound!,
                              if (widget.chatEnabled)
                                IconButton(
                                  tooltip: 'إرسال',
                                  onPressed: _leaving || widget.session.pending
                                      ? null
                                      : _send,
                                  icon: const Icon(Icons.send_outlined),
                                ),
                              IconButton(
                                tooltip: 'الموجودين',
                                onPressed: () => _members(snapshot),
                                icon: const Icon(Icons.groups_outlined),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      );
    },
  );
}

class _LayoutMini extends CustomPainter {
  const _LayoutMini(this.count, this.selected);
  final int count;
  final bool selected;
  @override
  void paint(Canvas canvas, Size size) {
    final layout = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(7),
    );
    final paint = Paint()..color = const Color(0xff101b29);
    canvas.drawRRect(layout, paint);
    paint
      ..color = _line
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(layout.deflate(0.5), paint);
    paint.style = PaintingStyle.fill;
    final geometry = MicSeatGeometry(count);
    final inset = geometry.separateFirstSeat ? 17.0 : 0.0;
    final firstColor = selected ? _teal : const Color(0xff84a99f);
    if (geometry.separateFirstSeat) {
      paint.color = firstColor;
      canvas.drawCircle(Offset(size.width / 2, 9), 3.8, paint);
    }
    for (var i = 0; i < count - geometry.firstGridSeat + 1; i++) {
      paint.color = i == 0 && !geometry.separateFirstSeat
          ? firstColor
          : const Color(0xff5a7284);
      final col = geometry.columns - 1 - (i % geometry.columns);
      final x = size.width / geometry.columns * (col + .5);
      final y =
          inset +
          (size.height - inset) /
              geometry.rows *
              ((i ~/ geometry.columns) + .5);
      canvas.drawCircle(Offset(x, y), 2.8, paint);
    }
  }

  @override
  bool shouldRepaint(_LayoutMini old) =>
      count != old.count || selected != old.selected;
}

class _ChairGlyph extends CustomPainter {
  const _ChairGlyph();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 32, size.height / 32);
    final stroke = Paint()
      ..color = _dim
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final outline = Path()
      ..moveTo(-10, -3)
      ..cubicTo(-10, -13, 10, -13, 10, -3)
      ..moveTo(-8, 9)
      ..lineTo(-8, 12)
      ..moveTo(8, 9)
      ..lineTo(8, 12)
      ..moveTo(-12, 2)
      ..cubicTo(-12, -4, -7, -5, -5, -1)
      ..lineTo(-4, 3)
      ..lineTo(4, 3)
      ..lineTo(5, -1)
      ..cubicTo(7, -5, 12, -4, 12, 2)
      ..lineTo(12, 6)
      ..quadraticBezierTo(12, 9, 9, 9)
      ..lineTo(-9, 9)
      ..quadraticBezierTo(-12, 9, -12, 6)
      ..close();
    canvas.drawPath(outline, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ChairGlyph old) => false;
}
