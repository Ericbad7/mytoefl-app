import 'package:flutter/material.dart';
import 'package:toefl/core/intelligence/exam_designer_service.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/intelligence/readiness_evaluator_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/pages/intelligence/review_queue_page.dart';
import 'package:toefl/pages/reflexes/reflexes_2026_page.dart';
import 'package:toefl/pages/skills2026/listening_2026_page.dart';
import 'package:toefl/pages/skills2026/reading_2026_page.dart';
import 'package:toefl/pages/skills2026/speaking_2026_page.dart';
import 'package:toefl/pages/skills2026/writing_2026_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Phase 4: Complete TOEFL iBT 2026 Exam Simulation Runner covering ALL 6 official task blocks:
/// 1. Reading (Adaptive 2-stage)
/// 2. Listening (Adaptive 2-stage · Strict single-play + timer)
/// 3a. Writing · Build a Sentence
/// 3b. Writing · Email + Academic Discussion (full sequence)
/// 4a. Speaking · Listen and Repeat
/// 4b. Speaking · Take an Interview (real AAC audio + Gemini Multimodal)
/// Persists every completed simulation in SQLite v10 `exam_simulations` for Readiness Gate tracking.
class FullSimulation2026Page extends StatefulWidget {
  const FullSimulation2026Page({super.key});

  @override
  State<FullSimulation2026Page> createState() => _FullSimulation2026PageState();
}

class _FullSimulation2026PageState extends State<FullSimulation2026Page> {
  double? _readingBand;
  double? _listeningBand;
  double? _buildSentenceBand;
  double? _writingTasksBand;
  double? _listenRepeatBand;
  double? _interviewBand;

  double _targetBand = 5.0;
  bool _designing = false;
  bool _savedCurrentRun = false;
  DateTime? _runStartedAt;
  List<ExamSimulationRecord> _history = [];

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    final p = await StudyRepository.instance.getProfile();
    final hist = await StudyRepository.instance.getExamSimulations(limit: 8);
    if (mounted) {
      setState(() {
        _targetBand = p.targetScore;
        _history = hist;
      });
    }
  }

  Future<void> _designCustomExam() async {
    setState(() => _designing = true);
    final report =
        await ExamDesignerService.instance.designTargetedExamPack();
    if (!mounted) return;
    setState(() => _designing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(report.message),
        behavior: SnackBarBehavior.floating,
        action: report.ok
            ? SnackBarAction(
                label: 'Valider',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ReviewQueuePage()),
                ),
              )
            : null,
      ),
    );
  }

  bool _isValidBand(double? v) => v != null && v > 0;

  double? get _combinedWritingBand {
    final bsValid = _isValidBand(_buildSentenceBand);
    final wtValid = _isValidBand(_writingTasksBand);
    if (!bsValid && !wtValid) return null;
    if (bsValid && wtValid) {
      return ToeflScoreScale.roundToHalf(
        _buildSentenceBand! * 0.30 + _writingTasksBand! * 0.70,
      );
    }
    // If Build a Sentence has too few items to score, do not fabricate a blend.
    return null;
  }

  double? get _combinedSpeakingBand {
    final lrValid = _isValidBand(_listenRepeatBand);
    final ivValid = _isValidBand(_interviewBand);
    if (!lrValid || !ivValid) return null;
    return ToeflScoreScale.roundToHalf(
      _listenRepeatBand! * 0.35 + _interviewBand! * 0.65,
    );
  }

  bool get _allDone =>
      _readingBand != null &&
      _listeningBand != null &&
      _buildSentenceBand != null &&
      _writingTasksBand != null &&
      _listenRepeatBand != null &&
      _interviewBand != null;

  bool get _isOverallEstimable =>
      _isValidBand(_readingBand) &&
      _isValidBand(_listeningBand) &&
      _isValidBand(_combinedWritingBand) &&
      _isValidBand(_combinedSpeakingBand);

  double? get _overallBand {
    if (!_isOverallEstimable) return null;
    return ToeflScoreScale.roundToHalf(
      (_readingBand! +
              _listeningBand! +
              _combinedWritingBand! +
              _combinedSpeakingBand!) /
          4.0,
    );
  }

  Future<void> _runStep(int step) async {
    Widget page;
    switch (step) {
      case 0:
        page = const Reading2026Page(returnBandOnFinish: true);
        break;
      case 1:
        page = const Listening2026Page(
          returnBandOnFinish: true,
          strictExamMode: true,
        );
        break;
      case 2:
        page = const Reflexes2026Page(
          initialTab: 0,
          returnBandOnFinish: true,
          examItemCount: 8,
        );
        break;
      case 3:
        page = const Writing2026Page(
          initialTask: 0,
          returnBandOnFinish: true,
          fullSequence: true,
        );
        break;
      case 4:
        page = const Reflexes2026Page(
          initialTab: 2,
          returnBandOnFinish: true,
          examItemCount: 7,
        );
        break;
      default:
        page = const Speaking2026Page(
          returnBandOnFinish: true,
          strictExamMode: true,
        );
    }

    _runStartedAt ??= DateTime.now();
    final result = await Navigator.push<double>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (step == 0) _readingBand = result;
      if (step == 1) _listeningBand = result;
      if (step == 2) _buildSentenceBand = result;
      if (step == 3) _writingTasksBand = result;
      if (step == 4) _listenRepeatBand = result;
      if (step == 5) _interviewBand = result;
    });

    if (_allDone && !_savedCurrentRun && _isOverallEstimable) {
      _savedCurrentRun = true;
      final w = _combinedWritingBand!;
      final s = _combinedSpeakingBand!;
      final overall = _overallBand!;
      final elapsedMin = _runStartedAt == null
          ? 35
          : DateTime.now().difference(_runStartedAt!).inMinutes.clamp(5, 140);
      final repo = StudyRepository.instance;
      await repo.setSkillBand('writing', w);
      await repo.setSkillBand('speaking', s);
      await repo.recordExamSimulation(
        readingBand: _readingBand!,
        listeningBand: _listeningBand!,
        writingBand: w,
        speakingBand: s,
        overallBand: overall,
        strictMode: true,
        durationMinutes: elapsedMin,
      );
      await repo.logStudySession(
        skill: 'reading',
        topic: 'Simulation Complète TOEFL iBT 2026 (${ToeflScoreScale.formatBand(overall)}/6)',
        durationMinutes: elapsedMin,
        scorePercent: ((overall / 6.0) * 100).round(),
      );
      await LearnerAnalystService.instance.analyzeLearner(persist: true);
      await _loadMeta();
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final sections = [
      (
        0,
        '1. Reading (Adaptatif 2 étapes)',
        'Complete the Words · Daily Life · Academic Passage',
        Icons.menu_book_rounded,
        HexColor('#6A5AE0'),
        _readingBand,
      ),
      (
        1,
        '2. Listening (12 audios · 1 écoute)',
        'Multi-accents US/UK/AU · Chrono strict · 2 étapes',
        Icons.headphones_rounded,
        HexColor('#FB8A00'),
        _listeningBand,
      ),
      (
        2,
        '3a. Writing · Build a Sentence (8 items)',
        'Réflexes syntaxiques officiels Writing 2026',
        Icons.bolt_rounded,
        HexColor('#FD7366'),
        _buildSentenceBand,
      ),
      (
        3,
        '3b. Writing · Email + Academic Discussion',
        'Séquence complète chronométrée · Grille 4 critères',
        Icons.edit_note_rounded,
        HexColor('#E64A19'),
        _writingTasksBand,
      ),
      (
        4,
        '4a. Speaking · Listen and Repeat (7 phrases ETS)',
        '7 phrases progressives sans texte + répétition fidèle',
        Icons.record_voice_over_rounded,
        HexColor('#24CE85'),
        _listenRepeatBand,
      ),
      (
        5,
        '4b. Speaking · Take an Interview (Audio IA)',
        'Enregistrement voix .m4a + analyse acoustique Gemini',
        Icons.mic_rounded,
        const Color(0xFF00897B),
        _interviewBand,
      ),
    ];

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Simulation Complète 2026',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Concevoir un nouvel examen (Exam Designer)',
            icon: _designing
                ? MyToeflInlineLoader(size: 18, color: primary)
                : Icon(Icons.auto_awesome_rounded, color: primary),
            onPressed: _designing ? null : _designCustomExam,
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_allDone)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 20),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [HexColor(mariner800), HexColor(mariner600)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'ESTIMATION PÉDAGOGIQUE TOEFL iBT 2026',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Estimation MYTOEFL — non officielle ETS',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_overallBand != null) ...[
                        Text(
                          '${ToeflScoreScale.formatBand(_overallBand!)} / 6',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 46,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'CECRL : ${ToeflScoreScale.cefrForBand(_overallBand!)}  •  ≈ ${ToeflScoreScale.comparable120(_overallBand!)} / 120',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _overallBand! >= _targetBand
                                ? '🎉 Objectif (${ToeflScoreScale.formatBand(_targetBand)}/6) atteint sur cette simulation ! Enregistrée dans ton historique Readiness.'
                                : 'Objectif : ${ToeflScoreScale.formatBand(_targetBand)}/6 — simulation enregistrée dans ton suivi de maturité examen.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ] else ...[
                        const Text(
                          'Score /6 non estimable',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'Au moins un bloc comporte trop peu d\'items ou aucune analyse audio. Aucun score global /6 n\'est fabriqué.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: HexColor(mariner50),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: HexColor(mariner200)),
                  ),
                  child: Text(
                    'Enchaîne les 6 blocs officiels du TOEFL iBT 2026 (y compris Build a Sentence, Email + Discussion, Listen & Repeat et Interview audio) pour enregistrer une simulation stricte dans ton score de maturité examen (estimation pédagogique MYTOEFL, non officielle ETS).',
                    style: TextStyle(
                        fontSize: 13,
                        color: HexColor(mariner900),
                        height: 1.4),
                  ),
                ),

              ...sections.map((s) {
                final (step, title, sub, icon, color, band) = s;
                final done = band != null;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: done ? HexColor('#F2FBF4') : Colors.white,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: done ? HexColor(softGreen) : HexColor(neutral40),
                      width: 1.3,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(icon, color: color, size: 21),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              sub,
                              style: TextStyle(
                                  fontSize: 11.8, color: HexColor(neutral60)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (done)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              band > 0
                                  ? '${ToeflScoreScale.formatBand(band)}/6'
                                  : (band == ExamScoreEstimator.noRecordingSentinel
                                      ? 'Aucune note'
                                      : 'Non estimable'),
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: band > 0 ? 15.5 : 12,
                                color: band > 0
                                    ? HexColor(colorSuccess)
                                    : const Color(0xFFE65100),
                              ),
                            ),
                            Text(
                              band > 0
                                  ? ToeflScoreScale.cefrForBand(band)
                                  : (band == ExamScoreEstimator.noRecordingSentinel
                                      ? '0 enregistrement'
                                      : 'Trop peu d\'items'),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: HexColor(neutral60),
                              ),
                            ),
                          ],
                        )
                      else
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 13, vertical: 8),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () => _runStep(step),
                          child: const Text(
                            'Lancer',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                );
              }),

              if (_history.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Historique de tes simulations strictes (${_history.length})',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: HexColor(neutral90),
                  ),
                ),
                const SizedBox(height: 8),
                ..._history.map((h) {
                  final date = h.createdAt.length >= 10
                      ? h.createdAt.substring(0, 10)
                      : h.createdAt;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: HexColor(neutral20),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Text(
                          '${ToeflScoreScale.formatBand(h.overallBand)}/6',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'R:${ToeflScoreScale.formatBand(h.readingBand)} · L:${ToeflScoreScale.formatBand(h.listeningBand)} · W:${ToeflScoreScale.formatBand(h.writingBand)} · S:${ToeflScoreScale.formatBand(h.speakingBand)}',
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          date,
                          style: TextStyle(
                              fontSize: 11.5, color: HexColor(neutral60)),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
