import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

final accent = ValueNotifier<Color>(const Color(0xFFD9DDE4));

final wallpaper = ValueNotifier<Uint8List?>(null);

final shape = ValueNotifier<int>(0);
OutlinedBorder shapeOf(double r) => switch (shape.value) {
  1 => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r)),
  2 => const StadiumBorder(),
  _ => BeveledRectangleBorder(borderRadius: BorderRadius.circular(r)),
};

class Sfx {
  static final _p = List.generate(3, (_) => AudioPlayer());
  static int _i = 0;
  static Future<void> init() async {
    for (final p in _p) {
      await p.setPlayerMode(PlayerMode.lowLatency);
      await p.setReleaseMode(ReleaseMode.stop);
      await p.setSource(AssetSource('click.mp3'));
    }
  }
  static void click() {
    final p = _p[_i++ % 3];
    p.stop().then((_) => p.resume());
  }
}

/// خلفية معتمة + 6 نجوم + شهب رمادية
class Backdrop extends StatefulWidget {
  final Widget child;
  const Backdrop({super.key, required this.child});
  @override
  State<Backdrop> createState() => _BackdropState();
}
class _BackdropState extends State<Backdrop> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    ValueListenableBuilder(valueListenable: wallpaper, builder: (_, w, __) => w == null
        ? Image.asset('assets/bg.png', fit: BoxFit.cover)
        : Image.memory(w, fit: BoxFit.cover, gaplessPlayback: true)),
    const ColoredBox(color: Color(0xB8000000)),
    RepaintBoundary(child: CustomPaint(painter: _Sky(c))),
    SafeArea(child: widget.child),
  ]);
}
class _Sky extends CustomPainter {
  final Animation<double> a;
  _Sky(this.a) : super(repaint: a);
  @override
  void paint(Canvas canvas, Size s) {
    final r = Random(7);
    for (var i = 0; i < 6; i++) {
      final o = max(0.0, sin((a.value * 3 + i / 6) * 2 * pi));
      canvas.drawCircle(Offset(r.nextDouble() * s.width, r.nextDouble() * s.height), 1.8,
          Paint()..color = Colors.white.withOpacity(o));
    }
    for (var i = 0; i < 4; i++) {
      final t = (a.value * 2 + i / 4) % 1;
      final head = Offset(s.width * (1.2 - t * 1.4) + i * 30, s.height * (i * .22 + t * .35));
      final tail = head + const Offset(60, -25);
      canvas.drawLine(head, tail, Paint()
        ..strokeWidth = 1.5
        ..shader = const LinearGradient(colors: [Colors.grey, Colors.transparent])
            .createShader(Rect.fromPoints(head, tail)));
    }
  }
  @override
  bool shouldRepaint(_) => false;
}

/// زر معدني: حافة متوهجة متحركة + تعليقة F متأرجحة
class MetalButton extends StatefulWidget {
  final String text;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? glow;
  final double phase;
  final bool charm;
  const MetalButton(this.text, {super.key, this.icon, this.onTap, this.glow, this.phase = 0, this.charm = true});
  @override
  State<MetalButton> createState() => _MetalState();
}
class _MetalState extends State<MetalButton> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  bool down = false;
  void _set(bool v) => setState(() => down = v);
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final glow = widget.glow ?? const Color(0xFFFF8A1E);
    return Opacity(
      opacity: widget.onTap == null ? .4 : 1,
      child: GestureDetector(
        onTapDown: widget.onTap == null ? null : (_) { _set(true); Sfx.click(); },
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: down ? .95 : 1,
          duration: const Duration(milliseconds: 60),
          child: Stack(clipBehavior: Clip.none, children: [
            AnimatedBuilder(
              animation: c,
              builder: (_, child) {
                final t = (c.value + widget.phase) % 1;
                return Container(
                  padding: const EdgeInsets.all(2),
                  decoration: ShapeDecoration(
                    shape: shapeOf(14),
                    gradient: SweepGradient(
                      transform: GradientRotation(t * 2 * pi),
                      colors: [const Color(0xFF555A61), accent.value, const Color(0xFF555A61), glow, const Color(0xFFFFD36A), const Color(0xFF555A61)],
                    ),
                    shadows: [BoxShadow(color: glow.withOpacity(down ? .8 : .2 + .2 * sin(t * 2 * pi).abs()), blurRadius: down ? 22 : 12)],
                  ),
                  child: child,
                );
              },
              child: Container(
                height: 58,
                decoration: ShapeDecoration(
                  shape: shapeOf(13),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [Color(0xFF3A3D43), Color(0xFF15161A), Color(0xFF26282D), Color(0xFF0B0B0D)]),
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (widget.icon != null) ...[Icon(widget.icon, color: accent.value), const SizedBox(width: 8)],
                  Text(widget.text, style: TextStyle(color: accent.value, fontSize: 17, fontWeight: FontWeight.w900,
                      shadows: const [Shadow(offset: Offset(0, 2), blurRadius: 3)])),
                ]),
              ),
            ),
            if (widget.charm)
              Positioned(left: 14, bottom: -23, child: IgnorePointer(child: AnimatedBuilder(
                animation: c,
                builder: (_, child) => Transform.rotate(
                    angle: .22 * sin((c.value * 2 + widget.phase) * 2 * pi),
                    alignment: Alignment.topCenter, child: child),
                child: Column(children: [
                  Container(width: 1.5, height: 12, color: const Color(0xFFC8CCD2)),
                  const Text('F', style: TextStyle(color: Color(0xFFFFB81E), fontSize: 15, height: 1,
                      fontStyle: FontStyle.italic, fontWeight: FontWeight.w900,
                      shadows: [Shadow(color: Color(0xFFFF8A1E), blurRadius: 8)])),
                ]),
              ))),
          ]),
        ),
      ),
    );
  }
}
