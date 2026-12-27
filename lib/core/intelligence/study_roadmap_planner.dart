import 'package:toefl/core/local/local_models.dart';

class StudyRoadmapPhase {
  final String code; // foundations | consolidation | intensive | taper
  final String titleFr;
  final String badgeFr;
  final String guidanceFr;
  final int daysRemaining;
  final bool prioritizeSimulations;
  final bool prioritizeLightReview;
  final int recommendedMocksPerWeek;

  const StudyRoadmapPhase({
    required this.code,
    required this.titleFr,
    required this.badgeFr,
    required this.guidanceFr,
    required this.daysRemaining,
    required this.prioritizeSimulations,
    required this.prioritizeLightReview,
    required this.recommendedMocksPerWeek,
  });
}

/// Phase 4: Exam-date-driven macro roadmap planner (J-XX backward pacing).
/// Adapts training phase, mock frequency & daily plan emphasis to the learner's
/// CEFR level, score gap, and exact remaining days until exam day.
class StudyRoadmapPlanner {
  const StudyRoadmapPlanner._();

  static StudyRoadmapPhase computePhase({
    required LocalUserProfile profile,
    DateTime? examDate,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final hasDate = examDate != null;
    final days = examDate == null
        ? 60
        : examDate.difference(today).inDays.clamp(0, 730);
    final jSuffix = hasDate ? ' (J-$days)' : '';
    final gap = (profile.targetScore - profile.overallScore).clamp(0.0, 5.0);
    final isBeginner =
        profile.level == 'Pré-A1' || profile.level == 'A1' || profile.level == 'A2';

    if (hasDate && days <= 7) {
      return StudyRoadmapPhase(
        code: 'taper',
        titleFr: 'Phase 4 · Affûtage final$jSuffix',
        badgeFr: 'Dernière ligne droite',
        guidanceFr:
            'Évite le surmenage : privilégie la révision espacée de tes erreurs clés, 1 mini-simulation chronométrée et le repos avant le jour J.',
        daysRemaining: days,
        prioritizeSimulations: false,
        prioritizeLightReview: true,
        recommendedMocksPerWeek: 1,
      );
    }

    if (hasDate && days <= 30 && !isBeginner) {
      return StudyRoadmapPhase(
        code: 'intensive',
        titleFr: 'Phase 3 · Simulations intensives$jSuffix',
        badgeFr: 'Sprint Examen',
        guidanceFr:
            'Écart restant : ${gap.toStringAsFixed(1)} pt/6. Enchaîne des simulations TOEFL 2026 en mode Examen strict (écoute unique + chrono) et corrige immédiatement tes lacunes.',
        daysRemaining: days,
        prioritizeSimulations: true,
        prioritizeLightReview: false,
        recommendedMocksPerWeek: 2,
      );
    }

    if (isBeginner || (hasDate && days > 60)) {
      return StudyRoadmapPhase(
        code: 'foundations',
        titleFr: isBeginner
            ? 'Phase 1 · Fondations ${profile.level} → B1$jSuffix'
            : 'Phase 1 · Socle & Méthode$jSuffix',
        badgeFr: 'Construction',
        guidanceFr: isBeginner
            ? 'Consolide d\'abord phonétique, vocabulaire gradué et grammaire de base avant de passer aux simulations chronométrées.'
            : 'Bâtis des automatismes solides sur tes compétences faibles (cours + réflexes + vocabulaire) avec 1 diagnostic toutes les 2 semaines.',
        daysRemaining: days,
        prioritizeSimulations: false,
        prioritizeLightReview: false,
        recommendedMocksPerWeek: isBeginner ? 0 : 1,
      );
    }

    return StudyRoadmapPhase(
      code: 'consolidation',
      titleFr: 'Phase 2 · Consolidation ciblée$jSuffix',
      badgeFr: 'Montée en puissance',
      guidanceFr:
          'Alterne leçons ciblées sur tes axes faibles, tâches TOEFL 2026 chronométrées et 1 simulation complète par semaine.',
      daysRemaining: days,
      prioritizeSimulations: false,
      prioritizeLightReview: false,
      recommendedMocksPerWeek: 1,
    );
  }
}
