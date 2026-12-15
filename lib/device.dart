import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'main.dart';
import 'ui.dart';

const _ch = MethodChannel('nada/device');
Future<T?> _call<T>(String m, [Object? args]) async {
  try {
    return await _ch.invokeMethod<T>(m, args);
  } catch (_) {
    return null;
  }
}

const _ffPkgs = ['com.dts.freefiremax', 'com.dts.freefireth'];

class DevicePage extends StatefulWidget {
  final bool autoBoost;
  const DevicePage({super.key, this.autoBoost = false});
  @override
  State<DevicePage> createState() => _DevicePageState();
}
class _DevicePageState extends State<DevicePage> {
  String brand = '-', model = '-', android = '-';
  int sdk = 0;
  int ramTotal = 0, ramAvail = 0;
  double? temp;
  int level = 0;
  BatteryState charge = BatteryState.unknown;
  String net = '-';
  int? ping;
  double refresh = 60, diag = 6;
  bool ready = false, busy = false;
  Timer? timer;

  String? gamePkg, gameName;

  @override
  void initState() {
    super.initState();
    gamePkg = prefs.getString('gpkg');
    gameName = prefs.getString('gname');
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await load();
      await detectGame();
      if (widget.autoBoost && mounted) boost();
    });
    timer = Timer.periodic(const Duration(seconds: 6), (_) => live());
  }
  @override
  void dispose() { timer?.cancel(); super.dispose(); }

  Future<void> load() async {
    try {
      final a = await DeviceInfoPlugin().androidInfo;
      brand = a.brand;
      model = a.model;
      android = a.version.release;
      sdk = a.version.sdkInt;
    } catch (_) {}
    if (mounted) {
      try {
        final v = View.of(context);
        refresh = v.display.refreshRate;
        final w = v.physicalSize.width / v.devicePixelRatio, h = v.physicalSize.height / v.devicePixelRatio;
        diag = sqrt(w * w + h * h) / 160;
      } catch (_) {}
    }
    await live();
    if (mounted) setState(() => ready = true);
  }

  Future<void> live() async {
    try {
      final r = await _call<Map>('ram');
      if (r != null) { ramTotal = (r['total'] as num).toInt(); ramAvail = (r['avail'] as num).toInt(); }
      temp = await _call<double>('batteryTemp');
      level = await Battery().batteryLevel;
      charge = await Battery().batteryState;
      final n = await Connectivity().checkConnectivity();
      net = n.contains(ConnectivityResult.wifi) ? 'Wi-Fi' : n.contains(ConnectivityResult.mobile) ? 'بيانات الهاتف' : 'غير متصل';
      ping = await _ping();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<int?> _ping() async {
    try {
      final sw = Stopwatch()..start();
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 4);
      final r = await (await c.getUrl(Uri.parse('https://www.google.com/generate_204'))).close();
      await r.drain();
      c.close();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return null;
    }
  }

  Future<void> detectGame() async {
    if (gamePkg != null) return;
    final apps = await _call<List>('apps');
    if (apps == null) return;
    for (final p in _ffPkgs) {
      for (final a in apps) {
        if (a is Map && a['pkg'] == p) {
          gamePkg = p;
          gameName = '${a['label']}';
          await prefs.setString('gpkg', p);
          await prefs.setString('gname', gameName!);
          if (mounted) setState(() {});
          return;
        }
      }
    }
  }

  Future<void> pickGame() async {
    final apps = await _call<List>('apps');
    if (apps == null || !mounted) {
      if (mounted) say(context, 'تعذر قراءة التطبيقات المثبتة', bad: true);
      return;
    }
    final q = TextEditingController();
    await showModalBottomSheet(context: context, isScrollControlled: true, builder: (c) => StatefulBuilder(builder: (c, set) {
      final key = q.text.trim().toLowerCase();
      final list = apps.whereType<Map>().where((a) => key.isEmpty || '${a['label']}'.toLowerCase().contains(key)).toList();
      return SafeArea(child: SizedBox(height: MediaQuery.of(c).size.height * .75, child: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          controller: q, onChanged: (_) => set(() {}),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'ابحث عن اللعبة', filled: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(30))),
        )),
        Expanded(child: ListView(children: [
          for (final a in list)
            ListTile(
              leading: const Icon(Icons.sports_esports),
              title: Text('${a['label']}'), subtitle: Text('${a['pkg']}', style: const TextStyle(fontSize: 11)),
              trailing: a['pkg'] == gamePkg ? const Icon(Icons.check_circle, color: Colors.green) : null,
              onTap: () async {
                gamePkg = '${a['pkg']}';
                gameName = '${a['label']}';
                await prefs.setString('gpkg', gamePkg!);
                await prefs.setString('gname', gameName!);
                if (c.mounted) Navigator.pop(c);
              },
            ),
        ])),
      ])));
    }));
    q.dispose();
    if (mounted) setState(() {});
  }

  Future<bool> launch() async {
    if (gamePkg == null) {
      if (mounted) say(context, 'حدّد اللعبة أولاً', bad: true, title: 'تنبيه');
      return false;
    }
    final ok = await _call<bool>('launch', {'pkg': gamePkg}) ?? false;
    if (!ok && mounted) say(context, 'تعذر فتح اللعبة، تأكد أنها مثبتة', bad: true);
    return ok;
  }

  Future<void> boost() async {
    if (busy) return;
    setState(() => busy = true);
    final r = await _call<Map>('boost');
    await live();
    if (mounted) setState(() => busy = false);
    if (r == null) {
      if (mounted) say(context, 'تعذر تشغيل المسرّع على هذا الجهاز', bad: true);
      return;
    }
    final freed = (r['freed'] as num).toInt();
    final ok = await confirmCard(
      'اكتمل التسريع',
      'تم إيقاف ${r['killed']} تطبيقاً في الخلفية${freed > 0 ? ' وتحرير $freed MB من الذاكرة' : ''}.\nفتح ${gameName ?? 'اللعبة'} الآن؟',
      yes: 'فتح اللعبة', no: 'لاحقاً', context: mounted ? context : null,
    );
    if (ok) await launch();
  }

  // ── التوصيات ──
  int get tier {
    final g = ramTotal / 1024;
    var t = g <= 3 ? 0 : g <= 4.5 ? 1 : g <= 6.5 ? 2 : g <= 9 ? 3 : 4;
    if (refresh >= 90 && t < 4) t++;
    if (sdk > 0 && sdk < 26 && t > 0) t--;
    return t;
  }
  String get tierName => const ['ضعيف', 'متوسط', 'جيد', 'قوي', 'ممتاز'][tier];
  int _clamp(num v) => v.clamp(40, 100).round();
  int get general => _clamp(72 + tier * 5 + (refresh >= 90 ? 3 : 0) - (diag > 6.8 ? 5 : 0));
  List<(String, int)> get sens => [
    ('الحساسية العامة', general),
    ('النقطة الحمراء', _clamp(general - 4)),
    ('العدسة 2x', _clamp(general - 11)),
    ('العدسة 4x', _clamp(general - 21)),
    ('قناص AWM', _clamp(general - 33)),
  ];
  List<String> get tips => [
    'الرسومات: ${const ['سلس', 'سلس', 'قياسي', 'عالي', 'ممتاز'][tier]}',
    'الإطارات: ${tier >= 3 ? (refresh >= 90 ? 'عالي جداً / 90 FPS إن توفر' : 'عالي / 60 FPS') : tier == 2 ? 'عالي / 60 FPS' : 'متوسط / 30-60 FPS'}',
    'الظلال: ${tier >= 3 ? 'مفعّلة' : 'مُطفأة لأداء أفضل'}',
    'أغلق التطبيقات الخلفية واستخدم «المسرّع» قبل اللعب.',
  ];

  Color netColor() => ping == null ? Colors.grey : ping! < 80 ? Colors.green : ping! < 200 ? Colors.orange : Colors.red;
  String netLabel() => ping == null ? 'لا يوجد اتصال' : ping! < 80 ? 'ممتازة' : ping! < 200 ? 'جيدة' : 'ضعيفة';

  Widget card(String title, IconData icon, List<Widget> children) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xE61B1C20), Color(0xE60B0B0D)]),
      border: Border.all(color: Colors.white24), borderRadius: BorderRadius.circular(16),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, color: accent.value), const SizedBox(width: 8), Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900))]),
      const SizedBox(height: 10),
      ...children,
    ]),
  );

  Widget bar(String label, double v, String value, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label), Text(value, style: TextStyle(color: color, fontWeight: FontWeight.w900))]),
      const SizedBox(height: 4),
      TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: v.clamp(0.0, 1.0).toDouble()), duration: const Duration(milliseconds: 700),
        builder: (_, x, __) => ClipRRect(borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: x, minHeight: 9, color: color, backgroundColor: Colors.white12)),
      ),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final ramUsed = ramTotal == 0 ? 0.0 : (ramTotal - ramAvail) / ramTotal;
    final t = temp;
    final tColor = t == null ? Colors.grey : t < 38 ? Colors.green : t < 43 ? Colors.orange : Colors.red;
    final charging = charge == BatteryState.charging || charge == BatteryState.full;
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات الجهاز')),
      body: Backdrop(child: !ready
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              card('جهازك', Icons.phone_android, [
                Text('$brand $model', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('أندرويد $android  •  ${refresh.round()} Hz  •  ${diag.toStringAsFixed(1)}"  •  ${(ramTotal / 1024).toStringAsFixed(1)} GB RAM'),
                const SizedBox(height: 8),
                Text('فئة الجهاز: $tierName', style: TextStyle(color: accent.value, fontWeight: FontWeight.w900)),
              ]),
              card('حالة الجهاز الآن', Icons.monitor_heart, [
                bar('الشحن ${charging ? '⚡' : ''}', level / 100, '$level%', level <= 20 ? Colors.red : Colors.green),
                bar('الحرارة', t == null ? 0 : (t / 60), t == null ? '-' : '${t.toStringAsFixed(1)}°C', tColor),
                bar('الذاكرة المستخدمة', ramUsed, '${(ramUsed * 100).round()}%', ramUsed > .85 ? Colors.red : ramUsed > .7 ? Colors.orange : Colors.green),
                bar('الإنترنت: $net', ping == null ? 0 : (1 - (ping! / 400)).clamp(.05, 1.0).toDouble(), ping == null ? '-' : '${ping}ms • ${netLabel()}', netColor()),
              ]),
              card('أفضل حساسية مقترحة لجهازك', Icons.my_location, [
                for (final (l, v) in sens) bar(l, v / 100, '$v', accent.value),
                const Text('قيم تقريبية حسب قوة جهازك وحجم شاشته، عدّلها حسب راحتك داخل اللعبة.', style: TextStyle(color: Colors.white60, fontSize: 12)),
              ]),
              card('إعدادات رسومات مقترحة', Icons.tune, [for (final s in tips) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $s'))]),
              card('اللعبة والمسرّع', Icons.sports_esports, [
                Text('اللعبة المحددة: ${gameName ?? 'لم تُحدد'}'),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(onPressed: pickGame, icon: const Icon(Icons.search), label: const Text('تحديد اللعبة'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(onPressed: launch, icon: const Icon(Icons.play_arrow), label: const Text('فتح اللعبة'))),
                ]),
                const SizedBox(height: 12),
                MetalButton(busy ? 'جارٍ التسريع...' : 'مسرّع اللعبة', icon: Icons.rocket_launch, glow: const Color(0xFFFF3B3B), charm: false, onTap: busy ? null : boost),
                const SizedBox(height: 6),
                const Text('يغلق تطبيقات الخلفية لتحرير الذاكرة ثم يفتح اللعبة.', style: TextStyle(color: Colors.white60, fontSize: 12)),
              ]),
              card('اختصارات إعدادات الهاتف', Icons.settings, [
                Wrap(spacing: 8, children: [
                  ActionChip(label: const Text('الشاشة'), onPressed: () => _call('settings', {'action': 'android.settings.DISPLAY_SETTINGS'})),
                  ActionChip(label: const Text('توفير الطاقة'), onPressed: () => _call('settings', {'action': 'android.settings.BATTERY_SAVER_SETTINGS'})),
                  ActionChip(label: const Text('الصوت وعدم الإزعاج'), onPressed: () => _call('settings', {'action': 'android.settings.SOUND_SETTINGS'})),
                ]),
              ]),
            ])),
    );
  }
}
