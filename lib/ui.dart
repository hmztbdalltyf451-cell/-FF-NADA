import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

final accent = ValueNotifier<Color>(const Color(0xFFD9DDE4));

final wallpaper = ValueNotifier<Uint8List?>(null);

final shape = ValueNotifier<int>(0);
OutlinedBorder shapeOf(double r) => switch (shape.value) {
  1 => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r)),
  2 => const StadiumBorder(),
  _ => BeveledRectangleBorder(borderRadius: BorderRadius.circular(r)),
};

final navKey = GlobalKey<NavigatorState>();

Future<void>? _ctx;
/// يسمح للموسيقى والمؤثرات بالعمل معاً دون أن يقطع أحدها الآخر
Future<void> audioContext() => _ctx ??= () async {
  try {
    await AudioPlayer.global.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
  } catch (_) {}
}();

class Sfx {
  static final _p = List.generate(3, (_) => AudioPlayer());
  static int _i = 0;
  static Future<void> init() async {
    await audioContext();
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
  /// تشغيل مؤثر مرة واحدة (ffffff / njnj / gfgf ...)
  static Future<void> play(String file, {VoidCallback? onDone}) async {
    try {
      await audioContext();
      final p = AudioPlayer();
      p.onPlayerComplete.first.then((_) { p.dispose(); onDone?.call(); });
      await p.play(AssetSource(file));
    } catch (_) {
      onDone?.call();
    }
  }
}

/// موسيقى الخلفية: assets/free.mp3 (تكرار) - المستوى الافتراضي 43%
class Music {
  static const defaultVolume = 0.43;
  static final AudioPlayer _p = AudioPlayer();
  static double volume = defaultVolume;
  static bool on = true;
  static bool _wanted = false, _bg = false, _loaded = false;
  static SharedPreferences? _prefs;

  static void load(SharedPreferences p) {
    _prefs = p;
    volume = p.getDouble('mvol') ?? defaultVolume;
    on = p.getBool('mon') ?? true;
    WidgetsBinding.instance.addObserver(_Life());
  }
  /// تبدأ الموسيقى (تُستدعى عند انتهاء njnj أو عند فتح التطبيق بحساب محفوظ)
  static Future<void> start() { _wanted = true; return _apply(); }

  static Future<void> _apply() async {
    try {
      await audioContext();
      final active = _wanted && on && volume > 0 && !_bg;
      if (active) {
        if (!_loaded) {
          _loaded = true;
          await _p.setReleaseMode(ReleaseMode.loop);
          await _p.play(AssetSource('free.mp3'), volume: volume);
        } else {
          await _p.setVolume(volume);
          if (_p.state != PlayerState.playing) await _p.resume();
        }
      } else if (_loaded && _p.state == PlayerState.playing) {
        await _p.pause();
      }
    } catch (_) {
      _loaded = false;
    }
  }
  static Future<void> setVolume(double v) {
    volume = v;
    if (v > 0) on = true;
    return _apply();
  }
  static Future<void> toggle() {
    on = !on;
    if (on && volume <= 0) volume = defaultVolume;
    save();
    return _apply();
  }
  static void save() {
    _prefs?.setDouble('mvol', volume);
    _prefs?.setBool('mon', on);
  }
}
class _Life with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    Music._bg = s == AppLifecycleState.paused;
    Music._apply();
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
    IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _Hang(c), size: Size.infinite))),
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
  final Widget? leading, trailing;
  final Color? tint;
  const MetalButton(this.text, {super.key, this.icon, this.onTap, this.glow, this.phase = 0, this.charm = true, this.leading, this.trailing, this.tint});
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
    final tint = widget.tint ?? accent.value;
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
                      colors: [const Color(0xFF555A61), tint, const Color(0xFF555A61), glow, const Color(0xFFFFD36A), const Color(0xFF555A61)],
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
                  if (widget.leading != null) ...[widget.leading!, const SizedBox(width: 10)],
                  if (widget.icon != null) ...[Icon(widget.icon, color: tint), const SizedBox(width: 8)],
                  Flexible(child: Text(widget.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: tint, fontSize: 17, fontWeight: FontWeight.w900,
                      shadows: const [Shadow(offset: Offset(0, 2), blurRadius: 3)]))),
                  if (widget.trailing != null) ...[const SizedBox(width: 10), widget.trailing!],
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

/// خيطان يتدليان من زاوية الشاشة، عليهما FF (أبيض + برتقالي) ويتمايلان كسائل يذوب
class _Hang extends CustomPainter {
  final Animation<double> a;
  _Hang(this.a) : super(repaint: a);
  static const _specs = [
    (26.0, 150.0, 0.0, Color(0xFFFFFFFF)),
    (64.0, 195.0, 1.7, Color(0xFFFF8A1E)),
  ];
  @override
  void paint(Canvas canvas, Size s) {
    final t = a.value * 2 * pi;
    for (final (x0, len, ph, col) in _specs) {
      const n = 30;
      final pts = <Offset>[];
      for (var i = 0; i <= n; i++) {
        final u = i / n;
        final sway = sin(2 * t + ph - u * 2.2) * 9 * u + sin(3 * t + ph + u * 5) * 2.5 * u * u;
        pts.add(Offset(x0 + sway, len * u));
      }
      final drop = (a.value * 2 + ph / (2 * pi)) % 1;
      final left = <Offset>[], right = <Offset>[];
      for (var i = 0; i <= n; i++) {
        final u = i / n;
        final prev = pts[max(i - 1, 0)], next = pts[min(i + 1, n)];
        final d = next - prev;
        final l = d.distance == 0 ? 1.0 : d.distance;
        final nx = -d.dy / l, ny = d.dx / l;
        final bulge = 2.6 * exp(-pow((u - drop) / .07, 2));
        final w = (2.6 - 1.2 * u + bulge) / 2;
        left.add(pts[i] + Offset(nx * w, ny * w));
        right.add(pts[i] - Offset(nx * w, ny * w));
      }
      final path = Path()..moveTo(left.first.dx, left.first.dy);
      for (final p in left.skip(1)) { path.lineTo(p.dx, p.dy); }
      for (final p in right.reversed) { path.lineTo(p.dx, p.dy); }
      path.close();
      canvas.drawPath(path, Paint()..color = col.withOpacity(.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawPath(path, Paint()..color = col.withOpacity(.92));
      canvas.drawCircle(pts.first, 3, Paint()..color = const Color(0xFF9AA0A8));

      final end = pts.last, d = pts.last - pts[n - 1];
      final tp = TextPainter(
        text: TextSpan(text: 'F', style: TextStyle(color: col, fontSize: 30, fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic, shadows: [Shadow(color: col, blurRadius: 12)])),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(end.dx, end.dy);
      canvas.rotate(-atan2(d.dx, d.dy));
      tp.paint(canvas, Offset(-tp.width / 2, -3));
      canvas.restore();
    }
  }
  @override
  bool shouldRepaint(_) => false;
}

// ───────────── بطاقات الأخطاء والتأكيد ─────────────
class _Art {
  final String asset;
  final double ar, l, t, w, h, by;
  const _Art(this.asset, this.ar, this.l, this.t, this.w, this.h, this.by);
}
// l,t,w,h = مستطيل النص داخل الصورة (نسب)، by = ارتفاع حافة الأزرار
const _red = _Art('assets/card_red.png', 1.7768, .50, .385, .37, .20, .665);
const _blue = _Art('assets/card_blue.png', 1.7758, .50, .375, .41, .22, .69);

class CardBtn {
  final String label;
  final bool primary;
  /// إن كانت null يُغلق البطاقة فقط
  final void Function(VoidCallback close)? onTap;
  const CardBtn(this.label, {this.primary = false, this.onTap});
}

class GameCard extends StatelessWidget {
  final bool bad;
  final String title;
  final String? message;
  final Widget? body;
  final List<CardBtn> buttons;
  const GameCard({super.key, required this.bad, required this.title, this.message, this.body, required this.buttons});

  @override
  Widget build(BuildContext context) {
    final art = bad ? _red : _blue;
    final tc = bad ? const Color(0xFFFF6A6A) : const Color(0xFF9CCBFF);
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(builder: (_, bc) {
        final w = min(bc.maxWidth - 8, 640.0);
        final h = w / art.ar;
        final bw = w * art.w;
        void close() => Navigator.of(context).pop();
        return SizedBox(width: w, height: h, child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: Image.asset(art.asset, fit: BoxFit.fill, filterQuality: FilterQuality.high)),
          Positioned(
            left: w * art.l, top: h * art.t, width: bw, height: h * art.h,
            child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: bw, child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tc, fontSize: 17, fontWeight: FontWeight.w900,
                      shadows: [Shadow(color: tc, blurRadius: 8)])),
              if (message != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(message!,
                  textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.25))),
              if (body != null) Padding(padding: const EdgeInsets.only(top: 4), child: body!),
            ]))),
          ),
          Positioned(
            left: w * art.l, width: bw, top: h * art.by - 21,
            child: Row(children: [
              for (final b in buttons) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _CardButton(b, bad: bad, onTap: () => b.onTap == null ? close() : b.onTap!(close)))),
            ]),
          ),
        ]));
      }),
    );
  }
}

class _CardButton extends StatefulWidget {
  final CardBtn b;
  final bool bad;
  final VoidCallback onTap;
  const _CardButton(this.b, {required this.bad, required this.onTap});
  @override
  State<_CardButton> createState() => _CardButtonState();
}
class _CardButtonState extends State<_CardButton> {
  bool down = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.bad ? const Color(0xFFFF2B2B) : const Color(0xFF4C9BFF);
    final p = widget.b.primary;
    return GestureDetector(
      onTapDown: (_) { setState(() => down = true); Sfx.click(); },
      onTapUp: (_) => setState(() => down = false),
      onTapCancel: () => setState(() => down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: down ? .93 : 1, duration: const Duration(milliseconds: 60),
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            shape: BeveledRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: c, width: 1.6)),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: p ? [c.withOpacity(.85), const Color(0xFF14080A)] : [const Color(0xFF2A2C33), const Color(0xFF08080A)]),
            shadows: [BoxShadow(color: c.withOpacity(down ? .9 : .5), blurRadius: down ? 18 : 10)],
          ),
          child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(widget.b.label, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900,
                  shadows: [Shadow(offset: Offset(0, 2), blurRadius: 3)])))),
        ),
      ),
    );
  }
}

/// يعرض بطاقة (حمراء للأخطاء، زرقاء للتأكيد) ويشغّل صوت ffffff لحظة الظهور
Future<void> showCard({
  BuildContext? context,
  required bool bad,
  required String title,
  String? message,
  Widget? body,
  required List<CardBtn> buttons,
  bool dismissible = false,
}) {
  final ctx = context ?? navKey.currentState?.overlay?.context;
  if (ctx == null) return Future.value();
  Sfx.play('ffffff.mp3');
  return showGeneralDialog(
    context: ctx,
    barrierDismissible: dismissible,
    barrierLabel: 'card',
    barrierColor: Colors.black87,
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (_, __, ___) => SafeArea(child: Center(
        child: GameCard(bad: bad, title: title, message: message, body: body, buttons: buttons))),
    transitionBuilder: (_, a, __, child) {
      final c = CurvedAnimation(parent: a, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
      return FadeTransition(opacity: a, child: ScaleTransition(scale: Tween<double>(begin: .8, end: 1).animate(c), child: child));
    },
  );
}

Future<void> popup(String m, {bool bad = false, String? title, BuildContext? context}) =>
    showCard(context: context, bad: bad, title: title ?? (bad ? 'خطأ' : 'تنبيه'), message: m,
        buttons: const [CardBtn('حسناً', primary: true)]);

// ───────────── دائرة التحميل والضباب ─────────────
class LoadingRing extends StatefulWidget {
  const LoadingRing({super.key});
  @override
  State<LoadingRing> createState() => _RingState();
}
class _RingState extends State<LoadingRing> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(size: const Size(84, 84), painter: _RingPainter(c)));
}
class _RingPainter extends CustomPainter {
  final Animation<double> a;
  _RingPainter(this.a) : super(repaint: a);
  @override
  void paint(Canvas canvas, Size s) {
    final r = Rect.fromCircle(center: s.center(Offset.zero), radius: s.width / 2 - 6);
    canvas.drawArc(r, 0, 2 * pi, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 5..color = Colors.white24);
    final rot = a.value * 2 * pi;
    canvas.drawArc(r, rot, 1.7, false, Paint()
      ..style = PaintingStyle.stroke..strokeWidth = 6..strokeCap = StrokeCap.round..color = Colors.white
      ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 2));
    canvas.drawArc(r, -rot * 1.4 + pi, .7, false, Paint()
      ..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round..color = const Color(0xFFFF8A1E));
  }
  @override
  bool shouldRepaint(_) => false;
}

/// ضباب رمادي متحرك
class Fog extends StatefulWidget {
  final double opacity;
  const Fog({super.key, required this.opacity});
  @override
  State<Fog> createState() => _FogState();
}
class _FogState extends State<Fog> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => IgnorePointer(child: Opacity(
      opacity: widget.opacity.clamp(0.0, 1.0),
      child: SizedBox.expand(child: CustomPaint(painter: _FogPainter(c)))));
}
class _FogPainter extends CustomPainter {
  final Animation<double> a;
  _FogPainter(this.a) : super(repaint: a);
  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF6F737A));
    for (var i = 0; i < 7; i++) {
      final t = a.value * 2 * pi;
      final c = Offset(s.width * (.5 + .45 * sin(t + i * .9)), s.height * ((i + .5) / 7 + .06 * cos(2 * t + i)));
      final r = Rect.fromCircle(center: c, radius: s.width * .8);
      canvas.drawRect(Offset.zero & s, Paint()..shader = const RadialGradient(
          colors: [Color(0xCCC4C7CD), Color(0x00C4C7CD)]).createShader(r));
    }
  }
  @override
  bool shouldRepaint(_) => false;
}

/// انتقال: يبدأ بضباب كامل ثم ينقشع لتظهر الواجهة
Route<T> fogRoute<T>(Widget page) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 1200),
  pageBuilder: (_, __, ___) => page,
  transitionsBuilder: (_, a, __, child) => Stack(fit: StackFit.expand, children: [
    FadeTransition(opacity: CurvedAnimation(parent: a, curve: const Interval(.3, 1)), child: child),
    AnimatedBuilder(animation: a, builder: (_, __) => Fog(opacity: 1 - Curves.easeIn.transform(a.value))),
  ]),
);

/// بطاقة تأكيد (زرقاء أو حمراء) تُرجع true عند الموافقة
Future<bool> confirmCard(String title, String message, {bool bad = false, String yes = 'تأكيد', String no = 'إلغاء', BuildContext? context}) {
  final done = Completer<bool>();
  showCard(context: context, bad: bad, title: title, message: message, buttons: [
    CardBtn(yes, primary: true, onTap: (close) { if (!done.isCompleted) done.complete(true); close(); }),
    CardBtn(no, onTap: (close) { if (!done.isCompleted) done.complete(false); close(); }),
  ]).then((_) { if (!done.isCompleted) done.complete(false); });
  return done.future;
}


/// انتقال بدخان ناعم من المقدمة إلى الواجهة
Route<T> smokeRoute<T>(Widget page) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 1500),
  pageBuilder: (_, __, ___) => page,
  transitionsBuilder: (_, a, __, child) => Stack(fit: StackFit.expand, children: [
    FadeTransition(opacity: CurvedAnimation(parent: a, curve: const Interval(.3, 1, curve: Curves.easeOut)),
        child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child)),
    IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _Smoke(a), size: Size.infinite))),
  ]),
);
class _Smoke extends CustomPainter {
  final Animation<double> a;
  _Smoke(this.a) : super(repaint: a);
  @override
  void paint(Canvas canvas, Size s) {
    final t = a.value;
    final fade = (1 - ((t - .15) / .85).clamp(0.0, 1.0));
    if (fade <= 0) return;
    final r = Random(11);
    const cols = [Color(0xFFB0B0B0), Color(0xFFE53935), Color(0xFF2EAA5A), Color(0xFFD0D0D0)];
    for (var i = 0; i < 14; i++) {
      final x = r.nextDouble() * s.width, y0 = r.nextDouble() * s.height;
      final rad = s.width * (.28 + r.nextDouble() * .3);
      final c = Offset(x + sin(t * 3 + i) * 30, y0 - t * s.height * (.25 + r.nextDouble() * .25));
      final col = cols[i % cols.length].withOpacity(.55 * fade);
      canvas.drawCircle(c, rad, Paint()..shader = RadialGradient(colors: [col, col.withOpacity(0)]).createShader(Rect.fromCircle(center: c, radius: rad)));
    }
  }
  @override
  bool shouldRepaint(_Smoke o) => false;
}
