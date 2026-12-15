import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter_tts/flutter_tts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const SayyadApp());
}

class SayyadApp extends StatelessWidget {
  const SayyadApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'صيّاد بشار',
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.red, fontFamily: 'Roboto'),
        home: const Directionality(textDirection: TextDirection.rtl, child: GamePage()),
      );
}

class Item {
  final String name, emoji, effect;
  final Color color;
  const Item(this.name, this.emoji, this.effect, this.color);
}

const items = [
  Item('قندرة', '👞', 'طاااخ!', Colors.brown),
  Item('طماطة', '🍅', 'طششش!', Colors.red),
  Item('بيض', '🥚', 'طق!', Colors.amber),
  Item('إسفنجة', '🧽', 'بوينغ!', Colors.yellow),
  Item('كعكة', '🍰', 'كريمة!', Colors.pink),
  Item('بالون ماء', '🎈', 'بلوب!', Colors.blue),
  Item('خيار', '🥒', 'طاخ!', Colors.green),
];
const reactions = ['آي! وجعتني!', 'لك شو عم تعمل؟!', 'يا ساتر!', 'دخيلك خليني!', 'آخ يا راسي!', 'لك حاج بقا!'];
const missReactions = ['ههه! ما صبتني!', 'ما صبتني! جرّب مرة تانية!', 'لك وين عم تصوّب؟!'];

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with SingleTickerProviderStateMixin {
  bool playing = false, paused = false, gameOver = false;
  int score = 0, best = 0, lives = 3, hits = 0;
  double tx = .5, dir = 1, ty = .42, bob = 0;
  Offset? projectile, splat;
  String reaction = '';
  Timer? timer;
  final rnd = Random();
  final AudioPlayer _player = AudioPlayer();
  final FlutterTts _tts = FlutterTts();
  bool soundOn = true;

  Future<void> playSound(String name) async {
    if (!soundOn) return;
    try {
      await _player.stop();
      await _player.setAsset('assets/$name.wav');
      await _player.setVolume(1.0);
      await _player.play();
    } catch (_) {}
  }

  bool _voiceReady = false;

  Future<void> _initSyrianVoice() async {
    if (_voiceReady) return;
    try {
      // Prefer a Syrian Arabic voice (ar-SY) when the phone provides one.
      final voices = await _tts.getVoices;
      Map? chosen;
      if (voices is List) {
        for (final v in voices) {
          if (v is Map) {
            final locale = '${v['locale'] ?? ''}'.toLowerCase().replaceAll('_', '-');
            if (locale == 'ar-sy') { chosen = v; break; }
            if (chosen == null && locale.startsWith('ar')) chosen = v;
          }
        }
      }
      if (chosen != null) {
        await _tts.setVoice({'name': '${chosen['name']}', 'locale': '${chosen['locale']}'});
      } else {
        final syAvailable = await _tts.isLanguageAvailable('ar-SY');
        await _tts.setLanguage(syAvailable == true ? 'ar-SY' : 'ar');
      }
      await _tts.setSpeechRate(0.52);
      await _tts.setPitch(1.2);
      await _tts.setVolume(1.0);
      _voiceReady = true;
    } catch (_) {}
  }

  Future<void> speak(String text) async {
    if (!soundOn) return;
    try {
      await _initSyrianVoice();
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  int get level => hits ~/ 5 + 1;
  Item get item => items[(level - 1) % items.length];
  double get speed => .0035 + level * .0009;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!playing || paused || gameOver) return;
      setState(() {
        tx += dir * speed;
        if (tx > .86) { tx = .86; dir = -1; }
        if (tx < .14) { tx = .14; dir = 1; }
        bob += .18;
        ty = .40 + sin(bob) * .025;
      });
    });
  }

  @override
  void dispose() { timer?.cancel(); _player.dispose(); _tts.stop(); super.dispose(); }

  void start() { playSound('click'); setState(() {
        playing = true; paused = false; gameOver = false;
        score = 0; lives = 3; hits = 0; tx = .5; reaction = '';
      }); }

  void saveBest() {
    if (score > best) best = score;
  }

  void throwAt(Offset tap, Size size) {
    if (!playing || paused || gameOver || projectile != null) return;
    HapticFeedback.selectionClick();
    playSound('throw');
    final start = Offset(size.width / 2, size.height - 70);
    var step = 0;
    Timer.periodic(const Duration(milliseconds: 16), (t) {
      step++;
      final f = step / 18;
      if (f >= 1) {
        t.cancel();
        final target = Offset(tx * size.width, ty * size.height);
        final hit = (tap - target).distance < size.shortestSide * .17;
        setState(() {
          projectile = null;
          splat = tap;
          if (hit) {
            hits++;
            score += 100 + level * 10;
            reaction = reactions[rnd.nextInt(reactions.length)];
            HapticFeedback.heavyImpact();
            if (hits % 5 == 0) { playSound('level'); reaction = 'لك شو عم تعمل؟! مرحلة جديدة!'; }
            else { playSound('hit'); }
            Future.delayed(const Duration(milliseconds: 250), () => speak(reaction));
          } else {
            lives--;
            reaction = missReactions[rnd.nextInt(missReactions.length)];
            if (lives <= 0) { gameOver = true; saveBest(); playSound('gameover'); speak('دخيلك خليني! انتهت اللعبة'); }
            else { playSound('miss'); speak(reaction); }
          }
        });
        Future.delayed(const Duration(milliseconds: 1100), () {
          if (mounted) setState(() { splat = null; reaction = ''; });
        });
      } else {
        setState(() => projectile = Offset.lerp(start, tap, f)! + Offset(0, -sin(f * pi) * 90));
      }
    });
  }

  Widget chip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: const Color(0xFF6D3B16), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.amber, width: 2)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SizedBox.expand(child: LayoutBuilder(builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        return Stack(fit: StackFit.expand, children: [
          Positioned.fill(child: Image.asset('assets/menu.jpg', fit: BoxFit.cover)),
          Positioned.fill(child: Container(color: Colors.black.withValues(alpha: playing ? .12 : .35))),
          if (playing) ...[
            Positioned(
              left: tx * size.width - size.shortestSide * .16, top: ty * size.height - size.shortestSide * .22,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.rotationZ(sin(bob) * .06)..scale(dir, 1.0),
                child: Column(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(55), child: Image.asset('assets/bashar.png', width: size.shortestSide * .32, height: size.shortestSide * .40, fit: BoxFit.cover)),
                  const Text('🏃‍♂️💨', style: TextStyle(fontSize: 42)),
                ]),
              ),
            ),
            if (splat != null)
              Positioned(left: splat!.dx - 55, top: splat!.dy - 55, child: Text(item.emoji, style: const TextStyle(fontSize: 105))),
            if (projectile != null)
              Positioned(left: projectile!.dx - 30, top: projectile!.dy - 30, child: Text(item.emoji, style: const TextStyle(fontSize: 60))),
            Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.translucent, onTapDown: (d) => throwAt(d.localPosition, size))),
            SafeArea(child: Padding(
              padding: const EdgeInsets.all(10),
              child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, runSpacing: 8, children: [
                chip('🏆 النقاط $score'),
                chip('المرحلة $level ${item.emoji} ${item.name}'),
                chip('أفضل نتيجة $best'),
                IconButton.filled(onPressed: () => setState(() => soundOn = !soundOn), icon: Icon(soundOn ? Icons.volume_up : Icons.volume_off)),
                IconButton.filled(onPressed: () { playSound('click'); setState(() => paused = !paused); }, icon: Icon(paused ? Icons.play_arrow : Icons.pause)),
              ]),
            )),
            Positioned(top: 72, left: 14, child: Text('❤️' * lives, style: const TextStyle(fontSize: 25))),
            Positioned(bottom: 12, right: 14, child: chip('إرمِ على بشار واجمع النقاط! 🎯')),
            Positioned(bottom: 8, left: size.width / 2 - 34, child: Text(item.emoji, style: const TextStyle(fontSize: 68))),
            if (reaction.isNotEmpty)
              Positioned(top: size.height * .18, right: size.width * .08, child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(28)),
                child: Text(reaction, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: Colors.red)),
              )),
            if (paused || gameOver)
              Positioned.fill(child: Container(color: Colors.black54, child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Card(margin: const EdgeInsets.all(24), child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(gameOver ? 'انتهت اللعبة!' : 'إيقاف مؤقت', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
                  Text('النقاط: $score\nأفضل نتيجة: $best', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22)),
                  const SizedBox(height: 16),
                  SizedBox(width: double.infinity, child: FilledButton(onPressed: gameOver ? start : () => setState(() => paused = false), child: Text(gameOver ? 'العب من جديد' : 'متابعة', style: const TextStyle(fontSize: 22)))),
                  SizedBox(width: double.infinity, child: TextButton(onPressed: () { playSound('click'); setState(() { playing = false; paused = false; gameOver = false; }); }, child: const Text('القائمة الرئيسية', style: TextStyle(fontSize: 20)))),
                ]),
              )))))),
          ] else
            SafeArea(child: Center(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(borderRadius: BorderRadius.circular(36), child: Image.asset('assets/icon.png', width: 190, height: 190, fit: BoxFit.cover)),
              const SizedBox(height: 14),
              const Text('صيّاد بشار', style: TextStyle(fontSize: 58, fontWeight: FontWeight.w900, color: Colors.yellow, shadows: [Shadow(color: Colors.black, blurRadius: 8)])),
              const Text('إصابة الهدف وجمع النقاط!', style: TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              chip('🏆 أفضل نتيجة $best'),
              const SizedBox(height: 18),
              FilledButton.icon(onPressed: start, icon: const Icon(Icons.play_arrow), label: const Text('ابدأ اللعبة', style: TextStyle(fontSize: 26))),
              const SizedBox(height: 12),
              const Text('👞 قندرة  🍅 طماطة  🥚 بيض  🧽 إسفنجة  🍰 كعكة  🎈 بالون ماء  🥒 خيار', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            ])))),
        ]);
      })),
    );
  }
}
