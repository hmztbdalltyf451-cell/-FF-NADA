import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'dev.dart';
import 'main.dart';
import 'social.dart';
import 'ui.dart';

/// زر الدردشات مع سهم ينزل منه شريط الدردشات (مثل واتساب) دون فتح واجهة ثانية
class ChatsSection extends StatefulWidget {
  const ChatsSection({super.key});
  @override
  State<ChatsSection> createState() => _ChatsSectionState();
}
class _ChatsSectionState extends State<ChatsSection> {
  bool open = false;
  @override
  Widget build(BuildContext context) => Column(children: [
    MetalButton(
      'الدردشات', icon: Icons.chat_bubble, phase: .76,
      trailing: AnimatedRotation(
        turns: open ? .5 : 0, duration: const Duration(milliseconds: 250),
        child: Icon(Icons.keyboard_arrow_down, color: accent.value, size: 30),
      ),
      onTap: () => setState(() => open = !open),
    ),
    AnimatedSize(
      duration: const Duration(milliseconds: 300), curve: Curves.easeOut, alignment: Alignment.topCenter,
      child: open ? const ChatsPanel() : const SizedBox(width: double.infinity),
    ),
  ]);
}

class ChatsPanel extends StatelessWidget {
  const ChatsPanel({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(future: boot, builder: (_, b) {
    if (b.connectionState != ConnectionState.done || b.hasError || FirebaseAuth.instance.currentUser == null) {
      return const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator()));
    }
    return StreamBuilder(stream: db.child('friends/$me').onValue, builder: (_, f) => StreamBuilder(
      stream: db.child('dm/$me').onValue,
      builder: (_, d) {
        final ids = <String>{
          ...((f.data?.snapshot.value as Map?) ?? {}).keys.map((k) => '$k'),
          ...((d.data?.snapshot.value as Map?) ?? {}).keys.map((k) => '$k'),
        };
        return Container(
          margin: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
            color: const Color(0xDD0B0B0D),
            border: Border.all(color: Colors.white24),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(children: [
            ListTile(
              dense: true,
              title: const Text('الدردشات', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              trailing: IconButton(
                tooltip: 'إضافة صديق',
                icon: Image.asset('assets/add_friend.png', width: 26, height: 26),
                onPressed: () { Sfx.click(); Navigator.push(context, MaterialPageRoute(builder: (_) => const Friends())); },
              ),
            ),
            const Divider(height: 1),
            if (ids.isEmpty)
              const Padding(padding: EdgeInsets.all(22), child: Text('لا توجد دردشات بعد، أضف صديقاً من زر ➕', textAlign: TextAlign.center))
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 380),
                child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [for (final id in ids) ChatRow(id, key: ValueKey(id))]),
              ),
          ]),
        );
      },
    ));
  });
}

String _preview(Map m) {
  if (m['sc'] is Map) return '📦 سكريبت: ${(m['sc'] as Map)['n'] ?? ''}';
  switch (m['type']) {
    case 'i': return '📷 صورة';
    case 'a': return '🎤 رسالة صوتية';
    case 'f': return '📎 ملف';
    case 's': return 'ملصق';
    default: return m['b'] == true ? 'رسالة مغبشة' : '${m['v'] ?? ''}';
  }
}

class ChatRow extends StatelessWidget {
  final String uid;
  const ChatRow(this.uid, {super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: db.child('chats/${([me, uid]..sort()).join('_')}').orderByKey().limitToLast(30).onValue,
    builder: (_, s) {
      final m = (s.data?.snapshot.value as Map?) ?? {};
      final keys = m.keys.map((k) => '$k').toList()..sort();
      Map? last;
      var unread = 0;
      for (final k in keys) {
        final v = m[k];
        if (v is! Map) continue;
        last = v;
        if (v['from'] != me && v['seen'] != true) unread++;
      }
      return FutureBuilder(future: userOf(uid), initialData: ucache[uid], builder: (_, u) {
        final x = u.data ?? {};
        final t = (last?['t'] as num?)?.toInt();
        return ListTile(
          leading: CircleAvatar(radius: 24, backgroundImage: photoImage(x['photo'] as String?)),
          title: Row(children: [
            Flexible(child: Text('${x['name'] ?? '...'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
            FutureBuilder(future: devOf(uid), builder: (_, d) => d.data == true
                ? const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.verified, color: Color(0xFF4C9BFF), size: 15))
                : const SizedBox()),
          ]),
          subtitle: Text(last == null ? 'ابدأ المحادثة' : '${last['from'] == me ? '✓ ' : ''}${_preview(last)}',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: unread > 0 ? Colors.white : Colors.grey)),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (t != null) Text(fmtClock(t), style: const TextStyle(fontSize: 11, color: Colors.grey)),
            if (unread > 0) Container(
              margin: const EdgeInsets.only(top: 4),
              width: 22, height: 22, alignment: Alignment.center,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF14A04F)),
              child: Text(unread > 99 ? '99+' : '$unread', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white)),
            ),
          ]),
          onTap: () { Sfx.click(); Navigator.push(context, MaterialPageRoute(builder: (_) => Chat(uid))); },
        );
      });
    },
  );
}
