import 'dart:math';

import 'package:flutter/material.dart';
import 'package:toefl/core/ai/coach_quick_sheet.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/resource_models.dart';
import 'package:toefl/core/resources/resource_rag_service.dart';
import 'package:toefl/pages/courses/courses_page.dart';
import 'package:toefl/pages/resources/resource_detail_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class LessonDetailPage extends StatefulWidget {
  const LessonDetailPage({super.key, required this.lesson});

  final CourseLesson lesson;

  @override
  State<LessonDetailPage> createState() => _LessonDetailPageState();
}

class _LessonDetailPageState extends State<LessonDetailPage> {
  final NaturalTtsService _tts = NaturalTtsService.instance;
  List<ResourceCitation> _relatedResources = [];
  bool _inGuidedPractice = false;
  bool _inQuiz = false;
  int _drillIndex = 0;
  final TextEditingController _drillController = TextEditingController();
  bool _drillChecked = false;
  bool _drillOk = false;
  int _qIndex = 0;
  String? _selectedChoice;
  bool _answered = false;
  int _correctCount = 0;
  bool _finished = false;
  final _rng = Random();
  late List<List<String>> _shuffledChoices;

  @override
  void initState() {
    super.initState();
    _shuffledChoices = widget.lesson.quiz
        .map((q) => List<String>.from(q.choices)..shuffle(_rng))
        .toList();
    _tts.ensureInitialized();
    _loadRelatedResources();
  }

  Future<void> _loadRelatedResources() async {
    final hits = await ResourceRagService.instance.retrieve(
      query: '${widget.lesson.title} ${widget.lesson.summary}',
      userLevel: widget.lesson.level,
      preferredCategory: widget.lesson.skill,
      usedIn: 'lesson',
      limit: 2,
      logUsage: false,
    );
    if (!mounted) return;
    setState(() => _relatedResources = hits);
  }

  @override
  void dispose() {
    _tts.stop();
    _drillController.dispose();
    super.dispose();
  }

  Future<void> _selectAnswer(String choice) async {
    if (_answered) return;
    final q = widget.lesson.quiz[_qIndex];
    final isCorrect = choice == q.answer;

    setState(() {
      _selectedChoice = choice;
      _answered = true;
      if (isCorrect) _correctCount++;
    });

    if (!isCorrect) {
      await StudyRepository.instance.recordMistake(
        skill: widget.lesson.skill,
        topic: widget.lesson.title,
        question: q.question,
        userAnswer: choice,
        correctAnswer: q.answer,
        explanation: q.explanation,
      );
    }
  }

  Future<void> _nextQuestion() async {
    if (_qIndex + 1 < widget.lesson.quiz.length) {
      setState(() {
        _qIndex++;
        _selectedChoice = null;
        _answered = false;
      });
    } else {
      final total = widget.lesson.quiz.length;
      final pct = total == 0 ? 100 : ((_correctCount / total) * 100).round();
      await StudyRepository.instance.saveCourseResult(
        courseId: widget.lesson.id,
        skill: widget.lesson.skill,
        title: widget.lesson.title,
        durationMinutes: widget.lesson.durationMin,
        scorePercent: pct,
      );
      if (!mounted) return;
      setState(() => _finished = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final lesson = widget.lesson;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: Text(
          '${lesson.level} • Cible ${ToeflScoreScale.formatBand(lesson.targetBand)}/6',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
      ),
      body: SafeArea(
        child: _finished
            ? _buildSummary(primary)
            : _inQuiz
                ? _buildQuiz(primary)
                : _inGuidedPractice
                    ? _buildGuidedPractice(primary)
                    : _buildLessonContent(primary),
      ),
    );
  }

  Widget _buildLessonContent(Color primary) {
    final lesson = widget.lesson;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            lesson.title,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: HexColor(mariner900),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            lesson.summary,
            style: TextStyle(fontSize: 14, color: HexColor(neutral60)),
          ),
          if (lesson.objectives.isNotEmpty ||
              lesson.prerequisites.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: HexColor(neutral20),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (lesson.objectives.isNotEmpty) ...[
                    Text(
                      '🎯 Objectifs',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: HexColor(neutral90),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ...lesson.objectives.map(
                      (o) => Text(
                        '• $o',
                        style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: HexColor(neutral70)),
                      ),
                    ),
                  ],
                  if (lesson.prerequisites.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Prérequis : ${lesson.prerequisites.join(" · ")}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                        color: HexColor(neutral60),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),

          // Rule card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '📘 Règle essentielle',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: HexColor(mariner900),
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  lesson.ruleFr,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: HexColor(neutral90),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Examples with TTS
          Text(
            '🗣️ Exemples naturels (clique 🔊 pour écouter)',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 8),
          ...lesson.examplesEn.map((ex) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: HexColor(neutral20),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        ex,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                          color: HexColor(neutral90),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.volume_up_rounded, color: primary),
                      onPressed: () {
                        final englishOnly = ex.split('(').first.trim();
                        _tts.speak(englishOnly);
                      },
                    ),
                  ],
                ),
              )),
          const SizedBox(height: 12),

          // TOEFL Trap card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: HexColor('#FFF8E1'),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: HexColor('#FFE082')),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '⚠️ Piège typique TOEFL 2026',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: HexColor('#E65100'),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  lesson.toeflTrap,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: HexColor(neutral90),
                  ),
                ),
              ],
            ),
          ),
          if (_relatedResources.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              '📚 Ressources validées associées',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90),
              ),
            ),
            const SizedBox(height: 8),
            ..._relatedResources.map(
              (r) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ResourceDetailPage(documentId: r.documentId),
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: HexColor(mariner50),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: HexColor(mariner200)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.library_books_rounded,
                            color: primary, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.title,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: HexColor(neutral90),
                                ),
                              ),
                              Text(
                                '${ResourceCategory.labelFr(r.category)} • ${r.cefrLevel}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: HexColor(neutral60),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: primary),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),

          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () {
                if (lesson.guidedPractice.isNotEmpty) {
                  setState(() {
                    _inGuidedPractice = true;
                    _drillIndex = 0;
                    _drillChecked = false;
                    _drillController.clear();
                  });
                } else if (lesson.quiz.isNotEmpty) {
                  setState(() => _inQuiz = true);
                } else {
                  StudyRepository.instance.saveCourseResult(
                    courseId: lesson.id,
                    skill: lesson.skill,
                    title: lesson.title,
                    durationMinutes: lesson.durationMin,
                    scorePercent: 100,
                  );
                  setState(() => _finished = true);
                }
              },
              icon: Icon(lesson.guidedPractice.isNotEmpty
                  ? Icons.edit_note_rounded
                  : (lesson.quiz.isNotEmpty
                      ? Icons.quiz_rounded
                      : Icons.check_circle_rounded)),
              label: Text(
                lesson.guidedPractice.isNotEmpty
                    ? 'Pratique guidée (${lesson.guidedPractice.length}) → Quiz (${lesson.quiz.length})'
                    : (lesson.quiz.isNotEmpty
                        ? 'Valider la leçon (${lesson.quiz.length} questions)'
                        : 'Marquer la fiche comme étudiée'),
                style:
                    const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuidedPractice(Color primary) {
    final drills = widget.lesson.guidedPractice;
    final drill = drills[_drillIndex];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: HexColor(mariner100),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Pratique guidée ${_drillIndex + 1} / ${drills.length}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: HexColor(mariner900),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  drill.promptFr,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700, height: 1.4),
                ),
                if (drill.hint.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '💡 Indice : ${drill.hint}',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontStyle: FontStyle.italic,
                        color: HexColor(neutral60)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _drillController,
            enabled: !_drillChecked,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: 'Ta réponse en anglais',
              filled: true,
              fillColor: HexColor(neutral20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (!_drillChecked)
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  final typed = _drillController.text.trim().toLowerCase();
                  final expected = drill.answer.trim().toLowerCase();
                  setState(() {
                    _drillChecked = true;
                    _drillOk = typed == expected;
                  });
                },
                child: const Text('Vérifier',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            )
          else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _drillOk
                    ? const Color(0xFFE8F5E9)
                    : const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _drillOk
                    ? '✅ Parfait ! Réponse attendue : "${drill.answer}".'
                    : '❌ Réponse attendue : "${drill.answer}". Retiens-la bien pour le quiz !',
                style: const TextStyle(fontSize: 13.5, height: 1.4),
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
                onPressed: () {
                  _drillController.clear();
                  if (_drillIndex + 1 < drills.length) {
                    setState(() {
                      _drillIndex++;
                      _drillChecked = false;
                    });
                  } else {
                    setState(() {
                      _inGuidedPractice = false;
                      _inQuiz = true;
                    });
                  }
                },
                child: Text(
                  _drillIndex + 1 < drills.length
                      ? 'Exercice suivant'
                      : 'Passer au Quiz (${widget.lesson.quiz.length} questions)',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuiz(Color primary) {
    final q = widget.lesson.quiz[_qIndex];
    final choices = _qIndex < _shuffledChoices.length
        ? _shuffledChoices[_qIndex]
        : q.choices;
    final total = widget.lesson.quiz.length;
    final isCorrect = _selectedChoice == q.answer;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Question ${_qIndex + 1} / $total',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: primary,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: (_qIndex + 1) / total,
              minHeight: 7,
              backgroundColor: HexColor(mariner100),
              valueColor: AlwaysStoppedAnimation(primary),
            ),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              q.question,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                height: 1.4,
                color: HexColor(neutral90),
              ),
            ),
          ),
          const SizedBox(height: 16),

          ...choices.map((choice) {
            Color borderColor = HexColor(neutral40);
            Color bg = Colors.white;
            if (_answered) {
              if (choice == q.answer) {
                borderColor = HexColor(colorSuccess);
                bg = HexColor('#E8F5E9');
              } else if (choice == _selectedChoice) {
                borderColor = HexColor(colorError);
                bg = HexColor('#FFEBEE');
              }
            }
            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _selectAnswer(choice),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor, width: 1.5),
                  ),
                  child: Text(
                    choice,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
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
                    isCorrect ? '✅ Exact !' : '❌ À retenir (ajouté à tes difficultés)',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: isCorrect
                          ? HexColor(colorSuccess)
                          : HexColor('#E65100'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    q.explanation,
                    style: TextStyle(fontSize: 13.5, height: 1.4),
                  ),
                  if (!isCorrect) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => showCoachExplanationSheet(
                        context,
                        topic: widget.lesson.title,
                        question: q.question,
                        userAnswer: _selectedChoice ?? '',
                        correctAnswer: q.answer,
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                      label: const Text('Demander au Coach IA'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _nextQuestion,
                child: Text(
                  _qIndex + 1 < total ? 'Question suivante' : 'Terminer la leçon',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummary(Color primary) {
    final total = widget.lesson.quiz.length;
    final pct = total == 0 ? 100 : ((_correctCount / total) * 100).round();
    final passed = pct >= 66;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              passed ? Icons.emoji_events_rounded : Icons.refresh_rounded,
              size: 64,
              color: passed ? HexColor(colorSuccess) : HexColor(colorWarning),
            ),
            const SizedBox(height: 14),
            Text(
              passed ? 'Leçon validée !' : 'Continue, tu progresses !',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: HexColor(neutral90),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Score : $_correctCount / $total ($pct %)',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              pct == 100
                  ? 'Sans faute ! Ta maîtrise a été enregistrée dans SQLite.'
                  : 'Tes erreurs ont été enregistrées dans ton module d\'exercices adaptatifs pour révision espacée.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: HexColor(neutral60)),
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
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => Navigator.pop(context),
                child: const Text(
                  'Retour aux cours',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
