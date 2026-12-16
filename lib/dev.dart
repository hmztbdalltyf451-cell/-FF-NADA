import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'main.dart';
import 'social.dart';
import 'ui.dart';

/// حسابات المطورين (التعرّف بالبريد فقط، لا تُخزَّن كلمات السر في التطبيق)
const devEmails = [
  'oncehuman010966@gmail.com',
  'nadaff8000@gmail.com',
  'hebasori8000@gmail.com',
  'freefire8000@gmail.com',
];

bool get isDev {
  try {
    final e = FirebaseAuth.instance.currentUser?.email?.toLowerCase();
    return e != null && devEmails.contains(e);
  } catch (_) {
    return false;
  }
}

Future<void> ensureDev() async {
  if (isDev) await db.child('devs/$me').set(true);
}

/// تُستدعى عند فتح الواجهة الرئيسية
Future<void> bootHome(BuildContext context) async {
  try {
    await boot;
  } catch (_) {
    return;
  }
  if (FirebaseAuth.instance.currentUser == null) return;
  try { await ensureDev(); } catch (_) {}
  try { await db.child('group/members/$me').set(true); } catch (_) {}
  watchBan();
}

void devWelcome() {
  if (!isDev) return;
  Future.delayed(const Duration(milliseconds: 1800), () =>
      popup('تم التعرف على حسابك كمطور، فُعّلت لك صلاحيات الإدارة.', title: 'وضع المطور'));
}

// ───────────── كاش المستخدمين ─────────────
final ucache = <String, Map>{};
final _uf = <String, Future<Map>>{};
Future<Map> userOf(String uid) => _uf[uid] ??= db.child('users/$uid').get().then((s) {
  final m = Map.from((s.value as Map?) ?? {});
  ucache[uid] = m;
  return m;
});
final _df = <String, Future<bool>>{};
Future<bool> devOf(String uid) => _df[uid] ??= db.child('devs/$uid').get().then((s) => s.exists);

ImageProvider photoImage(String? p) =>
    p == null ? const AssetImage('assets/avatar.png') as ImageProvider : MemoryImage(base64Decode(p));

String fmtClock(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final mm = '${d.minute}'.padLeft(2, '0');
  if (prefs.getBool('h24') ?? false) return '${d.hour}:$mm';
  return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:$mm ${d.hour < 12 ? 'ص' : 'م'}';
}

const foreverMs = 4102444800000;

/// سياق ثابت أسفل الـ Navigator لفتح بطاقات وصفحات بعد إغلاق القوائم
BuildContext get hostCtx => navKey.currentState!.overlay!.context;

// ───────────── الحظر / التعليق ─────────────
bool _banShown = false;
StreamSubscription? _banSub;
void watchBan() {
  _banSub?.cancel();
  _banSub = db.child('bans/$me').onValue.listen((e) {
    final v = e.snapshot.value;
    final until = v is num ? v.toInt() : 0;
    if (until > DateTime.now().millisecondsSinceEpoch && !_banShown) {
      _banShown = true;
      navKey.currentState?.push(MaterialPageRoute(builder: (_) => BanPage(until))).then((_) => _banShown = false);
    }
  }, onError: (_) {});
}

class BanPage extends StatefulWidget {
  final int until;
  const BanPage(this.until, {super.key});
  @override
  State<BanPage> createState() => _BanState();
}
class _BanState extends State<BanPage> {
  final text = TextEditingController();
  StreamSubscription? sub;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    sub = db.child('bans/$me').onValue.listen((e) {
      final v = e.snapshot.value;
      final u = v is num ? v.toInt() : 0;
      if (u <= DateTime.now().millisecondsSinceEpoch && mounted) Navigator.of(context).pop();
    }, onError: (_) {});
  }
  @override
  void dispose() { sub?.cancel(); text.dispose(); super.dispose(); }

  Future<void> send() async {
    final t = text.text.trim();
    if (t.isEmpty) return;
    setState(() => busy = true);
    try {
      await db.child('appeals/$me').push().set({'text': t, 't': ServerValue.timestamp, 'name': prefs.getString('name') ?? ''});
      text.clear();
      if (mounted) say(context, 'وصلت رسالتك إلى المطورين', title: 'تم الإرسال');
    } catch (_) {
      if (mounted) say(context, 'تعذر إرسال الرسالة', bad: true);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> logout() async {
    await FirebaseAuth.instance.signOut();
    await prefs.remove('name');
    await prefs.remove('id');
    navKey.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Register()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final forever = widget.until >= foreverMs;
    final when = DateTime.fromMillisecondsSinceEpoch(widget.until).toString().substring(0, 16);
    return PopScope(
      canPop: false,
      child: Scaffold(body: Backdrop(child: ListView(padding: const EdgeInsets.all(24), children: [
        const SizedBox(height: 40),
        const Icon(Icons.gpp_bad, color: Color(0xFFFF3B3B), size: 90),
        const SizedBox(height: 12),
        const Center(child: Text('تم تعليق حسابك', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Color(0xFFFF6A6A)))),
        const SizedBox(height: 8),
        Center(child: Text(forever ? 'التعليق دائم' : 'ينتهي التعليق في: $when', style: const TextStyle(fontSize: 16))),
        const SizedBox(height: 28),
        const Text('تستطيع إرسال رسالة للمطورين:'),
        const SizedBox(height: 8),
        TextField(controller: text, maxLines: 4, maxLength: 400,
            decoration: InputDecoration(filled: true, fillColor: Colors.black54, hintText: 'اكتب رسالتك هنا',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
        const SizedBox(height: 12),
        MetalButton(busy ? 'جارٍ الإرسال...' : 'إرسال للمطورين', icon: Icons.send, charm: false, onTap: busy ? null : send),
        const SizedBox(height: 22),
        MetalButton('تسجيل الخروج', icon: Icons.logout, charm: false, glow: const Color(0xFFFF3B3B), onTap: logout),
      ]))),
    );
  }
}
