import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dev.dart';
import 'main.dart';
import 'media.dart';
import 'profile.dart';
import 'social.dart';
import 'ui.dart';

const kGroupName = '𝑪𝑯𝑨𝑻 💬 𝑵𝑨𝑫𝑨';
const _green = Color(0xFF14A04F);
const _greenDark = Color(0xFF0B6B35);

final groupSeen = ValueNotifier<int>(prefs.getInt('gseen') ?? 0);

Stream<Map> groupInfo() =>
    db.child('group/info').onValue.map<Map>((e) => (e.snapshot.value as Map?) ?? <dynamic, dynamic>{});

const _pal = [
  Color(0xFFFF6A6A), Color(0xFFFFB84D), Color(0xFF7CFFB2), Color(0xFF6AD8FF),
  Color(0xFFC08BFF), Color(0xFFFF8AD8), Color(0xFFE6FF6A), Color(0xFF8AA8FF),
];
Color userColor(String uid) {
  var h = 0;
  for (final c in uid.codeUnits) { h = (h * 31 + c) & 0x7fffffff; }
  return _pal[h % _pal.length];
}

/// زر الجروب في الرئيسية: أخضر غامق + صورة الجروب + دائرة عدد الرسائل الجديدة
class GroupButton extends StatelessWidget {
  const GroupButton({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(future: boot, builder: (_, b) {
    void open() => Navigator.push(context, MaterialPageRoute(builder: (_) => const GroupChat()));
    if (b.connectionState != ConnectionState.done || b.hasError || FirebaseAuth.instance.currentUser == null) {
      return MetalButton(kGroupName, tint: _green, glow: _greenDark, phase: .95, charm: true, onTap: null);
    }
    return StreamBuilder<Map>(stream: groupInfo(), builder: (_, i) {
      final info = i.data ?? {};
      final n0 = '${info['name'] ?? ''}';
      final name = n0.isEmpty ? kGroupName : n0;
      return StreamBuilder(
        stream: db.child('group/msgs').orderByKey().limitToLast(50).onValue,
        builder: (_, s) => ValueListenableBuilder<int>(valueListenable: groupSeen, builder: (_, seen, __) {
          final m = (s.data?.snapshot.value as Map?) ?? {};
          var n = 0;
          for (final v in m.values) {
            if (v is Map && v['from'] != me && ((v['t'] as num?) ?? 0) > seen) n++;
          }
          return MetalButton(
            name, tint: _green, glow: _greenDark, phase: .95, onTap: open,
            leading: CircleAvatar(radius: 16, backgroundColor: Colors.black, backgroundImage: photoImage(info['photo'] as String?)),
            trailing: Container(
              width: 28, height: 28, alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: n > 0 ? _green : Colors.white12,
                  boxShadow: n > 0 ? const [BoxShadow(color: _green, blurRadius: 8)] : null),
              child: Text(n > 99 ? '99+' : '$n', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.white)),
            ),
          );
        }),
      );
    });
  });
}

// ───────────── شاشة الجروب ─────────────
class GroupChat extends StatefulWidget {
  const GroupChat({super.key});
  @override
  State<GroupChat> createState() => _GroupChatState();
}
class _GroupChatState extends State<GroupChat> {
  final input = TextEditingController();
  final ref = db.child('group/msgs');
  late final stream = ref.orderByKey().limitToLast(80).onValue;
  final imgs = <String, Uint8List>{};
  Map info = {};
  StreamSubscription? sub;
  String? editing;
  String? _bgSrc;
  Uint8List? _bg;

  @override
  void initState() {
    super.initState();
    sub = groupInfo().listen((v) { if (mounted) setState(() => info = v); }, onError: (_) {});
    checkKicked();
  }
  @override
  void dispose() { sub?.cancel(); input.dispose(); super.dispose(); }

  Future<void> checkKicked() async {
    try {
      if ((await db.child('group/kicked/$me').get()).exists) {
        if (!mounted) return;
        Navigator.pop(context);
        popup('تم طردك من هذا الجروب.', bad: true, title: 'تنبيه');
      }
    } catch (_) {}
  }

  Uint8List? bg() {
    final b = info['bg'] as String?;
    if (b == null) { _bgSrc = null; _bg = null; return null; }
    if (b != _bgSrc) { _bgSrc = b; _bg = base64Decode(b); }
    return _bg;
  }

  String get title {
    final n = '${info['name'] ?? ''}';
    return n.isEmpty ? kGroupName : n;
  }

  void openInfo() => Navigator.push(context, MaterialPageRoute(builder: (_) => const GroupInfoPage()));

  Future<void> send(String type, String v) async {
    if (v.isEmpty) return;
    Sfx.click();
    try {
      if (editing != null && type == 't') {
        await ref.child(editing!).update({'v': v, 'e': true});
      } else {
        await ref.push().set({'from': me, 'type': type, 'v': v, 't': ServerValue.timestamp});
      }
      if (type == 't') input.clear();
      if (mounted) setState(() => editing = null);
    } catch (_) {
      if (mounted) say(context, 'تعذر الإرسال، قد تكون مكتوماً أو محظوراً', bad: true);
    }
  }

  void menu(String k, Map m) {
    final mine = m['from'] == me;
    showModalBottomSheet(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (m['type'] == 't') ListTile(leading: const Icon(Icons.copy), title: const Text('نسخ'),
          onTap: () { Navigator.pop(c); Clipboard.setData(ClipboardData(text: '${m['v']}')); }),
      if (mine && m['type'] == 't') ListTile(leading: const Icon(Icons.edit), title: const Text('تعديل'),
          onTap: () { Navigator.pop(c); setState(() { editing = k; input.text = '${m['v']}'; }); }),
      if (mine || isDev) ListTile(leading: const Icon(Icons.delete), title: const Text('حذف'), onTap: () async {
        Navigator.pop(c);
        try { await ref.child(k).remove(); } catch (_) {
          if (mounted) say(this.context, 'تعذر الحذف', bad: true);
        }
      }),
      if (isDev && !mine) ListTile(leading: const Icon(Icons.shield), title: const Text('إدارة العضو (كتم / طرد / حظر)'),
          onTap: () { Navigator.pop(c); memberSheet(this.context, '${m['from']}'); }),
    ])));
  }

  Widget bubble(String k, Map m) {
    final uid = '${m['from']}';
    final col = userColor(uid);
    final style = (info['style'] as num?)?.toInt() ?? 0;
    Widget body;
    if (m['type'] == 'i') {
      final bytes = imgs[k] ??= base64Decode('${m['v']}');
      body = ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.memory(bytes, width: 200, gaplessPlayback: true));
    } else {
      body = Text('${m['v']}', style: const TextStyle(fontSize: 16, height: 1.3, color: Colors.white));
    }
    return FutureBuilder(future: userOf(uid), initialData: ucache[uid], builder: (_, u) {
      final x = u.data ?? {};
      final t = (m['t'] as num?)?.toInt() ?? 0;
      return GestureDetector(
        onLongPress: () => menu(k, m),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GestureDetector(
              onTap: () => memberSheet(context, uid),
              child: Container(
                width: 52, height: 52,
                decoration: BoxDecoration(
                  color: Colors.black,
                  border: Border.all(color: Colors.white, width: 2),
                  image: DecorationImage(image: photoImage(x['photo'] as String?), fit: BoxFit.cover),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text('${x['name'] ?? '...'}', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: col, fontSize: 18, fontWeight: FontWeight.w900, shadows: [Shadow(color: col.withOpacity(.5), blurRadius: 6)]))),
                FutureBuilder(future: devOf(uid), builder: (_, d) => d.data == true
                    ? const Padding(padding: EdgeInsets.only(right: 4, left: 4), child: Icon(Icons.verified, color: Color(0xFF4C9BFF), size: 16))
                    : const SizedBox()),
                const SizedBox(width: 8),
                Text(t == 0 ? '' : fmtClock(t), style: const TextStyle(color: Colors.grey, fontSize: 12)),
                if (m['e'] == true) const Text(' · معدلة', style: TextStyle(color: Colors.grey, fontSize: 11)),
              ]),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  color: col.withOpacity(.16),
                  border: style == 2 ? null : Border.all(color: col.withOpacity(.85), width: 1.2),
                  borderRadius: BorderRadius.circular(style == 1 ? 14 : 2),
                ),
                child: body,
              ),
            ])),
          ]),
        ),
      );
    });
  }

  Widget messages() => StreamBuilder(stream: stream, builder: (_, s) {
    if (s.hasError) return const Center(child: Text('لا تملك صلاحية عرض الرسائل'));
    final m = (s.data?.snapshot.value as Map?) ?? {};
    final keys = m.keys.map((k) => '$k').toList()..sort((a, b) => b.compareTo(a));
    var maxT = 0;
    for (final v in m.values) {
      if (v is Map) {
        final t = (v['t'] as num?)?.toInt() ?? 0;
        if (t > maxT) maxT = t;
      }
    }
    if (maxT > groupSeen.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        prefs.setInt('gseen', maxT);
        groupSeen.value = maxT;
      });
    }
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: keys.length,
      itemBuilder: (_, i) {
        final v = m[keys[i]];
        return v is Map ? bubble(keys[i], v) : const SizedBox();
      },
    );
  });

  @override
  Widget build(BuildContext context) {
    final b = bg();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: openInfo,
          child: Row(children: [
            CircleAvatar(radius: 18, backgroundColor: Colors.black, backgroundImage: photoImage(info['photo'] as String?)),
            const SizedBox(width: 10),
            Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ]),
        ),
        actions: [if (isDev) IconButton(icon: const Icon(Icons.edit), tooltip: 'إعدادات الجروب', onPressed: openInfo)],
      ),
      body: Backdrop(child: Stack(fit: StackFit.expand, children: [
        if (b != null) ...[
          Positioned.fill(child: Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true)),
          const Positioned.fill(child: ColoredBox(color: Color(0x99000000))),
        ],
        Column(children: [
          Expanded(child: messages()),
          if (editing != null) ListTile(dense: true, title: const Text('تعديل الرسالة'),
              trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() { editing = null; input.clear(); }))),
          SafeArea(top: false, child: Row(children: [
            IconButton(icon: const Icon(Icons.image), onPressed: () async {
              final img = await pickImage(700);
              if (img != null && mounted) send('i', img);
            }),
            Expanded(child: TextField(controller: input, maxLength: 1000,
                decoration: const InputDecoration(hintText: 'رسالة للجروب', counterText: '', filled: true))),
            IconButton(icon: const Icon(Icons.send), onPressed: () => send('t', input.text.trim())),
          ])),
        ]),
      ])),
    );
  }
}

// ───────────── إعدادات الجروب والأعضاء ─────────────
class GroupInfoPage extends StatefulWidget {
  const GroupInfoPage({super.key});
  @override
  State<GroupInfoPage> createState() => _GroupInfoState();
}
class _GroupInfoState extends State<GroupInfoPage> {
  final name = TextEditingController();
  final desc = TextEditingController();
  Map info = {};
  bool loaded = false, busy = false;
  StreamSubscription? sub;

  @override
  void initState() {
    super.initState();
    sub = groupInfo().listen((v) {
      if (!mounted) return;
      setState(() {
        info = v;
        if (!loaded) {
          loaded = true;
          name.text = '${v['name'] ?? kGroupName}';
          desc.text = '${v['desc'] ?? ''}';
        }
      });
    }, onError: (_) {});
  }
  @override
  void dispose() { sub?.cancel(); name.dispose(); desc.dispose(); super.dispose(); }

  Future<void> saveText() async {
    final n = name.text.trim(), d = desc.text.trim();
    if (n.length < 2 || n.length > 40) return say(context, 'اسم الجروب من 2 إلى 40 حرفاً', bad: true, title: 'تنبيه');
    setState(() => busy = true);
    try {
      await db.child('group/info').update({'name': n, 'desc': d});
      if (mounted) say(context, 'تم حفظ إعدادات الجروب', title: 'تم');
    } catch (_) {
      if (mounted) say(context, 'تعذر الحفظ', bad: true);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> changePhotoG() async {
    final raw = await pickImage(500);
    if (raw == null || !mounted) return;
    final out = await Navigator.push<dynamic>(context, MaterialPageRoute(builder: (_) => CropPage(base64Decode(raw))));
    if (out == null) return;
    try {
      await db.child('group/info/photo').set(base64Encode(out));
    } catch (_) {
      if (mounted) say(context, 'تعذر رفع الصورة', bad: true);
    }
  }

  Future<void> changeBg() async {
    final img = await pickImage(900);
    if (img == null) return;
    try {
      await db.child('group/info/bg').set(img);
    } catch (_) {
      if (mounted) say(context, 'تعذر رفع الخلفية', bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = (info['style'] as num?)?.toInt() ?? 0;
    final dev = isDev;
    return Scaffold(
      appBar: AppBar(title: const Text('الجروب')),
      body: Backdrop(child: ListView(padding: const EdgeInsets.all(20), children: [
        Center(child: GestureDetector(
          onTap: dev ? changePhotoG : null,
          child: Stack(children: [
            CircleAvatar(radius: 60, backgroundColor: Colors.black, backgroundImage: photoImage(info['photo'] as String?)),
            if (dev) const Positioned(bottom: 0, right: 0, child: CircleAvatar(radius: 17, backgroundColor: Colors.black87,
                child: Icon(Icons.camera_alt, size: 18, color: Colors.white))),
          ]),
        )),
        const SizedBox(height: 16),
        if (dev) ...[
          TextField(controller: name, maxLength: 40, decoration: InputDecoration(labelText: 'اسم الجروب', filled: true, fillColor: Colors.black54,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
          const SizedBox(height: 10),
          TextField(controller: desc, maxLength: 300, maxLines: 3, decoration: InputDecoration(labelText: 'وصف الجروب', filled: true, fillColor: Colors.black54,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
          const SizedBox(height: 10),
          const Text('شكل رسائل الجروب'),
          Wrap(spacing: 8, children: [
            for (final (i, n) in const ['إطار حاد', 'ناعم', 'بدون إطار'].indexed)
              ChoiceChip(label: Text(n), selected: style == i, onSelected: (_) => db.child('group/info/style').set(i)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: changeBg, icon: const Icon(Icons.wallpaper), label: const Text('خلفية الجروب'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(
                onPressed: info['bg'] == null ? null : () => db.child('group/info/bg').remove(),
                icon: const Icon(Icons.hide_image), label: const Text('إزالة الخلفية'))),
          ]),
          const SizedBox(height: 14),
          MetalButton(busy ? 'جارٍ الحفظ...' : 'حفظ', icon: Icons.save, charm: false, onTap: busy ? null : saveText),
        ] else ...[
          Center(child: Text('${info['name'] ?? kGroupName}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
          const SizedBox(height: 8),
          if ('${info['desc'] ?? ''}'.isNotEmpty) Center(child: Text('${info['desc']}', textAlign: TextAlign.center)),
        ],
        const SizedBox(height: 20),
        const Divider(),
        StreamBuilder(stream: db.child('group/members').onValue, builder: (_, s) {
          final m = (s.data?.snapshot.value as Map?) ?? {};
          final ids = m.keys.map((k) => '$k').toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('الأعضاء (${ids.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
            for (final id in ids) _MemberTile(id, key: ValueKey(id)),
          ]);
        }),
      ])),
    );
  }
}

class _MemberTile extends StatelessWidget {
  final String uid;
  const _MemberTile(this.uid, {super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(future: userOf(uid), initialData: ucache[uid], builder: (_, u) {
    final x = u.data ?? {};
    return ListTile(
      leading: CircleAvatar(backgroundImage: photoImage(x['photo'] as String?)),
      title: Row(children: [
        Flexible(child: Text('${x['name'] ?? '...'}', maxLines: 1, overflow: TextOverflow.ellipsis)),
        FutureBuilder(future: devOf(uid), builder: (_, d) => d.data == true
            ? const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.verified, color: Color(0xFF4C9BFF), size: 16))
            : const SizedBox()),
      ]),
      subtitle: Text('ID: ${x['id'] ?? ''}'),
      onTap: () => memberSheet(context, uid),
    );
  });
}

Future<int?> pickDuration(BuildContext context, String title) => showDialog<int>(
  context: context,
  builder: (c) => SimpleDialog(title: Text(title), children: [
    for (final (l, ms) in const [('10 دقائق', 600000), ('ساعة', 3600000), ('يوم', 86400000), ('أسبوع', 604800000), ('دائم', -1)])
      SimpleDialogOption(onPressed: () => Navigator.pop(c, ms), child: Text(l)),
  ]),
);

void memberSheet(BuildContext context, String uid) =>
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => _MemberSheet(uid));

class _MemberSheet extends StatefulWidget {
  final String uid;
  const _MemberSheet(this.uid);
  @override
  State<_MemberSheet> createState() => _MemberSheetState();
}
class _MemberSheetState extends State<_MemberSheet> {
  Map user = {};
  bool tDev = false, kicked = false;
  int muted = 0, banned = 0;
  @override
  void initState() { super.initState(); load(); }

  int num0(Object? v) => v is num ? v.toInt() : 0;

  Future<void> load() async {
    try {
      final u = await userOf(widget.uid);
      final d = await devOf(widget.uid);
      var k = false, mu = 0, ba = 0;
      if (isDev) {
        final r = await Future.wait([
          db.child('group/kicked/${widget.uid}').get(),
          db.child('muted/${widget.uid}').get(),
          db.child('bans/${widget.uid}').get(),
        ]);
        k = r[0].exists;
        mu = num0(r[1].value);
        ba = num0(r[2].value);
      }
      if (mounted) setState(() { user = u; tDev = d; kicked = k; muted = mu; banned = ba; });
    } catch (_) {}
  }

  Future<void> run(Future<void> Function() f, String done) async {
    try {
      await f();
      if (mounted) say(context, done, title: 'تم');
      await load();
    } catch (_) {
      if (mounted) say(context, 'تعذر تنفيذ الإجراء', bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.uid;
    final now = DateTime.now().millisecondsSinceEpoch;
    final isMuted = muted > now, isBanned = banned > now;
    final canMod = isDev && !tDev && uid != me;
    final name = '${user['name'] ?? '...'}';
    return SafeArea(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const SizedBox(height: 14),
      CircleAvatar(radius: 38, backgroundImage: photoImage(user['photo'] as String?)),
      const SizedBox(height: 6),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        if (tDev) const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.verified, color: Color(0xFF4C9BFF), size: 18)),
      ]),
      Text('ID: ${user['id'] ?? ''}', style: const TextStyle(color: Colors.grey)),
      const SizedBox(height: 6),
      ListTile(leading: const Icon(Icons.person), title: const Text('عرض الملف الشخصي'), onTap: () {
        final host = hostCtx;
        Navigator.pop(context);
        showProfile(host, uid, fmtClock);
      }),
      if (uid != me) ListTile(
        leading: Icon(isDev || tDev ? Icons.chat : Icons.person_add),
        title: Text(isDev || tDev ? 'مراسلة خاصة' : 'إضافة صديق'),
        onTap: () async {
          final host = hostCtx;
          Navigator.pop(context);
          if (isDev || tDev) {
            openDm(host, uid);
          } else {
            try {
              await db.child('requests/$uid/$me').set(true);
              if (host.mounted) say(host, 'تم إرسال طلب الصداقة', title: 'تم');
            } catch (_) {
              if (host.mounted) say(host, 'تعذر إرسال الطلب', bad: true);
            }
          }
        },
      ),
      if (canMod) ...[
        const Divider(),
        ListTile(
          leading: Icon(isMuted ? Icons.volume_up : Icons.volume_off),
          title: Text(isMuted ? 'إلغاء الكتم' : 'كتم في الجروب'),
          onTap: () async {
            if (isMuted) return run(() => db.child('muted/$uid').remove(), 'تم إلغاء الكتم');
            final ms = await pickDuration(context, 'مدة الكتم');
            if (ms == null) return;
            run(() => db.child('muted/$uid').set(ms < 0 ? foreverMs : DateTime.now().millisecondsSinceEpoch + ms), 'تم كتم $name');
          },
        ),
        ListTile(
          leading: Icon(kicked ? Icons.login : Icons.exit_to_app, color: Colors.orange),
          title: Text(kicked ? 'السماح بالعودة للجروب' : 'طرد من الجروب'),
          onTap: () async {
            if (kicked) return run(() => db.update({'group/kicked/$uid': null}), 'يستطيع العودة للجروب');
            if (!await confirmCard('تأكيد الطرد', 'طرد $name من الجروب؟', bad: true, context: context)) return;
            run(() => db.update({'group/members/$uid': null, 'group/kicked/$uid': true}), 'تم طرد $name');
          },
        ),
        ListTile(
          leading: Icon(isBanned ? Icons.lock_open : Icons.gavel, color: Colors.red),
          title: Text(isBanned ? 'رفع الحظر عن الحساب' : 'حظر / تعليق الحساب'),
          onTap: () async {
            if (isBanned) return run(() => db.child('bans/$uid').remove(), 'تم رفع الحظر');
            final ms = await pickDuration(context, 'مدة تعليق الحساب');
            if (ms == null) return;
            if (!context.mounted) return;
            if (!await confirmCard('تأكيد الحظر', 'تعليق حساب $name؟', bad: true, context: context)) return;
            run(() => db.child('bans/$uid').set(ms < 0 ? foreverMs : DateTime.now().millisecondsSinceEpoch + ms), 'تم تعليق حساب $name');
          },
        ),
      ],
      const SizedBox(height: 10),
    ])));
  }
}
