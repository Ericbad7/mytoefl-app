import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/intelligence/content_designer_service.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/pages/courses/graded_vocab_page.dart';
import 'package:toefl/pages/courses/lesson_detail_page.dart';
import 'package:toefl/pages/courses/level_gate_exam_page.dart';
import 'package:toefl/pages/courses/phonetics_lab_page.dart';
import 'package:toefl/pages/intelligence/review_queue_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class GuidedPracticeDrill {
  final String promptFr;
  final String hint;
  final String answer;

  const GuidedPracticeDrill({
    required this.promptFr,
    required this.hint,
    required this.answer,
  });

  factory GuidedPracticeDrill.fromJson(Map<String, dynamic> json) {
    return GuidedPracticeDrill(
      promptFr: (json['prompt_fr'] as String?) ?? '',
      hint: (json['hint'] as String?) ?? '',
      answer: (json['answer'] as String?) ?? '',
    );
  }
}

class CourseLesson {
  final String id;
  final int unitOrder;
  final String level;
  final double targetBand;
  final String skill;
  final String title;
  final int durationMin;
  final String summary;
  final List<String> objectives;
  final List<String> prerequisites;
  final String ruleFr;
  final List<String> examplesEn;
  final String toeflTrap;
  final List<GuidedPracticeDrill> guidedPractice;
  final List<CourseQuizQuestion> quiz;
  final bool isGenerated;

  const CourseLesson({
    required this.id,
    this.unitOrder = 99,
    required this.level,
    required this.targetBand,
    required this.skill,
    required this.title,
    required this.durationMin,
    required this.summary,
    this.objectives = const [],
    this.prerequisites = const [],
    required this.ruleFr,
    required this.examplesEn,
    required this.toeflTrap,
    this.guidedPractice = const [],
    required this.quiz,
    this.isGenerated = false,
  });

  factory CourseLesson.fromJson(Map<String, dynamic> json) {
    return CourseLesson(
      id: (json['id'] as String?) ?? '',
      unitOrder: (json['unit_order'] as num?)?.toInt() ?? 99,
      level: (json['level'] as String?) ?? 'B1',
      targetBand: (json['target_band'] as num?)?.toDouble() ?? 4.5,
      skill: (json['skill'] as String?) ?? 'writing',
      title: (json['title'] as String?) ?? '',
      durationMin: (json['duration_min'] as num?)?.toInt() ?? 8,
      summary: (json['summary'] as String?) ?? '',
      objectives: (json['objectives'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      prerequisites: (json['prerequisites'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      ruleFr: (json['rule_fr'] as String?) ?? '',
      examplesEn:
          (json['examples_en'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      toeflTrap: (json['toefl_trap'] as String?) ?? '',
      guidedPractice: (json['guided_practice'] as List? ?? const [])
          .map((e) => GuidedPracticeDrill.fromJson(e as Map<String, dynamic>))
          .toList(),
      quiz: (json['quiz'] as List? ?? const [])
          .map((e) => CourseQuizQuestion.fromJson(e as Map<String, dynamic>))
          .toList(),
      isGenerated: json['is_generated'] == true,
    );
  }
}

class CourseQuizQuestion {
  final String question;
  final List<String> choices;
  final String answer;
  final String explanation;

  const CourseQuizQuestion({
    required this.question,
    required this.choices,
    required this.answer,
    required this.explanation,
  });

  factory CourseQuizQuestion.fromJson(Map<String, dynamic> json) {
    return CourseQuizQuestion(
      question: json['question'] as String,
      choices: (json['choices'] as List).map((e) => e.toString()).toList(),
      answer: json['answer'] as String,
      explanation: json['explanation'] as String,
    );
  }
}

class CoursesPage extends StatefulWidget {
  const CoursesPage({super.key});

  @override
  State<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends State<CoursesPage> {
  final _repo = StudyRepository.instance;
  List<CourseLesson> _allLessons = [];
  Map<String, int> _bestScores = {};
  String _selectedLevel = 'TOUS';
  String _userLevel = 'B1';
  int _pendingReviewCount = 0;
  bool _loading = true;
  bool _designing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final foundationRaw =
        await rootBundle.loadString('assets/json/curriculum_pre_a1_a2.json');
    final foundationLessons = (json.decode(foundationRaw) as List)
        .map((e) => CourseLesson.fromJson(e as Map<String, dynamic>))
        .toList();

    final raw = await rootBundle.loadString('assets/json/courses_2026.json');
    final staticLessons = (json.decode(raw) as List)
        .map((e) => CourseLesson.fromJson(e as Map<String, dynamic>))
        .toList();
    final generatedRaw =
        await IntelligenceRepository.instance.getApprovedGeneratedCourses();
    final generatedLessons = generatedRaw.map(CourseLesson.fromJson).toList();
    final pendingCount =
        await IntelligenceRepository.instance.getPendingReviewCount();

    final scores = await _repo.getCourseBestScores();
    final profile = await _repo.getProfile();

    if (!mounted) return;
    setState(() {
      _allLessons = [
        ...foundationLessons,
        ...staticLessons,
        ...generatedLessons,
      ];
      _bestScores = scores;
      _userLevel = profile.level;
      _pendingReviewCount = pendingCount;
      _loading = false;
    });
  }

  Future<void> _designNewCourse() async {
    setState(() => _designing = true);
    final report =
        await ContentDesignerService.instance.designTargetedCourse();
    await _load();
    if (!mounted) return;
    setState(() => _designing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(report.message),
        behavior: SnackBarBehavior.floating,
        action: report.ok
            ? SnackBarAction(
                label: 'Valider',
                onPressed: _openReviewQueue,
              )
            : null,
      ),
    );
  }

  Future<void> _openReviewQueue() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ReviewQueuePage()),
    );
    if (mounted) await _load();
  }

  Color _levelColor(String level) {
    switch (level) {
      case 'Pré-A1':
        return const Color(0xFF00897B);
      case 'A1':
        return const Color(0xFF2E7D32);
      case 'A2':
        return const Color(0xFF0277BD);
      case 'C1':
        return HexColor('#6A5AE0');
      case 'B2':
        return HexColor('#FB8A00');
      default:
        return HexColor(mariner700);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final filtered = _selectedLevel == 'TOUS'
        ? _allLessons
        : _allLessons.where((l) => l.level == _selectedLevel).toList();
    final completedCount =
        _bestScores.values.where((score) => score >= 66).length;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Cours Progressifs 2026',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Progress banner
                Container(
                  margin: const EdgeInsets.fromLTRB(18, 6, 18, 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: HexColor(mariner50),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: HexColor(mariner200)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.school_rounded, color: primary, size: 28),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$completedCount / ${_allLessons.length} leçons validées',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: HexColor(mariner900),
                              ),
                            ),
                            Text(
                              'Ton niveau actuel : $_userLevel • Content Designer actif',
                              style: TextStyle(
                                fontSize: 12,
                                color: HexColor(neutral60),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Content Designer Action Bar (Phase 2)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _designing ? null : _designNewCourse,
                          icon: _designing
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.auto_awesome_rounded,
                                  size: 17),
                          label: Text(
                            _designing
                                ? 'Conception & contrôle...'
                                : 'Concevoir un cours ciblé',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _openReviewQueue,
                        icon: Icon(Icons.verified_user_rounded,
                            size: 17, color: primary),
                        label: Text(
                          'Valider ($_pendingReviewCount)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Quick foundation labs (Phonetics + Graded Vocab A1–C1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 9),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const PhoneticsLabPage()),
                          ),
                          icon: const Icon(Icons.hearing_rounded,
                              size: 17, color: Color(0xFF00897B)),
                          label: const Text(
                            'Sons & Phonétique',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF00897B),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 9),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const GradedVocabPage()),
                          ),
                          icon: Icon(Icons.style_rounded,
                              size: 17, color: primary),
                          label: Text(
                            'Vocabulaire SRS',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: primary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Level filter chips (Pré-A1 → C1, zero empty filters!)
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    children: [
                      'TOUS',
                      'Pré-A1',
                      'A1',
                      'A2',
                      'B1',
                      'B2',
                      'C1',
                    ].map((lvl) {
                      final sel = _selectedLevel == lvl;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            lvl,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: sel ? Colors.white : HexColor(neutral90),
                            ),
                          ),
                          selected: sel,
                          selectedColor: primary,
                          backgroundColor: HexColor(neutral20),
                          onSelected: (_) =>
                              setState(() => _selectedLevel = lvl),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                if (_selectedLevel != 'TOUS' &&
                    LevelGateExamPage.nextLevelFor(_selectedLevel) != null &&
                    filtered.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 2),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _levelColor(_selectedLevel),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          final passed = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => LevelGateExamPage(
                                currentLevel: _selectedLevel,
                                lessonsForLevel: filtered,
                              ),
                            ),
                          );
                          if (passed == true && mounted) _load();
                        },
                        icon: const Icon(Icons.workspace_premium_rounded,
                            size: 18),
                        label: Text(
                          'Examen de passage $_selectedLevel → ${LevelGateExamPage.nextLevelFor(_selectedLevel)} (75 % requis)',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),

                // Lesson list
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final lesson = filtered[index];
                      final best = _bestScores[lesson.id];
                      final done = (best ?? 0) >= 66;
                      final lvlColor = _levelColor(lesson.level);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(15),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    LessonDetailPage(lesson: lesson),
                              ),
                            );
                            if (mounted) _load();
                          },
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: done ? HexColor('#F2FBF4') : Colors.white,
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: done
                                    ? HexColor(softGreen)
                                    : HexColor(neutral40),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: lvlColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    lesson.level == 'Pré-A1'
                                        ? 'P-A1'
                                        : lesson.level,
                                    style: TextStyle(
                                      color: lvlColor,
                                      fontWeight: FontWeight.w900,
                                      fontSize:
                                          lesson.level == 'Pré-A1' ? 12 : 15,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        lesson.title,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14.5,
                                          color: HexColor(neutral90),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        lesson.summary,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: HexColor(neutral60),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Text(
                                            '${lesson.durationMin} min • Cible ${ToeflScoreScale.formatBand(lesson.targetBand)}/6',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: lvlColor,
                                            ),
                                          ),
                                          if (best != null) ...[
                                            const SizedBox(width: 10),
                                            Text(
                                              'Meilleur : $best%',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: HexColor(colorSuccess),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  done
                                      ? Icons.check_circle_rounded
                                      : Icons.chevron_right_rounded,
                                  color: done
                                      ? HexColor(colorSuccess)
                                      : HexColor(neutral60),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
