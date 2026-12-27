import 'dart:math';

import 'package:flutter/material.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Phase 2: English Sounds & Phonetics Lab tailored for French speakers (Pré-A1 → A2).
/// Tab 1: Guided pronunciation cards for the 8 core FR→EN trap sounds (slow + normal TTS).
/// Tab 2: Active Listening Minimal Pairs drill (ship/sheep, live/leave, think/sink, hat/at...).
class PhoneticsLabPage extends StatefulWidget {
  const PhoneticsLabPage({super.key});

  @override
  State<PhoneticsLabPage> createState() => _PhoneticsLabPageState();
}

class _PhoneticsLabPageState extends State<PhoneticsLabPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Atelier Sons & Phonétique',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        bottom: TabBar(
          controller: _tabs,
          labelColor: primary,
          unselectedLabelColor: HexColor(neutral60),
          indicatorColor: primary,
          tabs: const [
            Tab(text: '8 Sons Clés FR→EN'),
            Tab(text: 'Quiz Paires Minimales'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: const [
          _PhoneticSoundsTab(),
          _MinimalPairsQuizTab(),
        ],
      ),
    );
  }
}

class _PhoneticSoundsTab extends StatefulWidget {
  const _PhoneticSoundsTab();

  @override
  State<_PhoneticSoundsTab> createState() => _PhoneticSoundsTabState();
}

class _PhoneticSoundsTabState extends State<_PhoneticSoundsTab> {
  final _tts = NaturalTtsService.instance;

  static const _sounds = [
    (
      symbol: '/θ/ (TH soufflé)',
      title: 'Think, Thank, Three',
      tipFr:
          'Place le bout de la langue légèrement entre tes dents et souffle de l\'air sans faire vibrer ta gorge (jamais "s" ni "f").',
      examples: ['think', 'thank you', 'three', 'Thursday'],
      sentence: 'I think three students thanked the teacher on Thursday.',
    ),
    (
      symbol: '/ð/ (TH vibrant)',
      title: 'This, That, The, Mother',
      tipFr:
          'Même position de langue entre les dents, mais fais vibrer tes cordes vocales (comme un "z" doux avec la langue sortie).',
      examples: ['this', 'that', 'mother', 'weather'],
      sentence: 'This weather is better than that storm yesterday.',
    ),
    (
      symbol: '/h/ (H aspiré)',
      title: 'Hello, House, Hungry',
      tipFr:
          'Expire un vrai souffle au début du mot (comme pour faire de la buée sur une vitre). Ne confonds pas "hungry" (faim) et "angry" (colère).',
      examples: ['hello', 'house', 'happy', 'hungry'],
      sentence: 'Hello! He is happy in his new house.',
    ),
    (
      symbol: '/ɪ/ vs /iː/',
      title: 'Ship (court) vs Sheep (long)',
      tipFr:
          'Le /ɪ/ court ("ship, live, sit") est relâché (entre i et é). Le /iː/ long ("sheep, leave, seat") est tendu et étiré.',
      examples: ['ship — sheep', 'live — leave', 'sit — seat'],
      sentence: 'Please sit on this seat before the ship leaves.',
    ),
    (
      symbol: '/æ/ vs /e/',
      title: 'Bad / Man vs Bed / Men',
      tipFr:
          'Pour /æ/ ("bad, hat, man"), ouvre bien la mâchoire vers le bas (entre "a" et "è"). Pour /e/ ("bed, men"), reste plus fermé.',
      examples: ['bad — bed', 'man — men', 'hat — head'],
      sentence: 'The man left his black hat near the bed.',
    ),
    (
      symbol: '/r/ anglais',
      title: 'Read, Right, Around',
      tipFr:
          'Ne gratte jamais la gorge ! Recourbe légèrement la pointe de la langue vers le haut sans toucher le palais.',
      examples: ['read', 'right', 'library', 'remember'],
      sentence: 'Remember to read the right chapter in the library.',
    ),
    (
      symbol: '-ED final',
      title: 'Worked /t/ · Lived /d/ · Wanted /ɪd/',
      tipFr:
          'On ne prononce la syllabe "-id" QUE après un son "t" ou "d" (wanted, decided). Sinon, c\'est un simple /t/ (worked) ou /d/ (played).',
      examples: ['worked', 'watched', 'played', 'wanted', 'decided'],
      sentence: 'She worked hard, played tennis, and decided to rest.',
    ),
    (
      symbol: 'Accent tonique',
      title: 'IMportant · uniVERsity · deVELop',
      tipFr:
          'Chaque mot anglais de 2+ syllabes possède une syllabe plus forte et plus longue : les autres voyelles deviennent très courtes.',
      examples: ['imPORtant', 'uniVERsity', 'deVELopment', 'inFORmation'],
      sentence: 'University students need important information early.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _tts.ensureInitialized();
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _sounds.length,
      itemBuilder: (context, index) {
        final s = _sounds[index];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: HexColor(neutral40)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: HexColor(mariner100),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      s.symbol,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                        color: HexColor(mariner900),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: HexColor(neutral90),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                s.tipFr,
                style: TextStyle(
                    fontSize: 13, height: 1.4, color: HexColor(neutral70)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: s.examples
                    .map(
                      (ex) => ActionChip(
                        avatar: Icon(Icons.volume_up_rounded,
                            size: 16, color: primary),
                        label: Text(
                          ex,
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: HexColor(mariner50),
                        onPressed: () => _tts.speak(
                          ex.replaceAll('—', ', '),
                          forceLanguage: 'en-US',
                          rate: 0.42,
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '« ${s.sentence} »',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontStyle: FontStyle.italic,
                        color: HexColor(neutral60),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Écouter lentement (0.85x)',
                    icon: Icon(Icons.slow_motion_video_rounded, color: primary),
                    onPressed: () => _tts.speak(
                      s.sentence,
                      forceLanguage: 'en-US',
                      rate: 0.39,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Écouter vitesse normale',
                    icon: Icon(Icons.play_circle_fill_rounded, color: primary),
                    onPressed: () => _tts.speak(
                      s.sentence,
                      forceLanguage: 'en-US',
                      rate: 0.49,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MinimalPairsQuizTab extends StatefulWidget {
  const _MinimalPairsQuizTab();

  @override
  State<_MinimalPairsQuizTab> createState() => _MinimalPairsQuizTabState();
}

class _MinimalPairsQuizTabState extends State<_MinimalPairsQuizTab> {
  final _tts = NaturalTtsService.instance;
  final _rng = Random();

  static const _pairs = [
    (a: 'ship', aFr: 'bateau (/ɪ/ court)', b: 'sheep', bFr: 'mouton (/iː/ long)'),
    (a: 'live', aFr: 'habiter (/ɪ/)', b: 'leave', bFr: 'partir (/iː/)'),
    (a: 'think', aFr: 'penser (/θ/)', b: 'sink', bFr: 'évier (/s/)'),
    (a: 'hat', aFr: 'chapeau (H aspiré)', b: 'at', bFr: 'à (sans H)'),
    (a: 'hungry', aFr: 'avoir faim (H)', b: 'angry', bFr: 'en colère (sans H)'),
    (a: 'bad', aFr: 'mauvais (/æ/)', b: 'bed', bFr: 'lit (/e/)'),
    (a: 'three', aFr: 'trois (/θ/)', b: 'tree', bFr: 'arbre (/t/)'),
    (a: 'sit', aFr: 's\'asseoir (/ɪ/)', b: 'seat', bFr: 'siège (/iː/)'),
    (a: 'cheap', aFr: 'pas cher (/tʃ/)', b: 'sheep', bFr: 'mouton (/ʃ/)'),
    (a: 'heart', aFr: 'cœur (H aspiré)', b: 'art', bFr: 'art (sans H)'),
  ];

  late List<({String target, String other, String targetFr, String otherFr})>
      _questions;
  int _idx = 0;
  int _correct = 0;
  String? _selected;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _tts.ensureInitialized();
    _startNewRound();
  }

  void _startNewRound() {
    final shuffled = List.of(_pairs)..shuffle(_rng);
    _questions = shuffled.take(8).map((p) {
      final pickA = _rng.nextBool();
      return (
        target: pickA ? p.a : p.b,
        other: pickA ? p.b : p.a,
        targetFr: pickA ? p.aFr : p.bFr,
        otherFr: pickA ? p.bFr : p.aFr,
      );
    }).toList();
    setState(() {
      _idx = 0;
      _correct = 0;
      _selected = null;
      _finished = false;
    });
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Future<void> _playCurrent({double rate = 0.45}) async {
    await _tts.speak(
      _questions[_idx].target,
      forceLanguage: 'en-US',
      rate: rate,
    );
  }

  Future<void> _answer(String choice) async {
    if (_selected != null) return;
    final q = _questions[_idx];
    final ok = choice == q.target;
    setState(() {
      _selected = choice;
      if (ok) _correct++;
    });

    if (!ok) {
      await StudyRepository.instance.recordMistake(
        skill: 'listening',
        topic: 'Phonétique — Paires minimales',
        question: 'Quel mot a été prononcé entre "${q.target}" et "${q.other}" ?',
        userAnswer: choice,
        correctAnswer: q.target,
        explanation: '${q.target} (${q.targetFr}) ≠ ${q.other} (${q.otherFr}).',
      );
    }
  }

  Future<void> _next() async {
    if (_idx + 1 < _questions.length) {
      setState(() {
        _idx++;
        _selected = null;
      });
      await _playCurrent();
      return;
    }

    final pct = ((_correct / _questions.length) * 100).round();
    await StudyRepository.instance.logStudySession(
      skill: 'listening',
      topic: 'Atelier Phonétique — Paires minimales',
      durationMinutes: 6,
      scorePercent: pct,
    );
    if (!mounted) return;
    setState(() => _finished = true);
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    if (_finished) {
      final pct = ((_correct / _questions.length) * 100).round();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.hearing_rounded, size: 60, color: primary),
              const SizedBox(height: 12),
              Text(
                'Atelier terminé : $_correct / ${_questions.length} ($pct %)',
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              Text(
                pct >= 75
                    ? 'Excellente oreille anglaise ! Continue avec le niveau suivant.'
                    : 'Tes confusions ont été enregistrées pour révision espacée.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: HexColor(neutral60)),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: _startNewRound,
                icon: const Icon(Icons.replay_rounded),
                label: const Text('Nouvelle série variée'),
              ),
            ],
          ),
        ),
      );
    }

    final q = _questions[_idx];
    final choices = [q.target, q.other]..sort();
    final isCorrect = _selected == q.target;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Écoute ${_idx + 1} / ${_questions.length}',
            style: TextStyle(fontWeight: FontWeight.w800, color: primary),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (_idx + 1) / _questions.length,
              minHeight: 6,
              backgroundColor: HexColor(mariner100),
              valueColor: AlwaysStoppedAnimation(primary),
            ),
          ),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Column(
              children: [
                const Text(
                  'Écoute le mot prononcé et choisis la bonne orthographe :',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                      ),
                      onPressed: () => _playCurrent(rate: 0.46),
                      icon: const Icon(Icons.volume_up_rounded),
                      label: const Text('Écouter'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => _playCurrent(rate: 0.36),
                      icon: const Icon(Icons.slow_motion_video_rounded),
                      label: const Text('Lent'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: choices.map((c) {
              Color bg = Colors.white;
              Color border = HexColor(neutral40);
              if (_selected != null) {
                if (c == q.target) {
                  bg = const Color(0xFFE8F5E9);
                  border = HexColor(colorSuccess);
                } else if (c == _selected) {
                  bg = const Color(0xFFFFEBEE);
                  border = HexColor(colorError);
                }
              }
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _answer(c),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: border, width: 1.6),
                      ),
                      child: Center(
                        child: Text(
                          c,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (_selected != null) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isCorrect
                    ? const Color(0xFFE8F5E9)
                    : const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                '${isCorrect ? "✅ Exact !" : "❌ C\'était « ${q.target} »."}\n'
                '• ${q.target} = ${q.targetFr}\n'
                '• ${q.other} = ${q.otherFr}',
                style: const TextStyle(fontSize: 13.5, height: 1.45),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: _next,
                child: Text(
                  _idx + 1 < _questions.length ? 'Mot suivant' : 'Voir le bilan',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
