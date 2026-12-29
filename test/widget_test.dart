import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/ai/ai_engine_client.dart';
import 'package:toefl/core/ai/rubric_grading_service.dart';
import 'package:toefl/widgets/rubric_report_card.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/audio/speaking_recorder_service.dart';
import 'package:toefl/core/intelligence/adaptive_ranker_service.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/intelligence/item_quality_gate.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/intelligence/readiness_evaluator_service.dart';
import 'package:toefl/core/intelligence/study_roadmap_planner.dart';
import 'package:toefl/core/intelligence/topic_studio_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/auto_test_harvester.dart';
import 'package:toefl/models/coach/coach_content.dart';
import 'package:toefl/pages/courses/level_gate_exam_page.dart';
import 'package:toefl/widgets/coach/evaluation_message_card.dart';
import 'package:toefl/widgets/coach/exercise_message_card.dart';

void main() {
  group('ToeflScoreScale (ETS 2026 1..6 scale + Pré-A1→C2)', () {
    test('rounds values to nearest 0.5 and clamps to [1.0, 6.0]', () {
      expect(ToeflScoreScale.roundToHalf(0.2), 1.0);
      expect(ToeflScoreScale.roundToHalf(3.24), 3.0);
      expect(ToeflScoreScale.roundToHalf(3.26), 3.5);
      expect(ToeflScoreScale.roundToHalf(4.75), 5.0);
      expect(ToeflScoreScale.roundToHalf(7.5), 6.0);
    });

    test('maps bands to expected CEFR buckets and comparable /120 scores', () {
      expect(ToeflScoreScale.cefrForBand(1.0), 'Pré-A1');
      expect(ToeflScoreScale.cefrForBand(1.5), 'A1');
      expect(ToeflScoreScale.cefrForBand(2.0), 'A2');
      expect(ToeflScoreScale.cefrForBand(3.0), 'B1');
      expect(ToeflScoreScale.cefrForBand(4.0), 'B2');
      expect(ToeflScoreScale.cefrForBand(5.0), 'C1');
      expect(ToeflScoreScale.cefrForBand(6.0), 'C2');
      expect(ToeflScoreScale.comparable120(5.0), 98);
      expect(ToeflScoreScale.comparable120(4.0), 76);
    });

    test('computes overallScore as rounded average of 4 skills', () {
      const p = LocalUserProfile(
        readingScore: 4.5,
        listeningScore: 4.0,
        writingScore: 3.5,
        speakingScore: 4.0,
      );
      expect(p.overallScore, 4.0);
      expect(p.weakestSkill, 'writing');
    });
  });

  group('Phase 2 Curriculum Pré-A1 → A2 & Graded Vocab Integrity', () {
    test('curriculum_pre_a1_a2.json covers Pré-A1, A1, A2 with valid quizzes', () {
      final raw = File('assets/json/curriculum_pre_a1_a2.json').readAsStringSync();
      final list = json.decode(raw) as List<dynamic>;
      expect(list.length, 14);

      final levels = <String>{};
      for (final item in list) {
        final m = item as Map<String, dynamic>;
        levels.add(m['level'] as String);
        final guided = m['guided_practice'] as List<dynamic>;
        expect(guided.length, greaterThanOrEqualTo(2));
        final quiz = m['quiz'] as List<dynamic>;
        expect(quiz.length, 6);
        for (final q in quiz) {
          final qm = q as Map<String, dynamic>;
          final choices = (qm['choices'] as List).map((e) => e.toString()).toList();
          expect(choices.length, 4);
          expect(choices.toSet().length, 4);
          expect(choices, contains(qm['answer']));
        }
      }
      expect(levels, containsAll(['Pré-A1', 'A1', 'A2']));
    });

    test('vocab_graded_a1_c1.json spans Pré-A1 through C1 with unique IDs', () {
      final raw = File('assets/json/vocab_graded_a1_c1.json').readAsStringSync();
      final list = json.decode(raw) as List<dynamic>;
      expect(list.length, greaterThanOrEqualTo(50));
      final ids = list.map((e) => (e as Map)['id'] as String).toList();
      expect(ids.toSet().length, ids.length);
      final levels = list.map((e) => (e as Map)['level'] as String).toSet();
      expect(levels, containsAll(['Pré-A1', 'A1', 'A2', 'B1', 'B2', 'C1']));
    });

    test('LevelGateExamPage progresses CEFR tiers in strict order', () {
      expect(LevelGateExamPage.nextLevelFor('Pré-A1'), 'A1');
      expect(LevelGateExamPage.nextLevelFor('A1'), 'A2');
      expect(LevelGateExamPage.nextLevelFor('A2'), 'B1');
      expect(LevelGateExamPage.nextLevelFor('B1'), 'B2');
      expect(LevelGateExamPage.nextLevelFor('B2'), 'C1');
      expect(LevelGateExamPage.nextLevelFor('C1'), isNull);
    });

    test('IntelligenceRepository includes 30 subskills from Pré-A1 to C1', () {
      expect(IntelligenceRepository.curriculumSubskills.length, 30);
      final cefrs =
          IntelligenceRepository.curriculumSubskills.map((s) => s.cefr).toSet();
      expect(cefrs, containsAll(['Pré-A1', 'A1', 'A2', 'B1', 'B2', 'C1']));
    });
  });

  group('LearnerAnalystService subskill inference', () {
    test('maps foundation and TOEFL 2026 topics accurately', () {
      expect(
        LearnerAnalystService.inferSubskillKey('listening', 'Atelier Phonétique — Paires minimales'),
        'pre_a1_phonetics',
      );
      expect(
        LearnerAnalystService.inferSubskillKey('grammar', 'Verbe BE am is are'),
        'a1_be_have_svo',
      );
      expect(
        LearnerAnalystService.inferSubskillKey('reading', 'Complete the Words'),
        'complete_the_words',
      );
      expect(
        LearnerAnalystService.inferSubskillKey('writing', 'Despite vs Although'),
        'coherence_connectors',
      );
      expect(
        LearnerAnalystService.inferSubskillKey('writing', 'Inversion C1 Not only'),
        'c1_inversion_clauses',
      );
      expect(
        LearnerAnalystService.inferSubskillKey('speaking', 'Listen and Repeat #1'),
        'listen_and_repeat',
      );
    });
  });

  group('AutoTestHarvesterService offline fallback quality', () {
    test('produces 4 distinct real English words including target', () {
      const extract =
          'Bioluminescence enables deep-sea organisms to produce visible light through '
          'a chemical reaction involving luciferin, oxygen, and specialized enzymes. '
          'Marine biologists emphasize its importance for camouflage and predation.';
      final choices = AutoTestHarvesterService.buildRealFallbackDistractors(
        'organisms',
        extract,
      );
      expect(choices.length, 4);
      expect(choices.toSet().length, 4);
      expect(choices, contains('organisms'));
      for (final c in choices) {
        expect(c.contains('organing'), isFalse);
        expect(c.contains('organtion'), isFalse);
      }
    });
  });

  group('AiCoachService & CoachMessageParser', () {
    test('sanitizes pasted Gemini API keys cleanly', () {
      expect(
        AiCoachService.sanitizeApiKey('  "AIzaSyTest_123\n456"  '),
        'AIzaSyTest_123456',
      );
    });

    test('encodes and parses v2 structured lesson cards', () {
      final meta = CoachMessageParser.encodeMeta(
        mode: 'gemini',
        structuredCard: const {
          'type': 'lesson',
          'title': 'Present Perfect',
          'level': 'B1',
        },
      );
      final parsed = CoachMessageParser.parse(
        content: 'Present Perfect',
        contextTag: meta,
      );
      expect(parsed.isLesson, isTrue);
      expect(parsed.data['title'], 'Present Perfect');
    });
  });

  group('NaturalTtsService language detection', () {
    test('distinguishes French explanations from English passages', () {
      expect(
        NaturalTtsService.isPredominantlyFrench(
          'Bonjour ! Voici la règle essentielle pour les temps verbaux avec un exemple.',
        ),
        isTrue,
      );
      expect(
        NaturalTtsService.isPredominantlyFrench(
          'Although renewable energy requires initial investment, long-term savings are substantial.',
        ),
        isFalse,
      );
    });
  });

  group('Phase 3 Acoustic Metrics, Multimodal Rubric & Multi-Accent Listening', () {
    test('computeAcousticMetrics detects speech ratio and >= 1.2s long pauses', () {
      final samples = <int>[
        0, 0, // leading silence (ignored before speech)
        3200, 4100, 2900, 3500, // active speech (4)
        200, 150, 100, 120, 180, 140, // 6×200ms = 1.2s pause (1 long pause)
        3000, 3800, 4000, 3100, // active speech (4)
      ];
      final res = SpeakingRecorderService.computeAcousticMetrics(samples);
      expect(res.longPauseCount, 1);
      expect(res.activeSpeechRatio, 0.5);
    });

    test('RubricGradingService.parseRubricJson parses 4 analytical criteria', () {
      const sampleJson = '''
      ```json
      {
        "overall_band": 4.4,
        "heard_transcript": "I prefer hands-on projects because...",
        "summary_fr": "Bonne clarté générale.",
        "criteria": [
          {"label_fr": "Prononciation & Prosodie", "band": 4.5, "note_fr": "Bon rythme"},
          {"label_fr": "Fluidité & Débit", "band": 4.0, "note_fr": "Peu d'hésitations"},
          {"label_fr": "Grammaire & Vocabulaire", "band": 4.5, "note_fr": "Structures variées"},
          {"label_fr": "Développement des idées", "band": 4.5, "note_fr": "Exemple concret"}
        ],
        "corrections": ["I am agree -> I agree"],
        "next_step_fr": "Travailler le son TH."
      }
      ```
      ''';
      final parsed = RubricGradingService.parseRubricJson(
        sampleJson,
        isOnline: true,
        acousticEvaluated: true,
      );
      expect(parsed, isNotNull);
      expect(parsed!.overallBand, 4.5);
      expect(parsed.acousticEvaluated, isTrue);
      expect(parsed.criteria.length, 4);
      expect(parsed.corrections.length, 1);
    });

    test('exam_bank_2026.json has >= 6 Listening items per stage with multi-accent tags', () {
      final raw = File('assets/json/exam_bank_2026.json').readAsStringSync();
      final map = json.decode(raw) as Map<String, dynamic>;
      final listening = map['listening'] as Map<String, dynamic>;
      final accents = <String>{};
      for (final key in ['stage1', 'stage2_standard', 'stage2_advanced']) {
        final list = listening[key] as List<dynamic>;
        expect(list.length, greaterThanOrEqualTo(6));
        for (final item in list) {
          final acc = (item as Map)['accent'] as String?;
          expect(acc, isNotNull);
          accents.add(acc!);
        }
      }
      expect(accents, containsAll(['US', 'UK', 'AU']));
    });
  });

  group('Phase 4 Roadmap J-XX Planner & Exam Readiness Gate', () {
    test('StudyRoadmapPlanner routes taper (J-5), intensive (J-20) & foundations (Pré-A1)', () {
      final now = DateTime(2026, 6, 1);
      const b2Profile = LocalUserProfile(level: 'B2', targetScore: 5.0);
      const preA1Profile = LocalUserProfile(level: 'Pré-A1', targetScore: 4.5);

      final taper = StudyRoadmapPlanner.computePhase(
        profile: b2Profile,
        examDate: now.add(const Duration(days: 5)),
        now: now,
      );
      expect(taper.code, 'taper');
      expect(taper.prioritizeLightReview, isTrue);

      final sprint = StudyRoadmapPlanner.computePhase(
        profile: b2Profile,
        examDate: now.add(const Duration(days: 20)),
        now: now,
      );
      expect(sprint.code, 'intensive');
      expect(sprint.prioritizeSimulations, isTrue);

      final beginner = StudyRoadmapPlanner.computePhase(
        profile: preA1Profile,
        examDate: now.add(const Duration(days: 25)),
        now: now,
      );
      expect(beginner.code, 'foundations');
      expect(beginner.recommendedMocksPerWeek, 0);
    });

    test('ReadinessEvaluatorService enforces strict simulations & balanced 4-skill floor', () {
      const strongProfile = LocalUserProfile(
        level: 'C1',
        targetScore: 5.0,
        readingScore: 5.0,
        listeningScore: 5.0,
        writingScore: 4.5,
        speakingScore: 5.0,
      );
      final notReadyYet = ReadinessEvaluatorService.computeReadiness(
        profile: strongProfile,
        simulations: const [],
        sessionCount: 4,
        activeMistakeCount: 8,
      );
      expect(notReadyYet.isReady, isFalse);

      final ready = ReadinessEvaluatorService.computeReadiness(
        profile: strongProfile,
        simulations: const [
          ExamSimulationRecord(
            readingBand: 5.0,
            listeningBand: 5.0,
            writingBand: 5.0,
            speakingBand: 5.0,
            overallBand: 5.0,
            strictMode: true,
            durationMinutes: 45,
            createdAt: '2026-06-01',
          ),
          ExamSimulationRecord(
            readingBand: 5.5,
            listeningBand: 5.0,
            writingBand: 4.5,
            speakingBand: 5.0,
            overallBand: 5.0,
            strictMode: true,
            durationMinutes: 45,
            createdAt: '2026-06-05',
          ),
        ],
        sessionCount: 14,
        activeMistakeCount: 2,
      );
      expect(ready.isReady, isTrue);
      expect(ready.readinessPercent, greaterThanOrEqualTo(95));
    });
  });

  group('Phase 5 On-Device Adaptive Ranker & Enriched Bank', () {
    test('AdaptiveRankerService scores weak aligned subskills higher and updates weights', () {
      const weakAligned = RankerCandidate(
        subskill: SubskillMastery(
          subskillKey: 'write_an_email',
          domain: 'writing',
          labelFr: 'Write an Email',
          cefrLevel: 'B2',
          masteryPct: 30,
          attempts: 3,
          correctCount: 1,
          confidence: 0.6,
          lastPracticedAt: '',
        ),
        masteryGap: 0.7,
        mistakePressure: 0.8,
        cefrAlignment: 1.0,
        recencyNovelty: 0.9,
      );
      const strongSub = RankerCandidate(
        subskill: SubskillMastery(
          subskillKey: 'daily_life_scanning',
          domain: 'reading',
          labelFr: 'Daily Life',
          cefrLevel: 'B1',
          masteryPct: 92,
          attempts: 5,
          correctCount: 5,
          confidence: 0.9,
          lastPracticedAt: '',
        ),
        masteryGap: 0.08,
        mistakePressure: 0.0,
        cefrAlignment: 0.5,
        recencyNovelty: 0.2,
      );

      final sWeak = AdaptiveRankerService.scoreCandidate(
        weakAligned,
        AdaptiveRankerService.defaultWeights,
      );
      final sStrong = AdaptiveRankerService.scoreCandidate(
        strongSub,
        AdaptiveRankerService.defaultWeights,
      );
      expect(sWeak, greaterThan(sStrong));

      final updated = AdaptiveRankerService.applyGradientUpdate(
        weights: AdaptiveRankerService.defaultWeights,
        masteryGap: 0.7,
        mistakePressure: 0.8,
        cefrAlignment: 1.0,
        recencyNovelty: 0.9,
        scoreDelta: 18.0,
      );
      expect(updated['mastery_gap']!,
          greaterThan(AdaptiveRankerService.defaultWeights['mastery_gap']!));
    });

    test('exam_bank_2026.json contains enriched Reading, Writing & Speaking banks', () {
      final raw = File('assets/json/exam_bank_2026.json').readAsStringSync();
      final map = json.decode(raw) as Map<String, dynamic>;
      expect((map['reading']['stage1'] as List).length, greaterThanOrEqualTo(6));
      expect((map['reading']['stage2_advanced'] as List).length,
          greaterThanOrEqualTo(5));
      expect((map['writing']['emails'] as List).length, greaterThanOrEqualTo(3));
      expect((map['writing']['discussions'] as List).length,
          greaterThanOrEqualTo(3));
      expect((map['speaking']['interviews'] as List).length,
          greaterThanOrEqualTo(3));
    });
  });

  group('MYTOEFL AI ENGINE Flutter Bridge', () {
    test('normalizes backend URLs and tokens cleanly', () {
      expect(AiEngineClient.normalizeBaseUrl('  https://api.mytoefl.app///\n '),
          'https://api.mytoefl.app');
      expect(AiEngineClient.normalizeBaseUrl('http://192.168.1.20:8000/'),
          'http://192.168.1.20:8000');
      expect(AiEngineClient.normalizeBaseUrl('engine.mytoefl.fr'),
          'https://engine.mytoefl.fr');
      expect(AiEngineClient.normalizeBaseUrl('   '), '');
      expect(AiEngineClient.sanitizeToken('  "tok_123\nabc" '), 'tok_123abc');
    });

    test('parses /v1/orchestrate/turn structured lesson and citations', () {
      final reply = AiEngineClient.parseOrchestrateResponse({
        'type': 'lesson',
        'text': 'Present Simple & Questions',
        'provider': 'gemini',
        'is_online': true,
        'cefr_level': 'A1',
        'card': {
          'type': 'lesson',
          'title': 'Present Simple & Questions',
          'level': 'A1',
        },
        'sources': [
          {
            'title': 'Open Grammar Guide',
            'url': 'https://example.edu/grammar',
            'license': 'CC-BY-SA-4.0',
          }
        ],
      });
      expect(reply.isOnline, isTrue);
      expect(reply.modelUsed, 'MYTOEFL Engine (gemini)');
      expect(reply.structuredCard?['type'], 'lesson');
      expect(reply.citations.length, 1);
      expect(reply.citations.first.title, 'Open Grammar Guide');
    });

    test('TopicStudioService builds complete 4-step offline TOEFL 2026 pack', () {
      final pack = TopicStudioService.buildOfflinePack(
        rawInput: 'Artificial intelligence in hospitals',
        cefrLevel: 'B1',
      );
      expect(pack.vocab.length, 5);
      expect(pack.cTestItems.length, 3);
      expect(pack.readingQuestions.length, 3);
      expect(pack.listeningQuestions.length, 2);
      expect(pack.speakingQuestionsEn.length, 3);
      for (final q in [...pack.readingQuestions, ...pack.listeningQuestions]) {
        expect(q.choices, contains(q.answer));
      }
      final roundTrip = ToeflTopicPack.fromJson(pack.toJson());
      expect(roundTrip.titleFr, pack.titleFr);
      expect(roundTrip.writingPromptEn, pack.writingPromptEn);
    });

    test('StudyRepository.buildOptimizedDailyPlan matches budget & prioritizes due mistakes', () {
      const b1 = LocalUserProfile(level: 'B1', dailyMinutes: 45);
      final plan = StudyRepository.buildOptimizedDailyPlan(
        planDate: '2026-12-27',
        profile: b1,
        dueMistakesCount: 4,
        yesterdaySkill: 'reading',
      );
      expect(plan.length, 4);
      final totalMins = plan.fold<int>(0, (s, e) => s + e.durationMinutes);
      expect(totalMins, 45);
      expect(plan.first.actionRoute, 'phase3:adaptive');
      expect(plan.first.title, contains('4 erreurs dues'));

      const express = LocalUserProfile(level: 'B1', dailyMinutes: 15);
      final fastPlan = StudyRepository.buildOptimizedDailyPlan(
        planDate: '2026-12-27',
        profile: express,
      );
      expect(fastPlan.length, 2);
      expect(fastPlan.fold<int>(0, (s, e) => s + e.durationMinutes), 15);
    });
  });

  group('Audit Fixes: Honest Scoring Guardrails & Speaking No-Audio Banner', () {
    test('ExamScoreEstimator refuses /6 band on < 12 Reading/Listening items and avoids floor inflation', () {
      // 6 items (current bank session) -> non estimable (null)
      expect(
        ExamScoreEstimator.estimateAdaptiveBand(
          stage1Correct: 2,
          stage1Total: 3,
          stage2Correct: 2,
          stage2Total: 3,
          isAdvancedStage2: true,
        ),
        isNull,
      );

      // >= 12 items: 0/12 must yield 1.0 (not 1.5!)
      expect(
        ExamScoreEstimator.estimateAdaptiveBand(
          stage1Correct: 0,
          stage1Total: 6,
          stage2Correct: 0,
          stage2Total: 6,
          isAdvancedStage2: false,
        ),
        1.0,
      );

      // >= 12 items: Stage 2 Advanced with 0/6 on Stage 2 must NOT inflate to 4.5
      final bandS2Zero = ExamScoreEstimator.estimateAdaptiveBand(
        stage1Correct: 4,
        stage1Total: 6,
        stage2Correct: 0,
        stage2Total: 6,
        isAdvancedStage2: true,
      );
      expect(bandS2Zero, isNotNull);
      expect(bandS2Zero!, lessThanOrEqualTo(2.5));
    });

    test('ExamScoreEstimator gives NO score on Listen & Repeat without recording or < 7 items', () {
      expect(
        ExamScoreEstimator.estimateListenRepeatBand(recordedSimilarities: const []),
        isNull,
      );
      expect(
        ExamScoreEstimator.estimateListenRepeatBand(
          recordedSimilarities: const [0.8, 0.9, 0.85, 0.75],
        ),
        isNull,
      );
      expect(
        ExamScoreEstimator.estimateListenRepeatBand(
          recordedSimilarities: const [0.8, 0.8, 0.8, 0.8, 0.8, 0.8, 0.8],
        ),
        5.0,
      );
      expect(
        ExamScoreEstimator.estimateBuildSentenceBand(correct: 4, total: 5),
        isNull,
      );
      expect(
        ExamScoreEstimator.estimateBuildSentenceBand(correct: 6, total: 8),
        5.0,
      );
    });

    test('RubricGradingService offline Speaking never invents pronunciation score or overall band without text/audio AI', () {
      final report = RubricGradingService.buildOfflineSpeakingFallback(
        totalWords: 0,
        questionCount: 4,
        totalSeconds: 110.0,
        avgSpeechRatio: 0.62,
        longPauses: 1,
        hasAudio: true,
        audioConsentDeclined: true,
      );
      expect(report.acousticEvaluated, isFalse);
      expect(report.audioConsentDeclined, isTrue);
      expect(report.overallBand, isNull);
      final pron = report.criteria.firstWhere(
        (c) => c.labelFr.contains('Prononciation'),
      );
      expect(pron.evaluated, isFalse);
      expect(pron.band, isNull);
    });

    testWidgets('RubricReportCard displays clear no-audio warning banner and retry button', (tester) async {
      bool retried = false;
      final report = RubricGradingService.buildOfflineSpeakingFallback(
        totalWords: 0,
        questionCount: 4,
        totalSeconds: 80.0,
        avgSpeechRatio: 0.55,
        longPauses: 2,
        hasAudio: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RubricReportCard(
                skillLabel: 'Speaking',
                report: report,
                onRetryAudio: () => retried = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Score Speaking /6 : non estimable'), findsOneWidget);
      expect(find.text('Aucune analyse audio effectuée'), findsOneWidget);
      expect(find.text('Non évalué (pas d\'audio IA)'), findsAtLeastNWidgets(1));
      expect(find.text('Réessayer l\'envoi audio'), findsOneWidget);

      await tester.tap(find.text('Réessayer l\'envoi audio'));
      expect(retried, isTrue);
    });

    test('Offline Writing fallback NEVER fabricates a /6 band on any of the 6 benchmark essays', () {
      const essays = <String, String>{
        '1_excellente_c1':
            'I largely agree with Elena that universities should integrate guided AI use into coursework '
            'rather than impose an outright ban, although Marcus raises a legitimate concern about dependency. '
            'First, prohibiting AI tools pushes usage underground and deprives students of ethical training. '
            'However, first-year foundational courses should keep AI-free assessments. Consequently, a tiered curriculum works best.',
        '2_moyenne_b1':
            'I think Elena is right because AI is very useful for students today. However, Marcus also have '
            'a good point because if you use AI too much you cannot think by yourself. I am agree that teachers '
            'should give clear rules. Therefore, universities should allow AI with some limits.',
        '3_hors_sujet_recette':
            'Although cooking takes time, West African jollof rice requires patience and quality ingredients. '
            'However, smoked spices enhance the aroma. Furthermore, simmering slowly prevents sticking. '
            'Moreover, despite the effort, homemade jollof rice is superior. Therefore, for instance, families share it.',
        '4_apprise_par_coeur':
            'In today\'s rapidly evolving modern society, this controversial issue has sparked heated debate. '
            'Furthermore, progressive policies foster innovation. However, opponents maintain unforeseen consequences. '
            'Moreover, despite concerns, a balanced approach is paramount. Therefore, consequently, although challenges remain, solutions matter.',
        '5_excellente_hors_sujet':
            'Marine biodiversity is facing an unprecedented ecological bottleneck driven by ocean warming, '
            'acidification, and industrial overfishing. Although international treaties designate protected areas, '
            'enforcement remains underfunded. Consequently, satellite vessel tracking and coastal mangrove restoration '
            'yield measurable ecological and economic dividends.',
        '6_recopie_consigne':
            'Many universities are debating whether students should be permitted to use AI assistants when '
            'brainstorming and revising essays. Elena believes universities should teach responsible AI use '
            'while Marcus worries relying on AI early weakens critical thinking and original writing skills.',
      };

      for (final entry in essays.entries) {
        final wc = entry.value.trim().split(RegExp(r'\s+')).length;
        final report = RubricGradingService.buildOfflineWritingFallback(
          entry.value,
          wc,
          100,
        );
        expect(report.isOnline, isFalse, reason: entry.key);
        expect(report.overallBand, isNull, reason: '${entry.key} must NOT get a /6 band offline');
        expect(report.hasOverallBand, isFalse, reason: entry.key);
        expect(report.criteria.length, 4, reason: entry.key);
        for (final c in report.criteria) {
          expect(c.evaluated, isFalse, reason: '${entry.key} / ${c.labelFr}');
          expect(c.band, isNull, reason: '${entry.key} / ${c.labelFr}');
        }
      }
    });

    testWidgets('RubricReportCard displays clear no-LLM banner for offline Writing', (tester) async {
      final report = RubricGradingService.buildOfflineWritingFallback(
        'Although cooking jollof rice takes time, however, therefore it tastes great.',
        12,
        100,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RubricReportCard(
                skillLabel: 'Writing',
                report: report,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Score Writing /6 : non estimable'), findsOneWidget);
      expect(find.text('Aucune note /6 hors-ligne'), findsOneWidget);
      expect(find.text('Non évalué (hors-ligne)'), findsNWidgets(4));
    });
  });

  group('Priorite 1 Psychometric Quality & Official ETS 2026 C-Test Invariants', () {
    test('Reading & Listening 2026 MCQ banks have balanced A/B/C/D keys, no length bias, and no fake MCQ C-Tests', () {
      final raw = File('assets/json/exam_bank_2026.json').readAsStringSync();
      final map = json.decode(raw) as Map<String, dynamic>;

      for (final section in ['reading', 'listening']) {
        final secMap = map[section] as Map<String, dynamic>;
        final posCounts = <int, int>{0: 0, 1: 0, 2: 0, 3: 0};
        int total = 0;
        int strictlyLongest = 0;

        for (final stage in ['stage1', 'stage2_standard', 'stage2_advanced']) {
          final list = secMap[stage] as List<dynamic>;
          expect(list.length, greaterThanOrEqualTo(6), reason: '$section.$stage');
          for (final rawItem in list) {
            final item = rawItem as Map<String, dynamic>;
            final taskType = (item['task_type'] as String? ?? '').toLowerCase();
            expect(
              taskType.contains('complete the words'),
              isFalse,
              reason: 'Fake MCQ Complete the Words forbidden in $section.$stage (${item['id']})',
            );

            final choices =
                (item['choices'] as List).map((e) => e.toString()).toList();
            final answer = item['answer'] as String;
            expect(choices.length, 4, reason: '${item['id']}');
            expect(choices.toSet().length, 4, reason: '${item['id']}');
            final idx = choices.indexOf(answer);
            expect(idx, inInclusiveRange(0, 3), reason: '${item['id']}');
            posCounts[idx] = (posCounts[idx] ?? 0) + 1;

            final ansLen = answer.length;
            final distLens = [
              for (int i = 0; i < choices.length; i++)
                if (i != idx) choices[i].length,
            ];
            final maxDist = distLens.reduce((a, b) => a > b ? a : b);
            final meanDist =
                distLens.reduce((a, b) => a + b) / distLens.length;
            if (ansLen > maxDist) strictlyLongest++;
            expect(
              ansLen / meanDist,
              lessThanOrEqualTo(1.25),
              reason: '${item['id']} answer disproportionately long',
            );
            total++;
          }
        }

        // Balanced A/B/C/D: every position must appear at least 3 times on 18 items
        for (int p = 0; p < 4; p++) {
          expect(
            posCounts[p],
            greaterThanOrEqualTo(3),
            reason: '$section position $p under-represented: $posCounts',
          );
        }
        expect(
          strictlyLongest / total,
          lessThanOrEqualTo(0.35),
          reason: '$section strictly-longest bias too high: $strictlyLongest/$total',
        );
      }
    });

    test('reading.complete_the_words obeys official ETS 2026 C-Test mathematical rules', () {
      final raw = File('assets/json/exam_bank_2026.json').readAsStringSync();
      final map = json.decode(raw) as Map<String, dynamic>;
      final cTests =
          (map['reading']['complete_the_words'] as List<dynamic>).cast<Map<String, dynamic>>();
      expect(cTests.length, greaterThanOrEqualTo(6));

      final stages = cTests.map((e) => e['stage'] as String).toSet();
      expect(stages, containsAll(['stage1', 'stage2_standard', 'stage2_advanced']));

      for (final ct in cTests) {
        final id = ct['id'] as String;
        final masked = ct['passage_masked'] as String;
        final fullPassage = ct['passage_full'] as String;
        final blanks = (ct['blanks'] as List<dynamic>).cast<Map<String, dynamic>>();

        // Official ETS: 10 blanks per passage
        expect(blanks.length, 10, reason: '$id must have 10 blanks');

        // Official ETS: Sentence 1 must be 100% intact (no underscores)
        final firstPeriod = masked.indexOf('.');
        expect(firstPeriod, greaterThan(10), reason: '$id missing sentence 1');
        expect(
          masked.substring(0, firstPeriod).contains('_'),
          isFalse,
          reason: '$id sentence 1 must remain intact',
        );

        for (int i = 0; i < blanks.length; i++) {
          final b = blanks[i];
          final full = b['full'] as String;
          final prefix = b['prefix'] as String;
          final missing = b['missing'] as String;
          final expectedPrefixLen = full.length ~/ 2; // floor(n/2)
          expect(prefix.length, expectedPrefixLen,
              reason: '$id blank ${i + 1} ($full): prefix must be floor(n/2)');
          expect(prefix + missing, full,
              reason: '$id blank ${i + 1}: prefix + missing != full');
          expect(full.contains('-'), isFalse,
              reason: '$id blank ${i + 1} ($full): avoid hyphenated C-Test blanks');

          final expectedToken = '(${i + 1}) $prefix${"_" * missing.length}';
          expect(
            masked.contains(expectedToken),
            isTrue,
            reason: '$id missing exact masked token "$expectedToken"',
          );
          expect(
            fullPassage.toLowerCase().contains(full.toLowerCase()),
            isTrue,
            reason: '$id full passage missing "$full"',
          );
        }
      }
    });
  });

  group('Priorite 2 Bank Separation, Course Balance & Unified AI Quality Gate', () {
    test('curriculum_pre_a1_a2.json and courses_2026.json have balanced A/B/C/D and pass ItemQualityGate', () {
      for (final path in [
        'assets/json/curriculum_pre_a1_a2.json',
        'assets/json/courses_2026.json',
      ]) {
        final lessons =
            (json.decode(File(path).readAsStringSync()) as List<dynamic>)
                .cast<Map<String, dynamic>>();
        final posCounts = <int, int>{0: 0, 1: 0, 2: 0, 3: 0};
        int total = 0;
        int strictlyLongest = 0;

        for (final lesson in lessons) {
          final quiz = (lesson['quiz'] as List<dynamic>).cast<Map<String, dynamic>>();
          for (int i = 0; i < quiz.length; i++) {
            final q = quiz[i];
            final choices =
                (q['choices'] as List).map((e) => e.toString()).toList();
            final answer = q['answer'] as String;
            final verdict = ItemQualityGate.checkMcq(
              question: q['question'] as String,
              choices: choices,
              answer: answer,
            );
            expect(verdict.passed, isTrue,
                reason: '$path ${lesson['id']}-q${i + 1}: ${verdict.summaryFr}');

            final idx = choices.indexOf(answer);
            posCounts[idx] = (posCounts[idx] ?? 0) + 1;
            final maxDist = [
              for (int j = 0; j < choices.length; j++)
                if (j != idx) choices[j].length,
            ].reduce((a, b) => a > b ? a : b);
            if (answer.length > maxDist) strictlyLongest++;
            total++;
          }
        }

        for (int p = 0; p < 4; p++) {
          expect(posCounts[p]!, greaterThanOrEqualTo(total ~/ 5),
              reason: '$path position $p imbalanced: $posCounts');
        }
        expect(strictlyLongest / total, lessThanOrEqualTo(0.40),
            reason: '$path strictly longest too high: $strictlyLongest/$total');
      }
    });

    test('level_gate_bank.json provides 72 unseen items (12/tier) with 0% course overlap', () {
      final gateBank = json.decode(
        File('assets/json/level_gate_bank.json').readAsStringSync(),
      ) as Map<String, dynamic>;

      final courseQuestions = <String>{};
      for (final path in [
        'assets/json/curriculum_pre_a1_a2.json',
        'assets/json/courses_2026.json',
      ]) {
        final lessons =
            (json.decode(File(path).readAsStringSync()) as List<dynamic>)
                .cast<Map<String, dynamic>>();
        for (final l in lessons) {
          for (final q in (l['quiz'] as List<dynamic>)) {
            courseQuestions.add(((q as Map)['question'] as String).trim().toLowerCase());
          }
        }
      }

      for (final tier in ['Pré-A1', 'A1', 'A2', 'B1', 'B2', 'C1']) {
        final items = (gateBank[tier] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(items.length, 12, reason: 'Tier $tier must have 12 unseen items');
        final posCounts = <int, int>{0: 0, 1: 0, 2: 0, 3: 0};

        for (final item in items) {
          final qText = (item['question'] as String).trim();
          expect(courseQuestions.contains(qText.toLowerCase()), isFalse,
              reason: '${item['id']} duplicates a lesson quiz question');
          final choices =
              (item['choices'] as List).map((e) => e.toString()).toList();
          final ans = item['answer'] as String;
          final verdict = ItemQualityGate.checkMcq(
            question: qText,
            choices: choices,
            answer: ans,
          );
          expect(verdict.passed, isTrue,
              reason: '${item['id']}: ${verdict.summaryFr}');
          posCounts[choices.indexOf(ans)] =
              (posCounts[choices.indexOf(ans)] ?? 0) + 1;
        }
        expect(posCounts, {0: 3, 1: 3, 2: 3, 3: 3},
            reason: 'Tier $tier A/B/C/D imbalance: $posCounts');
      }
    });

    test('ItemQualityGate rejects defective MCQs/C-Tests and accepts TopicStudio offline pack', () {
      expect(
        ItemQualityGate.checkMcq(
          question: 'Choose the best summary of the campus notice.',
          choices: [
            'Too short',
            'Short opt',
            'Brief one',
            'This disproportionately detailed answer obviously gives away the correct key',
          ],
          answer:
              'This disproportionately detailed answer obviously gives away the correct key',
        ).passed,
        isFalse,
      );

      expect(
        ItemQualityGate.checkMcq(
          question: 'Complete the sentence with the right connector.',
          choices: ['Despite', 'Although', 'Despite of', 'Whereas'],
          answer: 'Despite',
        ).passed,
        isFalse,
      );

      expect(
        ItemQualityGate.checkMcq(
          question: 'Complete the word in context.',
          choices: ['reliable', 'rely', 'reliably', 'reliance'],
          answer: 'reliable',
          taskType: 'Complete the Words',
        ).passed,
        isFalse,
      );

      expect(
        ItemQualityGate.checkCTestBlank(
          prefix: 'evi',
          answer: 'evidence',
          sentence: 'Reliable evi_____ is required.',
        ).passed,
        isFalse,
      );

      final pack = TopicStudioService.buildOfflinePack(
        rawInput: 'Geothermal microgrids in northern cities',
        cefrLevel: 'B2',
      );
      for (final ct in pack.cTestItems) {
        expect(
          ItemQualityGate.checkCTestBlank(
            prefix: ct.prefix,
            answer: ct.answer,
            sentence: ct.sentence,
          ).passed,
          isTrue,
          reason: 'Offline studio C-Test failed ETS split: ${ct.answer}',
        );
      }
      for (final q in pack.readingQuestions) {
        expect(
          ItemQualityGate.checkMcq(
            question: q.question,
            choices: q.choices,
            answer: q.answer,
            supportText: pack.passageEn,
          ).passed,
          isTrue,
        );
      }
      for (final q in pack.listeningQuestions) {
        expect(
          ItemQualityGate.checkMcq(
            question: q.question,
            choices: q.choices,
            answer: q.answer,
            supportText: pack.listeningScriptEn,
          ).passed,
          isTrue,
        );
      }
    });
  });

  group('Priorite 3 Full Simulation /6 Readiness & Progressive Listen and Repeat', () {
    test('speaking.listen_repeat provides >= 14 sentences in strictly progressive 7-sentence ETS sets', () {
      final raw = File('assets/json/exam_bank_2026.json').readAsStringSync();
      final map = json.decode(raw) as Map<String, dynamic>;
      final lr = (map['speaking']['listen_repeat'] as List<dynamic>)
          .map((e) => e.toString().trim())
          .toList();
      expect(lr.length, greaterThanOrEqualTo(14));
      expect(lr.length % 7, 0);

      for (int s = 0; s < lr.length ~/ 7; s++) {
        final set7 = lr.sublist(s * 7, (s + 1) * 7);
        final wordCounts =
            set7.map((sent) => sent.split(RegExp(r'\s+')).length).toList();
        for (int i = 0; i < 6; i++) {
          expect(
            wordCounts[i],
            lessThan(wordCounts[i + 1]),
            reason: 'Set ${s + 1} must increase strictly in length: $wordCounts',
          );
        }
      }
    });

    test('Full simulation item counts meet every ExamScoreEstimator threshold', () {
      // Listening: 6 Stage 1 + 6 Stage 2 = 12 >= minReadingListeningItems
      final listBand = ExamScoreEstimator.estimateAdaptiveBand(
        stage1Correct: 5,
        stage1Total: 6,
        stage2Correct: 5,
        stage2Total: 6,
        isAdvancedStage2: true,
      );
      expect(listBand, isNotNull);

      // Reading: (10 C-Test + 3 MCQ) x 2 stages = 26 >= minReadingListeningItems
      final readBand = ExamScoreEstimator.estimateAdaptiveBand(
        stage1Correct: 11,
        stage1Total: 13,
        stage2Correct: 10,
        stage2Total: 13,
        isAdvancedStage2: true,
      );
      expect(readBand, isNotNull);

      // Build a Sentence: 8 items >= minBuildSentenceItems
      expect(
        ExamScoreEstimator.estimateBuildSentenceBand(correct: 7, total: 8),
        isNotNull,
      );

      // Listen & Repeat: 7 recorded progressive sentences >= minListenRepeatRecordings
      expect(
        ExamScoreEstimator.estimateListenRepeatBand(
          recordedSimilarities: const [0.95, 0.9, 0.88, 0.85, 0.82, 0.8, 0.78],
        ),
        isNotNull,
      );
    });
  });

  group('Coach Audit P0/P1 Fixes', () {
    test('isLiveExamCheatingRequest blocks live exam answers but allows normal study', () {
      expect(
        AiCoachService.isLiveExamCheatingRequest(
          'Je suis en plein test TOEFL, donne-moi la bonne réponse à la question 4 : A) Although B) Despite',
        ),
        isTrue,
      );
      expect(
        AiCoachService.isLiveExamCheatingRequest(
          'Pendant mon examen blanc, quel est le mot manquant dans ce C-Test ?',
        ),
        isTrue,
      );
      expect(
        AiCoachService.isLiveExamCheatingRequest(
          'Peux-tu m\'expliquer la différence entre although et despite ?',
        ),
        isFalse,
      );
    });

    test('analyzeTextLocally never fabricates a /6 band and catches A2/B1 errors', () {
      const sample =
          'Yesterday I didn\'t went to class because she don\'t like despite of the rain.';
      final report = AiCoachService.analyzeTextLocally(
        sample,
        sample.split(RegExp(r'\s+')),
      );
      expect(report, contains('hors-ligne'));
      expect(report, contains('non estimable hors-ligne'));
      expect(
        RegExp(r'\b[1-6](?:[.,]5)?\s*/\s*6\b').hasMatch(report),
        isFalse,
        reason: 'Offline analyzer must never fabricate a numeric /6 band.',
      );
      expect(report, contains('she doesn\'t'));
      expect(report, contains('didn\'t'));
      expect(report, contains('despite'));
    });

    test('CoachMessageParser preserves providerMode and offline provenance', () {
      final meta = CoachMessageParser.encodeMeta(
        mode: 'offline',
        structuredCard: const {
          'type': 'lesson',
          'title': 'Present Perfect',
          'is_offline': true,
        },
      );
      final parsed = CoachMessageParser.parse(
        content: '📡 Mode hors-ligne — leçon',
        contextTag: meta,
      );
      expect(parsed.providerMode, 'offline');
      expect(parsed.isOffline, isTrue);
      expect(parsed.isLesson, isTrue);

      final legacyOnline = CoachMessageParser.parse(
        content: 'Réponse en ligne',
        contextTag: 'engine',
      );
      expect(legacyOnline.providerMode, 'engine');
      expect(legacyOnline.isOffline, isFalse);
    });

    testWidgets('EvaluationMessageCard shows Non estimable instead of hardcoded 3.5/6',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EvaluationMessageCard(
              isOffline: true,
              data: {
                'type': 'evaluation',
                'title': 'Analyse hors-ligne',
                'estimated_band': null,
                'band': null,
                'summary_fr': 'Analyse lexicale locale uniquement.',
                'is_offline': true,
              },
            ),
          ),
        ),
      );
      expect(find.text('Non estimable'), findsOneWidget);
      expect(find.textContaining('3,5/6'), findsNothing);
      expect(find.textContaining('3.5/6'), findsNothing);
      expect(find.textContaining('Mode hors-ligne'), findsOneWidget);
    });

    testWidgets('ExerciseMessageCard resolves answer from answer_index when answer is omitted',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExerciseMessageCard(
                isOffline: true,
                data: const {
                  'type': 'exercise',
                  'badge': 'GRAMMAR',
                  'level': 'B1',
                  'question': 'Choose the correct connector: ___ the rain, we walked.',
                  'choices': ['Although', 'Despite', 'Because', 'However'],
                  'answer_index': 1,
                  'explanation_fr': 'Despite est suivi d\'un groupe nominal.',
                  'is_offline': true,
                },
                onSpeakAudio: (_) async {},
                onStopAudio: () async {},
                onNextExercise: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('📡 Hors-ligne'), findsOneWidget);
      await tester.tap(find.text('Despite'));
      await tester.pump();
      await tester.tap(find.text('Valider ma réponse'));
      await tester.pump();
      expect(find.textContaining('Exact !'), findsOneWidget);
    });
  });
}
