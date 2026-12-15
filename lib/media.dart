import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'main.dart';
import 'social.dart';
import 'ui.dart';

final messenger = GlobalKey<ScaffoldMessengerState>();
String? openChat;

/// إشعارات داخل التطبيق (أثناء تشغيله)
void startAlerts() {
  final watched = <String>{};
  void show(String text) {
    Sfx.click();
    messenger.currentState?.showSnackBar(SnackBar(content: Text(text)));
  }
  void watch(String other) {
    if (!watched.add(other)) return;
    final id = ([me, other]..sort()).join('_');
    db.child('chats/$id').orderByKey().limitToLast(1).onChildAdded.listen((e) {
      final m = e.snapshot.value as Map;
      if (m['from'] != me && m['seen'] != true && openChat != other) show('🔔 وصلتك رسالة جديدة');
    }, onError: (_) => watched.remove(other));
  }
  db.child('friends/$me').onChildAdded.listen((f) => watch(f.snapshot.key!));
  db.child('dm/$me').onChildAdded.listen((f) => watch(f.snapshot.key!), onError: (_) {});
  final since = DateTime.now();
  db.child('requests/$me').onChildAdded.listen((e) {
    if (DateTime.now().difference(since) < const Duration(seconds: 4)) return;
    show('🔔 وصلك طلب صداقة جديد، افتح الجرس');
  });
  db.child('rejected/$me').onChildAdded.listen((e) {
    popup('تم رفض طلب الصداقة', title: 'تنبيه');
    e.snapshot.ref.remove();
  });
}

Future<void> shareBytes(Uint8List bytes, String name) async {
  final f = File('${(await getTemporaryDirectory()).path}/${name.replaceAll('/', '_')}');
  await f.writeAsBytes(bytes);
  await Share.shareXFiles([XFile(f.path)]);
}

class VoiceBar extends StatefulWidget {
  final void Function(String? data) onDone;
  const VoiceBar(this.onDone, {super.key});
  @override
  State<VoiceBar> createState() => _VoiceState();
}
class _VoiceState extends State<VoiceBar> {
  final rec = AudioRecorder();
  Timer? timer;
  int secs = 0;
  bool paused = false, ended = false;
  @override
  void initState() { super.initState(); begin(); }
  Future<void> begin() async {
    try {
      if (!await rec.hasPermission()) return widget.onDone(null);
      final path = '${(await getTemporaryDirectory()).path}/v${DateTime.now().millisecondsSinceEpoch}.m4a';
      await rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 32000), path: path);
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (paused || !mounted) return;
        setState(() => secs++);
        if (secs >= 60) finish(true);
      });
    } catch (_) {
      widget.onDone(null);
    }
  }
  Future<void> finish(bool keep) async {
    if (ended) return;
    ended = true;
    timer?.cancel();
    final path = await rec.stop();
    widget.onDone(keep && path != null ? base64Encode(await File(path).readAsBytes()) : null);
  }
  @override
  void dispose() { timer?.cancel(); rec.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xEE15161A),
    child: Row(children: [
      IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => finish(false)),
      IconButton(icon: Icon(paused ? Icons.play_arrow : Icons.pause), onPressed: () async {
        paused ? await rec.resume() : await rec.pause();
        if (mounted) setState(() => paused = !paused);
      }),
      Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < 12; i++)
          AnimatedContainer(duration: const Duration(milliseconds: 400), margin: const EdgeInsets.all(2),
              width: 3, height: paused ? 4 : 6 + ((i * 7 + secs * 11) % 22).toDouble(),
              color: i.isEven ? const Color(0xFFFF8A1E) : const Color(0xFFD9DDE4)),
      ])),
      Text('0:${'$secs'.padLeft(2, '0')}'),
      IconButton(icon: const Icon(Icons.send, color: Color(0xFFFFB81E)), onPressed: () => finish(true)),
    ]),
  );
}

class AudioBubble extends StatefulWidget {
  final Uint8List bytes;
  const AudioBubble(this.bytes, {super.key});
  @override
  State<AudioBubble> createState() => _AudioState();
}
class _AudioState extends State<AudioBubble> {
  final player = AudioPlayer();
  bool playing = false;
  double progress = 0;
  Duration total = Duration.zero;
  @override
  void initState() {
    super.initState();
    player.onDurationChanged.listen((d) => total = d);
    player.onPositionChanged.listen((p) {
      if (total.inMilliseconds > 0 && mounted) {
        setState(() => progress = (p.inMilliseconds / total.inMilliseconds).clamp(0, 1).toDouble());
      }
    });
    player.onPlayerComplete.listen((_) { if (mounted) setState(() { playing = false; progress = 0; }); });
  }
  @override
  void dispose() { player.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    IconButton(icon: Icon(playing ? Icons.pause_circle : Icons.play_circle, size: 34, color: const Color(0xFFFFB81E)),
        onPressed: () async {
          playing ? await player.pause() : await player.play(BytesSource(widget.bytes, mimeType: 'audio/mp4'));
          if (mounted) setState(() => playing = !playing);
        }),
    SizedBox(width: 90, child: LinearProgressIndicator(value: progress, color: const Color(0xFFFF8A1E))),
    IconButton(icon: const Icon(Icons.download), onPressed: () => shareBytes(widget.bytes, 'voice.m4a')),
  ]);
}

class CropPage extends StatelessWidget {
  final Uint8List image;
  CropPage(this.image, {super.key});
  final c = CropController();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('قص الصورة'), actions: [
      IconButton(icon: const Icon(Icons.check), onPressed: c.cropCircle),
    ]),
    body: Crop(image: image, controller: c, withCircleUi: true,
        onCropped: (out) => Navigator.pop(context, out)),
  );
}
