import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';

/// Specialist #1 (Learner Analyst) running 100% locally in SQLite v7.
/// Evaluates the learner's 6 domains × 24 subskills from real sessions,
/// mistakes, course results, and band scores, then produces prioritized
/// pedagogical recommendations.
class LearnerAnalystService {
  LearnerAnalystService._();
  static final LearnerAnalystService instance = LearnerAnalystService._();

  final _intelRepo = IntelligenceRepository.instance;
  final _studyRepo = StudyRepository.instance;

  static double _bandToPct(double band) {
    // 1.0 -> 15%, 3.0 (B1) -> 50%, 4.0 (B2) -> 67%, 5.0 (C1) -> 83%, 6.0 -> 96%
    return ((band - 1.0) / 5.0 * 81.0 + 15.0).clamp(15.0, 96.0);
  }

  static double _cefrDifficultyOffset(String userLevel, String subskillCefr) {
    const order = {'Pré-A1': 0, 'A1': 1, 'A2': 2, 'B1': 3, 'B2': 4, 'C1': 5};
    final u = order[userLevel] ?? 3;
    final s = order[subskillCefr] ?? 3;
    final diff = s - u;
    if (diff >= 2) return -14.0;
    if (diff == 1) return -7.0;
    if (diff <= -1) return 6.0;
    return 0.0;
  }

  /// Maps any session topic or mistake topic/skill to the closest subskill key.
  static String inferSubskillKey(String skill, String topic) {
    final lower = '${skill.toLowerCase()} ${topic.toLowerCase()}';
    if (lower.contains('phonét') || lower.contains('phonet') || lower.contains('paires minimales') || lower.contains('alphabet')) {
      return 'pre_a1_phonetics';
    }
    if (lower.contains('verbe be') || lower.contains('do / does') || lower.contains('present simple') || lower.contains('have / has')) {
      return 'a1_be_have_svo';
    }
    if (lower.contains('vocabulaire gradué') || lower.contains('articles (a / an') || lower.contains('at, on, in')) {
      return 'a1_daily_vocab';
    }
    if (lower.contains('past simple :') || lower.contains('going to') || lower.contains('comparatif')) {
      return 'a2_past_future_tenses';
    }
    if (lower.contains('modaux') || lower.contains('quantifieur')) {
      return 'a2_daily_dialogues';
    }
    if (lower.contains('paragraphe clair')) {
      return 'a2_short_paragraphs';
    }
    if (lower.contains('complete the words') || lower.contains('c-test')) {
      return 'complete_the_words';
    }
    if (lower.contains('daily life')) return 'daily_life_scanning';
    if (lower.contains('inference') || lower.contains('rhetor')) {
      return 'inference_rhetoric';
    }
    if (lower.contains('reading')) return 'academic_main_idea';

    if (lower.contains('choose a response') || lower.contains('response')) {
      return 'choose_response';
    }
    if (lower.contains('announcement')) return 'campus_announcement';
    if (lower.contains('conversation')) return 'academic_conversation';
    if (lower.contains('listening') || lower.contains('lecture') || lower.contains('talk')) {
      return 'lecture_note_taking';
    }

    if (lower.contains('since') || lower.contains('for') || lower.contains('present perfect') || lower.contains('past') || lower.contains('temps')) {
      return 'tenses_aspect';
    }
    if (lower.contains('despite') || lower.contains('although') || lower.contains('however') || lower.contains('connecteur') || lower.contains('connector')) {
      return 'coherence_connectors';
    }
    if (lower.contains('inversion') || lower.contains('not only')) {
      return 'c1_inversion_clauses';
    }
    if (lower.contains('svo') || lower.contains('ordre') || lower.contains('adverb')) {
      return 'word_order_syntax';
    }
    if (lower.contains('preposition') || lower.contains('indénombrable') || lower.contains('information') || lower.contains('depend')) {
      return 'prepositions_collocations';
    }

    if (lower.contains('build a sentence') || lower.contains('scrambled_sentence') || lower.contains('réflexe')) {
      return 'build_a_sentence';
    }
    if (lower.contains('email')) return 'write_an_email';
    if (lower.contains('discussion') || lower.contains('essay') || lower.contains('writing')) {
      return 'academic_discussion';
    }

    if (lower.contains('repeat') || lower.contains('shadow')) {
      return 'listen_and_repeat';
    }
    if (lower.contains('prononciation') || lower.contains('pronunciation')) {
      return 'pronunciation_rhythm';
    }
    if (lower.contains('interview') || lower.contains('speaking')) {
      return 'interview_fluency';
    }

    if (lower.contains('synonym') || lower.contains('pairing')) {
      return 'synonyms_paraphrase';
    }
    if (lower.contains('faux ami') || lower.contains('false friend')) {
      return 'french_false_friends';
    }
    if (lower.contains('vocab') || lower.contains('word')) {
      return 'academic_word_list';
    }

    switch (skill.toLowerCase()) {
      case 'reading':
        return 'academic_main_idea';
      case 'listening':
        return 'lecture_note_taking';
      case 'writing':
        return 'build_a_sentence';
      case 'speaking':
        return 'interview_fluency';
      case 'vocabulary':
        return 'academic_word_list';
      default:
        return 'tenses_aspect';
    }
  }

  /// Recomputes and persists the learner's 6-domain × 24-subskill mastery profile
  /// and personalized recommendations from real SQLite learning history.
  Future<MasteryProfileSnapshot> analyzeLearner({bool persist = true}) async {
    final profile = await _studyRepo.getProfile();
    final sessions = await _studyRepo.getRecentSessions(limit: 80);
    final pendingMistakes =
        await _studyRepo.getPendingMistakes(limit: 100, includeFuture: true);
    final existingRows = await _intelRepo.getAllSubskills();
    final existingByKey = {for (final r in existingRows) r.subskillKey: r};

    // Baseline per domain derived from profile /6 bands
    final domainBaselines = <String, double>{
      MasteryDomain.reading: _bandToPct(profile.readingScore),
      MasteryDomain.listening: _bandToPct(profile.listeningScore),
      MasteryDomain.writing: _bandToPct(profile.writingScore),
      MasteryDomain.speaking: _bandToPct(profile.speakingScore),
      MasteryDomain.grammar:
          _bandToPct((profile.writingScore + profile.readingScore) / 2.0),
      MasteryDomain.vocabulary:
          _bandToPct((profile.readingScore + profile.listeningScore) / 2.0),
    };

    // Aggregate session scores & mistake penalties per subskill
    final sessionScores = <String, List<int>>{};
    final lastDates = <String, String>{};
    for (final s in sessions) {
      final key = inferSubskillKey(s.skill, s.topic);
      sessionScores.putIfAbsent(key, () => []).add(s.scorePercent);
      lastDates.putIfAbsent(key, () => s.createdAt);
    }

    final mistakePenalties = <String, int>{};
    for (final m in pendingMistakes) {
      final key = inferSubskillKey(m.skill, '${m.topic} ${m.question}');
      mistakePenalties[key] = (mistakePenalties[key] ?? 0) + 1;
    }

    final updatedSubskills = <SubskillMastery>[];
    for (final spec in IntelligenceRepository.curriculumSubskills) {
      final base = (domainBaselines[spec.domain] ?? 50.0) +
          _cefrDifficultyOffset(profile.level, spec.cefr);
      final scores = sessionScores[spec.key] ?? const <int>[];
      final errors = mistakePenalties[spec.key] ?? 0;
      final prev = existingByKey[spec.key];

      double computed = base;
      if (scores.isNotEmpty) {
        final avgSession = scores.reduce((a, b) => a + b) / scores.length;
        // Blend baseline (45%) with real observed performance (55%)
        computed = base * 0.45 + avgSession * 0.55;
      }
      // Each active unresolved mistake reduces mastery of that exact subskill
      computed -= errors * 7.5;
      computed = computed.clamp(12.0, 98.0);

      // Phase 1 fix: compute attempts directly from observed sessions + active
      // mistakes (never accumulate prev.attempts across repeated analyses).
      final attempts = scores.length + errors;
      final confidence = (0.25 + (scores.length + errors) * 0.12).clamp(0.25, 0.98);

      updatedSubskills.add(
        SubskillMastery(
          subskillKey: spec.key,
          domain: spec.domain,
          labelFr: spec.labelFr,
          cefrLevel: spec.cefr,
          masteryPct: double.parse(computed.toStringAsFixed(1)),
          attempts: attempts,
          correctCount: scores.where((v) => v >= 70).length,
          confidence: double.parse(confidence.toStringAsFixed(2)),
          lastPracticedAt: lastDates[spec.key] ?? (prev?.lastPracticedAt ?? ''),
        ),
      );
    }

    if (persist) {
      await _intelRepo.upsertSubskills(updatedSubskills);
    }

    // Build 6 domain summaries
    final domainSummaries = <DomainMasterySummary>[];
    for (final domain in MasteryDomain.all) {
      final list = updatedSubskills.where((s) => s.domain == domain).toList();
      final avg = list.isEmpty
          ? 50.0
          : list.map((s) => s.masteryPct).reduce((a, b) => a + b) / list.length;
      final sorted = List<SubskillMastery>.from(list)
        ..sort((a, b) => a.masteryPct.compareTo(b.masteryPct));
      domainSummaries.add(
        DomainMasterySummary(
          domain: domain,
          labelFr: MasteryDomain.labelFr(domain),
          masteryPct: double.parse(avg.toStringAsFixed(1)),
          weakestSubskill: sorted.first,
          subskills: list,
        ),
      );
    }

    final overallPct = domainSummaries
            .map((d) => d.masteryPct)
            .reduce((a, b) => a + b) /
        domainSummaries.length;

    // Generate prioritized recommendations
    final recs = _buildRecommendations(
      domains: domainSummaries,
      pendingMistakes: pendingMistakes,
      targetBand: profile.targetScore,
    );
    if (persist) {
      await _intelRepo.replaceRecommendations(recs);
    }

    final pendingReviews = await _intelRepo.getPendingReviewCount();

    return MasteryProfileSnapshot(
      estimatedCefr: profile.overallCefr,
      estimatedBand: profile.overallScore,
      targetBand: profile.targetScore,
      overallMasteryPct: double.parse(overallPct.toStringAsFixed(1)),
      domains: domainSummaries,
      recommendations: recs,
      pendingReviewCount: pendingReviews,
      activeMistakeCount: pendingMistakes.length,
    );
  }

  List<LearningRecommendation> _buildRecommendations({
    required List<DomainMasterySummary> domains,
    required List<MistakeRecord> pendingMistakes,
    required double targetBand,
  }) {
    final now = DateTime.now().toIso8601String();
    final ordered = List<DomainMasterySummary>.from(domains)
      ..sort((a, b) => a.masteryPct.compareTo(b.masteryPct));
    final recs = <LearningRecommendation>[];

    // Priority 1: Weakest domain
    final d1 = ordered.first;
    final (t1, target1) = _actionForDomain(d1.domain);
    recs.add(LearningRecommendation(
      domain: d1.domain,
      subskillKey: d1.weakestSubskill.subskillKey,
      priority: 1,
      titleFr: 'Priorité n°1 : Renforcer ${d1.labelFr} (${d1.masteryPct.round()} %)',
      reasonFr:
          'Sous-compétence la plus faible : « ${d1.weakestSubskill.labelFr} » (${d1.weakestSubskill.masteryPct.round()} %). Travaille ce point en priorité pour approcher ${ToeflScoreScale.formatBand(targetBand)}/6.',
      actionType: t1,
      actionTarget: target1,
      createdAt: now,
    ));

    // Priority 1b / 2: Active recorded mistakes
    if (pendingMistakes.isNotEmpty) {
      final topTopic = pendingMistakes.first.topic;
      recs.add(LearningRecommendation(
        domain: MasteryDomain.grammar,
        subskillKey: inferSubskillKey(pendingMistakes.first.skill, topTopic),
        priority: 1,
        titleFr: 'Corriger tes ${pendingMistakes.length} erreurs enregistrées',
        reasonFr:
            'Difficulté active détectée sur « $topTopic ». Une session de répétition espacée ancrera durablement la bonne règle.',
        actionType: 'adaptive',
        actionTarget: 'adaptive',
        createdAt: now,
      ));
    }

    // Priority 2: Second weakest domain
    if (ordered.length > 1) {
      final d2 = ordered[1];
      final (t2, target2) = _actionForDomain(d2.domain);
      recs.add(LearningRecommendation(
        domain: d2.domain,
        subskillKey: d2.weakestSubskill.subskillKey,
        priority: 2,
        titleFr: 'Priorité n°2 : Consolider ${d2.labelFr} (${d2.masteryPct.round()} %)',
        reasonFr:
            'Cible « ${d2.weakestSubskill.labelFr} » avec un entraînement régulier pour équilibrer ton profil TOEFL 2026.',
        actionType: t2,
        actionTarget: target2,
        createdAt: now,
      ));
    }

    // Priority 3: Challenge strongest domain at higher difficulty
    final strongest = ordered.last;
    final (ts, targets) = _actionForDomain(strongest.domain);
    recs.add(LearningRecommendation(
      domain: strongest.domain,
      subskillKey: strongest.weakestSubskill.subskillKey,
      priority: 3,
      titleFr: 'Défi C1 : Maintenir ${strongest.labelFr} (${strongest.masteryPct.round()} %)',
      reasonFr:
          '${strongest.labelFr} est ton point fort : passe directement sur des exercices avancés pour sécuriser 5–6/6.',
      actionType: ts,
      actionTarget: targets,
      createdAt: now,
    ));

    return recs;
  }

  static (String actionType, String actionTarget) _actionForDomain(String domain) {
    switch (domain) {
      case MasteryDomain.reading:
        return ('skill2026', 'reading');
      case MasteryDomain.listening:
        return ('skill2026', 'listening');
      case MasteryDomain.writing:
        return ('skill2026', 'writing');
      case MasteryDomain.speaking:
        return ('skill2026', 'speaking');
      case MasteryDomain.grammar:
        return ('course', 'courses');
      case MasteryDomain.vocabulary:
        return ('resources', 'vocabulary');
      default:
        return ('course', 'courses');
    }
  }
}
