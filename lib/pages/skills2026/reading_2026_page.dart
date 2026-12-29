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

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadBank() async {
    final raw = await rootBundle.loadString('assets/json/exam_bank_2026.json');
    final map = json.decode(raw) as Map<String, dynamic>;
    final reading = map['reading'] as Map<String, dynamic>;

    final harvestedS1 =
        await ResourceRepository.instance.getHarvestedExamItems('reading_s1', limit: 20);
    final harvestedS2A =
        await ResourceRepository.instance.getHarvestedExamItems('reading_s2a', limit: 20);
    final harvestedS2S =
        await ResourceRepository.instance.getHarvestedExamItems('reading_s2s', limit: 20);

    final variety = ExamVarietyService.instance;
    _stage1 = await variety.pickVariedItems(
      bucket: 'reading_s1',
      pool: [
        ...harvestedS1,
        ...List<Map<String, dynamic>>.from(reading['stage1'] as List),
      ],
      count: 3,
    );
    _stage2Standard = await variety.pickVariedItems(
      bucket: 'reading_s2s',
      pool: [
        ...harvestedS2S,
        ...List<Map<String, dynamic>>.from(reading['stage2_standard'] as List),
      ],
      count: 3,
    );
    _stage2Advanced = await variety.pickVariedItems(
      bucket: 'reading_s2a',
      pool: [
        ...harvestedS2A,
        ...List<Map<String, dynamic>>.from(reading['stage2_advanced'] as List),
      ],
      count: 3,
    );

    _currentItems = _stage1;
    await variety.markSeen(
      'reading_s1',
      _stage1.map((e) => (e['id'] as String?) ?? ''),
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

  Future<void> _next() async {
    if (_index + 1 < _currentItems.length) {
      setState(() {
        _index++;
        _selectedChoice = null;
        _answered = false;
      });
      return;
    }

    if (_stage == 1) {
      final ratio = _stage1.isEmpty ? 0.0 : _stage1Correct / _stage1.length;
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
    ExamVarietyService.instance.markSeen(
      _isAdvancedStage2 ? 'reading_s2a' : 'reading_s2s',
      s2Items.map((e) => (e['id'] ?? e['title'] ?? '').toString()).toList(),
    );
    setState(() {
      _stage = 2;
      _currentItems = s2Items;
      _index = 0;
      _selectedChoice = null;
      _answered = false;
      _showStageTransition = false;
    });
  }

  Future<void> _finishReading() async {
    _timer?.cancel();
    final stage2Len =
        _isAdvancedStage2 ? _stage2Advanced.length : _stage2Standard.length;
    final total = _stage1.length + stage2Len;
    final totalCorrect = _stage1Correct + _stage2Correct;
    final accuracy = total == 0 ? 0.0 : totalCorrect / total;
    final elapsedSec = (12 * 60 - _remainingSeconds).clamp(20, 12 * 60).toDouble();
    final elapsedMin = (elapsedSec / 60.0).ceil().clamp(1, 15);

    // Honest guardrail: refuse to fabricate a /6 TOEFL band on < 12 items.
    final band = ExamScoreEstimator.estimateAdaptiveBand(
      stage1Correct: _stage1Correct,
      stage1Total: _stage1.length,
      stage2Correct: _stage2Correct,
      stage2Total: stage2Len,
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
              'Étape 1 : $_stage1Correct / ${_stage1.length} réponses correctes.',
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

  Widget _buildQuestionView(Color primary) {
    final item = _currentItems[_index];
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
    final stage2Len =
        _isAdvancedStage2 ? _stage2Advanced.length : _stage2Standard.length;
    final total = _stage1.length + stage2Len;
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
                '$totalCorrect / $total bonnes réponses',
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
              'Étape 1 : $_stage1Correct/${_stage1.length} • Étape 2 : $_stage2Correct/$stage2Len${band != null ? "\nTa note Reading a été enregistrée dans SQLite." : "\nSession enregistrée (sans note /6 estimée)."}',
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
