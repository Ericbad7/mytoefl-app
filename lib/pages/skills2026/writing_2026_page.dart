import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/ai/rubric_grading_service.dart';
import 'package:toefl/core/intelligence/exam_variety_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';
import 'package:toefl/widgets/rubric_report_card.dart';

/// Official TOEFL iBT 2026 Writing module:
/// - Write an Email (7 min, 80-120 words)
/// - Write for an Academic Discussion (10 min, 100-150 words)
/// Graded on the 1.0..6.0 scale via Hybrid AI Coach (Gemini online + local offline fallback).
class Writing2026Page extends StatefulWidget {
  const Writing2026Page({
    super.key,
    this.initialTask = 0, // 0 = Email, 1 = Academic Discussion
    this.returnBandOnFinish = false,
    this.fullSequence = false,
  });

  final int initialTask;
  final bool returnBandOnFinish;
  final bool fullSequence;

  @override
  State<Writing2026Page> createState() => _Writing2026PageState();
}

class _Writing2026PageState extends State<Writing2026Page> {
  final TextEditingController _editorController = TextEditingController();
  List<Map<String, dynamic>> _emails = [];
  List<Map<String, dynamic>> _discussions = [];

  int _taskMode = 0; // 0 = Email, 1 = Discussion
  int _promptIndex = 0;
  bool _loading = true;
  bool _grading = false;
  AnalyticalRubricReport? _report;
  double? _emailBandInSequence;

  Timer? _timer;
  int _remainingSeconds = 7 * 60;

  @override
  void initState() {
    super.initState();
    _taskMode = widget.initialTask.clamp(0, 1);
    _editorController.addListener(() {
      if (mounted) setState(() {});
    });
    _loadBank();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _editorController.dispose();
    super.dispose();
  }

  Future<void> _loadBank() async {
    final raw = await rootBundle.loadString('assets/json/exam_bank_2026.json');
    final map = json.decode(raw) as Map<String, dynamic>;
    final writing = map['writing'] as Map<String, dynamic>;
    final harvestedEmails =
        await ResourceRepository.instance.getHarvestedExamItems('writing_email', limit: 20);
    final harvestedDiscussions =
        await ResourceRepository.instance.getHarvestedExamItems('writing_discussion', limit: 20);

    _emails = [
      ...harvestedEmails,
      ...List<Map<String, dynamic>>.from(writing['emails'] as List),
    ];
    _discussions = [
      ...harvestedDiscussions,
      ...List<Map<String, dynamic>>.from(writing['discussions'] as List),
    ];

    final activeList = _taskMode == 0 ? _emails : _discussions;
    _promptIndex = await ExamVarietyService.instance.pickVariedStartIndex(
      bucket: _taskMode == 0 ? 'writing_email' : 'writing_discussion',
      pool: activeList,
    );
    if (activeList.isNotEmpty) {
      await ExamVarietyService.instance.markSeen(
        _taskMode == 0 ? 'writing_email' : 'writing_discussion',
        [(activeList[_promptIndex]['id'] as String?) ?? ''],
      );
    }

    _resetTimerForTask();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Map<String, dynamic> get _currentPrompt {
    final list = _taskMode == 0 ? _emails : _discussions;
    return list[_promptIndex % list.length];
  }

  void _resetTimerForTask() {
    _timer?.cancel();
    final mins = (_currentPrompt['time_minutes'] as num?)?.toInt() ?? 7;
    _remainingSeconds = mins * 60;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _report != null || _grading) return;
      if (_remainingSeconds > 0) {
        setState(() => _remainingSeconds--);
      } else {
        _timer?.cancel();
        if (_wordCount >= 10) {
          _submitForGrading(allowShortOnTimeout: true);
        }
      }
    });
  }

  int get _wordCount {
    final t = _editorController.text.trim();
    if (t.isEmpty) return 0;
    return t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  String _formatTimer(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _submitForGrading({bool allowShortOnTimeout = false}) async {
    final text = _editorController.text.trim();
    if (!allowShortOnTimeout && text.split(RegExp(r'\s+')).length < 15) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Écris au moins 15 mots en anglais avant de soumettre.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    _timer?.cancel();
    setState(() => _grading = true);

    final promptData = _currentPrompt;
    final taskName =
        _taskMode == 0 ? 'Write an Email' : 'Write for an Academic Discussion';
    final contextPrompt = _taskMode == 0
        ? promptData['prompt'] as String
        : '${promptData['professor']}\n${promptData['student1']}\n${promptData['student2']}';
    final minWords = (promptData['min_words'] as num?)?.toInt() ?? 80;

    final report = await RubricGradingService.instance.gradeWriting(
      taskName: taskName,
      title: promptData['title'] as String,
      promptContext: contextPrompt,
      userText: text,
      minWords: minWords,
    );

    final maxSec = ((promptData['time_minutes'] as num?)?.toInt() ?? 8) * 60;
    final elapsedSec = (maxSec - _remainingSeconds).clamp(20, maxSec).toDouble();
    final elapsedMin = (elapsedSec / 60.0).ceil().clamp(1, 20);

    if (report.overallBand != null) {
      await StudyRepository.instance.setSkillBand('writing', report.overallBand!);
    }
    await StudyRepository.instance.logStudySession(
      skill: 'writing',
      topic: '$taskName — ${promptData['title']}',
      durationMinutes: elapsedMin,
      scorePercent: report.overallBand != null
          ? ((report.overallBand! / 6.0) * 100).round()
          : 0,
      measuredSeconds: elapsedSec,
    );
    // Log top rubric corrections into mistake_log for spaced-repetition review
    for (final c in report.corrections.take(2)) {
      await StudyRepository.instance.recordMistake(
        skill: 'writing',
        topic: taskName,
        question: 'Correction rédaction (${promptData['title']}) : $c',
        userAnswer: 'Production écrite',
        correctAnswer: c,
        explanation: report.summaryFr,
      );
    }

    if (!mounted) return;
    setState(() {
      _report = report;
      _grading = false;
    });
  }

  void _switchTask(int mode) {
    if (mode == _taskMode) return;
    _editorController.clear();
    setState(() {
      _taskMode = mode;
      _promptIndex = 0;
      _report = null;
    });
    _resetTimerForTask();
  }

  void _nextPrompt() {
    final list = _taskMode == 0 ? _emails : _discussions;
    final nextIdx = (_promptIndex + 1) % list.length;
    ExamVarietyService.instance.markSeen(
      _taskMode == 0 ? 'writing_email' : 'writing_discussion',
      [(list[nextIdx]['id'] ?? list[nextIdx]['title'] ?? '').toString()],
    );
    _editorController.clear();
    setState(() {
      _promptIndex = nextIdx;
      _report = null;
    });
    _resetTimerForTask();
  }

  @override
  Widget build(BuildContext context) {
    final accent = HexColor('#FD7366');
    final primary = HexColor(mariner700);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Writing TOEFL 2026',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          if (!_loading && _report == null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '⏱ ${_formatTimer(_remainingSeconds)}',
                    style: TextStyle(
                      color: accent,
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
            ? const MyToeflLoader(label: 'Préparation de l\'épreuve Writing…')
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Clean segmented mode switcher (no horizontal overflow)
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: HexColor(neutral20),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _switchTask(0),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 10, horizontal: 8),
                                decoration: BoxDecoration(
                                  color: _taskMode == 0
                                      ? Colors.white
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                  boxShadow: _taskMode == 0
                                      ? [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.06),
                                            blurRadius: 6,
                                          )
                                        ]
                                      : null,
                                ),
                                child: Text(
                                  '✉️ Write an Email',
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: _taskMode == 0
                                        ? accent
                                        : HexColor(neutral60),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _switchTask(1),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 10, horizontal: 8),
                                decoration: BoxDecoration(
                                  color: _taskMode == 1
                                      ? Colors.white
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                  boxShadow: _taskMode == 1
                                      ? [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.06),
                                            blurRadius: 6,
                                          )
                                        ]
                                      : null,
                                ),
                                child: Text(
                                  '✍️ Discussion',
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: _taskMode == 1
                                        ? accent
                                        : HexColor(neutral60),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Prompt box
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: HexColor(mariner50),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: HexColor(mariner200)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _currentPrompt['title'] as String,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    color: HexColor(mariner900),
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _nextPrompt,
                                child: const Text('Autre sujet'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (_taskMode == 0)
                            Text(
                              _currentPrompt['prompt'] as String,
                              style: const TextStyle(fontSize: 13.5, height: 1.45),
                            )
                          else ...[
                            Text(
                              _currentPrompt['professor'] as String,
                              style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.4),
                            ),
                            const Divider(height: 16),
                            Text(_currentPrompt['student1'] as String,
                                style: const TextStyle(fontSize: 13, height: 1.4)),
                            const SizedBox(height: 6),
                            Text(_currentPrompt['student2'] as String,
                                style: const TextStyle(fontSize: 13, height: 1.4)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Checklist
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List<String>.from(_currentPrompt['checklist'] as List)
                          .map((c) => Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: HexColor(neutral20),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '• $c',
                                  style: TextStyle(
                                      fontSize: 11.5, color: HexColor(neutral70)),
                                ),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 14),

                    // Word counter + Editor
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Ta réponse (en anglais) :',
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                        Text(
                          '$_wordCount / ${_currentPrompt['min_words']}+ mots',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: _wordCount >=
                                    ((_currentPrompt['min_words'] as num?)?.toInt() ?? 80)
                                ? HexColor(colorSuccess)
                                : HexColor(neutral60),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _editorController,
                      minLines: 7,
                      maxLines: 14,
                      decoration: InputDecoration(
                        hintText: _taskMode == 0
                            ? 'Dear Professor Clark,\n\nI am writing to...'
                            : 'I strongly agree with Elena\'s perspective because...',
                        filled: true,
                        fillColor: HexColor(neutral20),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _grading ? null : _submitForGrading,
                        icon: _grading
                            ? const MyToeflInlineLoader(
                                size: 18, color: Colors.white)
                            : const Icon(Icons.auto_awesome_rounded),
                        label: Text(
                          _grading
                              ? 'Évaluation par le Coach IA...'
                              : 'Soumettre & Noter sur 6',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),

                    if (_report != null) ...[
                      const SizedBox(height: 18),
                      RubricReportCard(skillLabel: 'Writing', report: _report!),
                      if (widget.returnBandOnFinish) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: HexColor(colorSuccess),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () {
                              if (widget.fullSequence && _taskMode == 0) {
                                _emailBandInSequence = _report!.overallBand;
                                _switchTask(1);
                                return;
                              }
                              final curBand = _report!.overallBand;
                              final finalBand = (_emailBandInSequence != null &&
                                      curBand != null)
                                  ? ((_emailBandInSequence! + curBand) / 2.0)
                                  : (curBand ?? -1.0);
                              Navigator.pop(context, finalBand);
                            },
                            child: Text(
                              (widget.fullSequence && _taskMode == 0)
                                  ? 'Continuer vers Academic Discussion →'
                                  : 'Valider Writing →',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
