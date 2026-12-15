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
  Item('بيض', '🥚', Color(0xFFFFC46B)),
  Item('إسفنجة', '🧽', Colors.yellow),
  Item('كعكة', '🍰', Colors.pink),
  Item('بالون ماء', '🎈', Colors.blue),
  Item('خيار', '🥒', Colors.green),
];
// counts exactly as mockup: shoe ∞, tomato 12, egg 8, sponge 5, cake 3, balloon 4, cucumber 10
const startCounts = [-1, 12, 8, 5, 3, 4, 10];
const reactions = ['آي! كفي كرمال الله بيكفي!', 'اشتعلت روح أبوك يا حافظ، ليش ورطتني بهالحكم؟!', 'ولك أنا بشار!', 'ذبحوني ذبحوني، أنقذوني يا ناس!', 'بيض بيض! انضربنا بالبيض!', 'شو تريد مني؟ تركني تركني!'];
// Voice (user clips later / TTS fallback) plays ONLY on a successful hit.
// User's own recorded clips (trimmed/normalized), played randomly on hit only.
const voiceClips = [
  'assets/voice_hit1.wav',
  'assets/voice_hit2.wav',
  'assets/voice_hit3.wav',
  'assets/voice_hit4.wav',
  'assets/voice_hit5.wav',
  'assets/voice_hit6.wav',
];

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> {
  bool playing = false, paused = false, gameOver = false, soundOn = true, musicOn = false;
  int score = 0, best = 0, lives = 3, hits = 0, selected = 1, plusScore = 0;
  List<int> counts = List.of(startCounts);
  double tx = .5, dir = 1, phase = 0;
  Offset? projectile, splat, aim;
  bool splatOnFace = false;
  Item? splatItem; // item that actually landed (splash colour/emoji)
  int get swellLevel => hits.clamp(0, 15); // face swells/reddens with hits
  String reaction = '';
  Timer? timer;
  final rnd = Random();
  final AudioPlayer _player = AudioPlayer();
  final AudioPlayer _music = AudioPlayer();
  final AudioPlayer _voicePlayer = AudioPlayer();
  final FlutterTts _tts = FlutterTts();
  bool _voiceReady = false;
  int _lastClip = -1;

  int get level => hits ~/ 5 + 1;
  double get progress => (hits % 5) / 5;
  Item get item => items[selected];
  double get speed => .0028 + level * .0007;

  Future<void> playSound(String name) async {
    if (!soundOn) return;
    try {
      await _player.stop();
      await _player.setAsset('assets/$name.wav');
      await _player.setVolume(1.0);
      await _player.play();
    } catch (_) {}
  }

  Future<void> toggleMusic() async {
    setState(() => musicOn = !musicOn);
    try {
      if (musicOn) {
        await _music.setAsset('assets/music.wav');
        await _music.setLoopMode(LoopMode.one);
        await _music.setVolume(0.55);
        await _music.play();
      } else {
        await _music.pause();
      }
    } catch (_) {}
  }

  Future<void> _initSyrianVoice() async {
    if (_voiceReady) return;
    try {
      await _tts.awaitSpeakCompletion(true);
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
      // Clear and loud: slow rate, full volume, natural pitch.
      await _tts.setSpeechRate(0.36);
      await _tts.setPitch(1.05);
      await _tts.setVolume(1.0);
      _voiceReady = true;
    } catch (_) {}
  }

  /// Voice ONLY on hit. Prefers the user's own recorded clips
  /// (assets/voice/hitN.wav) when added; otherwise Syrian TTS.
  Future<void> speakHit(String text) async {
    if (!soundOn) return;
    try {
      await _voicePlayer.stop();
      // Clip matches the shown phrase (same index in reactions/voiceClips).
      var clip = reactions.indexOf(text);
      if (clip < 0) clip = rnd.nextInt(voiceClips.length);
      _lastClip = clip;
      await _voicePlayer.setAsset(voiceClips[clip]);
      await _voicePlayer.setVolume(1.0);
      await _voicePlayer.play();
      return; // user voice clip played
    } catch (_) {
      // No user clip yet -> TTS fallback below.
    }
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
        if (tx > .74) { tx = .74; dir = -1; }
        if (tx < .26) { tx = .26; dir = 1; }
        phase += .30;
      });
    });
  }

  @override
  void dispose() { timer?.cancel(); _player.dispose(); _music.dispose(); _voicePlayer.dispose(); _tts.stop(); super.dispose(); }

  void start() {
    playSound('click');
    setState(() {
      playing = true; paused = false; gameOver = false;
      score = 0; lives = 3; hits = 0; tx = .5; selected = 1;
      counts = List.of(startCounts);
      reaction = ''; splat = null; splatItem = null; plusScore = 0; aim = null;
    });
  }

  void throwAt(Offset tap, Size size) {
    if (!playing || paused || gameOver || projectile != null) return;
    if (counts[selected] == 0) { setState(() => selected = 0); return; }
    aim = tap;
    HapticFeedback.selectionClick();
    playSound('throw');
    if (counts[selected] > 0) counts[selected]--;
    final thrown = item;
    final startPos = Offset(size.width / 2, size.height - 150);
    var step = 0;
    Timer.periodic(const Duration(milliseconds: 16), (t) {
      step++;
      final f = step / 15;
      if (f >= 1) {
        t.cancel();
        final charW = size.width * .88;
        final charH = charW * 1.50;
        final center = Offset(tx * size.width, size.height * .50);
        // Aim decides where it lands: projectile ends at the aim point and
        // the splash appears exactly there (face, body, wherever aimed).
        final hit = (tap.dx - center.dx).abs() < charW * .34 &&
            tap.dy > center.dy - charH * .52 && tap.dy < center.dy + charH * .52;
        setState(() {
          projectile = null;
          splatOnFace = hit;
          splatItem = thrown;
          splat = tap; // splash at the exact hit/aim point
          if (hit) {
            hits++;
            plusScore = 100;
            score += 100;
            if (score > best) best = score;
            reaction = reactions[rnd.nextInt(reactions.length)];
            HapticFeedback.heavyImpact();
            if (hits % 5 == 0) {
              playSound('level');
              reaction = reactions[2]; // ولك أنا بشار!
              // refill inventory a bit each level
              for (var i = 1; i < counts.length; i++) { counts[i] += 2; }
            } else {
              playSound('hit');
            }
            Future.delayed(const Duration(milliseconds: 200), () => speakHit(reaction));
          } else {
            lives--;
            plusScore = 0;
            reaction = ''; // no voice / no bubble on a miss
            if (lives <= 0) {
              gameOver = true;
              playSound('gameover'); // sound effect only, no voice
            } else { playSound('miss'); }
          }
          if (counts[selected] == 0) selected = 0;
        });
        Future.delayed(const Duration(milliseconds: 1500), () {
          if (mounted) setState(() { splat = null; reaction = ''; plusScore = 0; });
        });
      } else {
        setState(() => projectile = Offset.lerp(startPos, tap, f)! + Offset(0, -sin(f * pi) * 70));
      }
      // keep thrown item referenced for splash colour
      // ignore: unused_local_variable
      final _ = thrown;
    });
  }

  Widget woodSign(Widget child, {EdgeInsets pad = const EdgeInsets.symmetric(horizontal: 12, vertical: 7)}) => Container(
        padding: pad,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF9A652E), Color(0xFF6D3B16), Color(0xFF8D5A2B)]),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF4E2A0E), width: 2.5),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 5, offset: Offset(0, 3))],
        ),
        child: child,
      );

  TextStyle get signText => const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17, shadows: [Shadow(color: Colors.black, blurRadius: 3)]);

  Widget topButton(IconData icon, VoidCallback onTap, {bool active = true}) => Padding(
        padding: const EdgeInsets.only(left: 7),
        child: Material(
          color: active ? const Color(0xFFB23A2E) : const Color(0xFF7A4A3A),
          borderRadius: BorderRadius.circular(11),
          elevation: 4,
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white, size: 26)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF6FB7E8),
      body: SizedBox.expand(child: LayoutBuilder(builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        final charW = size.width * .88;
        final charH = charW * 1.50;
        final bob = sin(phase * 2) * 7;
        final tilt = sin(phase) * .045 * dir;
        final center = Offset(tx * size.width, size.height * .50 + bob);
        return Stack(fit: StackFit.expand, children: [
          // Rich photo-like city background (cropped/layered from supplied image)
          Positioned.fill(child: Image.asset('assets/bg.jpg', fit: BoxFit.cover)),
          Positioned.fill(child: Container(color: Colors.black.withValues(alpha: .04))),

          if (playing) ...[
            // Full-body character exactly as supplied image, moving L/R with bob/tilt only
            Positioned(
              left: center.dx - charW / 2,
              top: center.dy - charH / 2,
              width: charW, height: charH,
              child: Transform.rotate(
                angle: tilt,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.diagonal3Values(dir < 0 ? -1 : 1, 1, 1),
                  child: Image.asset('assets/runner.png', fit: BoxFit.contain),
                ),
              ),
            ),
            // Swollen/reddened face: grows progressively with successful hits
            if (swellLevel > 0)
              Positioned(
                left: center.dx - charW * .10 * dir - charW * (.13 + swellLevel * .006),
                top: center.dy - charH * .36 - charW * (.11 + swellLevel * .005),
                width: charW * (.26 + swellLevel * .012),
                height: charW * (.22 + swellLevel * .010),
                child: IgnorePointer(child: CustomPaint(painter: SwollenFacePainter(level: swellLevel))),
              ),
            // Splash at exact hit point
            if (splat != null)
              Positioned(
                left: splat!.dx - 75, top: splat!.dy - 75, width: 150, height: 150,
                child: CustomPaint(painter: SplashPainter(color: (splatItem ?? item).color, emoji: (splatItem ?? item).emoji)),
              ),
            if (projectile != null)
              Positioned(left: projectile!.dx - 32, top: projectile!.dy - 32, child: Text(item.emoji, style: const TextStyle(fontSize: 64))),
            // Dashed trajectory + crosshair + إرم هنا
            if (aim != null) ...[
              Positioned.fill(child: IgnorePointer(child: CustomPaint(
                painter: TrajectoryPainter(from: Offset(size.width / 2, size.height - 150), to: aim!),
              ))),
              Positioned(left: aim!.dx - 27, top: aim!.dy - 27, width: 54, height: 54,
                  child: IgnorePointer(child: CustomPaint(painter: CrosshairPainter()))),
              Positioned(left: aim!.dx - 45, top: aim!.dy + 34,
                  child: const IgnorePointer(child: Text('إرم هنا!', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19, shadows: [Shadow(color: Colors.black, blurRadius: 5)])))),
            ],
            // Speech bubble
            if (reaction.isNotEmpty)
              Positioned(top: size.height * .145, right: size.width * .04, child: Container(
                constraints: BoxConstraints(maxWidth: size.width * .52),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(34), border: Border.all(color: Colors.black, width: 2.5),
                    boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 3))]),
                child: Text(reaction, textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Color(0xFFC1272D))),
              )),
            if (plusScore > 0)
              Positioned(top: size.height * .30, left: size.width * .52,
                  child: Text('+$plusScore PTS!', style: const TextStyle(color: Colors.yellow, fontWeight: FontWeight.w900, fontSize: 26, shadows: [Shadow(color: Colors.black, blurRadius: 5)]))),

            // Touch layer (below HUD/inventory so buttons stay tappable)
            Positioned.fill(child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapDown: (d) => throwAt(d.localPosition, size),
              onPanUpdate: (d) => setState(() => aim = d.localPosition),
              onPanEnd: (d) { if (aim != null) throwAt(aim!, size); },
            )),

            // Top HUD exactly like mockup
            SafeArea(child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
              child: Column(children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  topButton(paused ? Icons.play_arrow : Icons.pause, () { playSound('click'); setState(() => paused = !paused); }),
                  topButton(soundOn ? Icons.volume_up : Icons.volume_off, () => setState(() => soundOn = !soundOn), active: soundOn),
                  topButton(Icons.music_note, toggleMusic, active: musicOn),
                  const Spacer(),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    woodSign(Text('النقاط: $score  🪙', style: signText)),
                    const SizedBox(height: 5),
                    Text('أفضل نتيجة: $best  🏆', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16, shadows: [Shadow(color: Colors.black, blurRadius: 5)])),
                  ]),
                ]),
                const SizedBox(height: 2),
                Row(children: [
                  Text('❤️' * lives, style: const TextStyle(fontSize: 24)),
                  const Spacer(),
                ]),
                // Level wooden sign + progress
                woodSign(Text('المرحلة  $level', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 30, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
                    pad: const EdgeInsets.symmetric(horizontal: 34, vertical: 6)),
                const SizedBox(height: 6),
                SizedBox(width: size.width * .58, child: Stack(alignment: Alignment.center, children: [
                  ClipRRect(borderRadius: BorderRadius.circular(12),
                      child: LinearProgressIndicator(value: progress, minHeight: 20, backgroundColor: const Color(0xFF6D3B16), valueColor: const AlwaysStoppedAnimation(Color(0xFFFFC93C)))),
                  Text('${(progress * 100).round()}%', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13, shadows: [Shadow(color: Colors.black, blurRadius: 3)])),
                ])),
              ]),
            )),

            // Bottom banner + inventory bar
            Positioned(left: 8, right: 8, bottom: 8, child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFFFD34D), Color(0xFFF2A81D)]),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF8A5A10), width: 2),
                  boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 5, offset: Offset(0, 3))],
                ),
                child: const Text('إرم على بشار واجمع النقاط! 🎯',
                    style: TextStyle(color: Color(0xFF5A3400), fontWeight: FontWeight.w900, fontSize: 20)),
              ),
              const SizedBox(height: 7),
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF8D5A2B), Color(0xFF5F3410)]),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFF3E2208), width: 2.5),
                ),
                child: Row(children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(child: GestureDetector(
                      onTap: () {
                        if (counts[i] == 0) { playSound('miss'); return; }
                        playSound('click');
                        setState(() => selected = i);
                      },
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2.5),
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        decoration: BoxDecoration(
                          color: selected == i ? const Color(0xFFFFF3C4) : const Color(0xFFF7E8C8),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: selected == i ? const Color(0xFFFFB300) : const Color(0xFFB98A4A), width: selected == i ? 3.5 : 1.5),
                        ),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(items[i].emoji, style: TextStyle(fontSize: 30, color: counts[i] == 0 ? Colors.grey : null)),
                          Text(counts[i] < 0 ? '∞' : 'x${counts[i]}',
                              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: counts[i] == 0 ? Colors.red : const Color(0xFF5A3400))),
                          Text(items[i].name, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Color(0xFF5A3400))),
                        ]),
                      ),
                    )),
                ]),
              ),
            ])),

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
            // Menu over rich background with exact character sprite
            SafeArea(child: Center(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/runner.png', width: size.width * .72, fit: BoxFit.contain),
              const Text('صيّاد بشار', style: TextStyle(fontSize: 58, fontWeight: FontWeight.w900, color: Colors.yellow, shadows: [Shadow(color: Colors.black, blurRadius: 9)])),
              const Text('إرم على بشار واجمع النقاط!', style: TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black, blurRadius: 7)])),
              const SizedBox(height: 12),
              woodSign(Text('🏆 أفضل نتيجة $best', style: signText)),
              const SizedBox(height: 18),
              FilledButton.icon(onPressed: start, icon: const Icon(Icons.play_arrow, size: 30),
                  label: const Text('ابدأ اللعبة', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 14))),
              const SizedBox(height: 12),
              woodSign(const Text('👞 قندرة  🍅 طماطة  🥚 بيض  🧽 إسفنجة  🍰 كعكة  🎈 بالون  🥒 خيار',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15))),
            ])))),
        ]);
      })),
    );
  }
}

/// Progressive face swelling: red cheeks/forehead tint + puffy ellipses.
/// level 1..15 (successful hits), capped so the face stays recognisable.
class SwollenFacePainter extends CustomPainter {
  final int level;
  SwollenFacePainter({required this.level});
  @override
  void paint(Canvas canvas, Size size) {
    final t = level / 15; // 0..1
    final red = Paint()..color = const Color(0xFFD32F2F).withValues(alpha: .10 + t * .38);
    final puff = Paint()..color = const Color(0xFFFF8A65).withValues(alpha: .12 + t * .40);
    final bruise = Paint()..color = const Color(0xFF7B1FA2).withValues(alpha: t * .30);
    final c = Offset(size.width / 2, size.height / 2);
    // overall redness
    canvas.drawOval(Rect.fromCenter(center: c, width: size.width, height: size.height), red);
    // swollen cheeks (grow with level)
    final cheekW = size.width * (.30 + t * .22);
    final cheekH = size.height * (.26 + t * .20);
    canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .28, size.height * .66), width: cheekW, height: cheekH), puff);
    canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .72, size.height * .66), width: cheekW, height: cheekH), puff);
    // swollen forehead / under-eye bruising at higher levels
    if (level >= 4) {
      canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .5, size.height * .22), width: size.width * .62, height: size.height * .30), puff);
    }
    if (level >= 8) {
      canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .34, size.height * .44), width: size.width * .30, height: size.height * .18), bruise);
      canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .66, size.height * .44), width: size.width * .30, height: size.height * .18), bruise);
    }
  }
  @override
  bool shouldRepaint(covariant SwollenFacePainter old) => old.level != level;
}

class TrajectoryPainter extends CustomPainter {
  final Offset from, to;
  TrajectoryPainter({required this.from, required this.to});
  @override
  void paint(Canvas canvas, Size size) {
    final ctrl = Offset((from.dx + to.dx) / 2, min(from.dy, to.dy) - 90);
    final paint = Paint()..color = Colors.white..strokeWidth = 4..strokeCap = StrokeCap.round;
    const steps = 26;
    for (var i = 0; i < steps; i += 2) {
      Offset pt(double t) {
        final a = Offset.lerp(from, ctrl, t)!;
        final b = Offset.lerp(ctrl, to, t)!;
        return Offset.lerp(a, b, t)!;
      }
      canvas.drawLine(pt(i / steps), pt((i + 1) / steps), paint);
    }
  }
  @override
  bool shouldRepaint(covariant TrajectoryPainter old) => old.from != from || old.to != to;
}

class SplashPainter extends CustomPainter {
  final Color color;
  final String emoji;
  SplashPainter({required this.color, required this.emoji});
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final rnd = Random(3);
    final paint = Paint()..color = color.withValues(alpha: .94);
    canvas.drawCircle(c, 34, paint);
    for (var i = 0; i < 14; i++) {
      final a = i / 14 * 2 * pi;
      final d = 38 + rnd.nextDouble() * 30;
      canvas.drawCircle(c + Offset(cos(a) * d, sin(a) * d), 6 + rnd.nextDouble() * 10, paint);
      canvas.drawLine(c, c + Offset(cos(a) * d, sin(a) * d), Paint()..color = color.withValues(alpha: .88)..strokeWidth = 6..strokeCap = StrokeCap.round);
    }
    for (var i = 0; i < 5; i++) {
      final dx = c.dx - 24 + i * 12;
      canvas.drawLine(Offset(dx, c.dy + 18), Offset(dx, c.dy + 44 + rnd.nextDouble() * 18), Paint()..color = color..strokeWidth = 6..strokeCap = StrokeCap.round);
    }
    final tp = TextPainter(text: TextSpan(text: emoji, style: const TextStyle(fontSize: 56)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }
  @override
  bool shouldRepaint(covariant SplashPainter old) => old.color != color || old.emoji != emoji;
}

class CrosshairPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final p = Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 3.5;
    final shadow = Paint()..color = Colors.black54..style = PaintingStyle.stroke..strokeWidth = 5.5;
    canvas.drawCircle(c, 19, shadow);
    canvas.drawCircle(c, 19, p);
    canvas.drawCircle(c, 3.5, Paint()..color = Colors.red);
    for (final d in [const Offset(0, -1), const Offset(0, 1), const Offset(-1, 0), const Offset(1, 0)]) {
      canvas.drawLine(c + d * 12, c + d * 26, shadow);
      canvas.drawLine(c + d * 12, c + d * 26, p);
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
