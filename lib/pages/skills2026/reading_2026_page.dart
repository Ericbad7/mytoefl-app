import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/ai/coach_quick_sheet.dart';
import 'package:toefl/core/intelligence/exam_variety_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Official TOEFL iBT 2026 Adaptive 2-Stage Reading module.
/// Stage 1 evaluates performance and routes Stage 2 to Advanced (up to 6/6)
/// or Standard (up to 4.5/6).
class Reading2026Page extends StatefulWidget {
  const Reading2026Page({super.key, this.returnBandOnFinish = false});

  final bool returnBandOnFinish;

  @override
  State<Reading2026Page> createState() => _Reading2026PageState();
}

class _Reading2026PageState extends State<Reading2026Page> {
  List<Map<String, dynamic>> _stage1 = [];
  List<Map<String, dynamic>> _stage2Standard = [];
  List<Map<String, dynamic>> _stage2Advanced = [];

  List<Map<String, dynamic>> _currentItems = [];
  int _stage = 1; // 1 or 2
  bool _isAdvancedStage2 = false;
  int _index = 0;
  int _stage1Correct = 0;
  int _stage2Correct = 0;

  String? _selectedChoice;
  bool _answered = false;
  List<TextEditingController> _cTestCtrls = [];
  List<bool?> _cTestResults = [];
  int _cTestLastScore = 0;
  bool _loading = true;
  bool _showStageTransition = false;
  bool _finished = false;
  double? _finalBand;
  Set<String> _bookmarkedIds = {};

  Timer? _timer;
  int _remainingSeconds = 12 * 60;

  @override
  void initState() {
    super.initState();
    _loadBank();
  }

  void _disposeCTestCtrls() {
    for (final c in _cTestCtrls) {
      c.dispose();
    }
    _cTestCtrls = [];
    _cTestResults = [];
    _cTestLastScore = 0;
  }

  bool _isCTest(Map<String, dynamic> item) =>
      item['blanks'] is List && (item['blanks'] as List).isNotEmpty;

  int _pointsForItems(List<Map<String, dynamic>> items) {
    int pts = 0;
    for (final item in items) {
      if (_isCTest(item)) {
        pts += (item['blanks'] as List).length;
      } else {
        pts += 1;
      }
    }
    return pts;
  }

  void _prepareCurrentItemState() {
    _disposeCTestCtrls();
    if (_index < 0 || _index >= _currentItems.length) return;
    final item = _currentItems[_index];
    if (_isCTest(item)) {
      final blanks = item['blanks'] as List;
      _cTestCtrls = List.generate(blanks.length, (_) => TextEditingController());
      _cTestResults = List<bool?>.filled(blanks.length, null);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _disposeCTestCtrls();
    super.dispose();
  }

  Future<void> _loadBank() async {
    final raw = await rootBundle.loadString('assets/json/exam_bank_2026.json');
    final map = json.decode(raw) as Map<String, dynamic>;
    final reading = map['reading'] as Map<String, dynamic>;
    final allCTests = List<Map<String, dynamic>>.from(
      (reading['complete_the_words'] as List?) ?? const [],
    );

    final harvestedS1 =
        await ResourceRepository.instance.getHarvestedExamItems('reading_s1', limit: 20);
    final harvestedS2A =
        await ResourceRepository.instance.getHarvestedExamItems('reading_s2a', limit: 20);
    final harvestedS2S =
        await ResourceRepository.instance.getHarvestedExamItems('reading_s2s', limit: 20);

    final variety = ExamVarietyService.instance;
    final ctS1 = await variety.pickVariedItems(
      bucket: 'reading_ctest_s1',
      pool: allCTests.where((e) => e['stage'] == 'stage1').toList(),
      count: 1,
      shuffleChoices: false,
    );
    final ctS2S = await variety.pickVariedItems(
      bucket: 'reading_ctest_s2s',
      pool: allCTests.where((e) => e['stage'] == 'stage2_standard').toList(),
      count: 1,
      shuffleChoices: false,
    );
    final ctS2A = await variety.pickVariedItems(
      bucket: 'reading_ctest_s2a',
      pool: allCTests.where((e) => e['stage'] == 'stage2_advanced').toList(),
      count: 1,
      shuffleChoices: false,
    );

    final mcqsS1 = await variety.pickVariedItems(
      bucket: 'reading_s1',
      pool: [
        ...harvestedS1,
        ...List<Map<String, dynamic>>.from(reading['stage1'] as List),
      ],
      count: 3,
    );
    final mcqsS2S = await variety.pickVariedItems(
      bucket: 'reading_s2s',
      pool: [
        ...harvestedS2S,
        ...List<Map<String, dynamic>>.from(reading['stage2_standard'] as List),
      ],
      count: 3,
    );
    final mcqsS2A = await variety.pickVariedItems(
      bucket: 'reading_s2a',
      pool: [
        ...harvestedS2A,
        ...List<Map<String, dynamic>>.from(reading['stage2_advanced'] as List),
      ],
      count: 3,
    );

    _stage1 = [...ctS1, ...mcqsS1];
    _stage2Standard = [...ctS2S, ...mcqsS2S];
    _stage2Advanced = [...ctS2A, ...mcqsS2A];

    _currentItems = _stage1;
    _prepareCurrentItemState();
    await variety.markSeen(
      'reading_s1',
      mcqsS1.map((e) => (e['id'] as String?) ?? ''),
    );
    await variety.markSeen(
      'reading_ctest_s1',
      ctS1.map((e) => (e['id'] as String?) ?? ''),
    );
    _bookmarkedIds = await StudyRepository.instance.getLocalBookmarkIds();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finished) return;
      if (_remainingSeconds > 0) {
        setState(() => _remainingSeconds--);
      } else {
        _finishReading();
      }
    });

    if (!mounted) return;
    setState(() => _loading = false);
  }

  String _formatTimer(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _select(String choice) async {
    if (_answered) return;
    final item = _currentItems[_index];
    final correct = choice == item['answer'];

    setState(() {
      _selectedChoice = choice;
      _answered = true;
      if (correct) {
        if (_stage == 1) {
          _stage1Correct++;
        } else {
          _stage2Correct++;
        }
      }
    });

    if (!correct) {
      await StudyRepository.instance.recordMistake(
        skill: 'reading',
        topic: '${item['task_type']} — ${item['title']}',
        question: item['question'] as String,
        userAnswer: choice,
        correctAnswer: item['answer'] as String,
        explanation: item['explanation'] as String,
      );
    }
  }

  Future<void> _submitCTest() async {
    if (_answered) return;
    final item = _currentItems[_index];
    final blanks = List<Map<String, dynamic>>.from(item['blanks'] as List);
    int correctCount = 0;
    final results = <bool>[];
    final missedUser = <String>[];
    final missedCorrect = <String>[];

    for (int i = 0; i < blanks.length; i++) {
      final b = blanks[i];
      final expectedMissing = (b['missing'] as String).toLowerCase().trim();
      final expectedFull = (b['full'] as String).toLowerCase().trim();
      final typed = _cTestCtrls[i].text.toLowerCase().trim();
      final ok = typed == expectedMissing || typed == expectedFull;
      results.add(ok);
      if (ok) {
        correctCount++;
      } else {
        missedUser.add('(${i + 1}) ${b['prefix']}${typed.isEmpty ? "…" : typed}');
        missedCorrect.add('(${i + 1}) ${b['full']}');
      }
    }

    setState(() {
      _cTestResults = results;
      _cTestLastScore = correctCount;
      _answered = true;
      if (_stage == 1) {
        _stage1Correct += correctCount;
      } else {
        _stage2Correct += correctCount;
      }
    });

    if (correctCount < blanks.length) {
      await StudyRepository.instance.recordMistake(
        skill: 'reading',
        topic: 'Complete the Words — ${item['title']}',
        question: 'C-Test (${blanks.length} blancs ETS) : ${item['title']}',
        userAnswer: missedUser.take(4).join(', '),
        correctAnswer: missedCorrect.take(4).join(', '),
        explanation: (item['explanation'] as String?) ??
            'En Complete the Words ETS, la phrase 1 est intacte et chaque blanc correspond à la seconde moitié exacte du mot.',
      );
    }
  }

  Future<void> _next() async {
    if (_index + 1 < _currentItems.length) {
      setState(() {
        _index++;
        _selectedChoice = null;
        _answered = false;
        _prepareCurrentItemState();
      });
      return;
    }

    if (_stage == 1) {
      final s1Total = _pointsForItems(_stage1);
      final ratio = s1Total == 0 ? 0.0 : _stage1Correct / s1Total;
      final advanced = ratio >= 0.66;
      setState(() {
        _isAdvancedStage2 = advanced;
        _showStageTransition = true;
      });
      return;
    }

    await _finishReading();
  }

  void _startStage2() {
    final s2Items = _isAdvancedStage2 ? _stage2Advanced : _stage2Standard;
    final s2Mcqs = s2Items.where((e) => !_isCTest(e)).toList();
    final s2CTests = s2Items.where(_isCTest).toList();
    ExamVarietyService.instance.markSeen(
      _isAdvancedStage2 ? 'reading_s2a' : 'reading_s2s',
      s2Mcqs.map((e) => (e['id'] ?? e['title'] ?? '').toString()).toList(),
    );
    ExamVarietyService.instance.markSeen(
      _isAdvancedStage2 ? 'reading_ctest_s2a' : 'reading_ctest_s2s',
      s2CTests.map((e) => (e['id'] ?? e['title'] ?? '').toString()).toList(),
    );
    setState(() {
      _stage = 2;
      _currentItems = s2Items;
      _index = 0;
      _selectedChoice = null;
      _answered = false;
      _showStageTransition = false;
      _prepareCurrentItemState();
    });
  }

  Future<void> _finishReading() async {
    _timer?.cancel();
    final s1Total = _pointsForItems(_stage1);
    final s2Items = _isAdvancedStage2 ? _stage2Advanced : _stage2Standard;
    final s2Total = _pointsForItems(s2Items);
    final total = s1Total + s2Total;
    final totalCorrect = _stage1Correct + _stage2Correct;
    final accuracy = total == 0 ? 0.0 : totalCorrect / total;
    final elapsedSec = (12 * 60 - _remainingSeconds).clamp(20, 12 * 60).toDouble();
    final elapsedMin = (elapsedSec / 60.0).ceil().clamp(1, 15);

    // Honest guardrail: refuse to fabricate a /6 TOEFL band on < 12 items.
    final band = ExamScoreEstimator.estimateAdaptiveBand(
      stage1Correct: _stage1Correct,
      stage1Total: s1Total,
      stage2Correct: _stage2Correct,
      stage2Total: s2Total,
      isAdvancedStage2: _isAdvancedStage2,
    );

    if (band != null) {
      await StudyRepository.instance.setSkillBand('reading', band);
    }
    await StudyRepository.instance.logStudySession(
      skill: 'reading',
      topic:
          'Reading Adaptatif 2026 (${_isAdvancedStage2 ? "Avancé" : "Standard"})',
      durationMinutes: elapsedMin,
      scorePercent: (accuracy * 100).round(),
      measuredSeconds: elapsedSec,
    );

    if (!mounted) return;
    setState(() {
      _finalBand = band;
      _finished = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor('#6A5AE0');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: Text(
          'Reading 2026 • Étape $_stage/2',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        actions: [
          if (!_finished)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '⏱ ${_formatTimer(_remainingSeconds)}',
                    style: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const MyToeflLoader(label: 'Préparation de l\'épreuve Reading…')
            : _finished
                ? _buildResult(primary)
                : _showStageTransition
                    ? _buildStageTransition(primary)
                    : _buildQuestionView(primary),
      ),
    );
  }

  Widget _buildStageTransition(Color primary) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _isAdvancedStage2
                  ? Icons.trending_up_rounded
                  : Icons.tune_rounded,
              size: 62,
              color: primary,
            ),
            const SizedBox(height: 14),
            Text(
              'Routage Adaptatif — Étape 2',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w900,
                color: HexColor(neutral90),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Étape 1 : $_stage1Correct / ${_pointsForItems(_stage1)} points.',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: primary),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _isAdvancedStage2
                    ? '🚀 Parcours Avancé C1–C2 débloqué !\nTu accèdes aux questions d\'inférence et de rhétorique académique (score jusqu\'à 6/6).'
                    : '📘 Parcours Consolidation B1–B2 activé.\nL\'étape 2 adapte la difficulté pour renforcer tes bases (score jusqu\'à 4,5/6).',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, height: 1.45),
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _startStage2,
                child: const Text(
                  'Commencer l\'Étape 2',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleBookmark(Map<String, dynamic> item) async {
    final id = (item['id'] as String?) ?? 'r-${item['title']}';
    final saved = await StudyRepository.instance.toggleLocalBookmark(
      id: id,
      skill: 'reading',
      question: '${item['title'] ?? ""}\n${item['question'] ?? ""}'.trim(),
      choices: List<String>.from(item['choices'] as List),
      correctAnswer: (item['answer'] as String?) ?? '',
      explanation: (item['explanation'] as String?) ?? '',
    );
    if (!mounted) return;
    setState(() {
      if (saved) {
        _bookmarkedIds.add(id);
      } else {
        _bookmarkedIds.remove(id);
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(saved ? '🔖 Question ajoutée aux favoris !' : 'Retirée des favoris.'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Widget _buildCTestView(Color primary, Map<String, dynamic> item) {
    final blanks = List<Map<String, dynamic>>.from(item['blanks'] as List);
    final level = (item['level'] as String?) ?? 'B2';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Complete the Words • $level • ${blanks.length} blancs ETS',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Tâche ${_index + 1}/${_currentItems.length}',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: HexColor(neutral60)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (_index + 1) / _currentItems.length,
              minHeight: 6,
              backgroundColor: primary.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation(primary),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            item['title'] as String,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Format officiel ETS 2026 : la phrase 1 est intacte. Complète exactement les lettres manquantes de chaque mot numéroté (1 pt par blanc).',
            style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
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
              _answered
                  ? (item['passage_full'] as String)
                  : (item['passage_masked'] as String),
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: HexColor(neutral90),
              ),
            ),
          ),
          const SizedBox(height: 14),
          ...List.generate(blanks.length, (i) {
            final b = blanks[i];
            final prefix = b['prefix'] as String;
            final missing = b['missing'] as String;
            final full = b['full'] as String;
            final ok = i < _cTestResults.length ? _cTestResults[i] : null;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: ok == null
                    ? Colors.white
                    : (ok ? HexColor('#E8F5E9') : HexColor('#FFEBEE')),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: ok == null
                      ? HexColor(neutral40)
                      : (ok ? HexColor(colorSuccess) : HexColor(colorError)),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      '(${i + 1})',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: primary,
                      ),
                    ),
                  ),
                  Text(
                    prefix,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15.5,
                      color: HexColor(neutral90),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _cTestCtrls[i],
                      enabled: !_answered,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: i + 1 < blanks.length
                          ? TextInputAction.next
                          : TextInputAction.done,
                      decoration: InputDecoration(
                        hintText:
                            '${"_" * missing.length} (${missing.length} lettres)',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 7),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  if (_answered) ...[
                    const SizedBox(width: 8),
                    Text(
                      ok == true ? '✅' : '→ $full',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: ok == true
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
          if (!_answered)
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _submitCTest,
                child: const Text(
                  'Valider mes 10 blancs',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            )
          else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _cTestLastScore >= 7
                    ? HexColor('#E8F5E9')
                    : HexColor('#FFF3E0'),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Score Complete the Words : $_cTestLastScore / ${blanks.length}',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: _cTestLastScore >= 7
                          ? HexColor(colorSuccess)
                          : HexColor('#E65100'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (item['explanation'] as String?) ??
                        'Le texte complet ci-dessus est désormais révélé.',
                    style: const TextStyle(fontSize: 13.5, height: 1.4),
                  ),
                ],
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
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _next,
                child: Text(
                  _index + 1 < _currentItems.length
                      ? 'Passer aux questions suivantes'
                      : (_stage == 1
                          ? 'Passer au routage Étape 2'
                          : 'Voir mon résultat Reading'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuestionView(Color primary) {
    final item = _currentItems[_index];
    if (_isCTest(item)) {
      return _buildCTestView(primary, item);
    }
    final itemId = (item['id'] as String?) ?? 'r-${item['title']}';
    final isBookmarked = _bookmarkedIds.contains(itemId);
    final choices = List<String>.from(item['choices'] as List);
    final isCorrect = _selectedChoice == item['answer'];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    item['task_type'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: isBookmarked ? 'Retirer des favoris' : 'Mettre en favori',
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.all(4),
                icon: Icon(
                  isBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: primary,
                  size: 21,
                ),
                onPressed: () => _toggleBookmark(item),
              ),
              const SizedBox(width: 4),
              Text(
                'Q${_index + 1}/${_currentItems.length}',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: HexColor(neutral60)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (_index + 1) / _currentItems.length,
              minHeight: 6,
              backgroundColor: primary.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation(primary),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            item['title'] as String,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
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
              item['passage'] as String,
              style: TextStyle(
                fontSize: 14,
                height: 1.55,
                color: HexColor(neutral90),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            item['question'] as String,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 10),
          ...choices.map((c) {
            Color border = HexColor(neutral40);
            Color bg = Colors.white;
            if (_answered) {
              if (c == item['answer']) {
                border = HexColor(colorSuccess);
                bg = HexColor('#E8F5E9');
              } else if (c == _selectedChoice) {
                border = HexColor(colorError);
                bg = HexColor('#FFEBEE');
              }
            }
            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 9),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _select(c),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: border, width: 1.5),
                  ),
                  child: Text(
                    c,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: HexColor(neutral90),
                    ),
                  ),
                ),
              ),
            );
          }),
          if (_answered) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isCorrect ? HexColor('#E8F5E9') : HexColor('#FFF3E0'),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isCorrect ? '✅ Bonne réponse !' : '❌ Explication :',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: isCorrect
                          ? HexColor(colorSuccess)
                          : HexColor('#E65100'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(item['explanation'] as String,
                      style: const TextStyle(fontSize: 13.5, height: 1.4)),
                  if (!isCorrect) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => showCoachExplanationSheet(
                        context,
                        topic: 'Reading 2026 — ${item['task_type']}',
                        question: item['question'] as String,
                        userAnswer: _selectedChoice ?? '',
                        correctAnswer: item['answer'] as String,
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
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _next,
                child: Text(
                  _index + 1 < _currentItems.length
                      ? 'Question suivante'
                      : (_stage == 1
                          ? 'Passer au routage Étape 2'
                          : 'Voir mon résultat Reading'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResult(Color primary) {
    final s1Total = _pointsForItems(_stage1);
    final s2Items = _isAdvancedStage2 ? _stage2Advanced : _stage2Standard;
    final s2Total = _pointsForItems(s2Items);
    final total = s1Total + s2Total;
    final totalCorrect = _stage1Correct + _stage2Correct;
    final band = _finalBand;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_rounded, size: 60, color: primary),
            const SizedBox(height: 12),
            const Text(
              'Épreuve Reading 2026 terminée',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 10),
            if (band != null) ...[
              Text(
                '${ToeflScoreScale.formatBand(band)} / 6',
                style: TextStyle(
                  fontSize: 44,
                  fontWeight: FontWeight.w900,
                  color: primary,
                ),
              ),
              Text(
                'Niveau CECRL : ${ToeflScoreScale.cefrForBand(band)} • Parcours ${_isAdvancedStage2 ? "Avancé" : "Standard"}',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: HexColor(neutral60)),
              ),
            ] else ...[
              Text(
                '$totalCorrect / $total points',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  color: primary,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFFB300)),
                ),
                child: const Text(
                  'Score /6 non estimable',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13.5,
                    color: Color(0xFFE65100),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Trop peu d\'items ($total sur ${ExamScoreEstimator.minReadingListeningItems} minimum requis) pour estimer un score TOEFL /6 fiable.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'Étape 1 : $_stage1Correct/$s1Total pts • Étape 2 : $_stage2Correct/$s2Total pts${band != null ? "\nTa note Reading a été enregistrée dans SQLite." : "\nSession enregistrée (sans note /6 estimée)."}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: HexColor(neutral70)),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  if (widget.returnBandOnFinish) {
                    Navigator.pop(
                      context,
                      band ?? ExamScoreEstimator.nonEstimableSentinel,
                    );
                  } else {
                    Navigator.pop(context);
                  }
                },
                child: Text(
                  widget.returnBandOnFinish
                      ? 'Continuer vers 2. Listening →'
                      : 'Retour',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
