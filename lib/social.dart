import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;
import 'package:gal/gal.dart';
import 'profile.dart';
import 'media.dart';
import 'package:file_selector/file_selector.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dev.dart';
import 'main.dart';
import 'scripts.dart';
import 'ui.dart';

const stickerCount = 24;
DatabaseReference get db => FirebaseDatabase.instance.ref();
String get me => FirebaseAuth.instance.currentUser!.uid;
Widget nameOf(String uid) => FutureBuilder(
    future: db.child('users/$uid/name').get(),
    builder: (_, s) => Text('${s.data?.value ?? '...'}'));

Future<void> answerRequest(BuildContext context, String uid, bool ok) async {
  Sfx.click();
  try {
    await db.update({
      'requests/$me/$uid': null,
      if (!ok) 'rejected/$uid/$me': true,
      if (ok) 'friends/$me/$uid': true,
      if (ok) 'friends/$uid/$me': true,
    });
    if (context.mounted) say(context, ok ? 'تمت إضافة الصديق، تقدر تراسله من قائمة الأصدقاء' : 'تم رفض الطلب', title: ok ? 'تم القبول' : 'تم الرفض');
  } catch (_) {
    if (context.mounted) say(context, 'تعذر تنفيذ الإجراء', bad: true);
  }
}

/// فتح دردشة خاصة (للمطورين مع أي عضو، وللأعضاء مع المطورين) حتى دون صداقة
Future<void> openDm(BuildContext context, String other) async {
  try {
    await db.update({'dm/$me/$other': true, 'dm/$other/$me': true});
  } catch (_) {}
  if (context.mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => Chat(other)));
}

ImageProvider _photoOf(String? p) => p == null ? const AssetImage('assets/avatar.png') as ImageProvider : MemoryImage(base64Decode(p));

class UserAvatar extends StatelessWidget {
  final String uid;
  final double radius;
  const UserAvatar(this.uid, {super.key, this.radius = 20});
  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: db.child('users/$uid/photo').get(),
      builder: (_, s) => CircleAvatar(radius: radius, backgroundImage: _photoOf(s.data?.value as String?)));
}

/// سطر طلب صداقة: الصورة والاسم والـ ID مع زر قبول ورفض
class RequestTile extends StatelessWidget {
  final String uid;
  const RequestTile(this.uid, {super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: db.child('users/$uid').get(),
    builder: (_, s) {
      final u = (s.data?.value as Map?) ?? {};
      final bio = '${u['bio'] ?? ''}';
      return ListTile(
        leading: CircleAvatar(radius: 24, backgroundImage: _photoOf(u['photo'] as String?)),
        title: Text('${u['name'] ?? '...'}', style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('ID: ${u['id'] ?? ''}${bio.isEmpty ? '' : '\n$bio'}', maxLines: 3, overflow: TextOverflow.ellipsis),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(icon: const Icon(Icons.check_circle, color: Colors.green, size: 30), onPressed: () => answerRequest(context, uid, true)),
          IconButton(icon: const Icon(Icons.cancel, color: Colors.red, size: 30), onPressed: () => answerRequest(context, uid, false)),
        ]),
      );
    },
  );
}

void requestsSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  builder: (_) => SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Text('الإشعارات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    Flexible(child: ListView(shrinkWrap: true, children: [
      StreamBuilder(stream: db.child('requests/$me').onValue, builder: (_, s) {
        final m = (s.data?.snapshot.value as Map?) ?? {};
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('طلبات الصداقة', style: TextStyle(color: Colors.grey))),
          if (m.isEmpty) const Padding(padding: EdgeInsets.all(14), child: Text('لا توجد طلبات صداقة')),
          for (final k in m.keys) RequestTile('$k', key: ValueKey('$k')),
        ]);
      }),
      if (isDev) StreamBuilder(stream: db.child('appeals').onValue, builder: (_, s) {
        final m = (s.data?.snapshot.value as Map?) ?? {};
        final rows = <(String, String, Map)>[];
        for (final u in m.entries) {
          if (u.value is Map) {
            for (final p in (u.value as Map).entries) {
              if (p.value is Map) rows.add(('${u.key}', '${p.key}', p.value as Map));
            }
          }
        }
        rows.sort((a, b) => ((b.$3['t'] as num?) ?? 0).compareTo((a.$3['t'] as num?) ?? 0));
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Divider(),
          const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('رسائل المحظورين (للمطورين)', style: TextStyle(color: Colors.grey))),
          if (rows.isEmpty) const Padding(padding: EdgeInsets.all(14), child: Text('لا توجد رسائل')),
          for (final (uid, pid, v) in rows) ListTile(
            title: Text('${v['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${v['text'] ?? ''}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const Icon(Icons.chat), tooltip: 'رد', onPressed: () => openDm(context, uid)),
              IconButton(icon: const Icon(Icons.lock_open, color: Colors.green), tooltip: 'رفع الحظر', onPressed: () async {
                try { await db.child('bans/$uid').remove(); } catch (_) {}
              }),
              IconButton(icon: const Icon(Icons.delete, color: Colors.red), tooltip: 'حذف', onPressed: () async {
                try { await db.child('appeals/$uid/$pid').remove(); } catch (_) {}
              }),
            ]),
          ),
        ]);
      }),
    ])),
  ]))),
);

/// زر الجرس: يعرض عدد الإشعارات (طلبات الصداقة + رسائل المحظورين للمطورين)
class RequestBell extends StatelessWidget {
  const RequestBell({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(future: boot, builder: (ctx, b) {
    if (b.connectionState != ConnectionState.done || b.hasError || FirebaseAuth.instance.currentUser == null) {
      return const IconButton(icon: Icon(Icons.notifications), onPressed: null);
    }
    return StreamBuilder(stream: db.child('requests/$me').onValue, builder: (_, s) {
      final n = ((s.data?.snapshot.value as Map?) ?? {}).length;
      Widget bell(int total) => IconButton(
        icon: Badge(isLabelVisible: total > 0, label: Text('$total'), child: const Icon(Icons.notifications)),
        onPressed: () { Sfx.click(); requestsSheet(context); },
      );
      if (!isDev) return bell(n);
      return StreamBuilder(stream: db.child('appeals').onValue, builder: (_, a) {
        var c = 0;
        for (final u in ((a.data?.snapshot.value as Map?) ?? {}).values) {
          if (u is Map) c += u.length;
        }
        return bell(n + c);
      });
    });
  });
}

class Friends extends StatefulWidget {
  const Friends({super.key});
  @override
  State<Friends> createState() => _FriendsState();
}
class _FriendsState extends State<Friends> {
  final id = TextEditingController();

  Future<void> add() async {
    String msg;
    var bad = true;
    try {
      final uid = (await db.child('ids/${id.text.trim()}').get()).value as String?;
      if (uid == null) {
        msg = 'لا يوجد مستخدم بهذا ID';
      } else if (uid == me) {
        msg = 'هذا حسابك';
      } else if ((await db.child('friends/$me/$uid').get()).exists) {
        msg = 'صديقك بالفعل';
        bad = false;
      } else if ((await db.child('requests/$me/$uid').get()).exists) {
        msg = 'أرسل لك طلباً، اقبله من القائمة';
        bad = false;
      } else {
        await db.child('requests/$uid/$me').set(true);
        msg = 'تم إرسال الطلب';
        bad = false;
      }
    } catch (_) {
      msg = 'تعذر الإرسال';
    }
    if (mounted) say(context, msg, bad: bad);
  }

  Widget list(String path, Widget Function(String) row) => StreamBuilder(
      stream: db.child(path).onValue,
      builder: (_, s) {
        final m = (s.data?.snapshot.value as Map?) ?? {};
        return Column(children: [for (final k in m.keys) row('$k')]);
      });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الأصدقاء')),
    body: Backdrop(child: FutureBuilder(future: boot, builder: (_, b) {
      if (b.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (b.hasError) return const Center(child: Text('لا يوجد اتصال'));
      return ListView(padding: const EdgeInsets.all(18), children: [
        TextField(controller: id, keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'ابحث بالـ ID', filled: true)),
        const SizedBox(height: 10),
        MetalButton('إضافة صديق', icon: Icons.person_add, charm: false, onTap: add),
        const SizedBox(height: 20),
        const Text('طلبات الصداقة'),
        list('requests/$me', (u) => RequestTile(u)),
        const Divider(),
        list('friends/$me', (u) => ListTile(
            leading: UserAvatar(u), title: nameOf(u),
            onTap: () { Sfx.click(); Navigator.push(context, MaterialPageRoute(builder: (_) => Chat(u))); })),
      ]);
    })),
  );
}

class Chat extends StatefulWidget {
  final String other;
  const Chat(this.other, {super.key});
  @override
  State<Chat> createState() => _ChatState();
}
class _ChatState extends State<Chat> {
  final input = TextEditingController();
  late final ref = db.child('chats/${([me, widget.other]..sort()).join('_')}');
  late final stream = ref.orderByKey().limitToLast(50).onValue;
  bool stickers = false, blur = false, recording = false;
  @override
  void initState() { super.initState(); openChat = widget.other; }
  @override
  void dispose() { openChat = null; input.dispose(); super.dispose(); }
  String? reply, editing;
  final shown = <String>{};
  final images = <String, Uint8List>{};
  static const colors = [Colors.white, Color(0xFFFFC46B), Color(0xFF9FD0FF), Color(0xFFFF9AD5), Color(0xFF9CFFB0)];

  Future<void> save(Uint8List bytes) async {
    var msg = 'تم التنزيل', bad = false;
    try { await Gal.putImageBytes(bytes); } catch (_) { msg = 'تعذر التنزيل'; bad = true; }
    if (mounted) say(context, msg, bad: bad);
  }

  void plus() => showModalBottomSheet(context: context, builder: (c) => Column(mainAxisSize: MainAxisSize.min, children: [
    ListTile(leading: const Icon(Icons.image), title: const Text('إرسال صورة'), onTap: () async {
      Navigator.pop(c);
      final img = await pickImage(900);
      if (img != null && mounted) send('i', img);
    }),
    ListTile(leading: Icon(blur ? Icons.blur_on : Icons.blur_off),
        title: Text(blur ? 'إلغاء التغبيش' : 'رسالة مغبشة'),
        onTap: () { Navigator.pop(c); setState(() => blur = !blur); }),
    ListTile(leading: const Icon(Icons.attach_file), title: const Text('إرسال ملف'), onTap: () async {
      Navigator.pop(c);
      final f = await openFile();
      if (f == null || !mounted) return;
      if (await f.length() > 1000000) { if (mounted) say(context, 'الحد 1 ميغابايت', bad: true); return; }
      final data = base64Encode(await f.readAsBytes());
      if (mounted) send('f', data, f.name);
    }),
    const Text('لون الخط (يبقى حتى تغيره)'),
    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      for (final color in colors)
        IconButton(iconSize: 34, color: color, icon: const Icon(Icons.circle), onPressed: () {
          prefs.setInt('ink', color.value);
          Navigator.pop(c);
        }),
    ]),
  ]));

  void send(String type, String v, [String? name]) {
    if (v.isEmpty) return;
    Sfx.click();
    if (editing != null && type == 't') {
      ref.child(editing!).update({'v': v, 'e': true});
    } else {
      ref.push().set({'from': me, 'type': type, 'v': v, 'c': prefs.getInt('ink') ?? 0xFFFFFFFF, 't': ServerValue.timestamp,
        if (name != null) 'n': name, if (blur) 'b': true, if (reply != null) 'r': reply});
    }
    if (type == 't') input.clear();
    setState(() { reply = editing = null; blur = false; });
  }

  String clock(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final mm = '${d.minute}'.padLeft(2, '0');
    if (prefs.getBool('h24') ?? false) return '${d.hour}:$mm';
    return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:$mm ${d.hour < 12 ? 'ص' : 'م'}';
  }

  void menu(String k, Map m, bool mine) => showModalBottomSheet(context: context, builder: (c) {
    Widget item(String t, IconData i, VoidCallback f) => ListTile(
        leading: Icon(i), title: Text(t), onTap: () { Navigator.pop(c); f(); });
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (m['type'] == 't') item('نسخ', Icons.copy, () => Clipboard.setData(ClipboardData(text: m['v']))),
      if (mine && m['type'] == 't') item('تعديل', Icons.edit, () => setState(() { editing = k; input.text = m['v']; })),
      if (mine) item('حذف', Icons.delete, () => ref.child(k).remove()),
    ]);
  });

  Widget bubble(String k, Map m) {
    final mine = m['from'] == me;
    if (!mine && m['seen'] != true) ref.child('$k/seen').set(true).ignore();
    final sticker = m['type'] == 's';
    Widget body = sticker
        ? Image.asset('assets/stickers/${m['v']}.png', width: 110)
        : Text('${m['v']}', style: TextStyle(fontSize: 16, color: Color(m['c'] ?? 0xFFFFFFFF)));
    if (m['type'] == 'i') {
      final bytes = images[k] ??= base64Decode(m['v']);
      body = Column(children: [
        Image.memory(bytes, width: 220, gaplessPlayback: true),
        if (mine || m['b'] != true || shown.contains(k))
          IconButton(icon: const Icon(Icons.download), onPressed: () => save(bytes)),
      ]);
    }
    if (m['type'] == 'a') body = AudioBubble(images[k] ??= base64Decode(m['v']));
    if (m['type'] == 'f') {
      body = Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.insert_drive_file),
        Flexible(child: Text(' ${m['n']}', overflow: TextOverflow.ellipsis)),
        IconButton(icon: const Icon(Icons.download), onPressed: () => shareBytes(base64Decode(m['v']), '${m['n']}')),
      ]);
    }
    if (m['b'] == true && !mine) {
      body = GestureDetector(
        onTap: () => setState(() => shown.add(k)),
        child: TweenAnimationBuilder(
          tween: Tween<double>(end: shown.contains(k) ? 0 : 8),
          duration: const Duration(milliseconds: 500),
          builder: (_, s, child) => ImageFiltered(
              enabled: s > 0, imageFilter: ImageFilter.blur(sigmaX: s, sigmaY: s), child: child),
          child: AbsorbPointer(absorbing: !shown.contains(k), child: body),
        ),
      );
    }
    final sc = m['sc'];
    if (sc is Map) body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [body, ScriptRefCard(sc)]);
    return Dismissible(
      key: ValueKey(k),
      confirmDismiss: (_) async {
        setState(() => reply = sticker ? 'ملصق' : m['type'] == 'i' ? 'صورة' : m['type'] == 'a' ? 'رسالة صوتية' : m['type'] == 'f' ? 'ملف' : (m['b'] == true ? 'رسالة مغبشة' : '${m['v']}'));
        return false;
      },
      child: TweenAnimationBuilder(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Transform.scale(scale: .7 + .3 * v, child: child),
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: GestureDetector(
            onLongPress: () => menu(k, m, mine),
            child: Container(
              margin: const EdgeInsets.all(5),
              padding: const EdgeInsets.all(10),
              constraints: const BoxConstraints(maxWidth: 260),
              decoration: sticker ? null : BoxDecoration(
                  color: mine ? const Color(0xFF3A3D43) : const Color(0xFF17181C),
                  border: Border.all(color: Colors.white24),
                  borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (m['r'] != null) Text('↩ ${m['r']}', maxLines: 1, style: const TextStyle(color: Colors.grey)),
                body,
                Text('${clock(m['t'] ?? 0)}${m['e'] == true ? ' · معدلة' : ''}${mine && m['seen'] == true ? ' 👁' : ''}',
                    style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: InkWell(onTap: () => showProfile(context, widget.other, clock), child: nameOf(widget.other))),
    body: Backdrop(child: Column(children: [
      Expanded(child: StreamBuilder(stream: stream, builder: (_, s) {
        final m = (s.data?.snapshot.value as Map?) ?? {};
        final keys = m.keys.cast<String>().toList()..sort((a, b) => b.compareTo(a));
        return ListView.builder(reverse: true, itemCount: keys.length,
            itemBuilder: (_, i) => bubble(keys[i], m[keys[i]] as Map));
      })),
      if (reply != null || editing != null) ListTile(dense: true,
          title: Text(editing != null ? 'تعديل الرسالة' : 'رد على: $reply', maxLines: 1),
          trailing: IconButton(icon: const Icon(Icons.close),
              onPressed: () => setState(() { reply = editing = null; input.clear(); }))),
      if (recording) VoiceBar((data) {
        if (!mounted) return;
        setState(() => recording = false);
        if (data != null) send('a', data);
      }) else Row(children: [
        IconButton(icon: const Icon(Icons.mic), onPressed: () => setState(() => recording = true)),
        IconButton(icon: Icon(Icons.add_circle, color: blur ? Colors.amber : null), onPressed: plus),
        IconButton(icon: const Text('🙂', style: TextStyle(fontSize: 22)), onPressed: () => setState(() => stickers = !stickers)),
        Expanded(child: TextField(controller: input, maxLength: 1000,
            decoration: const InputDecoration(hintText: 'رسالة', counterText: '', filled: true))),
        IconButton(icon: const Icon(Icons.send), onPressed: () => send('t', input.text.trim())),
      ]),
      if (stickers) SizedBox(height: 220, child: GridView.count(crossAxisCount: 5, padding: const EdgeInsets.all(8), children: [
        for (var i = 0; i < stickerCount; i++)
          InkWell(onTap: () => send('s', '$i'), child: Padding(padding: const EdgeInsets.all(4), child: Image.asset('assets/stickers/$i.png'))),
      ])),
    ])),
  );
}
