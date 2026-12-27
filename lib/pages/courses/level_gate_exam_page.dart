import 'dart:math';

import 'package:flutter/material.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/pages/courses/courses_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Phase 2: Level-Gate Certification Exam (Pré-A1→A1, A1→A2, A2→B1, B1→B2, B2→C1).
/// Draws 8 varied questions from all lessons of the current CEFR tier; passing
/// at >= 75% officially upgrades the learner's profile level and regenerates
/// the daily adaptive plan.
class LevelGateExamPage extends StatefulWidget {
  const LevelGateExamPage({
    super.key,
    required this.currentLevel,
    required this.lessonsForLevel,
  });

  final String currentLevel;
  final List<CourseLesson> lessonsForLevel;

  static String? nextLevelFor(String current) {
    return switch (current) {
      'Pré-A1' => 'A1',
      'A1' => 'A2',
      'A2' => 'B1',
      'B1' => 'B2',
      'B2' => 'C1',
      _ => null,
    };
  }

  @override
  State<LevelGateExamPage> createState() => _LevelGateExamPageState();
}

class _LevelGateExamPageState extends State<LevelGateExamPage> {
  final _rng = Random();
  late List<({CourseQuizQuestion q, String lessonTitle, String skill})> _items;
  int _idx = 0;
  int _correct = 0;
  String? _selected;
  bool _finished = false;
  bool _promoted = false;

  @override
  void initState() {
    super.initState();
    final pool = <({CourseQuizQuestion q, String lessonTitle, String skill})>[];
    for (final l in widget.lessonsForLevel) {
      for (final q in l.quiz) {
        pool.add((q: q, lessonTitle: l.title, skill: l.skill));
      }
    }
    pool.shuffle(_rng);
    _items = pool.take(8).toList();
  }

  Future<void> _select(String choice) async {
    if (_selected != null) return;
    final current = _items[_idx];
    final ok = choice == current.q.answer;
    setState(() {
      _selected = choice;
      if (ok) _correct++;
    });

    if (!ok) {
      await StudyRepository.instance.recordMistake(
        skill: current.skill,
        topic: 'Examen ${widget.currentLevel} — ${current.lessonTitle}',
        question: current.q.question,
        userAnswer: choice,
        correctAnswer: current.q.answer,
        explanation: current.q.explanation,
      );
    }
  }

  Future<void> _next() async {
    if (_idx + 1 < _items.length) {
      setState(() {
        _idx++;
        _selected = null;
      });
      return;
    }

    final total = _items.length;
    final pct = total == 0 ? 0 : ((_correct / total) * 100).round();
    final passed = pct >= 75;
    final nextLvl = LevelGateExamPage.nextLevelFor(widget.currentLevel);

    final repo = StudyRepository.instance;
    await repo.logStudySession(
      skill: 'writing',
      topic: 'Examen de passage ${widget.currentLevel} → ${nextLvl ?? "C1"}',
      durationMinutes: 10,
      scorePercent: pct,
    );

    if (passed && nextLvl != null) {
      final profile = await repo.getProfile();
      const order = {'Pré-A1': 0, 'A1': 1, 'A2': 2, 'B1': 3, 'B2': 4, 'C1': 5};
      if ((order[nextLvl] ?? 0) > (order[profile.level] ?? 0)) {
        final floorBand = switch (nextLvl) {
          'A1' => 1.5,
          'A2' => 2.0,
          'B1' => 3.0,
          'B2' => 4.0,
          'C1' => 5.0,
          _ => profile.overallScore,
        };
        await repo.saveProfile(profile.copyWith(
          level: nextLvl,
          readingScore: max(profile.readingScore, floorBand),
          listeningScore: max(profile.listeningScore, floorBand),
          writingScore: max(profile.writingScore, floorBand),
          speakingScore: max(profile.speakingScore, floorBand),
        ));
        await repo.getOrGenerateTodayPlan(forceRegenerate: true);
        _promoted = true;
      }
    }

    if (!mounted) return;
    setState(() => _finished = true);
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final nextLvl = LevelGateExamPage.nextLevelFor(widget.currentLevel);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: Text(
          'Examen ${widget.currentLevel} → ${nextLvl ?? "Maîtrise"}',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: _items.isEmpty
            ? const Center(child: Text('Pas assez de questions pour cet examen.'))
            : _finished
                ? _buildResult(primary, nextLvl)
                : _buildQuestion(primary),
      ),
    );
  }

  Widget _buildQuestion(Color primary) {
    final item = _items[_idx];
    final q = item.q;
    final isCorrect = _selected == q.answer;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Question ${_idx + 1} / ${_items.length} · Seuil de réussite : 75 %',
            style: TextStyle(fontWeight: FontWeight.w800, color: primary),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (_idx + 1) / _items.length,
              minHeight: 7,
              backgroundColor: HexColor(mariner100),
              valueColor: AlwaysStoppedAnimation(primary),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              q.question,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w700, height: 1.4),
            ),
          ),
          const SizedBox(height: 16),
          ...q.choices.map((c) {
            Color bg = Colors.white;
            Color border = HexColor(neutral40);
            if (_selected != null) {
              if (c == q.answer) {
                bg = const Color(0xFFE8F5E9);
                border = HexColor(colorSuccess);
              } else if (c == _selected) {
                bg = const Color(0xFFFFEBEE);
                border = HexColor(colorError);
              }
            }
            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _select(c),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: border, width: 1.5),
                  ),
                  child: Text(
                    c,
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            );
          }),
          if (_selected != null) ...[
            const SizedBox(height: 8),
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
                '${isCorrect ? "✅ Correct !" : "❌ Réponse : ${q.answer}"}\n${q.explanation}',
                style: const TextStyle(fontSize: 13.5, height: 1.4),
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
                ),
                onPressed: _next,
                child: Text(
                  _idx + 1 < _items.length
                      ? 'Question suivante'
                      : 'Voir mon résultat',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResult(Color primary, String? nextLvl) {
    final pct = ((_correct / _items.length) * 100).round();
    final passed = pct >= 75;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              passed ? Icons.workspace_premium_rounded : Icons.refresh_rounded,
              size: 66,
              color: passed ? const Color(0xFF2E7D32) : HexColor(colorWarning),
            ),
            const SizedBox(height: 12),
            Text(
              passed
                  ? (_promoted
                      ? 'Félicitations ! Niveau $nextLvl débloqué !'
                      : 'Palier ${widget.currentLevel} validé !')
                  : 'Palier non validé ($pct %)',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text(
              'Score : $_correct / ${_items.length} ($pct %) — Seuil : 75 %',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: primary),
            ),
            const SizedBox(height: 10),
            Text(
              passed
                  ? 'Ton profil et ton programme quotidien ont été mis à jour pour accompagner ta nouvelle étape (estimation pédagogique MYTOEFL).'
                  : 'Tes erreurs ont été enregistrées en révision espacée. Revois les leçons du palier puis retente l\'examen !',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: HexColor(neutral60)),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(context, passed),
                child: const Text('Retour aux cours',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
