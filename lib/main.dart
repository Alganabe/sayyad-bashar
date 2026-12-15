import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const SayyadApp());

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
const reactions = ['آآآي!', 'أوجعتني!', 'يا ساتر!', 'مو كل هذا!', 'يا جماعة خلوني!', 'آخ يا راسي!'];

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

  int get level => hits ~/ 5 + 1;
  Item get item => items[(level - 1) % items.length];
  double get speed => .0035 + level * .0009;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => best = p.getInt('best') ?? 0);
    }).catchError((_) {});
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
  void dispose() { timer?.cancel(); super.dispose(); }

  void start() => setState(() {
        playing = true; paused = false; gameOver = false;
        score = 0; lives = 3; hits = 0; tx = .5; reaction = '';
      });

  Future<void> saveBest() async {
    if (score > best) {
      best = score;
      try { (await SharedPreferences.getInstance()).setInt('best', best); } catch (_) {}
    }
  }

  void throwAt(Offset tap, Size size) {
    if (!playing || paused || gameOver || projectile != null) return;
    HapticFeedback.selectionClick();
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
            SystemSound.play(SystemSoundType.click);
          } else {
            lives--;
            reaction = 'ههه! ما صبتني!';
            if (lives <= 0) { gameOver = true; saveBest(); }
          }
        });
        Future.delayed(const Duration(milliseconds: 650), () {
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
      body: LayoutBuilder(builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        return Stack(children: [
          Positioned.fill(child: Image.asset('assets/menu.jpg', fit: BoxFit.cover)),
          Positioned.fill(child: Container(color: Colors.black.withValues(alpha: playing ? .12 : .35))),
          if (playing) ...[
            Positioned(
              left: tx * size.width - 78, top: ty * size.height - 105,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.rotationZ(sin(bob) * .06)..scale(dir, 1.0),
                child: Column(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(55), child: Image.asset('assets/bashar.png', width: 110, height: 140, fit: BoxFit.cover)),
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
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                chip('🏆 النقاط $score'),
                chip('المرحلة $level ${item.emoji} ${item.name}'),
                chip('أفضل نتيجة $best'),
                IconButton.filled(onPressed: () => setState(() => paused = !paused), icon: Icon(paused ? Icons.play_arrow : Icons.pause)),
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
              Positioned.fill(child: Container(color: Colors.black54, child: Center(child: Card(child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(gameOver ? 'انتهت اللعبة!' : 'إيقاف مؤقت', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
                  Text('النقاط: $score\nأفضل نتيجة: $best', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22)),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: gameOver ? start : () => setState(() => paused = false), child: Text(gameOver ? 'العب من جديد' : 'متابعة')),
                  TextButton(onPressed: () => setState(() { playing = false; paused = false; gameOver = false; }), child: const Text('القائمة الرئيسية')),
                ]),
              ))))),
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
      }),
    );
  }
}
