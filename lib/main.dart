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
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.red),
        home: const Directionality(textDirection: TextDirection.rtl, child: GamePage()),
      );
}

class Item {
  final String name, emoji;
  final Color color;
  const Item(this.name, this.emoji, this.color);
}

const items = [
  Item('قندرة', '👞', Colors.brown),
  Item('طماطة', '🍅', Colors.red),
  Item('بيض', '🥚', Colors.amber),
  Item('إسفنجة', '🧽', Colors.yellow),
  Item('كعكة', '🍰', Colors.pink),
  Item('بالون ماء', '🎈', Colors.blue),
  Item('خيار', '🥒', Colors.green),
];
const reactions = ['آي! وجعتني!', 'لك شو عم تعمل؟!', 'يا ساتر!', 'دخيلك خليني!', 'آخ يا راسي!', 'لك حاج بقا!'];
const missReactions = ['ههه! ما صبتني!', 'ما صبتني! جرّب مرة تانية!', 'لك وين عم تصوّب؟!'];

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> {
  bool playing = false, paused = false, gameOver = false, soundOn = true;
  int score = 0, best = 0, lives = 3, hits = 0;
  double tx = .5, dir = 1, ty = .44, runPhase = 0;
  Offset? projectile, splat, aim;
  bool splatOnFace = false;
  String reaction = '';
  Timer? timer;
  final rnd = Random();
  final AudioPlayer _player = AudioPlayer();
  final FlutterTts _tts = FlutterTts();
  bool _voiceReady = false;

  int get level => hits ~/ 5 + 1;
  Item get item => items[(level - 1) % items.length];
  double get speed => .0032 + level * .0008;

  Future<void> playSound(String name) async {
    if (!soundOn) return;
    try {
      await _player.stop();
      await _player.setAsset('assets/$name.wav');
      await _player.setVolume(1.0);
      await _player.play();
    } catch (_) {}
  }

  Future<void> _initSyrianVoice() async {
    if (_voiceReady) return;
    try {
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
        final sy = await _tts.isLanguageAvailable('ar-SY');
        await _tts.setLanguage(sy == true ? 'ar-SY' : 'ar');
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

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!playing || paused || gameOver) return;
      setState(() {
        tx += dir * speed;
        if (tx > .82) { tx = .82; dir = -1; }
        if (tx < .18) { tx = .18; dir = 1; }
        runPhase += .32;
        ty = .44 + sin(runPhase * 2) * .008;
      });
    });
  }

  @override
  void dispose() { timer?.cancel(); _player.dispose(); _tts.stop(); super.dispose(); }

  void start() {
    playSound('click');
    setState(() { playing = true; paused = false; gameOver = false; score = 0; lives = 3; hits = 0; tx = .5; reaction = ''; splat = null; });
  }

  void throwAt(Offset tap, Size size) {
    if (!playing || paused || gameOver || projectile != null) return;
    aim = tap;
    HapticFeedback.selectionClick();
    playSound('throw');
    final startPos = Offset(size.width / 2, size.height - 90);
    var step = 0;
    Timer.periodic(const Duration(milliseconds: 16), (t) {
      step++;
      final f = step / 16;
      if (f >= 1) {
        t.cancel();
        final target = Offset(tx * size.width, ty * size.height);
        final hit = (tap - target).distance < size.shortestSide * .20;
        setState(() {
          projectile = null;
          splatOnFace = hit;
          splat = hit ? Offset(tx * size.width, ty * size.height - size.shortestSide * .16) : tap;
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
            if (lives <= 0) {
              gameOver = true;
              if (score > best) best = score;
              playSound('gameover');
              speak('دخيلك خليني! انتهت اللعبة');
            } else { playSound('miss'); speak(reaction); }
          }
        });
        Future.delayed(const Duration(milliseconds: 1300), () {
          if (mounted) setState(() { splat = null; reaction = ''; });
        });
      } else {
        setState(() => projectile = Offset.lerp(startPos, tap, f)! + Offset(0, -sin(f * pi) * 80));
      }
    });
  }

  Widget woodSign(String text, {double font = 16}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF8D5A2B), Color(0xFF6D3B16), Color(0xFF8D5A2B)]),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF4E2A0E), width: 2.5),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: Text(text, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: font, shadows: const [Shadow(color: Colors.black, blurRadius: 3)])),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF87CEEB),
      body: SizedBox.expand(child: LayoutBuilder(builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        final charW = size.shortestSide * .46;
        final charH = charW * 1.55;
        return Stack(fit: StackFit.expand, children: [
          Positioned.fill(child: CustomPaint(painter: CityPainter())),
          if (playing) ...[
            // Full-body running character
            Positioned(
              left: tx * size.width - charW / 2,
              top: ty * size.height - charH / 2,
              width: charW, height: charH,
              child: CustomPaint(painter: BasharPainter(phase: runPhase, dir: dir, hit: splatOnFace && splat != null)),
            ),
            // Splash on face / ground
            if (splat != null)
              Positioned(
                left: splat!.dx - 60, top: splat!.dy - 60, width: 120, height: 120,
                child: CustomPaint(painter: SplashPainter(color: item.color, emoji: item.emoji)),
              ),
            if (projectile != null)
              Positioned(left: projectile!.dx - 30, top: projectile!.dy - 30, child: Text(item.emoji, style: const TextStyle(fontSize: 60))),
            // Crosshair
            if (aim != null)
              Positioned(left: aim!.dx - 26, top: aim!.dy - 26, width: 52, height: 52, child: CustomPaint(painter: CrosshairPainter())),
            Positioned.fill(child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapDown: (d) => throwAt(d.localPosition, size),
              onPanUpdate: (d) => setState(() => aim = d.localPosition),
              onPanEnd: (d) { if (aim != null) throwAt(aim!, size); },
            )),
            // HUD wooden signs
            SafeArea(child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  woodSign('🏆 النقاط $score'),
                  woodSign('المرحلة $level'),
                  woodSign('الأفضل $best'),
                ]),
                const SizedBox(height: 6),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  woodSign('${'❤️' * lives}', font: 15),
                  woodSign('${item.emoji} ${item.name}'),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton.filled(onPressed: () => setState(() => soundOn = !soundOn), icon: Icon(soundOn ? Icons.volume_up : Icons.volume_off)),
                    const SizedBox(width: 6),
                    IconButton.filled(onPressed: () { playSound('click'); setState(() => paused = !paused); }, icon: Icon(paused ? Icons.play_arrow : Icons.pause)),
                  ]),
                ]),
              ]),
            )),
            // Upcoming items panel
            Positioned(
              top: size.height * .20, right: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                decoration: BoxDecoration(color: const Color(0xCC6D3B16), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF4E2A0E), width: 2)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('القادم', style: TextStyle(color: Colors.yellow, fontWeight: FontWeight.w900, fontSize: 13)),
                  for (var i = 1; i <= 3; i++)
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text(items[(level - 1 + i) % items.length].emoji, style: const TextStyle(fontSize: 26))),
                ]),
              ),
            ),
            if (reaction.isNotEmpty)
              Positioned(top: size.height * .15, left: size.width * .06, child: Container(
                constraints: BoxConstraints(maxWidth: size.width * .55),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26), border: Border.all(color: Colors.black, width: 2)),
                child: Text(reaction, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Colors.red)),
              )),
            // Hand holding current item at bottom
            Positioned(
              bottom: -10, left: size.width / 2 - 75, width: 150, height: 150,
              child: Stack(alignment: Alignment.center, children: [
                CustomPaint(size: const Size(150, 150), painter: HandPainter()),
                Positioned(top: 8, child: Text(item.emoji, style: const TextStyle(fontSize: 64))),
              ]),
            ),
            Positioned(bottom: 12, right: 10, child: woodSign('صوّب وارمِ! 🎯', font: 14)),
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
              SizedBox(width: 200, height: 300, child: CustomPaint(painter: BasharPainter(phase: 0.6, dir: 1, hit: false))),
              const Text('صيّاد بشار', style: TextStyle(fontSize: 56, fontWeight: FontWeight.w900, color: Colors.yellow, shadows: [Shadow(color: Colors.black, blurRadius: 8)])),
              const Text('إصابة الهدف وجمع النقاط!', style: TextStyle(fontSize: 23, color: Colors.white, fontWeight: FontWeight.bold, shadows: [Shadow(color: Colors.black, blurRadius: 6)])),
              const SizedBox(height: 10),
              woodSign('🏆 أفضل نتيجة $best'),
              const SizedBox(height: 18),
              FilledButton.icon(onPressed: start, icon: const Icon(Icons.play_arrow), label: const Text('ابدأ اللعبة', style: TextStyle(fontSize: 26))),
              const SizedBox(height: 12),
              woodSign('👞 قندرة  🍅 طماطة  🥚 بيض  🧽 إسفنجة  🍰 كعكة  🎈 بالون  🥒 خيار', font: 15),
            ])))),
        ]);
      })),
    );
  }
}

// ---------- Painters ----------

class CityPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()..shader = const LinearGradient(colors: [Color(0xFF4FA8E8), Color(0xFFBFE6F7)]).createShader(Rect.fromLTWH(0, 0, size.width, size.height * .7));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), sky);
    // sun + clouds
    canvas.drawCircle(Offset(size.width * .85, size.height * .08), 30, Paint()..color = Colors.yellow);
    final cloud = Paint()..color = Colors.white.withValues(alpha: .9);
    for (final c in [Offset(size.width * .18, size.height * .07), Offset(size.width * .55, size.height * .05)]) {
      canvas.drawOval(Rect.fromCenter(center: c, width: 110, height: 34), cloud);
      canvas.drawOval(Rect.fromCenter(center: c + const Offset(28, -12), width: 70, height: 30), cloud);
    }
    // houses / city buildings
    final rnd = Random(7);
    final groundY = size.height * .78;
    var x = -10.0;
    final palette = [const Color(0xFFE8D8B0), const Color(0xFFD9C29A), const Color(0xFFCBB489), const Color(0xFFE2CFA8), const Color(0xFFB8A888)];
    while (x < size.width) {
      final w = 58 + rnd.nextDouble() * 55;
      final h = size.height * (.20 + rnd.nextDouble() * .22);
      final top = groundY - h;
      canvas.drawRect(Rect.fromLTWH(x, top, w, h), Paint()..color = palette[rnd.nextInt(palette.length)]);
      canvas.drawRect(Rect.fromLTWH(x, top, w, h), Paint()..color = Colors.black26..style = PaintingStyle.stroke..strokeWidth = 1.5);
      // roof
      final roof = Path()..moveTo(x - 3, top)..lineTo(x + w / 2, top - 16)..lineTo(x + w + 3, top)..close();
      canvas.drawPath(roof, Paint()..color = const Color(0xFF9A5B3C));
      // windows
      for (var wy = top + 14; wy < groundY - 22; wy += 30) {
        for (var wx = x + 9; wx < x + w - 14; wx += 24) {
          canvas.drawRect(Rect.fromLTWH(wx, wy, 13, 17), Paint()..color = rnd.nextBool() ? const Color(0xFF5B7A99) : const Color(0xFF3E4A56));
        }
      }
      x += w + 4;
    }
    // minaret
    final mx = size.width * .88;
    canvas.drawRect(Rect.fromLTWH(mx, groundY - size.height * .42, 20, size.height * .42), Paint()..color = const Color(0xFFE8D8B0));
    final dome = Path()..moveTo(mx - 4, groundY - size.height * .42)..quadraticBezierTo(mx + 10, groundY - size.height * .52, mx + 24, groundY - size.height * .42)..close();
    canvas.drawPath(dome, Paint()..color = const Color(0xFF2E7D5B));
    // street
    canvas.drawRect(Rect.fromLTWH(0, groundY, size.width, size.height - groundY), Paint()..color = const Color(0xFF9A8F80));
    canvas.drawRect(Rect.fromLTWH(0, groundY, size.width, 8), Paint()..color = const Color(0xFF7A6F60));
    final line = Paint()..color = Colors.white70..strokeWidth = 4;
    for (var lx = 10.0; lx < size.width; lx += 56) {
      canvas.drawLine(Offset(lx, size.height * .90), Offset(lx + 30, size.height * .90), line);
    }
    // crates + tomato boxes
    for (final bx in [size.width * .04, size.width * .82]) {
      canvas.drawRect(Rect.fromLTWH(bx, groundY - 34, 52, 34), Paint()..color = const Color(0xFFA9743F));
      canvas.drawRect(Rect.fromLTWH(bx, groundY - 34, 52, 34), Paint()..color = Colors.brown..style = PaintingStyle.stroke..strokeWidth = 2);
      for (var i = 0; i < 4; i++) {
        canvas.drawCircle(Offset(bx + 10 + i * 12, groundY - 38), 7, Paint()..color = Colors.red);
      }
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class BasharPainter extends CustomPainter {
  final double phase, dir;
  final bool hit;
  BasharPainter({required this.phase, required this.dir, required this.hit});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.save();
    if (dir < 0) { canvas.translate(w, 0); canvas.scale(-1, 1); }
    final cx = w * .5;
    final swing = sin(phase);
    final swing2 = sin(phase + pi);
    final suit = Paint()..color = const Color(0xFF2B3550);
    final suitDark = Paint()..color = const Color(0xFF1F2740);
    final skin = Paint()..color = const Color(0xFFF0C8A0);
    final shirt = Paint()..color = const Color(0xFFF5EFE0);

    Offset hip = Offset(cx, h * .52);
    Offset shoulder = Offset(cx + w * .06, h * .30);

    // back arm
    _limb(canvas, shoulder, Offset(cx - w * .30 + swing2 * w * .10, h * .46), w * .085, suitDark);
    canvas.drawCircle(Offset(cx - w * .30 + swing2 * w * .10, h * .46), w * .055, skin);
    // back leg (sandal foot)
    final backKnee = Offset(cx - w * .16 + swing2 * w * .14, h * .72);
    final backFoot = Offset(cx - w * .26 + swing2 * w * .22, h * .94);
    _limb(canvas, hip, backKnee, w * .11, suitDark);
    _limb(canvas, backKnee, backFoot, w * .09, suitDark);
    _sandal(canvas, backFoot, w);
    // front leg (black shoe)
    final frontKnee = Offset(cx + w * .18 + swing * w * .14, h * .70);
    final frontFoot = Offset(cx + w * .10 + swing * w * .24, h * .95);
    _limb(canvas, hip, frontKnee, w * .115, suit);
    _limb(canvas, frontKnee, frontFoot, w * .095, suit);
    _shoe(canvas, frontFoot, w);
    // torn patches on trousers
    canvas.drawCircle(Offset(cx + w * .14, h * .78), w * .045, skin);
    canvas.drawCircle(Offset(cx - w * .10, h * .66), w * .04, skin);

    // torso: torn jacket flapping
    final torso = Path()
      ..moveTo(cx - w * .20, h * .28)
      ..lineTo(cx + w * .24, h * .28)
      ..lineTo(cx + w * .20, h * .54)
      ..lineTo(cx + w * .02, h * .50)
      ..lineTo(cx - w * .06, h * .58)
      ..lineTo(cx - w * .16, h * .50)
      ..lineTo(cx - w * .30 - swing * w * .04, h * .58)
      ..close();
    canvas.drawPath(torso, suit);
    // dirty shirt triangle + tie flying
    final shirtPath = Path()
      ..moveTo(cx - w * .02, h * .28)..lineTo(cx + w * .16, h * .28)..lineTo(cx + w * .05, h * .52)..close();
    canvas.drawPath(shirtPath, shirt);
    canvas.drawCircle(Offset(cx + w * .06, h * .42), w * .035, Paint()..color = const Color(0xFFB09A70));
    final tie = Path()
      ..moveTo(cx + w * .07, h * .30)
      ..lineTo(cx + w * .13, h * .30)
      ..lineTo(cx - w * .16 - swing * w * .06, h * .46)
      ..lineTo(cx - w * .22 - swing * w * .06, h * .40)
      ..close();
    canvas.drawPath(tie, Paint()..color = const Color(0xFF31449E));
    // jacket tear holes
    canvas.drawCircle(Offset(cx - w * .12, h * .40), w * .04, shirt);
    canvas.drawCircle(Offset(cx + w * .16, h * .48), w * .035, shirt);

    // front arm reaching forward
    final handPos = Offset(cx + w * .40 + swing * w * .06, h * .40);
    _limb(canvas, shoulder, handPos, w * .09, suit);
    canvas.drawCircle(handPos, w * .065, skin);
    for (var i = -1; i <= 1; i++) {
      canvas.drawLine(handPos, handPos + Offset(w * .07, i * w * .05), Paint()..color = const Color(0xFFF0C8A0)..strokeWidth = w * .028..strokeCap = StrokeCap.round);
    }

    // head
    final headC = Offset(cx + w * .08, h * .17);
    final headR = w * .20;
    canvas.drawCircle(headC + Offset(-headR * .95, 0), headR * .28, skin); // ear
    canvas.drawOval(Rect.fromCenter(center: headC, width: headR * 1.7, height: headR * 2.05), skin);
    // messy hair
    final hair = Paint()..color = const Color(0xFF2A2118);
    canvas.drawArc(Rect.fromCenter(center: headC + Offset(0, -headR * .28), width: headR * 1.75, height: headR * 1.5), pi, pi, true, hair);
    for (var i = 0; i < 5; i++) {
      final hx = headC.dx - headR * .7 + i * headR * .35;
      canvas.drawLine(Offset(hx, headC.dy - headR * .85), Offset(hx + (i.isEven ? 6 : -6), headC.dy - headR * 1.25), Paint()..color = const Color(0xFF2A2118)..strokeWidth = 4..strokeCap = StrokeCap.round);
    }
    // eyes (wide when hit)
    final eyeY = headC.dy - headR * .05;
    for (final ex in [headC.dx - headR * .34, headC.dx + headR * .38]) {
      canvas.drawCircle(Offset(ex, eyeY), headR * (hit ? .20 : .15), Paint()..color = Colors.white);
      canvas.drawCircle(Offset(ex + 2, eyeY), headR * .07, Paint()..color = const Color(0xFF3A5A7A));
      canvas.drawCircle(Offset(ex + 2, eyeY), headR * .035, Paint()..color = Colors.black);
    }
    // brows raised / angled
    final brow = Paint()..color = const Color(0xFF2A2118)..strokeWidth = 4.5..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(headC.dx - headR * .55, eyeY - headR * (hit ? .42 : .30)), Offset(headC.dx - headR * .14, eyeY - headR * .34), brow);
    canvas.drawLine(Offset(headC.dx + headR * .18, eyeY - headR * .34), Offset(headC.dx + headR * .60, eyeY - headR * (hit ? .42 : .30)), brow);
    // long nose
    canvas.drawLine(Offset(headC.dx + headR * .05, eyeY + headR * .08), Offset(headC.dx + headR * .16, eyeY + headR * .48), Paint()..color = const Color(0xFFD9A878)..strokeWidth = 4..strokeCap = StrokeCap.round);
    // moustache
    canvas.drawOval(Rect.fromCenter(center: Offset(headC.dx + headR * .05, headC.dy + headR * .58), width: headR * .95, height: headR * .26), Paint()..color = const Color(0xFF3A2E22));
    // mouth: open shout when hit, grimace otherwise
    if (hit) {
      canvas.drawOval(Rect.fromCenter(center: Offset(headC.dx + headR * .08, headC.dy + headR * .82), width: headR * .55, height: headR * .45), Paint()..color = const Color(0xFF7A2020));
    } else {
      canvas.drawArc(Rect.fromCenter(center: Offset(headC.dx + headR * .08, headC.dy + headR * .72), width: headR * .6, height: headR * .4), 0.15 * pi, 0.7 * pi, false, Paint()..color = const Color(0xFF8A4A3A)..strokeWidth = 4..style = PaintingStyle.stroke);
    }
    canvas.restore();
  }

  void _limb(Canvas canvas, Offset a, Offset b, double width, Paint paint) {
    canvas.drawLine(a, b, Paint()..color = paint.color..strokeWidth = width..strokeCap = StrokeCap.round);
  }

  void _shoe(Canvas canvas, Offset foot, double w) {
    final p = Path()
      ..moveTo(foot.dx - w * .05, foot.dy - w * .06)
      ..lineTo(foot.dx + w * .16, foot.dy - w * .02)
      ..quadraticBezierTo(foot.dx + w * .20, foot.dy + w * .05, foot.dx + w * .12, foot.dy + w * .06)
      ..lineTo(foot.dx - w * .07, foot.dy + w * .06)
      ..close();
    canvas.drawPath(p, Paint()..color = Colors.black);
  }

  void _sandal(Canvas canvas, Offset foot, double w) {
    canvas.drawOval(Rect.fromCenter(center: foot + Offset(w * .03, w * .03), width: w * .24, height: w * .08), Paint()..color = const Color(0xFF8A5A30));
    canvas.drawLine(foot + Offset(-w * .04, -w * .02), foot + Offset(w * .08, w * .02), Paint()..color = const Color(0xFF8A5A30)..strokeWidth = 4);
    // toes
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(foot + Offset(w * .10 + i * w * .035, w * .015), w * .022, Paint()..color = const Color(0xFFF0C8A0));
    }
  }

  @override
  bool shouldRepaint(covariant BasharPainter old) => old.phase != phase || old.dir != dir || old.hit != hit;
}

class SplashPainter extends CustomPainter {
  final Color color;
  final String emoji;
  SplashPainter({required this.color, required this.emoji});
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final rnd = Random(3);
    final paint = Paint()..color = color.withValues(alpha: .92);
    // splat blobs + drips
    canvas.drawCircle(c, 26, paint);
    for (var i = 0; i < 12; i++) {
      final a = i / 12 * 2 * pi;
      final d = 30 + rnd.nextDouble() * 24;
      canvas.drawCircle(c + Offset(cos(a) * d, sin(a) * d), 5 + rnd.nextDouble() * 8, paint);
      canvas.drawLine(c, c + Offset(cos(a) * d, sin(a) * d), Paint()..color = color.withValues(alpha: .85)..strokeWidth = 5..strokeCap = StrokeCap.round);
    }
    for (var i = 0; i < 4; i++) {
      final dx = c.dx - 18 + i * 12;
      canvas.drawLine(Offset(dx, c.dy + 14), Offset(dx, c.dy + 34 + rnd.nextDouble() * 16), Paint()..color = color..strokeWidth = 5..strokeCap = StrokeCap.round);
    }
    final tp = TextPainter(text: TextSpan(text: emoji, style: const TextStyle(fontSize: 44)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }
  @override
  bool shouldRepaint(covariant SplashPainter old) => old.color != color || old.emoji != emoji;
}

class CrosshairPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final p = Paint()..color = Colors.red..style = PaintingStyle.stroke..strokeWidth = 3;
    canvas.drawCircle(c, 18, p);
    canvas.drawCircle(c, 3, Paint()..color = Colors.red);
    for (final d in [const Offset(0, -1), const Offset(0, 1), const Offset(-1, 0), const Offset(1, 0)]) {
      canvas.drawLine(c + d * 12, c + d * 25, p);
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class HandPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final skin = Paint()..color = const Color(0xFFF0C8A0);
    final shade = Paint()..color = const Color(0xFFD9A878);
    // wrist / forearm from bottom
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(size.width * .38, size.height * .62, size.width * .26, size.height * .42), const Radius.circular(18)), skin);
    // palm cupping item
    canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .5, size.height * .58), width: size.width * .52, height: size.height * .40), skin);
    // fingers curled around
    for (var i = 0; i < 4; i++) {
      final fx = size.width * (.30 + i * .135);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(fx, size.height * .34, size.width * .11, size.height * .30), const Radius.circular(12)), i.isEven ? skin : shade);
    }
    // thumb
    canvas.save();
    canvas.translate(size.width * .74, size.height * .58);
    canvas.rotate(-.6);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-9, -34, 20, 52), const Radius.circular(10)), skin);
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
