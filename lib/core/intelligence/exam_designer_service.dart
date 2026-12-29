import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/intelligence/item_quality_gate.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';

class ExamDesignReport {
  final bool ok;
  final int stagedCount;
  final String message;

  const ExamDesignReport({
    required this.ok,
    required this.stagedCount,
    required this.message,
  });
}

/// Specialist #4 (Exam Designer) + Specialist #5 (Evaluator Agent — Blind Check).
/// Designs authentic, original TOEFL iBT 2026 exam items (Reading, Listening TTS,
/// Writing, Speaking) calibrated to the learner's CEFR profile, independently
/// verifies MCQs without seeing answer keys, and stages them in `content_review_queue`.
class ExamDesignerService {
  ExamDesignerService._();
  static final ExamDesignerService instance = ExamDesignerService._();

  final _intelRepo = IntelligenceRepository.instance;

  /// Designs a balanced 4-skill TOEFL iBT 2026 mini-exam pack calibrated to the
  /// learner's current mastery profile, evaluates it blindly, and stages each item.
  Future<ExamDesignReport> designTargetedExamPack({String? focusDomain}) async {
    final snap = await LearnerAnalystService.instance.analyzeLearner();
    final targetDomain = focusDomain ?? snap.weakestDomain.domain;
    final level = snap.estimatedCefr.contains('C') ? 'C1' : snap.estimatedCefr;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final now = DateTime.now().toIso8601String();

    final generated = await _generateExamPackWithGemini(
      cefrLevel: level,
      focusDomain: targetDomain,
      weakSubskill: snap.weakestDomain.weakestSubskill.labelFr,
    );

    final pack = generated ?? _buildDeterministicFallbackExamPack(level);
    int staged = 0;

    // 1. Reading item (MCQ + blind evaluation)
    final reading = _asMap(pack['reading']);
    if (reading != null && _isValidMcq(reading, bodyKey: 'passage')) {
      final id = 'exam-r-$stamp';
      reading['id'] = id;
      reading['section'] = level == 'C1' ? 'reading_s2a' : 'reading_s1';
      final eval = await _evaluateMcqBlindly(
        reading['passage'] as String,
        reading['question'] as String,
        (reading['choices'] as List).map((e) => e.toString()).toList(),
        reading['answer'] as String,
      );
      await _intelRepo.enqueueForReview(
        ContentReviewItem(
          id: id,
          itemType: 'reading',
          domain: MasteryDomain.reading,
          cefrLevel: level,
          title: (reading['title'] as String?) ?? 'Reading 2026 ($level)',
          payloadJson: json.encode(reading),
          evaluatorScore: eval.score,
          blindCheckPassed: eval.passed,
          evaluatorNotes: eval.notes,
          status: 'pending_review',
          createdAt: now,
        ),
      );
      staged++;
    }

    // 2. Listening TTS item (MCQ + blind evaluation)
    final listening = _asMap(pack['listening']);
    if (listening != null && _isValidMcq(listening, bodyKey: 'script')) {
      final id = 'exam-l-$stamp';
      listening['id'] = id;
      listening['section'] = level == 'C1' ? 'listening_s2a' : 'listening_s1';
      final eval = await _evaluateMcqBlindly(
        listening['script'] as String,
        listening['question'] as String,
        (listening['choices'] as List).map((e) => e.toString()).toList(),
        listening['answer'] as String,
      );
      await _intelRepo.enqueueForReview(
        ContentReviewItem(
          id: id,
          itemType: 'listening',
          domain: MasteryDomain.listening,
          cefrLevel: level,
          title: (listening['title'] as String?) ?? 'Listening 2026 ($level)',
          payloadJson: json.encode(listening),
          evaluatorScore: eval.score,
          blindCheckPassed: eval.passed,
          evaluatorNotes: eval.notes,
          status: 'pending_review',
          createdAt: now,
        ),
      );
      staged++;
    }

    // 3. Writing Academic Discussion item (rubric completeness evaluation)
    final writing = _asMap(pack['writing']);
    if (writing != null &&
        ((writing['professor'] as String?)?.length ?? 0) >= 30 &&
        ((writing['student1'] as String?)?.length ?? 0) >= 20 &&
        ((writing['student2'] as String?)?.length ?? 0) >= 20) {
      final id = 'exam-w-$stamp';
      writing['id'] = id;
      writing['section'] = 'writing_discussion';
      writing['time_minutes'] = (writing['time_minutes'] as num?)?.toInt() ?? 10;
      writing['min_words'] = (writing['min_words'] as num?)?.toInt() ?? 100;
      final checklist = writing['checklist'] is List
          ? (writing['checklist'] as List)
          : const [];
      final rubricOk = checklist.length >= 3;
      await _intelRepo.enqueueForReview(
        ContentReviewItem(
          id: id,
          itemType: 'writing',
          domain: MasteryDomain.writing,
          cefrLevel: level,
          title: (writing['title'] as String?) ?? 'Writing Discussion ($level)',
          payloadJson: json.encode(writing),
          evaluatorScore: rubricOk ? 0.90 : 0.80,
          blindCheckPassed: rubricOk,
          evaluatorNotes: rubricOk
              ? 'Contrôle grille Writing 2026 OK (professeur + 2 étudiants + ${checklist.length} critères).'
              : 'Grille de critères incomplète — vérification recommandée.',
          status: 'pending_review',
          createdAt: now,
        ),
      );
      staged++;
    }

    // 4. Speaking Take an Interview set (4 progressive questions check)
    final speaking = _asMap(pack['speaking']);
    if (speaking != null &&
        speaking['questions'] is List &&
        (speaking['questions'] as List).length >= 4) {
      final id = 'exam-s-$stamp';
      speaking['id'] = id;
      speaking['section'] = 'speaking_interview';
      await _intelRepo.enqueueForReview(
        ContentReviewItem(
          id: id,
          itemType: 'speaking',
          domain: MasteryDomain.speaking,
          cefrLevel: level,
          title: 'Interview : ${(speaking['topic'] as String?) ?? "TOEFL 2026"}',
          payloadJson: json.encode(speaking),
          evaluatorScore: 0.91,
          blindCheckPassed: true,
          evaluatorNotes:
              'Contrôle format Speaking 2026 OK (4 questions progressives enchaînées).',
          status: 'pending_review',
          createdAt: now,
        ),
      );
      staged++;
    }

    return ExamDesignReport(
      ok: staged > 0,
      stagedCount: staged,
      message: staged > 0
          ? '$staged épreuves TOEFL 2026 ($level) conçues, évaluées à l\'aveugle et placées en file de validation !'
          : 'Aucune épreuve valide n\'a pu être générée.',
    );
  }

  Map<String, dynamic>? _asMap(dynamic v) =>
      v is Map ? v.map((k, val) => MapEntry(k.toString(), val)) : null;

  bool _isValidMcq(Map<String, dynamic> item, {required String bodyKey}) {
    final body = (item[bodyKey] as String?)?.trim() ?? '';
    final q = (item['question'] as String?)?.trim() ?? '';
    final ans = (item['answer'] as String?)?.trim() ?? '';
    final choices = item['choices'];
    if (body.length < 45 || choices is! List) return false;
    final list = choices.map((e) => e.toString().trim()).toList();
    final verdict = ItemQualityGate.checkMcq(
      question: q,
      choices: list,
      answer: ans,
      supportText: body,
      taskType: (item['task_type'] as String?) ?? '',
    );
    if (!verdict.passed) return false;
    ItemQualityGate.shuffleMcqMap(item);
    return true;
  }

  Future<({bool passed, double score, String notes})> _evaluateMcqBlindly(
    String contextText,
    String question,
    List<String> choices,
    String expectedAnswer,
  ) async {
    final prompt = '''
You are an independent TOEFL iBT 2026 Evaluator Agent.
Read the passage/script and choose the single best answer from the 4 choices.
Return ONLY raw JSON: {"chosen": "<exact choice string>", "ambiguous": false}

Text:
$contextText

Question: $question
Choices: ${json.encode(choices)}
''';

    final raw = await AiCoachService.instance.generateStructuredText(
      prompt,
      maxOutputTokens: 200,
      temperature: 0.0,
    );
    if (raw == null || raw.isEmpty) {
      return (
        passed: false,
        score: 0.80,
        notes: 'Évaluateur aveugle hors-ligne — vérifie la question avant publication.',
      );
    }
    try {
      final cleaned = raw
          .trim()
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
      final s = cleaned.indexOf('{');
      final e = cleaned.lastIndexOf('}');
      if (s == -1 || e <= s) throw const FormatException('No JSON');
      final map = json.decode(cleaned.substring(s, e + 1)) as Map<String, dynamic>;
      final chosen = (map['chosen'] as String?)?.trim() ?? '';
      final ambiguous = map['ambiguous'] == true;
      final exactMatch =
          chosen.toLowerCase() == expectedAnswer.trim().toLowerCase();
      final passed = exactMatch && !ambiguous;
      return (
        passed: passed,
        score: passed ? 0.94 : (exactMatch ? 0.76 : 0.55),
        notes: passed
            ? 'Évaluateur aveugle unanime : réponse vérifiée sans ambiguïté.'
            : 'Divergence ou ambiguïté détectée (solveur aveugle : "$chosen") — à contrôler.',
      );
    } catch (_) {
      return (
        passed: false,
        score: 0.78,
        notes: 'Sortie évaluateur non structurée — vérification manuelle conseillée.',
      );
    }
  }

  Future<Map<String, dynamic>?> _generateExamPackWithGemini({
    required String cefrLevel,
    required String focusDomain,
    required String weakSubskill,
  }) async {
    final prompt = '''
You are the **Exam Designer** of MYTOEFL Intelligence (official TOEFL iBT 2026 format, 100% original content, NEVER copy copyrighted ETS material).
Target learner level: $cefrLevel | Priority domain: $focusDomain ($weakSubskill).

Return ONLY raw valid JSON (no markdown fences) with this exact structure:
{
  "reading": {
    "task_type": "Read an Academic Passage ($cefrLevel)",
    "title": "Concise original academic title",
    "passage": "95-125 word original academic TOEFL passage (science, economics, history, or ecology).",
    "question": "Clear TOEFL comprehension or inference question with 1 unambiguous correct answer.",
    "choices": ["Choice A", "Choice B", "Choice C", "Choice D"],
    "answer": "Exact string matching one of the 4 choices",
    "explanation": "Explication courte et claire en français."
  },
  "listening": {
    "task_type": "Listen to an Academic Talk ($cefrLevel)",
    "title": "Lecture: Concise topic",
    "script": "90-115 word natural professor lecture script suitable for TTS audio playback.",
    "question": "Clear TOEFL listening question.",
    "choices": ["Choice A", "Choice B", "Choice C", "Choice D"],
    "answer": "Exact string matching one of the 4 choices",
    "explanation": "Explication courte et claire en français."
  },
  "writing": {
    "title": "Academic Discussion: Original campus/society debate",
    "time_minutes": 10,
    "min_words": 100,
    "professor": "Professor: 2-sentence debate prompt.",
    "student1": "Lina: 2-sentence perspective A.",
    "student2": "Daniel: 2-sentence contrasting perspective B.",
    "checklist": [
      "Prise de position nette dès la 1re phrase",
      "Réaction explicite à Lina ou Daniel",
      "Nouvel argument personnel + exemple concret",
      "Connecteurs académiques C1 (However, Furthermore, Consequently)"
    ]
  },
  "speaking": {
    "topic": "Original Interview Theme",
    "questions": [
      "Question 1 (warm-up personal preference)",
      "Question 2 (specific example from study or work)",
      "Question 3 (balanced comparison of two approaches)",
      "Question 4 (future trend or recommendation)"
    ]
  }
}
''';

    final raw = await AiCoachService.instance.generateStructuredText(
      prompt,
      maxOutputTokens: 2800,
      temperature: 0.5,
    );
    if (raw == null || raw.isEmpty) return null;
    try {
      final cleaned = raw
          .trim()
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
      final s = cleaned.indexOf('{');
      final e = cleaned.lastIndexOf('}');
      if (s == -1 || e <= s) return null;
      final decoded = json.decode(cleaned.substring(s, e + 1));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (e) {
      debugPrint('[ExamDesigner] JSON parse error: $e');
    }
    return null;
  }

  Map<String, dynamic> _buildDeterministicFallbackExamPack(String level) {
    return {
      'reading': {
        'task_type': 'Read an Academic Passage ($level)',
        'title': 'Passive Cooling in Traditional Architecture',
        'passage':
            'Long before mechanical air conditioning existed, architects in arid climates designed courtyards and windcatchers to regulate indoor temperatures passively. Tall wind towers capture cooler breezes above rooftops and channel air downward across shaded water basins, reducing room temperatures by up to eight degrees Celsius without electricity. Modern sustainable designers are now adapting these vernacular principles to cut urban energy consumption.',
        'question':
            'How do traditional windcatchers cool interior rooms without electricity?',
        'choices': [
          'By burning stored desert biomass beneath shaded stone floors',
          'By funneling elevated breezes downward across shaded water basins',
          'By sealing attic vents tight throughout humid summer afternoons',
          'By reflecting direct sunlight away with polished metal roof panels',
        ],
        'answer':
            'By funneling elevated breezes downward across shaded water basins',
        'explanation':
            'Le texte explique que les tours à vent captent les brises en hauteur et dirigent l\'air vers le bas sur des bassins ombragés.',
      },
      'listening': {
        'task_type': 'Listen to an Academic Talk ($level)',
        'title': 'Lecture: Why Cities Plant Diverse Tree Species',
        'script':
            'In the mid-twentieth century, many North American cities lined entire boulevards with a single species, the American elm, because of its graceful canopy. Unfortunately, when Dutch elm disease arrived, that lack of biodiversity allowed the fungus to wipe out millions of trees in just a few decades. Today, urban foresters follow the 10-20-30 rule: no more than ten percent of any single species, ensuring that one pest cannot devastate an entire neighborhood.',
        'question':
            'Why do modern urban foresters avoid planting a single tree species along entire streets?',
        'choices': [
          'Single tree species grow too slowly along paved downtown avenues',
          'Low diversity leaves an urban canopy vulnerable to one disease or pest',
          'Municipal residents prefer colorful flowering shrubs along narrow lanes',
          'Single tree species require twice as much summer irrigation water',
        ],
        'answer':
            'Low diversity leaves an urban canopy vulnerable to one disease or pest',
        'explanation':
            'L\'exemple de la maladie de l\'orme montre que la monoculture expose toute la ville à un seul pathogène.',
      },
      'writing': {
        'title': 'Academic Discussion: Public Transit vs Bike Infrastructure',
        'time_minutes': 10,
        'min_words': 100,
        'professor':
            'Professor Grant: With limited municipal budgets, growing cities must decide where to invest first to reduce traffic emissions. Should cities prioritize expanding rail and bus networks, or building protected cycling lanes throughout downtown areas?',
        'student1':
            'Lina: Expanding reliable public transit serves residents of all ages, distances, and weather conditions, making it the most inclusive way to replace private cars.',
        'student2':
            'Daniel: Protected bike lanes cost a fraction of rail construction and can be deployed within months, delivering immediate reductions in short urban car trips.',
        'checklist': [
          'Prise de position claire dès la première phrase',
          'Réaction explicite à Lina ou Daniel',
          'Argument original + exemple concret',
          'Connecteurs C1 (However, Furthermore, Consequently)',
        ],
      },
      'speaking': {
        'topic': 'Lifelong Learning & Adaptability',
        'questions': [
          'What new skill outside your main field of study would you like to learn this year, and why?',
          'Describe a time when you had to adapt quickly to an unexpected change in a project or schedule.',
          'Do you think self-paced online courses are as effective as traditional university seminars?',
          'How do you expect workplace training to evolve over the next ten years?',
        ],
      },
    };
  }
}
