import 'dart:async';
import 'dart:convert';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'filter.dart';
import 'main.dart';
import 'social.dart';
import 'ui.dart';
import 'media.dart';

Future<String?> pickImage(double width) async {
  final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: width, imageQuality: 60);
  return f == null ? null : base64Encode(await f.readAsBytes());
}

class Presence with WidgetsBindingObserver {
  static bool _started = false;
  static void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(Presence());
    db.child('.info/connected').onValue.listen((e) {
      if (e.snapshot.value == true) beat(true);
    });
    startAlerts();
    Timer.periodic(const Duration(minutes: 1), (_) {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) beat(true);
    });
  }
  static Future<void> beat(bool online) async {
    if (prefs.getString('name') == null) return;
    try {
      final ref = db.child('users/$me/p');
      await ref.onDisconnect().update({'on': false, 't': ServerValue.timestamp});
      final w = Stopwatch()..start();
      String q = 'ضعيفة';
      try {
        await db.child('users/$me/name').get().timeout(const Duration(seconds: 5));
        q = w.elapsedMilliseconds < 400 ? 'قوية' : w.elapsedMilliseconds < 1200 ? 'متوسطة' : 'ضعيفة';
      } catch (_) {}
      int? bat;
      try { bat = await Battery().batteryLevel; } catch (_) {}
      final n = await Connectivity().checkConnectivity();
      await ref.set({'on': online, 't': ServerValue.timestamp, 'bat': bat, 'ver': '1.0.0', 'q': q,
        'net': n.contains(ConnectivityResult.wifi) ? 'Wi-Fi' : n.contains(ConnectivityResult.mobile) ? 'بيانات' : 'أخرى'});
    } catch (_) {}
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) beat(true);
    if (s == AppLifecycleState.paused) beat(false);
  }
}

void showProfile(BuildContext context, String uid, String Function(int) clock) => showModalBottomSheet(
  context: context,
  builder: (_) => StreamBuilder(stream: db.child('users/$uid').onValue, builder: (_, s) {
    final u = (s.data?.snapshot.value as Map?) ?? {};
    final p = (u['p'] as Map?) ?? {};
    final bat = p['bat'] as int?;
    final low = bat != null && bat <= 20;
    final seen = p['t'] as int?;
    final when = seen == null ? 'غير معروف'
        : '${DateTime.fromMillisecondsSinceEpoch(seen).toString().substring(0, 10)}  ${clock(seen)}';
    return Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
      CircleAvatar(radius: 40, backgroundImage: u['photo'] != null
          ? MemoryImage(base64Decode(u['photo'])) as ImageProvider
          : const AssetImage('assets/avatar.png')),
      Text('${u['name'] ?? ''}', style: const TextStyle(fontSize: 22)),
      if (u['id'] != null) Text('ID: ${u['id']}', style: const TextStyle(color: Colors.grey)),
      if ('${u['bio'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6),
          child: Text('${u['bio']}', textAlign: TextAlign.center)),
      ListTile(leading: Icon(Icons.circle, size: 14, color: p['on'] == true ? Colors.green : Colors.grey),
          title: Text(p['on'] == true ? 'متصل الآن' : 'آخر اتصال: $when')),
      ListTile(
        leading: Icon(low ? Icons.battery_alert : Icons.battery_full, color: low ? Colors.red : Colors.green),
        title: Text(bat == null ? 'البطارية غير معروفة' : 'البطارية $bat%'),
        subtitle: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: (bat ?? 0) / 100), duration: const Duration(milliseconds: 900),
          builder: (_, v, __) => LinearProgressIndicator(value: v, color: low ? Colors.red : Colors.green)),
      ),
      ListTile(leading: const Icon(Icons.network_check), title: Text('الشبكة: ${p['net'] ?? '-'} (${p['q'] ?? '-'})')),
      ListTile(leading: const Icon(Icons.info_outline), title: Text('النسخة: ${p['ver'] ?? '-'}')),
    ]));
  }),
);

/// صفحة الملف الشخصي: الاسم والصورة والـ ID (9 أرقام) ولمحة عن الشخصية
class EditProfile extends StatefulWidget {
  const EditProfile({super.key});
  @override
  State<EditProfile> createState() => _EditProfileState();
}
class _EditProfileState extends State<EditProfile> {
  late final name = TextEditingController(text: prefs.getString('name'));
  late final id = TextEditingController(text: prefs.getString('id'));
  final bio = TextEditingController();
  bool busy = false;

  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    try {
      await boot;
      final s = await db.child('users/$me/bio').get();
      if (mounted) bio.text = '${s.value ?? ''}';
    } catch (_) {}
  }

  Future<void> save() async {
    final n = name.text.trim(), i = id.text.trim(), b = bio.text.trim();
    final oldN = prefs.getString('name') ?? '', oldI = prefs.getString('id') ?? '';
    final idChanged = i != oldI, keyChanged = nameKey(n) != nameKey(oldN);
    String? err;
    if (n != oldN) err = checkName(n);
    if (err == null && idChanged && !RegExp(r'^[0-9]{9}$').hasMatch(i)) err = 'الـ ID لازم يكون 9 أرقام بالضبط';
    if (err != null) return say(context, err, bad: true, title: 'تنبيه');
    setState(() => busy = true);
    try {
      await boot;
      if (keyChanged) {
        final o = (await db.child('usernames/${nameKey(n)}').get()).value;
        if (o != null && o != me) {
          if (mounted) say(context, 'الاسم محجوز، اختر غيره', bad: true);
          setState(() => busy = false);
          return;
        }
        if (o == null) await db.child('usernames/${nameKey(n)}').set(me);
      }
      if (idChanged) {
        final o = (await db.child('ids/$i').get()).value;
        if (o != null && o != me) {
          if (mounted) say(context, 'هذا الـ ID مستخدم، اختر رقماً آخر', bad: true);
          setState(() => busy = false);
          return;
        }
        if (o == null) await db.child('ids/$i').set(me);
      }
      await db.child('users/$me').update({'name': n, 'bio': b, if (idChanged) 'id': i});
      if (keyChanged) db.child('usernames/${nameKey(oldN)}').remove().ignore();
      if (idChanged) db.child('ids/$oldI').remove().ignore();
      await prefs.setString('name', n);
      await prefs.setString('id', i);
      photo.value++;
      if (mounted) say(context, 'تم حفظ ملفك الشخصي', title: 'تم');
    } catch (_) {
      if (mounted) say(context, 'تعذر الحفظ، تأكد من الاتصال', bad: true);
    }
    if (mounted) setState(() => busy = false);
  }

  Widget field(TextEditingController c, String label, {TextInputType? t, int? max, int lines = 1, List<TextInputFormatter>? f}) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(controller: c, keyboardType: t, maxLength: max, maxLines: lines, inputFormatters: f,
        decoration: InputDecoration(labelText: label, filled: true, fillColor: Colors.black54,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الملف الشخصي')),
    body: Backdrop(child: ListView(padding: const EdgeInsets.all(22), children: [
      Center(child: GestureDetector(
        onTap: () { Sfx.click(); changePhoto(context); },
        child: ValueListenableBuilder(valueListenable: photo, builder: (_, __, ___) {
          final p = prefs.getString('photo');
          return Stack(children: [
            CircleAvatar(radius: 58, backgroundImage: p == null
                ? const AssetImage('assets/avatar.png') as ImageProvider : MemoryImage(base64Decode(p))),
            const Positioned(bottom: 0, right: 0, child: CircleAvatar(radius: 17, backgroundColor: Colors.black87,
                child: Icon(Icons.camera_alt, size: 18, color: Colors.white))),
          ]);
        }),
      )),
      const SizedBox(height: 6),
      const Center(child: Text('اضغط على الصورة لتغييرها', style: TextStyle(color: Colors.grey, fontSize: 12))),
      const SizedBox(height: 18),
      field(name, 'اسم المستخدم', max: 16),
      field(id, 'الـ ID (9 أرقام)', t: TextInputType.number, max: 9,
          f: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)]),
      field(bio, 'لمحة عن شخصيتك', lines: 3, max: 120),
      const SizedBox(height: 6),
      MetalButton(busy ? 'جارٍ الحفظ...' : 'حفظ', icon: Icons.save, charm: false, onTap: busy ? null : save),
    ])),
  );
}
