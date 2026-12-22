import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'room_voice.dart';

abstract interface class RoomSoundOutput {
  Future<bool> setIncomingRoomSoundMuted(bool muted);
}

class NativeRoomAudioBinding {
  const NativeRoomAudioBinding({required this.voice, required this.sound});
  final NativeRoomVoice voice;
  final NativeRoomSound sound;
  void dispose() {
    sound.dispose();
    voice.dispose();
  }
}

/// Join as a listener only after the person taps. Mic permission is separate.
class VeeRoomJoinAudio extends StatefulWidget {
  const VeeRoomJoinAudio({super.key, required this.audio});
  final NativeRoomAudioBinding audio;
  @override
  State<VeeRoomJoinAudio> createState() => _VeeRoomJoinAudioState();
}

class _VeeRoomJoinAudioState extends State<VeeRoomJoinAudio> {
  bool _joining = false;
  Future<void> _join() async {
    if (_joining) return;
    setState(() => _joining = true);
    final joined = await widget.audio.voice.joinListening();
    if (!mounted) return;
    setState(() => _joining = false);
    if (!joined) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('صوت الروم مش متاح دلوقتي.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.audio.voice,
    builder: (_, _) => widget.audio.voice.listening
        ? VeeRoomSpeakerControl(sound: widget.audio.sound)
        : TextButton(
            key: const ValueKey('vee-group-listen'),
            onPressed: _joining ? null : () => unawaited(_join()),
            child: Text(_joining ? 'جاري تشغيل الصوت' : 'اسمع الروم'),
          ),
  );
}

/// Speaker mute affects only the current phone's received audio. It never
/// asks for microphone permission, changes the publisher role, or mutes a peer.
class NativeRoomSound extends ChangeNotifier {
  NativeRoomSound({required this.voice, required this.output}) {
    voice.addListener(_connectionChanged);
  }
  final NativeRoomVoice voice;
  final RoomSoundOutput output;
  bool _muted = false, _busy = false, _disposed = false;
  int _revision = 0;
  bool get muted => _muted;
  bool get busy => _busy;

  void _connectionChanged() {
    if (_disposed || voice.listening) return;
    _revision++;
    if (_muted || _busy) {
      _muted = _busy = false;
      notifyListeners();
    }
  }

  Future<bool> toggle() async {
    if (_disposed || _busy || !voice.listening) return false;
    final v = ++_revision, next = !_muted;
    _busy = true;
    notifyListeners();
    try {
      final applied = await output.setIncomingRoomSoundMuted(next);
      if (!applied || _disposed || _revision != v || !voice.listening) {
        return false;
      }
      _muted = next;
      return true;
    } catch (_) {
      return false;
    } finally {
      if (!_disposed && _revision == v) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    voice.removeListener(_connectionChanged);
    super.dispose();
  }
}

class VeeMicrophoneControl extends StatefulWidget {
  const VeeMicrophoneControl({super.key, required this.voice});
  final NativeRoomVoice voice;
  @override
  State<VeeMicrophoneControl> createState() => _VeeMicrophoneControlState();
}

class _VeeMicrophoneControlState extends State<VeeMicrophoneControl> {
  bool _busy = false;
  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (widget.voice.microphoneOpen) {
        await widget.voice.closeMicrophone();
      } else if (!await widget.voice.openMicrophone() && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('المايك ما اتفتحش.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.voice, widget.voice.room]),
    builder: (_, _) {
      final open = widget.voice.microphoneOpen;
      return VeeRoomAudioButton(
        key: const ValueKey('vee-room-microphone'),
        label: open ? 'اقفل المايك' : 'افتح المايك',
        glyph: VeeAudioGlyph.microphone,
        muted: !open,
        enabled:
            !_busy &&
            widget.voice.listening &&
            widget.voice.room.me?.seat != null,
        onTap: () => unawaited(_toggle()),
      );
    },
  );
}

class VeeRoomSpeakerControl extends StatelessWidget {
  const VeeRoomSpeakerControl({super.key, required this.sound});
  final NativeRoomSound sound;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([sound, sound.voice]),
    builder: (_, _) => VeeRoomAudioButton(
      key: const ValueKey('vee-room-speaker'),
      label: sound.muted ? 'شغّل صوت الروم عندك' : 'اكتم صوت الروم عندك',
      glyph: VeeAudioGlyph.speaker,
      muted: sound.muted,
      enabled: sound.voice.listening && !sound.busy,
      onTap: () async {
        if (!await sound.toggle() && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('صوت الروم ما اتغيّرش.')),
          );
        }
      },
    ),
  );
}

enum VeeAudioGlyph { microphone, speaker }

/// Original outline glyphs and subtle depth: a capsule-and-yoke microphone,
/// and a cone with sound arcs. Slash means local off; color is secondary.
class VeeRoomAudioButton extends StatelessWidget {
  const VeeRoomAudioButton({
    super.key,
    required this.label,
    required this.glyph,
    required this.muted,
    required this.enabled,
    required this.onTap,
  });
  final String label;
  final VeeAudioGlyph glyph;
  final bool muted, enabled;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    padding: const EdgeInsets.all(4),
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    onPressed: enabled ? onTap : null,
    icon: Opacity(
      opacity: enabled ? 1 : .42,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xff293743), Color(0xff111c27)],
          ),
          border: Border.all(
            color: !muted ? const Color(0xff4e7a7c) : const Color(0xff425361),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 4,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: CustomPaint(painter: _VeeAudioPainter(glyph, muted)),
        ),
      ),
    ),
  );
}

class _VeeAudioPainter extends CustomPainter {
  const _VeeAudioPainter(this.glyph, this.muted);
  final VeeAudioGlyph glyph;
  final bool muted;
  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.scale(s.width / 24, s.height / 24);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = muted ? const Color(0xffd3e0e6) : const Color(0xff7beedc);
    if (glyph == VeeAudioGlyph.microphone) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(8.9, 2, 6.2, 12.6),
          const Radius.circular(3.1),
        ),
        p,
      );
      c.drawPath(
        Path()
          ..moveTo(5.8, 11)
          ..lineTo(5.8, 12.3)
          ..cubicTo(5.8, 20, 18.2, 20, 18.2, 12.3)
          ..lineTo(18.2, 11),
        p,
      );
      c.drawLine(const Offset(12, 18.3), const Offset(12, 22), p);
      c.drawLine(const Offset(9.2, 22), const Offset(14.8, 22), p);
    } else {
      c.drawPath(
        Path()
          ..moveTo(3, 9)
          ..lineTo(7, 9)
          ..lineTo(12, 5)
          ..lineTo(12, 19)
          ..lineTo(7, 15)
          ..lineTo(3, 15)
          ..close(),
        p,
      );
      if (!muted) {
        c.drawPath(
          Path()
            ..moveTo(15.4, 8.5)
            ..quadraticBezierTo(19, 12, 15.4, 15.5),
          p,
        );
        c.drawPath(
          Path()
            ..moveTo(18, 6)
            ..quadraticBezierTo(23, 12, 18, 18),
          p,
        );
      }
    }
    if (muted) {
      final a = const Offset(3, 3), b = const Offset(21, 21);
      c.drawLine(
        a,
        b,
        Paint()
          ..color = const Color(0xff1c2933)
          ..strokeWidth = 4.25
          ..strokeCap = StrokeCap.round,
      );
      c.drawLine(a, b, p..color = const Color(0xffe5c7b6));
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_VeeAudioPainter old) =>
      old.glyph != glyph || old.muted != muted;
}
