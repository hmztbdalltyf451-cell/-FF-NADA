import 'dart:async';
import 'dart:convert';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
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
          : const AssetImage('assets/icon.png')),
      Text('${u['name'] ?? ''}', style: const TextStyle(fontSize: 22)),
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
