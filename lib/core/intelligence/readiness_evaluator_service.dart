import 'dart:math';

import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';

class ExamSimulationRecord {
  final int? id;
  final double readingBand;
  final double listeningBand;
  final double writingBand;
  final double speakingBand;
  final double overallBand;
  final bool strictMode;
  final int durationMinutes;
  final String createdAt;

  const ExamSimulationRecord({
    this.id,
    required this.readingBand,
    required this.listeningBand,
    required this.writingBand,
    required this.speakingBand,
    required this.overallBand,
    required this.strictMode,
    required this.durationMinutes,
    required this.createdAt,
  });

  factory ExamSimulationRecord.fromMap(Map<String, dynamic> m) {
    return ExamSimulationRecord(
      id: (m['id'] as num?)?.toInt(),
      readingBand: (m['reading_band'] as num?)?.toDouble() ?? 3.0,
      listeningBand: (m['listening_band'] as num?)?.toDouble() ?? 3.0,
      writingBand: (m['writing_band'] as num?)?.toDouble() ?? 3.0,
      speakingBand: (m['speaking_band'] as num?)?.toDouble() ?? 3.0,
      overallBand: (m['overall_band'] as num?)?.toDouble() ?? 3.0,
      strictMode: ((m['strict_mode'] as num?)?.toInt() ?? 1) == 1,
      durationMinutes: (m['duration_minutes'] as num?)?.toInt() ?? 40,
      createdAt: (m['created_at'] as String?) ?? '',
    );
  }
}

class ReadinessChecklistItem {
  final String labelFr;
  final bool met;
  final String detailFr;

  const ReadinessChecklistItem({
    required this.labelFr,
    required this.met,
    required this.detailFr,
  });
}

class ExamReadinessReport {
  final String statusLabelFr; // Non prêt | En progression | Presque prêt | Prêt pour l'objectif
  final int readinessPercent; // 0..100
  final bool isReady;
  final String verdictFr;
  final List<ReadinessChecklistItem> checklist;
  final int completedSimulations;
  final double? recentStrictAverage;

  const ExamReadinessReport({
    required this.statusLabelFr,
    required this.readinessPercent,
    required this.isReady,
    required this.verdictFr,
    required this.checklist,
    required this.completedSimulations,
    this.recentStrictAverage,
  });
}

/// Phase 4: Objective Exam Readiness Gate.
/// Evaluates whether a candidate is genuinely ready for their target TOEFL iBT 2026
/// score based on strict simulations, balanced 4-skill floors, real practice volume,
/// and unresolved mistake backlog (never inflated by easy course quizzes).
class ReadinessEvaluatorService {
  ReadinessEvaluatorService._();
  static final ReadinessEvaluatorService instance =
      ReadinessEvaluatorService._();

  Future<ExamReadinessReport> evaluateReadiness() async {
    final repo = StudyRepository.instance;
    final profile = await repo.getProfile();
    final sims = await repo.getExamSimulations(limit: 10);
    final sessions = await repo.getRecentSessions(limit: 60);
    final activeMistakes = await repo.getActiveMistakeCount();

    return computeReadiness(
      profile: profile,
      simulations: sims,
      sessionCount: sessions.length,
      activeMistakeCount: activeMistakes,
    );
  }

  /// Pure deterministic calculator (unit-testable).
  static ExamReadinessReport computeReadiness({
    required LocalUserProfile profile,
    required List<ExamSimulationRecord> simulations,
    required int sessionCount,
    required int activeMistakeCount,
  }) {
    final target = profile.targetScore;
    final strictSims = simulations.where((s) => s.strictMode).toList();
    final recentTwo = strictSims.take(2).toList();
    final double? avgRecent = recentTwo.isEmpty
        ? null
        : recentTwo.map((s) => s.overallBand).reduce((a, b) => a + b) /
            recentTwo.length;

    // 1. Two strict full simulations averaging >= target (40 pts)
    final hasTwoSims = strictSims.length >= 2;
    final simsMeetTarget =
        hasTwoSims && avgRecent != null && avgRecent >= target;
    double score1 = 0;
    if (avgRecent != null) {
      final ratio = (avgRecent / max(1.0, target)).clamp(0.0, 1.0);
      score1 = ratio * (hasTwoSims ? 40.0 : 22.0);
    }

    // 2. Balanced 4-skill floor: no skill < target - 0.5 (25 pts)
    final minSkill = [
      profile.readingScore,
      profile.listeningScore,
      profile.writingScore,
      profile.speakingScore,
    ].reduce(min);
    final floorTarget = (target - 0.5).clamp(1.0, 6.0);
    final balancedOk = minSkill >= floorTarget;
    final score2 = ((minSkill / max(1.0, floorTarget)).clamp(0.0, 1.0)) * 25.0;

    // 3. Consistent practice volume: >= 10 real sessions (20 pts)
    final volumeOk = sessionCount >= 10;
    final score3 = (min(sessionCount, 10) / 10.0) * 20.0;

    // 4. Controlled mistake backlog: <= 5 unresolved mistakes (15 pts)
    final backlogOk = activeMistakeCount <= 5;
    final score4 = activeMistakeCount <= 5
        ? 15.0
        : (15.0 - (activeMistakeCount - 5) * 1.5).clamp(0.0, 15.0);

    final totalPct = (score1 + score2 + score3 + score4).round().clamp(0, 100);
    final isReady = simsMeetTarget && balancedOk && volumeOk && backlogOk;

    final String statusLabel;
    final String verdict;
    if (isReady) {
      statusLabel = 'Prêt pour l\'objectif';
      verdict =
          'Tes 2 dernières simulations strictes atteignent ${ToeflScoreScale.formatBand(target)}/6 avec un profil équilibré sur les 4 compétences (estimation pédagogique MYTOEFL).';
    } else if (totalPct >= 72) {
      statusLabel = 'Presque prêt';
      verdict = hasTwoSims
          ? 'Tu approches du score cible : renforce ta compétence la plus basse (${ToeflScoreScale.formatBand(minSkill)}/6) et valide une simulation complète.'
          : 'Bon niveau de pratique : valide au moins 2 simulations complètes en mode Examen strict pour confirmer ta maturité.';
    } else if (totalPct >= 40) {
      statusLabel = 'En progression';
      verdict =
          'Tu avances bien, mais l\'objectif ${ToeflScoreScale.formatBand(target)}/6 demande encore de consolider tes compétences faibles et ta régularité.';
    } else {
      statusLabel = 'Non prêt';
      verdict =
          'Poursuis d\'abord tes cours progressifs, ton entraînement quotidien et réalise une première simulation complète pour établir un repère fiable.';
    }

    return ExamReadinessReport(
      statusLabelFr: statusLabel,
      readinessPercent: totalPct,
      isReady: isReady,
      verdictFr: verdict,
      completedSimulations: strictSims.length,
      recentStrictAverage: avgRecent,
      checklist: [
        ReadinessChecklistItem(
          labelFr: '2 simulations complètes strictes ≥ ${ToeflScoreScale.formatBand(target)}/6',
          met: simsMeetTarget,
          detailFr: avgRecent == null
              ? '${strictSims.length}/2 simulation(s) effectuée(s)'
              : '${strictSims.length} simulation(s) · moyenne récente ${ToeflScoreScale.formatBand(avgRecent)}/6',
        ),
        ReadinessChecklistItem(
          labelFr: 'Équilibre 4 compétences (aucune < ${ToeflScoreScale.formatBand(floorTarget)}/6)',
          met: balancedOk,
          detailFr:
              'Compétence la plus basse : ${ToeflScoreScale.formatBand(minSkill)}/6',
        ),
        ReadinessChecklistItem(
          labelFr: 'Régularité (≥ 10 séances réelles)',
          met: volumeOk,
          detailFr: '$sessionCount séance(s) enregistrée(s)',
        ),
        ReadinessChecklistItem(
          labelFr: 'Erreurs actives maîtrisées (≤ 5 en attente)',
          met: backlogOk,
          detailFr: '$activeMistakeCount erreur(s) active(s) à consolider',
        ),
      ],
    );
  }
}
