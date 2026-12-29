import 'dart:math';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:string_similarity/string_similarity.dart';
import 'package:toefl/core/ai/coach_quick_sheet.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Official TOEFL iBT 2026 Linguistic Reflexes Hub (100% Offline):
/// 1. Build a Sentence (Writing 2026)
/// 2. Complete the Words (Reading 2026 C-test)
/// 3. Listen and Repeat (Speaking 2026 TTS + Mic fidelity)
class Reflexes2026Page extends StatefulWidget {
  const Reflexes2026Page({
    super.key,
    this.initialTab = 0,
    this.returnBandOnFinish = false,
    this.examItemCount = 4,
  });

  final int initialTab;
  final bool returnBandOnFinish;
  final int examItemCount;

  @override
  State<Reflexes2026Page> createState() => _Reflexes2026PageState();
}

class _Reflexes2026PageState extends State<Reflexes2026Page>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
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
          'Réflexes TOEFL 2026',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: primary,
          unselectedLabelColor: HexColor(neutral60),
          indicatorColor: primary,
          labelStyle:
              const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          tabs: const [
            Tab(text: 'Build a Sentence'),
            Tab(text: 'Complete Words'),
            Tab(text: 'Listen & Repeat'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _BuildSentenceTab(
            returnBandOnFinish: widget.returnBandOnFinish,
            examItemCount: widget.examItemCount,
          ),
          const _CompleteWordsTab(),
          _ListenRepeatTab(
            returnBandOnFinish: widget.returnBandOnFinish,
            examItemCount: widget.examItemCount,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// TAB 1: BUILD A SENTENCE (Writing 2026)
// ============================================================================
class _BuildSentenceTab extends StatefulWidget {
  const _BuildSentenceTab({
    this.returnBandOnFinish = false,
    this.examItemCount = 4,
  });

  final bool returnBandOnFinish;
  final int examItemCount;

  @override
  State<_BuildSentenceTab> createState() => _BuildSentenceTabState();
}

class _BuildSentenceTabState extends State<_BuildSentenceTab> {
  static const _baseItems = [
    (
      'Inversion négative (C1)',
      ['Not only', 'did the study', 'confirm', 'our hypothesis,', 'but it also', 'revealed', 'new patterns.'],
      'Not only + auxiliaire (did) + sujet + base verbale.'
    ),
    (
      'Contraste Despite (B2)',
      ['Despite', 'the tight deadline,', 'the students', 'delivered', 'an impressive', 'presentation.'],
      '"Despite" est suivi d\'un groupe nominal (jamais "despite of").'
    ),
    (
      'Present Perfect + For (B1)',
      ['She', 'has been', 'working on', 'her thesis', 'for', 'six months.'],
      'Action commencée dans le passé et toujours en cours → Present Perfect Continuous + for.'
    ),
    (
      'Conditionnel inversé (C1)',
      ['Had we', 'received', 'the data earlier,', 'we would have', 'finished', 'on Friday.'],
      '"Had we received" équivaut à "If we had received" (style C1 5–6/6).'
    ),
    (
      'Clause relative académique (B2)',
      ['The policy', 'that the council', 'approved yesterday', 'will take effect', 'next month.'],
      'Proposition relative "that the council approved yesterday" qualifiant "The policy".'
    ),
    (
      'Although + Proposition (B2)',
      ['Although', 'the lecture', 'was complex,', 'everyone', 'understood', 'the main concept.'],
      '"Although" est suivi de Sujet + Verbe (sans "but" ensuite).'
    ),
    (
      'Adverbe de fréquence SVO (B1)',
      ['Graduate students', 'usually', 'review', 'their lab notes', 'before', 'each seminar.'],
      'L\'adverbe de fréquence se place avant le verbe principal.'
    ),
    (
      'Inversion Rarely (C1)',
      ['Rarely', 'have researchers', 'observed', 'such rapid', 'ecological recovery', 'in cities.'],
      'Inversion obligatoire après "Rarely" en tête de phrase.'
    ),
    (
      'Indénombrable Information (B2)',
      ['The advisor', 'provided', 'useful information', 'about', 'the international', 'scholarship.'],
      '"information" est indénombrable (jamais de -s).'
    ),
    (
      'Connecteur However (C1)',
      ['Tuition increased', 'this year;', 'however,', 'more grants', 'are now', 'available.'],
      'Point-virgule avant "however," suivi d\'une virgule entre deux indépendantes.'
    ),
  ];

  late final List<(String, List<String>, String)> _items;
  int _index = 0;
  int _correctCount = 0;
  List<String> _pool = [];
  List<String> _chosen = [];
  bool _checked = false;
  bool _isCorrect = false;

  @override
  void initState() {
    super.initState();
    final shuffled = List<(String, List<String>, String)>.from(_baseItems)
      ..shuffle(Random());
    _items = widget.returnBandOnFinish
        ? shuffled.take(widget.examItemCount.clamp(1, shuffled.length)).toList()
        : shuffled;
    _loadItem(0);
  }

  void _loadItem(int idx) {
    final chunks = List<String>.from(_items[idx].$2);
    chunks.shuffle(Random(idx * 31 + DateTime.now().millisecond));
    setState(() {
      _index = idx;
      _pool = chunks;
      _chosen = [];
      _checked = false;
      _isCorrect = false;
    });
  }

  Future<void> _check() async {
    final expected = _items[_index].$2.join(' ');
    final actual = _chosen.join(' ');
    final ok = actual == expected;
    setState(() {
      _checked = true;
      _isCorrect = ok;
      if (ok) _correctCount++;
    });

    if (!ok) {
      await StudyRepository.instance.recordMistake(
        skill: 'writing',
        topic: 'Build a Sentence — ${_items[_index].$1}',
        question: 'Construire la phrase : ${_items[_index].$2.join(" / ")}',
        userAnswer: actual,
        correctAnswer: expected,
        explanation: _items[_index].$3,
      );
    } else {
      await StudyRepository.instance.logStudySession(
        skill: 'writing',
        topic: 'Build a Sentence (${_items[_index].$1})',
        durationMinutes: 3,
        scorePercent: 100,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final (topic, targetChunks, rule) = _items[_index];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Tâche Writing 2026 • ${_index + 1}/${_items.length}',
                style: TextStyle(color: primary, fontWeight: FontWeight.w800),
              ),
              Text(
                topic,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: HexColor(neutral60)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Touche les blocs dans le bon ordre pour former une phrase anglaise naturelle :',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 14),

          // Built sentence box
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 88),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _checked
                    ? (_isCorrect
                        ? HexColor(colorSuccess)
                        : HexColor(colorError))
                    : HexColor(mariner200),
                width: 1.5,
              ),
            ),
            child: _chosen.isEmpty
                ? Text(
                    'Ta phrase apparaîtra ici...',
                    style: TextStyle(color: HexColor(neutral50)),
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(_chosen.length, (i) {
                      return InputChip(
                        label: Text(
                          _chosen[i],
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                        backgroundColor: primary,
                        onPressed: _checked
                            ? null
                            : () {
                                setState(() {
                                  final w = _chosen.removeAt(i);
                                  _pool.add(w);
                                });
                              },
                      );
                    }),
                  ),
          ),
          const SizedBox(height: 16),

          // Available chunks
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(_pool.length, (i) {
              return ActionChip(
                backgroundColor: HexColor(neutral20),
                side: BorderSide(color: HexColor(neutral40)),
                label: Text(
                  _pool[i],
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: HexColor(neutral90),
                  ),
                ),
                onPressed: _checked
                    ? null
                    : () {
                        setState(() {
                          final w = _pool.removeAt(i);
                          _chosen.add(w);
                        });
                      },
              );
            }),
          ),
          const SizedBox(height: 20),

          if (!_checked)
            Row(
              children: [
                OutlinedButton(
                  onPressed: () => _loadItem(_index),
                  child: const Text('Réinitialiser'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _pool.isEmpty ? _check : null,
                    child: const Text(
                      'Valider la phrase',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            )
          else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _isCorrect ? HexColor('#E8F5E9') : HexColor('#FFF3E0'),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isCorrect ? '✅ Parfait ! Réflexe acquis.' : '❌ Ordre attendu :',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _isCorrect
                          ? HexColor(colorSuccess)
                          : HexColor('#E65100'),
                    ),
                  ),
                  if (!_isCorrect) ...[
                    const SizedBox(height: 4),
                    Text(
                      targetChunks.join(' '),
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text('📘 $rule', style: const TextStyle(fontSize: 13)),
                  if (!_isCorrect) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => showCoachExplanationSheet(
                        context,
                        topic: 'Build a Sentence ($topic)',
                        question: targetChunks.join(' / '),
                        userAnswer: _chosen.join(' '),
                        correctAnswer: targetChunks.join(' '),
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                      label: const Text('Demander au Coach IA'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: () {
                  if (widget.returnBandOnFinish && _index + 1 >= _items.length) {
                    final band = ExamScoreEstimator.estimateBuildSentenceBand(
                      correct: _correctCount,
                      total: _items.length,
                    );
                    Navigator.pop(
                      context,
                      band ?? ExamScoreEstimator.nonEstimableSentinel,
                    );
                  } else {
                    _loadItem((_index + 1) % _items.length);
                  }
                },
                child: Text(
                  (widget.returnBandOnFinish && _index + 1 >= _items.length)
                      ? 'Valider Build a Sentence →'
                      : 'Phrase suivante',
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

// ============================================================================
// TAB 2: COMPLETE THE WORDS (Reading 2026 C-Test)
// ============================================================================
class _CompleteWordsTab extends StatefulWidget {
  const _CompleteWordsTab();

  @override
  State<_CompleteWordsTab> createState() => _CompleteWordsTabState();
}

class _CompleteWordsTabState extends State<_CompleteWordsTab> {
  static const List<Map<String, dynamic>> _baseCTests = [
    {
      'title': 'Urban Sustainability (Reading 2026)',
      'context':
          'Modern cities face growing environmental challenges. Planners invest in pub___ trans____ sys____ to promote sustai______ hab___ in daily life.',
      'blanks': [
        {'prefix': 'pub', 'missing': 'lic', 'full': 'public'},
        {'prefix': 'trans', 'missing': 'port', 'full': 'transport'},
        {'prefix': 'sys', 'missing': 'tems', 'full': 'systems'},
        {'prefix': 'sustai', 'missing': 'nable', 'full': 'sustainable'},
        {'prefix': 'hab', 'missing': 'its', 'full': 'habits'},
      ],
    },
    {
      'title': 'University Research Grant (Reading 2026)',
      'context':
          'The committee caref____ revie___ every proposal before making its fi___ deci____. Strong appli______ clearly explain their metho______. ',
      'blanks': [
        {'prefix': 'caref', 'missing': 'ully', 'full': 'carefully'},
        {'prefix': 'revie', 'missing': 'wed', 'full': 'reviewed'},
        {'prefix': 'fi', 'missing': 'nal', 'full': 'final'},
        {'prefix': 'deci', 'missing': 'sion', 'full': 'decision'},
        {'prefix': 'appli', 'missing': 'cants', 'full': 'applicants'},
        {'prefix': 'metho', 'missing': 'dology', 'full': 'methodology'},
      ],
    },
    {
      'title': 'Cognitive Sleep Research (Reading 2026)',
      'context':
          'Adequate sleep plays a cru____ role in mem___ consoli______. Students who reg_____ rest before exams perform signifi______ better.',
      'blanks': [
        {'prefix': 'cru', 'missing': 'cial', 'full': 'crucial'},
        {'prefix': 'mem', 'missing': 'ory', 'full': 'memory'},
        {'prefix': 'consoli', 'missing': 'dation', 'full': 'consolidation'},
        {'prefix': 'reg', 'missing': 'ularly', 'full': 'regularly'},
        {'prefix': 'signifi', 'missing': 'cantly', 'full': 'significantly'},
      ],
    },
    {
      'title': 'Renewable Energy Grids (Reading 2026)',
      'context':
          'As solar capacity expands, engineers develop bat____ stor___ solutions to bal____ daily elect_____ dem___.',
      'blanks': [
        {'prefix': 'bat', 'missing': 'tery', 'full': 'battery'},
        {'prefix': 'stor', 'missing': 'age', 'full': 'storage'},
        {'prefix': 'bal', 'missing': 'ance', 'full': 'balance'},
        {'prefix': 'elect', 'missing': 'ricity', 'full': 'electricity'},
        {'prefix': 'dem', 'missing': 'and', 'full': 'demand'},
      ],
    },
  ];

  late final List<Map<String, dynamic>> _cTests;
  int _idx = 0;
  List<TextEditingController> _controllers = [];
  bool _checked = false;
  int _score = 0;

  @override
  void initState() {
    super.initState();
    _cTests = List.from(_baseCTests)..shuffle(Random());
    _initPassage(0);
  }

  void _initPassage(int idx) {
    for (final c in _controllers) {
      c.dispose();
    }
    final blanks = _cTests[idx]['blanks'] as List;
    _controllers = List.generate(blanks.length, (_) => TextEditingController());
    setState(() {
      _idx = idx;
      _checked = false;
      _score = 0;
    });
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _validate() async {
    final blanks = _cTests[_idx]['blanks'] as List;
    int ok = 0;
    for (var i = 0; i < blanks.length; i++) {
      final b = blanks[i] as Map<String, String>;
      final typed = _controllers[i].text.trim().toLowerCase();
      if (typed == b['missing'] || typed == b['full']) {
        ok++;
      } else {
        await StudyRepository.instance.recordMistake(
          skill: 'reading',
          topic: 'Complete the Words',
          question: 'Compléter "${b['prefix']}___" dans : ${_cTests[_idx]['title']}',
          userAnswer: '${b['prefix']}$typed',
          correctAnswer: b['full']!,
          explanation:
              'Le mot complet en contexte est "${b['full']}" (fin manquante : "${b['missing']}").',
        );
      }
    }
    final pct = ((ok / blanks.length) * 100).round();
    await StudyRepository.instance.logStudySession(
      skill: 'reading',
      topic: 'Complete the Words (${_cTests[_idx]['title']})',
      durationMinutes: 5,
      scorePercent: pct,
    );
    if (!mounted) return;
    setState(() {
      _checked = true;
      _score = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final test = _cTests[_idx];
    final blanks = test['blanks'] as List;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tâche Reading 2026 • ${test['title']}',
            style: TextStyle(color: primary, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Text(
              test['context'] as String,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.55,
                color: HexColor(neutral90),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Complète les lettres manquantes de chaque mot :',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
          const SizedBox(height: 10),

          ...List.generate(blanks.length, (i) {
            final b = blanks[i] as Map<String, String>;
            final typed = _controllers[i].text.trim().toLowerCase();
            final isOk = typed == b['missing'] || typed == b['full'];

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(
                      '${i + 1}. ${b['prefix']}...',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: HexColor(mariner900),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _controllers[i],
                      enabled: !_checked,
                      decoration: InputDecoration(
                        hintText: 'Fin du mot (${b['missing']!.length} lettres)',
                        filled: true,
                        fillColor: _checked
                            ? (isOk
                                ? HexColor('#E8F5E9')
                                : HexColor('#FFEBEE'))
                            : HexColor(neutral20),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  if (_checked) ...[
                    const SizedBox(width: 8),
                    Text(
                      isOk ? '✅' : b['full']!,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: isOk
                            ? HexColor(colorSuccess)
                            : HexColor(colorError),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
          const SizedBox(height: 12),

          if (!_checked)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: _validate,
                child: const Text(
                  'Corriger mes mots',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            )
          else ...[
            Text(
              'Score : $_score / ${blanks.length} (${((_score / blanks.length) * 100).round()} %)',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: primary,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: () => _initPassage((_idx + 1) % _cTests.length),
                child: const Text(
                  'Passage suivant',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// TAB 3: LISTEN AND REPEAT (Speaking 2026)
// ============================================================================
class _ListenRepeatTab extends StatefulWidget {
  const _ListenRepeatTab({
    this.returnBandOnFinish = false,
    this.examItemCount = 4,
  });

  final bool returnBandOnFinish;
  final int examItemCount;

  @override
  State<_ListenRepeatTab> createState() => _ListenRepeatTabState();
}

class _ListenRepeatTabState extends State<_ListenRepeatTab> {
  final NaturalTtsService _tts = NaturalTtsService.instance;
  final SpeechToText _stt = SpeechToText();

  static const _baseSentences = [
    'Welcome to the student center, where advising offices are located on the second floor.',
    'Please remember to bring your university identification card to every laboratory session.',
    'Although the research grant was highly competitive, our department secured full funding.',
    'Could you clarify whether the reading summary should be submitted before Thursday afternoon?',
    'Not only did the conference attract international speakers, but it also inspired new collaborations.',
    'Despite heavy morning traffic, the campus shuttle arrived ahead of schedule.',
    'Graduates who combine analytical thinking with clear communication adapt quickly to global careers.',
    'The museum exhibition highlights how ancient architects cooled buildings without electricity.',
    'Before registering for advanced seminars, first-year students should meet their academic advisor.',
    'Consequently, expanding public transit reduces both urban congestion and carbon emissions.',
  ];

  late final List<String> _sentences;
  int _idx = 0;
  final List<double> _simScores = [];
  bool _sttReady = false;
  bool _listening = false;
  bool _hideText = true;
  double _speechRate = 0.48;
  String _spoken = '';
  double? _similarity;

  @override
  void initState() {
    super.initState();
    final shuffled = List<String>.from(_baseSentences)..shuffle(Random());
    _sentences = widget.returnBandOnFinish
        ? shuffled.take(widget.examItemCount.clamp(1, shuffled.length)).toList()
        : shuffled;
    _initAudio();
  }

  Future<void> _initAudio() async {
    await _tts.ensureInitialized();
    _speechRate = _tts.defaultRate;
    try {
      _sttReady = await _stt.initialize();
    } catch (_) {
      _sttReady = false;
    }
  }

  @override
  void dispose() {
    _tts.stop();
    _stt.stop();
    super.dispose();
  }

  Future<void> _playPrompt() async {
    await _tts.speak(
      _sentences[_idx],
      forceLanguage: 'en-US',
      rate: _speechRate,
    );
  }

  Future<void> _toggleRecord() async {
    if (!_sttReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Micro indisponible (vérifie les permissions micro).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_listening) {
      await _stt.stop();
      _evaluate();
      setState(() => _listening = false);
      return;
    }

    setState(() {
      _spoken = '';
      _similarity = null;
      _listening = true;
    });

    await _stt.listen(
      listenOptions: SpeechListenOptions(partialResults: true),
      localeId: 'en_US',
      onResult: (res) {
        if (!mounted) return;
        setState(() {
          _spoken = res.recognizedWords;
        });
        if (res.finalResult) {
          _evaluate();
          setState(() => _listening = false);
        }
      },
    );
  }

  Future<void> _evaluate() async {
    if (_spoken.trim().isEmpty) return;
    final cleanTarget =
        _sentences[_idx].toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '');
    final cleanSpoken =
        _spoken.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '');
    final sim = cleanTarget.similarityTo(cleanSpoken);
    final pct = (sim * 100).round();

    await StudyRepository.instance.logStudySession(
      skill: 'speaking',
      topic: 'Listen and Repeat #${_idx + 1}',
      durationMinutes: 2,
      scorePercent: pct,
    );

    if (!mounted) return;
    setState(() {
      _similarity = sim;
      _simScores.add(sim);
      _hideText = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final pct = _similarity == null ? null : (_similarity! * 100).round();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Tâche Speaking 2026 • ${_idx + 1}/${_sentences.length}',
                style: TextStyle(color: primary, fontWeight: FontWeight.w800),
              ),
              TextButton(
                onPressed: () => setState(() => _hideText = !_hideText),
                child: Text(_hideText ? 'Afficher le texte' : 'Masquer'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '1. Écoute attentivement la phrase (conditions réelles sans texte).\n2. Appuie sur le micro et répète-la exactement.',
            style: TextStyle(fontSize: 13.5, height: 1.4),
          ),
          const SizedBox(height: 16),

          // Audio prompt card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Column(
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                  ),
                  onPressed: _playPrompt,
                  icon: const Icon(Icons.volume_up_rounded),
                  label: const Text(
                    'Écouter la phrase',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('Vitesse : ', style: TextStyle(fontSize: 12)),
                    ChoiceChip(
                      label: const Text('Lent'),
                      selected: _speechRate < 0.42,
                      onSelected: (_) => setState(() => _speechRate = 0.38),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Normal'),
                      selected: _speechRate >= 0.42 && _speechRate <= 0.52,
                      onSelected: (_) => setState(() => _speechRate = 0.48),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Examen'),
                      selected: _speechRate > 0.52,
                      onSelected: (_) => setState(() => _speechRate = 0.56),
                    ),
                  ],
                ),
                if (!_hideText) ...[
                  const Divider(height: 20),
                  Text(
                    _sentences[_idx],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: HexColor(mariner900),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Mic button
          Center(
            child: GestureDetector(
              onTap: _toggleRecord,
              child: CircleAvatar(
                radius: 38,
                backgroundColor: _listening ? Colors.red : HexColor('#24CE85'),
                child: Icon(
                  _listening ? Icons.stop_rounded : Icons.mic_rounded,
                  color: Colors.white,
                  size: 36,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              _listening
                  ? 'Écoute en cours... Appuie pour arrêter'
                  : 'Appuie sur le micro pour répéter',
              style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
            ),
          ),
          const SizedBox(height: 16),

          if (_spoken.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: HexColor(neutral20),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ce que le micro a entendu :',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  Text(_spoken, style: const TextStyle(fontSize: 14)),
                  if (pct != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Fidélité : $pct % ${pct >= 85 ? "🎉 Niveau 5–6/6 !" : pct >= 65 ? "👍 Bien, affine le rythme" : "🔁 Réécoute et réessaie"}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: pct >= 85
                            ? HexColor(colorSuccess)
                            : HexColor(mariner800),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 18),

          if (_spoken.isEmpty && _simScores.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFFB300)),
                ),
                child: const Text(
                  'Aucun enregistrement vocal effectué : aucune note ne sera attribuée tant que tu ne parles pas au micro.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFE65100),
                  ),
                ),
              ),
            ),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              onPressed: () {
                if (widget.returnBandOnFinish && _idx + 1 >= _sentences.length) {
                  if (_simScores.isEmpty) {
                    Navigator.pop(
                      context,
                      ExamScoreEstimator.noRecordingSentinel,
                    );
                    return;
                  }
                  final band = ExamScoreEstimator.estimateListenRepeatBand(
                    recordedSimilarities: _simScores,
                  );
                  Navigator.pop(
                    context,
                    band ?? ExamScoreEstimator.nonEstimableSentinel,
                  );
                  return;
                }
                setState(() {
                  _idx = (_idx + 1) % _sentences.length;
                  _spoken = '';
                  _similarity = null;
                  _hideText = true;
                });
              },
              child: Text(
                (widget.returnBandOnFinish && _idx + 1 >= _sentences.length)
                    ? 'Valider Listen & Repeat →'
                    : 'Phrase suivante',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
