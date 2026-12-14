import 'dart:convert';
import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'config.dart';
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
  boot = _boot();
  boot.then((_) {
    if (FirebaseAuth.instance.currentUser != null && prefs.getString('name') != null) Presence.start();
  }).ignore();
  Sfx.init().ignore();
  runApp(MaterialApp(
    title: 'NADA FF',
    scaffoldMessengerKey: messenger,
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!),
    home: const Splash(),
  ));
}

void go(BuildContext c, Widget w) => Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => w));
void say(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));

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
    v.addListener(() {
      final x = v.value;
      if (x.hasError || (x.isInitialized && x.duration > Duration.zero && x.position >= x.duration)) next();
    });
    v.initialize().then((_) { if (mounted) { setState(() {}); v.play(); } }, onError: (_) => next());
  }
  void next() {
    if (done || !mounted) return;
    done = true;
    go(context, prefs.getString('name') == null ? const Register() : const Home());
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
  bool busy = false;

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
    if (mounted) go(context, const Home());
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
    if (err != null) return say(context, err);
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
          say(context, 'أكمل بيانات حسابك');
          setState(() { login = false; busy = false; pass2.text = pass.text; });
        }
        return;
      }
      final key = db.child('usernames/${nameKey(n)}');
      step = 'قراءة الاسم';
      final owner = (await key.get().timeout(const Duration(seconds: 10))).value;
      if (owner != null && owner != uid) {
        if (mounted) {
          say(context, 'الاسم محجوز، اختر غيره');
          setState(() => busy = false);
        }
        return;
      }
      step = 'حجز الاسم';
      if (owner == null) await key.set(uid).timeout(const Duration(seconds: 10));
      step = 'إنشاء ID';
      String id = '';
      for (var i = 0; i < 5; i++) {
        id = '${10000000 + Random.secure().nextInt(90000000)}';
        try { await db.child('ids/$id').set(uid); break; } catch (_) { if (i == 4) rethrow; }
      }
      step = 'حفظ بيانات المستخدم';
      await db.child('users/$uid').set({'name': n, 'age': a, 'gender': gender, 'id': id});
      await enter(n, id, null);
    } on FirebaseAuthException catch (e) {
      if (mounted) say(context, authError(e.code));
    } catch (e) {
      if (mounted) {
        showDialog(context: context, builder: (_) => AlertDialog(
            title: Text('فشل في: $step'),
            content: SingleChildScrollView(child: SelectableText('$e', textDirection: TextDirection.ltr))));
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
  Widget build(BuildContext context) => Scaffold(body: Backdrop(child: ListView(padding: const EdgeInsets.all(22), children: [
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
  ])));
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
    if (context.mounted) say(context, 'تعذر رفع الصورة');
  }
}

class Home extends StatelessWidget {
  const Home({super.key});
  void settings(BuildContext context) => showModalBottomSheet(context: context, isScrollControlled: true, builder: (c) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      SelectableText('ID: ${prefs.getString('id') ?? ''}', style: const TextStyle(fontSize: 20)),
      const SizedBox(height: 16),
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
    ]),
  ));

  @override
  Widget build(BuildContext context) {
    const items = [('السكريبتات', Icons.code), ('البنال', Icons.dashboard), ('طلب الإعدادات', Icons.tune),
      ('مسرع FREE FIRE', Icons.rocket_launch), ('الأصدقاء ↓', Icons.group)];
    return Scaffold(body: Backdrop(child: ValueListenableBuilder(
      valueListenable: shape,
      builder: (_, __, ___) => ValueListenableBuilder(valueListenable: accent, builder: (_, __, ___) => ListView(padding: const EdgeInsets.all(22), children: [
        Row(children: [
          GestureDetector(
            onTap: () { Sfx.click(); changePhoto(context); },
            child: ValueListenableBuilder(valueListenable: photo, builder: (_, __, ___) {
              final p = prefs.getString('photo');
              return CircleAvatar(radius: 26, backgroundImage: p == null
                  ? const AssetImage('assets/icon.png') as ImageProvider
                  : MemoryImage(base64Decode(p)));
            }),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(prefs.getString('name') ?? '', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
          IconButton(icon: const Icon(Icons.settings), onPressed: () { Sfx.click(); settings(context); }),
        ]),
        const SizedBox(height: 34),
        for (var i = 0; i < items.length; i++)
          Padding(padding: const EdgeInsets.only(bottom: 34), child: MetalButton(items[i].$1,
              key: ValueKey('$i${accent.value}${shape.value}'), icon: items[i].$2, phase: i * .19,
              onTap: () => i == 4
                  ? Navigator.push(context, MaterialPageRoute(builder: (_) => const Friends()))
                  : say(context, 'تحت التطوير...'))),
      ]),
    ))));
  }
}
