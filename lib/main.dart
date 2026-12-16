import 'dart:convert';
import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'chatlist.dart';
import 'config.dart';
import 'dev.dart';
import 'device.dart';
import 'group.dart';
import 'scripts.dart';
import 'filter.dart';
import 'media.dart';
import 'profile.dart';
import 'social.dart';
import 'ui.dart';

late SharedPreferences prefs;
late Future<void> boot;

Future<void> _boot() async {
  await Firebase.initializeApp(options: firebaseOptions);
  await FirebaseAuth.instance.authStateChanges().first;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  accent.value = Color(prefs.getInt('accent') ?? accent.value.value);
  final w = prefs.getString('bg');
  if (w != null) wallpaper.value = base64Decode(w);
  shape.value = prefs.getInt('shape') ?? 0;
  Music.load(prefs);
  boot = _boot();
  boot.then((_) {
    if (FirebaseAuth.instance.currentUser != null && prefs.getString('name') != null) Presence.start();
  }).ignore();
  Sfx.init().ignore();
  runApp(MaterialApp(
    title: 'TOMMY XIT',
    navigatorKey: navKey,
    scaffoldMessengerKey: messenger,
    debugShowCheckedModeBanner: false,
    theme: _theme(),
    builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!),
    home: const Splash(),
  ));
  watchNet();
}

ThemeData _theme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'GFF'),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'GFF'),
  );
}

void go(BuildContext c, Widget w) => Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => w));
/// رسائل التطبيق: بطاقة حمراء للأخطاء (bad) وزرقاء للتأكيد والتنبيه
void say(BuildContext c, String m, {bool bad = false, String? title}) => popup(m, bad: bad, title: title, context: c);

/// مراقبة الاتصال: فشل الاتصال (حمراء) / تبدّل الشبكة (زرقاء)
bool _offCard = false;
Future<void> watchNet() async {
  bool off(List<ConnectivityResult> r) => r.isEmpty || r.every((x) => x == ConnectivityResult.none);
  var last = await Connectivity().checkConnectivity();
  Connectivity().onConnectivityChanged.listen((r) {
    final was = last;
    last = r;
    if (off(r)) {
      if (_offCard) return;
      _offCard = true;
      showCard(bad: true, title: 'فشل الاتصال', message: 'تعذر الاتصال بالإنترنت، تحقق من الشبكة.',
          buttons: const [CardBtn('حسناً', primary: true)]).then((_) => _offCard = false);
    } else if (!off(was)) {
      if (was.contains(ConnectivityResult.wifi) && !r.contains(ConnectivityResult.wifi) && r.contains(ConnectivityResult.mobile)) {
        popup('تم التحويل إلى بيانات الهاتف', title: 'تغيّر الشبكة');
      } else if (was.contains(ConnectivityResult.mobile) && r.contains(ConnectivityResult.wifi)) {
        popup('تم الاتصال عبر Wi-Fi', title: 'تغيّر الشبكة');
      }
    }
  });
}

Future<void> contactDev(BuildContext context) async {
  try {
    final ok = await launchUrl(Uri.parse('https://wa.me/201096634807'), mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) say(context, 'تعذر فتح واتساب', bad: true);
  } catch (_) {
    if (context.mounted) say(context, 'تعذر فتح واتساب', bad: true);
  }
}

/// بطاقة التقييم: 5 نجوم + إرسال + إغلاق
Future<void> rateDialog(BuildContext context) {
  final stars = ValueNotifier<int>(0);
  final hint = ValueNotifier<String>('');
  return showCard(
    context: context,
    bad: false,
    title: 'تقييمك يهمنا 🙂',
    body: Column(mainAxisSize: MainAxisSize.min, children: [
      ValueListenableBuilder(valueListenable: stars, builder: (_, v, __) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          GestureDetector(
            onTap: () { Sfx.click(); stars.value = i; hint.value = ''; },
            child: Icon(i <= v ? Icons.star_rounded : Icons.star_outline_rounded, size: 34,
                color: i <= v ? const Color(0xFFFFC21E) : Colors.white54),
          ),
      ])),
      ValueListenableBuilder(valueListenable: hint, builder: (_, h, __) =>
          h.isEmpty ? const SizedBox(height: 0) : Text(h, style: const TextStyle(color: Color(0xFFFFB066), fontSize: 12))),
    ]),
    buttons: [
      CardBtn('إرسال', primary: true, onTap: (close) async {
        if (stars.value == 0) { hint.value = 'اختر عدد النجوم أولاً'; return; }
        try {
          await boot;
          await FirebaseDatabase.instance.ref('ratings/${FirebaseAuth.instance.currentUser!.uid}').set(
              {'s': stars.value, 't': ServerValue.timestamp, 'n': prefs.getString('name') ?? ''}).timeout(const Duration(seconds: 10));
          close();
          popup('شكراً لك على تقييمك ❤️', title: 'تم الإرسال');
        } catch (_) {
          hint.value = 'تعذر الإرسال، حاول لاحقاً';
        }
      }),
      const CardBtn('إغلاق'),
    ],
  );
}

class Splash extends StatefulWidget {
  const Splash({super.key});
  @override
  State<Splash> createState() => _SplashState();
}
class _SplashState extends State<Splash> {
  final v = VideoPlayerController.asset('assets/intro.mp4');
  bool done = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (!mounted) return; for (final p in const ['assets/bg.png', 'assets/logo.png', 'assets/avatar.png']) { precacheImage(AssetImage(p), context).ignore(); } });
    v.addListener(() {
      final x = v.value;
      if (x.hasError || (x.isInitialized && x.duration > Duration.zero && x.position >= x.duration)) next();
    });
    v.initialize().then((_) { if (mounted) { setState(() {}); v.play(); } }, onError: (_) => next());
  }
  void next() {
    if (done || !mounted) return;
    done = true;
    final known = prefs.getString('name') != null;
    if (known) Music.start();
    Navigator.pushReplacement(context, smokeRoute(known ? const Home() : const Register()));
  }
  @override
  void dispose() { v.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: Center(child: v.value.isInitialized
        ? AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v))
        : const SizedBox()),
  );
}

class Register extends StatefulWidget {
  const Register({super.key});
  @override
  State<Register> createState() => _RegState();
}
class _RegState extends State<Register> {
  final age = TextEditingController(), name = TextEditingController();
  final email = TextEditingController(), pass = TextEditingController(), pass2 = TextEditingController();
  bool login = false;
  String? gender;
  bool busy = false, fog = false;
  late DateTime t0;
  // أقل مدة تظهر فيها دائرة التحميل (يمكن تغييرها)
  static const minLoad = Duration(seconds: 5);

  String authError(String code) => switch (code) {
    'invalid-email' => 'البريد غير صحيح',
    'weak-password' => 'كلمة المرور ضعيفة',
    'email-already-in-use' || 'wrong-password' || 'invalid-credential' || 'user-not-found' =>
      login ? 'البريد أو كلمة المرور خطأ' : 'البريد مستخدم بكلمة مرور أخرى',
    'network-request-failed' => 'لا يوجد اتصال',
    'operation-not-allowed' => 'فعّل Email/Password في Firebase',
    _ => 'تعذر الدخول ($code)',
  };

  Future<void> enter(String n, String id, String? img) async {
    await prefs.setString('name', n);
    await prefs.setString('id', id);
    if (img != null) {
      await prefs.setString('photo', img);
    } else {
      await prefs.remove('photo');
    }
    Presence.start();
    try { await ensureDev(); } catch (_) {}
    try { await db.child('group/members/$me').set(true); } catch (_) {}
    final rest = minLoad - DateTime.now().difference(t0);
    if (rest > Duration.zero) await Future.delayed(rest);
    if (!mounted) return;
    setState(() => fog = true);
    await Future.delayed(const Duration(milliseconds: 750));
    if (!mounted) return;
    Sfx.play('gfgf.mp3');
    Navigator.pushReplacement(context, fogRoute(const Home()));
    devWelcome();
  }

  Future<void> save() async {
    final a = int.tryParse(age.text.trim());
    final n = name.text.trim();
    final mail = email.text.trim();
    final err = !mail.contains('@') ? 'اكتب البريد بشكل صحيح'
        : pass.text.length < 6 ? 'كلمة المرور 6 أحرف على الأقل'
        : login ? null
        : pass.text != pass2.text ? 'كلمتا المرور غير متطابقتين'
        : (a == null || a < 10 || a > 99) ? 'اكتب عمرك بشكل صحيح'
        : gender == null ? 'حدد الجنس' : checkName(n);
    if (err != null) return say(context, err, bad: true, title: 'تنبيه');
    t0 = DateTime.now();
    Sfx.play('njnj.mp3', onDone: Music.start);
    setState(() => busy = true);
    var step = 'الدخول بالبريد';
    try {
      await boot.catchError((_) { boot = _boot(); return boot; });
      final auth = FirebaseAuth.instance;
      if (login) {
        await auth.signInWithEmailAndPassword(email: mail, password: pass.text);
      } else {
        try {
          await auth.createUserWithEmailAndPassword(email: mail, password: pass.text);
        } on FirebaseAuthException catch (e) {
          // حساب أُنشئ ولم يكتمل تسجيله: ندخل به ونكمل
          if (e.code != 'email-already-in-use') rethrow;
          await auth.signInWithEmailAndPassword(email: mail, password: pass.text);
        }
      }
      final uid = auth.currentUser!.uid;
      final db = FirebaseDatabase.instance.ref();
      step = 'قراءة الحساب';
      final old = (await db.child('users/$uid').get().timeout(const Duration(seconds: 10))).value as Map?;
      if (old?['name'] != null) {
        await enter('${old!['name']}', '${old['id']}', old['photo'] as String?);
        return;
      }
      if (login) {
        if (mounted) {
          say(context, 'أكمل بيانات حسابك', title: 'تنبيه');
          setState(() { login = false; busy = false; pass2.text = pass.text; });
        }
        return;
      }
      final key = db.child('usernames/${nameKey(n)}');
      step = 'قراءة الاسم';
      final owner = (await key.get().timeout(const Duration(seconds: 10))).value;
      if (owner != null && owner != uid) {
        if (mounted) {
          say(context, 'الاسم محجوز، اختر غيره', bad: true);
          setState(() => busy = false);
        }
        return;
      }
      step = 'حجز الاسم';
      if (owner == null) await key.set(uid).timeout(const Duration(seconds: 10));
      step = 'إنشاء ID';
      String id = '';
      for (var i = 0; i < 5; i++) {
        id = '${100000000 + Random.secure().nextInt(900000000)}';
        try { await db.child('ids/$id').set(uid); break; } catch (_) { if (i == 4) rethrow; }
      }
      step = 'حفظ بيانات المستخدم';
      await db.child('users/$uid').set({'name': n, 'age': a, 'gender': gender, 'id': id});
      await enter(n, id, null);
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        final m = authError(e.code);
        if (m.startsWith('تعذر الدخول')) {
          // خطأ غير معروف: نعرض الرسالة الحقيقية من Firebase مع زر نسخ
          final full = '${e.code}: ${e.message}';
          showCard(context: context, bad: true, title: 'تعذر الدخول',
              message: full.length > 90 ? '${full.substring(0, 90)}...' : full,
              buttons: [
                const CardBtn('حسناً', primary: true),
                CardBtn('نسخ', onTap: (_) => Clipboard.setData(ClipboardData(text: full))),
              ]);
        } else {
          say(context, m, bad: true);
        }
      }
    } catch (e) {
      if (mounted) {
        final full = '$e';
        showCard(context: context, bad: true, title: 'فشل في: $step',
            message: full.length > 90 ? '${full.substring(0, 90)}...' : full,
            buttons: [
              const CardBtn('حسناً', primary: true),
              CardBtn('نسخ', onTap: (_) => Clipboard.setData(ClipboardData(text: full))),
            ]);
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Widget field(TextEditingController c, String label, TextInputType t, {bool hide = false}) => TextField(
    controller: c, keyboardType: t, obscureText: hide, autocorrect: !hide,
    decoration: InputDecoration(labelText: label, filled: true, fillColor: Colors.black54,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
  );

  @override
  Widget build(BuildContext context) => Scaffold(body: Stack(fit: StackFit.expand, children: [
    Backdrop(child: ListView(padding: const EdgeInsets.all(22), children: [
    Image.asset('assets/logo.png', height: 210),
    const SizedBox(height: 16),
    field(email, 'البريد الإلكتروني', TextInputType.emailAddress),
    const SizedBox(height: 14),
    field(pass, 'كلمة المرور', TextInputType.visiblePassword, hide: true),
    const SizedBox(height: 14),
    if (!login) ...[
      field(pass2, 'تأكيد كلمة المرور', TextInputType.visiblePassword, hide: true),
      const SizedBox(height: 14),
      field(age, 'العمر', TextInputType.number),
      const SizedBox(height: 14),
      field(name, 'اسم المستخدم', TextInputType.text),
      const SizedBox(height: 18),
      Row(children: [
        for (final g in const [('أنثى', Color(0xFFD65CFF)), ('ذكر', Color(0xFF2E9BFF)), ('مخصص', Colors.white)])
          Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: AnimatedScale(
            scale: gender == g.$1 ? 1.08 : .94, duration: const Duration(milliseconds: 120),
            child: MetalButton(g.$1, glow: g.$2, charm: false, onTap: () => setState(() => gender = g.$1)),
          ))),
      ]),
    ],
    const SizedBox(height: 28),
    MetalButton(busy ? 'جارٍ الدخول...' : login ? 'دخول' : 'إنشاء حساب',
        icon: login ? Icons.login : Icons.person_add, onTap: busy ? null : save),
    const SizedBox(height: 34),
    MetalButton(login ? 'إنشاء حساب جديد' : 'لدي حساب', charm: false,
        onTap: busy ? null : () => setState(() => login = !login)),
    const SizedBox(height: 34),
    MetalButton('ضيف 👤', charm: false, onTap: busy ? null : () => say(context, 'عذراً هذا الخيار تحت الصيانة...', bad: true, title: 'عذراً')),
  ])),
    // زر التواصل مع المطورين
    SafeArea(child: Align(alignment: Alignment.topRight, child: Padding(padding: const EdgeInsets.all(8), child: GestureDetector(
      onTap: () { Sfx.click(); contactDev(context); },
      child: Container(
        width: 42, height: 42,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black87,
            border: Border.all(color: const Color(0xFFFF8A1E), width: 1.5),
            boxShadow: const [BoxShadow(color: Color(0x88FF8A1E), blurRadius: 10)]),
        child: const Icon(Icons.support_agent, color: Colors.white, size: 24),
      ),
    )))),
    // دائرة التحميل + الضباب
    if (busy) Positioned.fill(child: Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: Color(0xCC000000), child: Center(child: LoadingRing())),
      AnimatedOpacity(opacity: fog ? 1 : 0, duration: const Duration(milliseconds: 700), child: const Fog(opacity: 1)),
    ])),
  ]));
}

final photo = ValueNotifier<int>(0);

Future<void> changePhoto(BuildContext context) async {
  final raw = await pickImage(400);
  if (raw == null || !context.mounted) return;
  final out = await Navigator.push<dynamic>(context, MaterialPageRoute(builder: (_) => CropPage(base64Decode(raw))));
  if (out == null) return;
  final img = base64Encode(out);
  try {
    await boot;
    await FirebaseDatabase.instance.ref('users/${FirebaseAuth.instance.currentUser!.uid}/photo').set(img);
    await prefs.setString('photo', img);
    photo.value++;
  } catch (_) {
    if (context.mounted) say(context, 'تعذر رفع الصورة', bad: true);
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}
class _HomeState extends State<Home> {
  @override
  void initState() {
    super.initState();
    bootHome(context);
    boot.then((_) { if (mounted) setState(() {}); }).ignore();
  }

  void tap(int i) {
    switch (i) {
      case 0: Navigator.push(context, MaterialPageRoute(builder: (_) => const ScriptsPage()));
      case 2: Navigator.push(context, MaterialPageRoute(builder: (_) => const DevicePage()));
      case 3: Navigator.push(context, MaterialPageRoute(builder: (_) => const DevicePage(autoBoost: true)));
      default: say(context, 'تحت التطوير...', title: 'قريباً');
    }
  }

  void settings(BuildContext context) => showModalBottomSheet(context: context, isScrollControlled: true, builder: (c) => Padding(
    padding: const EdgeInsets.all(20),
    child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      SelectableText('ID: ${prefs.getString('id') ?? ''}', style: const TextStyle(fontSize: 20)),
      const SizedBox(height: 8),
      ListTile(leading: const Icon(Icons.person), title: const Text('الملف الشخصي'), onTap: () {
        Navigator.pop(c);
        Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfile()));
      }),
      const SizedBox(height: 8),
      const Text('مستوى الموسيقى'),
      StatefulBuilder(builder: (_, set) => Row(children: [
        IconButton(
          icon: Icon(Music.on && Music.volume > 0 ? Icons.music_note : Icons.music_off),
          onPressed: () async { await Music.toggle(); set(() {}); },
        ),
        Expanded(child: Slider(
          value: Music.on ? Music.volume : 0, min: 0, max: 1,
          onChanged: (v) { Music.setVolume(v); set(() {}); },
          onChangeEnd: (_) => Music.save(),
        )),
        SizedBox(width: 44, child: Text('${((Music.on ? Music.volume : 0) * 100).round()}%')),
      ])),
      StatefulBuilder(builder: (_, set) => SwitchListTile(title: const Text('توقيت 24 ساعة'),
          value: prefs.getBool('h24') ?? false, onChanged: (v) async { await prefs.setBool('h24', v); set(() {}); })),
      ListTile(leading: const Icon(Icons.wallpaper), title: const Text('تغيير الخلفية'), onTap: () async {
        final img = await pickImage(1080);
        if (img == null) return;
        await prefs.setString('bg', img);
        wallpaper.value = base64Decode(img);
      }),
      ListTile(leading: const Icon(Icons.restore), title: const Text('الخلفية الأصلية'), onTap: () async {
        await prefs.remove('bg');
        wallpaper.value = null;
      }),
      const Text('شكل الأزرار'),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        for (final (i, n) in const ['مقصوص', 'ناعم', 'دائري'].indexed)
          TextButton(child: Text(n), onPressed: () { Sfx.click(); shape.value = i; prefs.setInt('shape', i); }),
      ]),
      const Text('لون الواجهة'),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        for (final color in const [Color(0xFFD9DDE4), Color(0xFFFFFFFF), Color(0xFFFFC46B), Color(0xFF9FD0FF)])
          IconButton(iconSize: 40, color: color, icon: const Icon(Icons.hexagon), onPressed: () {
            Sfx.click();
            accent.value = color;
            prefs.setInt('accent', color.value);
          }),
      ]),
    ])),
  ));

  @override
  Widget build(BuildContext context) {
    const items = [('السكريبتات', Icons.code), ('البنال', Icons.dashboard), ('إعدادات الجهاز', Icons.tune),
      ('مسرع FREE FIRE', Icons.rocket_launch), ('الدردشات', Icons.chat_bubble), ('', Icons.group)];
    return Scaffold(body: Backdrop(child: ValueListenableBuilder(
      valueListenable: shape,
      builder: (_, __, ___) => ValueListenableBuilder(valueListenable: accent, builder: (_, __, ___) => ListView(padding: const EdgeInsets.all(22), children: [
        Row(children: [
          GestureDetector(
            onTap: () { Sfx.click(); Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfile())); },
            child: ValueListenableBuilder(valueListenable: photo, builder: (_, __, ___) {
              final p = prefs.getString('photo');
              return CircleAvatar(radius: 26, backgroundImage: p == null
                  ? const AssetImage('assets/avatar.png') as ImageProvider
                  : MemoryImage(base64Decode(p)));
            }),
          ),
          const SizedBox(width: 12),
          Expanded(child: ValueListenableBuilder(valueListenable: photo, builder: (_, __, ___) => Row(children: [
            Flexible(child: Text(prefs.getString('name') ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
            if (isDev) const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.verified, color: Color(0xFF4C9BFF), size: 20)),
          ]))),
          IconButton(
            iconSize: 20, tooltip: 'قيّم التطبيق',
            icon: const Icon(Icons.star_rounded, color: Color(0xFFFFC21E)),
            onPressed: () { Sfx.click(); rateDialog(context); },
          ),
          const RequestBell(),
          IconButton(icon: const Icon(Icons.settings), onPressed: () { Sfx.click(); settings(context); }),
        ]),
        const SizedBox(height: 34),
        for (var i = 0; i < items.length; i++)
          Padding(padding: const EdgeInsets.only(bottom: 34), child: i == 4
              ? const ChatsSection()
              : i == 5
                  ? const GroupButton()
                  : MetalButton(items[i].$1, key: ValueKey('$i${accent.value}${shape.value}'),
                      icon: items[i].$2, phase: i * .19, onTap: () => tap(i))),
      ])),
    )));
  }
}
