import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  // Single ETS-2026-exact fallback (10 blanks, Sentence 1 intact, floor(n/2) split)
  // used only if exam_bank_2026.json fails to load.
  static const List<Map<String, dynamic>> _fallbackCTests = [
    {
      'id': 'ct-s1-1',
      'level': 'B1',
      'title': 'Campus Bike Repair Station',
      'passage_masked':
          'The university recently installed a free bicycle repair station beside the student union. '
              'Cyclists (1) c__ borrow (2) stu___ wrenches, (3) a__ pumps, (4) a__ spare (5) pat____ whenever (6) th__ encounter (7) mi___ mechanical (8) prob____. '
              'Every Tuesday (9) afte_____, trained (10) stu____ mechanics volunteer outside the workshop to guide beginners through simple brake adjustments.',
      'passage_full':
          'The university recently installed a free bicycle repair station beside the student union. '
              'Cyclists can borrow sturdy wrenches, air pumps, and spare patches whenever they encounter minor mechanical problems. '
              'Every Tuesday afternoon, trained student mechanics volunteer outside the workshop to guide beginners through simple brake adjustments.',
      'explanation':
          'Format officiel ETS 2026 : 1re phrase intacte, 10 blancs (1 mot sur 2, moitié supprimée).',
      'blanks': [
        {'index': 1, 'prefix': 'c', 'missing': 'an', 'full': 'can'},
        {'index': 2, 'prefix': 'stu', 'missing': 'rdy', 'full': 'sturdy'},
        {'index': 3, 'prefix': 'a', 'missing': 'ir', 'full': 'air'},
        {'index': 4, 'prefix': 'a', 'missing': 'nd', 'full': 'and'},
        {'index': 5, 'prefix': 'pat', 'missing': 'ches', 'full': 'patches'},
        {'index': 6, 'prefix': 'th', 'missing': 'ey', 'full': 'they'},
        {'index': 7, 'prefix': 'mi', 'missing': 'nor', 'full': 'minor'},
        {'index': 8, 'prefix': 'prob', 'missing': 'lems', 'full': 'problems'},
        {'index': 9, 'prefix': 'afte', 'missing': 'rnoon', 'full': 'afternoon'},
        {'index': 10, 'prefix': 'stu', 'missing': 'dent', 'full': 'student'},
      ],
    },
  ];

  List<Map<String, dynamic>> _cTests = [];
  bool _loading = true;
  int _idx = 0;
  List<TextEditingController> _controllers = [];
  bool _checked = false;
  int _score = 0;

  @override
  void initState() {
    super.initState();
    _loadCTests();
  }

  Future<void> _loadCTests() async {
    List<Map<String, dynamic>> loaded = [];
    try {
      final raw = await rootBundle.loadString('assets/json/exam_bank_2026.json');
      final map = json.decode(raw) as Map<String, dynamic>;
      final reading = map['reading'] as Map<String, dynamic>?;
      final rawList = reading?['complete_the_words'] as List<dynamic>?;
      if (rawList != null && rawList.isNotEmpty) {
        loaded = rawList
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}

    if (loaded.isEmpty) {
      loaded = _fallbackCTests.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    loaded.shuffle(Random());
    if (!mounted) return;
    _cTests = loaded;
    _initPassage(0);
    setState(() => _loading = false);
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

  bool _isBlankCorrect(Map<String, dynamic> b, String typedRaw) {
    final typed = typedRaw.trim().toLowerCase();
    final missing = (b['missing'] ?? '').toString().toLowerCase();
    final full = (b['full'] ?? '').toString().toLowerCase();
    return typed == missing || typed == full;
  }

  Future<void> _validate() async {
    final blanks = _cTests[_idx]['blanks'] as List;
    int ok = 0;
    for (var i = 0; i < blanks.length; i++) {
      final b = Map<String, dynamic>.from(blanks[i] as Map);
      final typed = _controllers[i].text.trim().toLowerCase();
      final prefix = (b['prefix'] ?? '').toString();
      final missing = (b['missing'] ?? '').toString();
      final full = (b['full'] ?? '').toString();
      if (_isBlankCorrect(b, typed)) {
        ok++;
      } else {
        await StudyRepository.instance.recordMistake(
          skill: 'reading',
          topic: 'Complete the Words',
          question:
              'Compléter "$prefix${'_' * missing.length}" dans : ${_cTests[_idx]['title']}',
          userAnswer: typed.isEmpty ? '(vide)' : '$prefix$typed',
          correctAnswer: full,
          explanation:
              'Le mot complet en contexte est "$full" (fin manquante : "$missing", ${missing.length} lettres).',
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
    if (_loading || _cTests.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final test = _cTests[_idx];
    final blanks = test['blanks'] as List;
    final level = (test['level'] ?? 'B2').toString();
    final maskedText =
        (test['passage_masked'] ?? test['context'] ?? '').toString();
    final fullText = (test['passage_full'] ?? '').toString();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Complete the Words • ${test['title']}',
                  style: TextStyle(color: primary, fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$level · ${blanks.length} blancs ETS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Règle ETS 2026 : 1re phrase intacte, 10 blancs (1 mot sur 2), nombre exact de lettres indiqué par les tirets.',
            style: TextStyle(fontSize: 12, color: HexColor(neutral60)),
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
            child: SelectableText(
              maskedText,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.6,
                color: HexColor(neutral90),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Complète les lettres manquantes de chaque mot (saisie exacte, sans crédit partiel) :',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
          const SizedBox(height: 10),

          ...List.generate(blanks.length, (i) {
            final b = Map<String, dynamic>.from(blanks[i] as Map);
            final prefix = (b['prefix'] ?? '').toString();
            final missing = (b['missing'] ?? '').toString();
            final full = (b['full'] ?? '').toString();
            final isOk = _isBlankCorrect(b, _controllers[i].text);

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(
                      '(${i + 1}) $prefix${'_' * missing.length}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: HexColor(mariner900),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _controllers[i],
                      enabled: !_checked,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        hintText: '${missing.length} lettres manquantes',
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
                      isOk ? '✅' : full,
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
                  'Corriger mes 10 mots',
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
            if (fullText.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Texte complet :\n$fullText',
                  style: const TextStyle(fontSize: 13.2, height: 1.45),
                ),
              ),
            ],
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
                child: Text(
                  'Passage suivant (${(_idx + 1) % _cTests.length + 1}/${_cTests.length})',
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
// TAB 3: LISTEN AND REPEAT (Speaking 2026)
// ============================================================================
class _ListenRepeatTab extends StatefulWidget {
  const _ListenRepeatTab({
    this.returnBandOnFinish = false,
    this.examItemCount = 7,
  });

  final bool returnBandOnFinish;
  final int examItemCount;

  @override
  State<_ListenRepeatTab> createState() => _ListenRepeatTabState();
}

class _ListenRepeatTabState extends State<_ListenRepeatTab> {
  final NaturalTtsService _tts = NaturalTtsService.instance;
  final SpeechToText _stt = SpeechToText();

  // Official ETS 2026 fallback: 7 strictly progressive sentences (6 -> 18 words)
  static const _fallbackProgressiveSet = [
    'Welcome to the central science library.',
    'Please scan your student card at the entrance.',
    'Group study rooms are located on the second floor.',
    'Quiet reading tables remain open until midnight during final exams.',
    'Before borrowing specialized lab manuals, first-year students should register at the reference desk.',
    'Although printed journals are archived downstairs, most recent articles can be downloaded from campus computers.',
    'If you need assistance locating historical maps for your thesis, please schedule a brief consultation with our archivist.',
  ];

  List<String> _sentences = List<String>.from(_fallbackProgressiveSet);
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
    _initAudioAndBank();
  }

  Future<void> _initAudioAndBank() async {
    try {
      final raw = await rootBundle.loadString('assets/json/exam_bank_2026.json');
      final map = json.decode(raw) as Map<String, dynamic>;
      final lr = (map['speaking']?['listen_repeat'] as List?)
              ?.map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toList() ??
          const <String>[];
      if (lr.length >= 7) {
        // Select a progressive 7-sentence set preserving short -> long order
        final numSets = lr.length ~/ 7;
        final chosenSet = Random().nextInt(numSets);
        final set7 = lr.sublist(chosenSet * 7, (chosenSet + 1) * 7);
        final targetLen = widget.returnBandOnFinish
            ? widget.examItemCount.clamp(1, set7.length)
            : set7.length;
        if (mounted) {
          setState(() {
            _sentences = set7.take(targetLen).toList();
          });
        }
      }
    } catch (_) {
      final targetLen = widget.returnBandOnFinish
          ? widget.examItemCount.clamp(1, _fallbackProgressiveSet.length)
          : _fallbackProgressiveSet.length;
      if (mounted) {
        setState(() {
          _sentences = _fallbackProgressiveSet.take(targetLen).toList();
        });
      }
    }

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
