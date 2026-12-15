import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:file_selector/file_selector.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'dev.dart';
import 'main.dart';
import 'profile.dart';
import 'social.dart';
import 'ui.dart';

const maxScriptBytes = 80 * 1024 * 1024;
const maxVideoBytes = 40 * 1024 * 1024;

/// ألوان الأسعار: 1-4 أخضر، 5-8 برتقالي، 9 وما فوق أحمر
Color priceColor(int p) => p <= 4 ? const Color(0xFF2ECC71) : p <= 8 ? const Color(0xFFFF9A1E) : const Color(0xFFFF3B3B);
String priceText(int p) => p == 0 ? 'مجاني' : '\$$p';
Widget priceChip(int p) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  decoration: BoxDecoration(
    color: priceColor(p).withOpacity(.18),
    border: Border.all(color: priceColor(p)),
    borderRadius: BorderRadius.circular(20),
  ),
  child: Text(priceText(p), style: TextStyle(color: priceColor(p), fontWeight: FontWeight.w900)),
);

String mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';
String safeName(String n) => n.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

Future<File> realFile(XFile x) async {
  final f = File(x.path);
  if (await f.exists()) return f;
  final t = File('${(await getTemporaryDirectory()).path}/${safeName(x.name)}');
  await t.writeAsBytes(await x.readAsBytes());
  return t;
}

class Src {
  final File file;
  final String name;
  final int size;
  Src(this.file, this.name, this.size);
}

/// kind: file | folder | zip
Future<Src?> pickSrc(String kind) async {
  if (kind == 'folder') {
    await popup('حدّد كل ملفات المجلد من منتقي الملفات (مع تحديد الكل)، وسيجمعها التطبيق في ملف ZIP واحد.', title: 'رفع مجلد');
    final files = await openFiles();
    if (files.isEmpty) return null;
    final tmp = await getTemporaryDirectory();
    final out = '${tmp.path}/folder_${DateTime.now().millisecondsSinceEpoch}.zip';
    final enc = ZipFileEncoder()..create(out);
    for (final x in files) {
      await enc.addFile(await realFile(x), x.name);
    }
    enc.close();
    final f = File(out);
    return Src(f, 'folder.zip', await f.length());
  }
  final x = await openFile(acceptedTypeGroups: kind == 'zip' ? [const XTypeGroup(label: 'ZIP', extensions: ['zip'])] : []);
  if (x == null) return null;
  final f = await realFile(x);
  return Src(f, x.name, await f.length());
}

// ───────────── التخزين داخل قاعدة البيانات (مجاني بدون بطاقة) ─────────────
/// يقسّم الملف إلى قطع ويحفظها في blobs/$sid/$part
Future<void> putBlob(String sid, String part, File f, void Function(double) prog) async {
  const chunk = 900 * 1024;
  final size = await f.length();
  final total = (size / chunk).ceil();
  final raf = await f.open();
  try {
    for (var i = 0; i < total; i++) {
      final bytes = await raf.read(chunk);
      await db.child('blobs/$sid/$part/c/$i').set(base64Encode(bytes));
      prog((i + 1) / total);
    }
  } finally {
    await raf.close();
  }
  await db.child('blobs/$sid/$part').update({'n': total, 'sz': size});
}

/// يجمع قطع الملف من القاعدة (4 قطع بالتوازي لسرعة أعلى)
Future<File?> getBlob(String sid, String part, String name, void Function(double) prog, bool Function() cancelled) async {
  final n = (await db.child('blobs/$sid/$part/n').get()).value;
  if (n is! num) return null;
  final total = n.toInt();
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/${safeName(name)}');
  final tmp = File('${f.path}.part');
  final sink = tmp.openWrite();
  try {
    final q = <Future<DataSnapshot>>[];
    var next = 0;
    for (var i = 0; i < total; i++) {
      while (next < total && q.length < 4) {
        q.add(db.child('blobs/$sid/$part/c/$next').get());
        next++;
      }
      final snap = await q.removeAt(0);
      final v = snap.value;
      if (cancelled() || v is! String) {
        await sink.close();
        return null;
      }
      sink.add(base64Decode(v));
      prog((i + 1) / total);
    }
    await sink.flush();
    await sink.close();
    if (await f.exists()) await f.delete();
    return await tmp.rename(f.path);
  } catch (_) {
    try { await sink.close(); } catch (_) {}
    return null;
  }
}

/// بطاقة تقدم مع زر إلغاء أثناء تنفيذ مهمة تحميل
Future<File?> withProgressCard(String title, Future<File?> Function(void Function(double) prog, bool Function() cancelled) job) async {
  final p = ValueNotifier<double>(0);
  var cancelled = false, finished = false;
  showCard(
    bad: false, title: title,
    body: ValueListenableBuilder<double>(valueListenable: p, builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(width: 170, child: LinearProgressIndicator(value: v > 0 ? v : null)),
      const SizedBox(height: 4),
      Text(v > 0 ? '${(v * 100).round()}%' : '...'),
    ])),
    buttons: [CardBtn('إلغاء', onTap: (close) { cancelled = true; close(); })],
  ).then((_) { if (!finished) cancelled = true; });
  File? out;
  try {
    out = await job((v) => p.value = v, () => cancelled);
  } catch (_) {
    out = null;
  }
  finished = true;
  if (!cancelled) navKey.currentState?.pop();
  return cancelled ? null : out;
}

// ───────────── صفحة السكريبتات ─────────────
class ScriptsPage extends StatefulWidget {
  const ScriptsPage({super.key});
  @override
  State<ScriptsPage> createState() => _ScriptsPageState();
}
class _ScriptsPageState extends State<ScriptsPage> {
  final q = TextEditingController();

  Future<void> add(String kind) async {
    try {
      final src = await pickSrc(kind);
      if (src == null || !mounted) return;
      if (src.size > maxScriptBytes) {
        say(context, 'حجم الملف ${mb(src.size)} والحد الأقصى 80 MB', bad: true);
        return;
      }
      Navigator.push(context, MaterialPageRoute(builder: (_) => ScriptForm(src)));
    } catch (_) {
      if (mounted) say(context, 'تعذر اختيار الملف', bad: true);
    }
  }

  void addMenu() => showModalBottomSheet(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Padding(padding: EdgeInsets.all(14), child: Text('إضافة سكريبت', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
    ListTile(leading: const Icon(Icons.insert_drive_file), title: const Text('رفع ملف'), onTap: () { Navigator.pop(c); add('file'); }),
    ListTile(leading: const Icon(Icons.folder), title: const Text('رفع مجلد'), onTap: () { Navigator.pop(c); add('folder'); }),
    ListTile(leading: const Icon(Icons.folder_zip), title: const Text('رفع ملف مضغوط (ZIP)'), onTap: () { Navigator.pop(c); add('zip'); }),
  ])));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('السكريبتات'), actions: [
      if (isDev) IconButton(icon: const Icon(Icons.add_circle, size: 28), tooltip: 'إضافة سكريبت', onPressed: addMenu),
    ]),
    body: Backdrop(child: Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: TextField(
          controller: q, onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search), hintText: 'ابحث عن سكريبت...', filled: true, fillColor: Colors.black54,
            suffixIcon: q.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(q.clear)),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
          ),
        ),
      ),
      Expanded(child: FutureBuilder(future: boot, builder: (_, b) {
        if (b.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (b.hasError) return const Center(child: Text('لا يوجد اتصال'));
        return StreamBuilder(stream: db.child('scripts').onValue, builder: (_, s) {
          if (s.hasError) return const Center(child: Text('تعذر تحميل السكريبتات'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final m = (s.data!.snapshot.value as Map?) ?? {};
          final key = q.text.trim().toLowerCase();
          final items = [for (final e in m.entries) if (e.value is Map) MapEntry('${e.key}', e.value as Map)]
            ..sort((a, b) => ((b.value['t'] as num?) ?? 0).compareTo((a.value['t'] as num?) ?? 0));
          final shown = items.where((e) => key.isEmpty ||
              '${e.value['n']}'.toLowerCase().contains(key) || '${e.value['d']}'.toLowerCase().contains(key)).toList();
          if (shown.isEmpty) return Center(child: Text(items.isEmpty ? 'لا توجد سكريبتات بعد' : 'لا توجد نتائج'));
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
            itemCount: shown.length,
            itemBuilder: (_, i) => ScriptCard(shown[i].key, shown[i].value),
          );
        });
      })),
    ])),
  );
}

class ScriptCard extends StatelessWidget {
  final String id;
  final Map d;
  const ScriptCard(this.id, this.d, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = (d['p'] as num?)?.toInt() ?? 0;
    final ic = d['ic'] as String?;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF1B1C20), Color(0xFF0B0B0D)]),
        border: Border.all(color: priceColor(p).withOpacity(.55)),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: priceColor(p).withOpacity(.15), blurRadius: 10)],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () { Sfx.click(); Navigator.push(context, MaterialPageRoute(builder: (_) => ScriptDetail(id, d))); },
        child: Padding(padding: const EdgeInsets.all(12), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 66, height: 66, color: Colors.black,
              child: ic == null ? const Icon(Icons.code, size: 34) : Image.memory(base64Decode(ic), fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${d['n'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('${d['d'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, height: 1.3)),
          ])),
          const SizedBox(width: 8),
          priceChip(p),
        ])),
      ),
    );
  }
}

// ───────────── رفع سكريبت (للمطورين) ─────────────
class ScriptForm extends StatefulWidget {
  final Src src;
  const ScriptForm(this.src, {super.key});
  @override
  State<ScriptForm> createState() => _ScriptFormState();
}
class _ScriptFormState extends State<ScriptForm> {
  final name = TextEditingController();
  final desc = TextEditingController();
  final price = TextEditingController();
  bool free = true, busy = false;
  String? icon, cover;
  File? video, video2;
  double prog = 0;
  String stage = '';

  Future<bool> videoOk(File f) async {
    if (await f.length() > maxVideoBytes) return false;
    final c = VideoPlayerController.file(f);
    try {
      await c.initialize();
      return c.value.duration.inSeconds <= 600;
    } catch (_) {
      return false;
    } finally {
      await c.dispose();
    }
  }

  Future<void> pickVideo(bool light) async {
    final x = await openFile(acceptedTypeGroups: [const XTypeGroup(label: 'Video', extensions: ['mp4', 'mov', 'mkv', 'webm'])]);
    if (x == null) return;
    final f = await realFile(x);
    if (!await videoOk(f)) {
      if (mounted) say(context, 'الفيديو يجب أن يكون أقل من 10 دقائق وبحجم أقل من 40 MB', bad: true);
      return;
    }
    setState(() { if (light) { video2 = f; } else { video = f; } });
  }

  void setProg(double v) {
    if (mounted) setState(() => prog = v);
  }

  Future<void> upload() async {
    final n = name.text.trim(), d = desc.text.trim();
    final p = free ? 0 : int.tryParse(price.text.trim());
    final err = n.length < 2 ? 'اكتب اسم السكريبت'
        : (p == null || p < 0 || p > 999) ? 'اكتب سعراً صحيحاً'
        : (!free && p == 0) ? 'السعر لا يمكن أن يكون صفراً، اختر مجاني'
        : icon == null ? 'ارفع صورة الأيقونة'
        : cover == null ? 'ارفع صورة الغلاف'
        : d.length < 5 ? 'اكتب وصف السكريبت'
        : (video2 != null && video == null) ? 'ارفع الفيديو الأساسي أولاً'
        : null;
    if (err != null) return say(context, err, bad: true, title: 'تنبيه');
    setState(() { busy = true; prog = 0; });
    final id = db.child('scripts').push().key!;
    try {
      final src = widget.src;
      stage = 'رفع السكريبت';
      await putBlob(id, 'f', src.file, setProg);
      if (video != null) {
        stage = 'رفع الفيديو';
        await putBlob(id, 'v', video!, setProg);
      }
      if (video2 != null) {
        stage = 'رفع النسخة الخفيفة';
        await putBlob(id, 'v2', video2!, setProg);
      }
      stage = 'حفظ البيانات';
      await db.update({
        'scripts/$id': {
          'n': n, 'd': d, 'p': p, 'ic': icon, 'by': me, 't': ServerValue.timestamp, 'sz': src.size, 'fn': src.name,
          if (video != null) 'vp': 'v',
          if (video2 != null) 'vp2': 'v2',
        },
        'covers/$id': cover,
      });
      if (!mounted) return;
      Navigator.pop(context);
      popup('تمت إضافة السكريبت «$n» وظهر في قائمة السكريبتات.', title: 'تم الرفع');
      return;
    } catch (e) {
      if (mounted) {
        final full = '$e';
        say(context, full.length > 110 ? full.substring(0, 110) : full, bad: true, title: 'فشل: $stage');
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Widget imgPicker(String label, String? val, double size, void Function(String) set) => Row(children: [
    ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(width: 64, height: 64, color: Colors.black54,
          child: val == null ? const Icon(Icons.image) : Image.memory(base64Decode(val), fit: BoxFit.cover)),
    ),
    const SizedBox(width: 12),
    Expanded(child: OutlinedButton.icon(
      icon: const Icon(Icons.upload), label: Text(label),
      onPressed: busy ? null : () async {
        final img = await pickImage(size);
        if (img != null) set(img);
      },
    )),
  ]);

  Widget videoPicker(String label, File? f, bool light) => Row(children: [
    Expanded(child: OutlinedButton.icon(
      icon: Icon(f == null ? Icons.video_library : Icons.check_circle, color: f == null ? null : Colors.green),
      label: Text(f == null ? label : '$label ✓'),
      onPressed: busy ? null : () => pickVideo(light),
    )),
    if (f != null) IconButton(icon: const Icon(Icons.close), onPressed: busy ? null : () => setState(() { if (light) { video2 = null; } else { video = null; } })),
  ]);

  InputDecoration deco(String l) => InputDecoration(labelText: l, filled: true, fillColor: Colors.black54,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)));

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('إضافة سكريبت')),
      body: Backdrop(child: ListView(padding: const EdgeInsets.all(18), children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(border: Border.all(color: Colors.white24), borderRadius: BorderRadius.circular(14), color: Colors.black45),
          child: Row(children: [
            const Icon(Icons.folder_zip, size: 34),
            const SizedBox(width: 10),
            Expanded(child: Text('${widget.src.name}\n${mb(widget.src.size)}')),
          ]),
        ),
        const SizedBox(height: 14),
        TextField(controller: name, maxLength: 40, enabled: !busy, decoration: deco('اسم السكريبت')),
        const Text('السعر'),
        const SizedBox(height: 6),
        Wrap(spacing: 10, children: [
          ChoiceChip(label: const Text('مجاني'), selected: free, selectedColor: const Color(0xFF2ECC71),
              onSelected: busy ? null : (_) => setState(() => free = true)),
          ChoiceChip(label: const Text('مدفوع'), selected: !free, onSelected: busy ? null : (_) => setState(() => free = false)),
        ]),
        if (!free) Padding(padding: const EdgeInsets.only(top: 10), child: TextField(
          controller: price, keyboardType: TextInputType.number, enabled: !busy,
          decoration: deco('السعر بالدولار (مثال: 8 أو 20)').copyWith(prefixText: '\$ '),
        )),
        const SizedBox(height: 16),
        imgPicker('صورة أيقونة السكريبت', icon, 256, (v) => setState(() => icon = v)),
        const SizedBox(height: 12),
        imgPicker('صورة الغلاف (خلفية العرض)', cover, 900, (v) => setState(() => cover = v)),
        const SizedBox(height: 16),
        TextField(controller: desc, maxLines: 5, maxLength: 800, enabled: !busy,
            decoration: deco('وصف السكريبت: ماذا يحتوي وما فائدته')),
        const SizedBox(height: 8),
        const Text('فيديو التعليمات (اختياري، حتى 10 دقائق و40 MB)'),
        const SizedBox(height: 6),
        videoPicker('رفع الفيديو', video, false),
        const SizedBox(height: 6),
        videoPicker('نسخة خفيفة للجودة الأقل (اختياري)', video2, true),
        const SizedBox(height: 18),
        if (busy) ...[
          Text(stage),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: prog > 0 ? prog : null),
          const SizedBox(height: 14),
        ],
        MetalButton(busy ? 'جارٍ الرفع...' : 'رفع السكريبت', icon: Icons.cloud_upload, charm: false, onTap: busy ? null : upload),
      ])),
    ),
  );
}

// ───────────── عرض سكريبت ─────────────
Future<void> openScriptById(BuildContext context, String id) async {
  try {
    final s = await db.child('scripts/$id').get();
    if (!s.exists) {
      if (context.mounted) say(context, 'هذا السكريبت لم يعد متوفراً', bad: true);
      return;
    }
    if (context.mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => ScriptDetail(id, Map.from(s.value as Map))));
    }
  } catch (_) {
    if (context.mounted) say(context, 'تعذر فتح السكريبت', bad: true);
  }
}

/// بطاقة سكريبت داخل المحادثة (المطور يضغط عليها وينتقل للسكريبت)
class ScriptRefCard extends StatelessWidget {
  final Map sc;
  const ScriptRefCard(this.sc, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = (sc['p'] as num?)?.toInt() ?? 0;
    return InkWell(
      onTap: () => openScriptById(context, '${sc['id']}'),
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.black38,
          border: Border.all(color: priceColor(p)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.inventory_2),
          const SizedBox(width: 8),
          Flexible(child: Text('${sc['n'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
          const SizedBox(width: 8),
          priceChip(p),
        ]),
      ),
    );
  }
}

class ScriptDetail extends StatefulWidget {
  final String id;
  final Map data;
  const ScriptDetail(this.id, this.data, {super.key});
  @override
  State<ScriptDetail> createState() => _ScriptDetailState();
}
class _ScriptDetailState extends State<ScriptDetail> {
  String? cover;
  Map get d => widget.data;
  int get p => (d['p'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    load();
  }
  Future<void> load() async {
    try {
      final s = await db.child('covers/${widget.id}').get();
      if (mounted && s.value is String) setState(() => cover = s.value as String);
    } catch (_) {}
  }

  Future<void> getFree() async {
    if (!await confirmCard('تأكيد التحميل', 'تحميل «${d['n']}» مجاناً؟', context: context)) return;
    try {
      final fname = '${d['fn'] ?? 'script.zip'}';
      final f = await withProgressCard('جارٍ التحميل', (prog, cancelled) => getBlob(widget.id, 'f', fname, prog, cancelled));
      if (f == null) return;
      showCard(bad: false, title: 'تم التحميل', message: 'اضغط «حفظ» لاختيار مكان الحفظ أو المشاركة.', buttons: [
        CardBtn('حفظ', primary: true, onTap: (close) { close(); Share.shareXFiles([XFile(f.path)]); }),
        const CardBtn('إغلاق'),
      ]);
    } catch (_) {
      if (mounted) say(context, 'تعذر تحميل السكريبت، تأكد من الاتصال', bad: true);
    }
  }

  Future<void> buy() async {
    final dev = '${d['by']}';
    if (dev == me) return say(context, 'هذا سكريبتك أنت', title: 'تنبيه');
    final my = prefs.getString('name') ?? '';
    final text = 'السلام عليكم 👋\nأريد شراء هذا السكريبت:\n📦 الاسم: ${d['n']}\n💵 السعر: \$$p\n🆔 رقم السكريبت: ${widget.id}\n👤 المشتري: $my (ID: ${prefs.getString('id') ?? ''})\nأرجو إرسال طريقة الدفع.';
    try {
      await db.update({'dm/$me/$dev': true, 'dm/$dev/$me': true});
      await db.child('chats/${([me, dev]..sort()).join('_')}').push().set({
        'from': me, 'type': 't', 'v': text, 'c': 0xFFFFFFFF, 't': ServerValue.timestamp,
        'sc': {'id': widget.id, 'n': d['n'], 'p': p},
      });
      if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => Chat(dev)));
    } catch (_) {
      if (mounted) say(context, 'تعذر الوصول للمطور', bad: true);
    }
  }

  Future<void> delete() async {
    if (!await confirmCard('حذف السكريبت', 'حذف «${d['n']}» نهائياً؟', bad: true, context: context)) return;
    try {
      await db.update({'scripts/${widget.id}': null, 'blobs/${widget.id}': null, 'covers/${widget.id}': null});
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) say(context, 'تعذر الحذف', bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ic = d['ic'] as String?;
    final vp = d['vp'] as String?, vp2 = d['vp2'] as String?;
    return Scaffold(
      appBar: AppBar(title: Text('${d['n'] ?? ''}'), actions: [
        if (isDev) IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: delete),
      ]),
      body: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Colors.black),
        if (cover != null) Opacity(opacity: .3, child: Image.memory(base64Decode(cover!), fit: BoxFit.cover, gaplessPlayback: true)),
        ListView(padding: const EdgeInsets.all(18), children: [
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(width: 80, height: 80, color: Colors.black54,
                  child: ic == null ? const Icon(Icons.code, size: 40) : Image.memory(base64Decode(ic), fit: BoxFit.cover)),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${d['n'] ?? ''}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Row(children: [priceChip(p), const SizedBox(width: 10), if (d['sz'] != null) Text(mb((d['sz'] as num).toInt()), style: const TextStyle(color: Colors.white70))]),
            ])),
          ]),
          const SizedBox(height: 20),
          const Text('وصف السكريبت', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFFFB84D))),
          const SizedBox(height: 6),
          Text('${d['d'] ?? ''}', style: const TextStyle(fontSize: 16, height: 1.5)),
          const SizedBox(height: 24),
          MetalButton(p == 0 ? 'مجاني' : 'شراء  ${priceText(p)}', icon: p == 0 ? Icons.download : Icons.shopping_cart,
              glow: priceColor(p), charm: false, onTap: p == 0 ? getFree : buy),
          if (vp != null) ...[
            const SizedBox(height: 28),
            const Text('التعليمات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFFFFB84D))),
            const SizedBox(height: 8),
            ScriptVideo(widget.id, {'الأصلية': 'v', if (vp2 != null) 'خفيفة': 'v2'}, '${d['n']}'),
          ],
        ]),
      ]),
    );
  }
}

class ScriptVideo extends StatefulWidget {
  final String sid;
  final Map<String, String> sources; // الجودة -> اسم الجزء (v / v2)
  final String title;
  const ScriptVideo(this.sid, this.sources, this.title, {super.key});
  @override
  State<ScriptVideo> createState() => _ScriptVideoState();
}
class _ScriptVideoState extends State<ScriptVideo> {
  VideoPlayerController? c;
  File? file;
  late String cur = widget.sources.keys.first;
  bool loading = true, error = false;
  double dl = 0;

  @override
  void initState() {
    super.initState();
    load(cur);
  }
  @override
  void dispose() { c?.dispose(); super.dispose(); }

  Future<void> load(String label, {Duration? at, bool play = false}) async {
    setState(() { loading = true; error = false; cur = label; dl = 0; });
    try {
      final part = widget.sources[label]!;
      final name = 'vid_${widget.sid}_$part.mp4';
      final dir = await getTemporaryDirectory();
      var f = File('${dir.path}/${safeName(name)}');
      if (!await f.exists() || await f.length() == 0) {
        final got = await getBlob(widget.sid, part, name, (v) { if (mounted) setState(() => dl = v); }, () => !mounted);
        if (got == null) throw 'download';
        f = got;
      }
      final n = VideoPlayerController.file(f);
      await n.initialize();
      if (at != null) await n.seekTo(at);
      n.addListener(() { if (mounted) setState(() {}); });
      final old = c;
      c = n;
      file = f;
      if (play) await n.play();
      await old?.dispose();
    } catch (_) {
      error = true;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> download() async {
    final f = file;
    if (f == null) return;
    try {
      await Gal.putVideo(f.path);
      popup('تم حفظ الفيديو في المعرض.', title: 'تم التحميل');
    } catch (_) {
      popup('تعذر حفظ الفيديو', bad: true);
    }
  }

  String t(Duration d) => '${d.inMinutes}:${'${d.inSeconds % 60}'.padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final v = c;
    if (error) return const Padding(padding: EdgeInsets.all(14), child: Text('تعذر تحميل الفيديو'));
    if (v == null || !v.value.isInitialized) {
      return SizedBox(height: 150, child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 200, child: LinearProgressIndicator(value: dl > 0 ? dl : null)),
        const SizedBox(height: 8),
        Text(dl > 0 ? 'جارٍ تجهيز الفيديو ${(dl * 100).round()}%' : 'جارٍ تجهيز الفيديو...'),
      ])));
    }
    final dur = v.value.duration.inMilliseconds;
    final pos = v.value.position.inMilliseconds.clamp(0, dur > 0 ? dur : 1);
    return Column(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(alignment: Alignment.center, children: [
          AspectRatio(aspectRatio: v.value.aspectRatio, child: GestureDetector(
            onTap: () => v.value.isPlaying ? v.pause() : v.play(),
            child: VideoPlayer(v),
          )),
          if (loading) const CircularProgressIndicator(),
          if (!v.value.isPlaying && !loading) IgnorePointer(child: Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black54),
            child: const Icon(Icons.play_arrow, size: 40),
          )),
        ]),
      ),
      Row(children: [
        IconButton(icon: Icon(v.value.isPlaying ? Icons.pause : Icons.play_arrow), onPressed: () => v.value.isPlaying ? v.pause() : v.play()),
        Text(t(v.value.position), style: const TextStyle(fontSize: 12)),
        Expanded(child: Slider(
          value: pos.toDouble(), min: 0, max: (dur > 0 ? dur : 1).toDouble(),
          onChanged: (x) => v.seekTo(Duration(milliseconds: x.toInt())),
        )),
        Text(t(v.value.duration), style: const TextStyle(fontSize: 12)),
        if (widget.sources.length > 1) PopupMenuButton<String>(
          tooltip: 'الجودة',
          icon: const Icon(Icons.high_quality),
          onSelected: (l) { if (l != cur) load(l, at: v.value.position, play: v.value.isPlaying); },
          itemBuilder: (_) => [for (final k in widget.sources.keys) PopupMenuItem(value: k, child: Text(k == cur ? '✓ $k' : k))],
        ),
        IconButton(icon: const Icon(Icons.download), tooltip: 'حفظ الفيديو', onPressed: download),
      ]),
    ]);
  }
}
