import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/intelligence/item_quality_gate.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/resources/resource_rag_service.dart';

class CourseDesignReport {
  final bool ok;
  final String message;
  final ContentReviewItem? stagedItem;

  const CourseDesignReport({
    required this.ok,
    required this.message,
    this.stagedItem,
  });
}

/// Specialist #3 (Content Designer) + Independent Blind Verification Gate.
/// Designs structured A2–C1 TOEFL 2026 lessons targeting the learner's real
/// weaknesses, verifies quiz consistency via a blind second pass, and stages
/// them in `content_review_queue` (`pending_review`) before publication.
class ContentDesignerService {
  ContentDesignerService._();
  static final ContentDesignerService instance = ContentDesignerService._();

  final _intelRepo = IntelligenceRepository.instance;

  /// Designs a targeted course for `targetSubskill` (or automatically selects
  /// the learner's #1 weakest subskill from LearnerAnalystService).
  Future<CourseDesignReport> designTargetedCourse({
    SubskillMastery? targetSubskill,
  }) async {
    final snapshot = await LearnerAnalystService.instance.analyzeLearner();
    final chosen = targetSubskill ?? snapshot.weakestDomain.weakestSubskill;

    // Ground the course in validated local RAG resources when available
    final citations = await ResourceRagService.instance.retrieve(
      query: '${chosen.labelFr} ${chosen.domain} ${chosen.cefrLevel}',
      userLevel: chosen.cefrLevel,
      usedIn: 'course_designer',
      limit: 2,
      logUsage: false,
    );
    final ragContext =
        ResourceRagService.instance.formatRagContextForPrompt(citations);

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final courseId = 'gen-${chosen.subskillKey}-$stamp';

    Map<String, dynamic>? payload = await _generateCourseWithGemini(
      courseId: courseId,
      subskill: chosen,
      ragContext: ragContext,
    );

    bool usedAi = payload != null;
    payload ??= _buildDeterministicFallbackCourse(
      courseId: courseId,
      subskill: chosen,
    );

    // Barrier 1: Deterministic structural integrity check
    final structCheck = _validateCourseStructure(payload);
    if (!structCheck.valid) {
      return CourseDesignReport(
        ok: false,
        message: 'Cours rejeté au contrôle structurel : ${structCheck.reason}',
      );
    }

    // Barrier 2: Independent blind quiz check (second Gemini call WITHOUT answer keys)
    bool blindPassed = false;
    double evalScore = usedAi ? 0.84 : 0.78;
    String evalNotes = usedAi
        ? 'Contrôle structurel OK.'
        : 'Cours modèle hors-ligne (sans clé Gemini active).';

    if (usedAi) {
      final blind = await _runBlindQuizVerification(
        payload['quiz'] as List<dynamic>,
      );
      blindPassed = blind.passed;
      evalScore = blind.score;
      evalNotes = blind.notes;
    }

    final now = DateTime.now().toIso8601String();
    final reviewItem = ContentReviewItem(
      id: courseId,
      itemType: 'course',
      domain: chosen.domain,
      cefrLevel: (payload['level'] as String?) ?? chosen.cefrLevel,
      title: (payload['title'] as String?) ?? chosen.labelFr,
      payloadJson: json.encode(payload),
      evaluatorScore: evalScore,
      blindCheckPassed: blindPassed,
      evaluatorNotes: evalNotes,
      status: 'pending_review',
      createdAt: now,
    );

    await _intelRepo.enqueueForReview(reviewItem);

    return CourseDesignReport(
      ok: true,
      stagedItem: reviewItem,
      message:
          'Cours « ${reviewItem.title} » conçu et envoyé en file de validation (${(evalScore * 100).round()} % · ${blindPassed ? "Contrôle aveugle OK" : "À vérifier"}) !',
    );
  }

  Future<Map<String, dynamic>?> _generateCourseWithGemini({
    required String courseId,
    required SubskillMastery subskill,
    required String ragContext,
  }) async {
    final targetBand = switch (subskill.cefrLevel) {
      'A2' => 3.0,
      'B1' => 3.5,
      'B2' => 4.5,
      _ => 5.5,
    };

    final prompt = '''
Tu es le **Content Designer & Teacher Agent** de MYTOEFL (TOEFL iBT 2026 + anglais général A2–C1).
Conçois un cours complet, original et pédagogique en français avec exemples en anglais naturel pour un apprenant francophone.

Sous-compétence ciblée : ${subskill.labelFr} (domaine: ${subskill.domain}, niveau: ${subskill.cefrLevel}, maîtrise actuelle: ${subskill.masteryPct.round()} %)
${ragContext.isNotEmpty ? '\n$ragContext\n' : ''}

Retourne UNIQUEMENT un objet JSON valide (sans markdown, sans texte autour) avec exactement cette structure :
{
  "id": "$courseId",
  "level": "${subskill.cefrLevel}",
  "target_band": $targetBand,
  "skill": "${subskill.domain}",
  "subskill_key": "${subskill.subskillKey}",
  "title": "Titre concis et clair du cours (max 65 caractères)",
  "duration_min": 8,
  "summary": "Résumé en 1 phrase de ce que l'élève va maîtriser.",
  "objectives": [
    "Objectif pédagogique concret 1",
    "Objectif pédagogique concret 2"
  ],
  "prerequisites": [
    "Prérequis court 1"
  ],
  "rule_fr": "Explication claire, structurée et concrète en français (4 à 6 phrases max, lisible sur mobile).",
  "examples_en": [
    "Example sentence 1 in natural academic English. (courte note FR)",
    "Example sentence 2 in natural academic English. (courte note FR)",
    "Example sentence 3 in natural academic English. (courte note FR)"
  ],
  "toefl_trap": "Le piège francophone ou piège TOEFL 2026 le plus fréquent à éviter absolument.",
  "quiz": [
    {
      "question": "Question 1 en anglais (format TOEFL clair, un seul bon choix indiscutable)",
      "choices": ["Choix A", "Choix B", "Choix C", "Choix D"],
      "answer": "Chaîne exacte identique à l'un des 4 choix",
      "explanation": "Explication courte et précise en français."
    },
    {
      "question": "Question 2 en anglais",
      "choices": ["Choix A", "Choix B", "Choix C", "Choix D"],
      "answer": "Chaîne exacte identique à l'un des 4 choix",
      "explanation": "Explication courte en français."
    },
    {
      "question": "Question 3 en anglais",
      "choices": ["Choix A", "Choix B", "Choix C", "Choix D"],
      "answer": "Chaîne exacte identique à l'un des 4 choix",
      "explanation": "Explication courte en français."
    }
  ]
}
''';

    final raw = await AiCoachService.instance.generateStructuredText(
      prompt,
      maxOutputTokens: 2600,
      temperature: 0.4,
    );
    if (raw == null || raw.isEmpty) return null;

    try {
      var cleaned = raw
          .trim()
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start == -1 || end <= start) return null;
      final decoded = json.decode(cleaned.substring(start, end + 1));
      if (decoded is Map<String, dynamic>) {
        decoded['id'] = courseId;
        decoded['subskill_key'] = subskill.subskillKey;
        return decoded;
      }
    } catch (e) {
      debugPrint('[ContentDesigner] JSON parse error: $e');
    }
    return null;
  }

  ({bool valid, String reason}) _validateCourseStructure(
    Map<String, dynamic> doc,
  ) {
    final title = (doc['title'] as String?)?.trim() ?? '';
    final rule = (doc['rule_fr'] as String?)?.trim() ?? '';
    final examples = doc['examples_en'];
    final quiz = doc['quiz'];
    if (title.length < 5) return (valid: false, reason: 'Titre trop court');
    if (rule.length < 30) return (valid: false, reason: 'Règle trop courte');
    if (examples is! List || examples.length < 2) {
      return (valid: false, reason: 'Au moins 2 exemples anglais requis');
    }
    if (quiz is! List || quiz.length < 3) {
      return (valid: false, reason: 'Au moins 3 questions de quiz requises');
    }
    for (int i = 0; i < quiz.length; i++) {
      final q = quiz[i];
      if (q is! Map) return (valid: false, reason: 'Question $i invalide');
      final choices = q['choices'];
      final ans = (q['answer'] as String?)?.trim() ?? '';
      if (choices is! List || choices.length != 4) {
        return (valid: false, reason: 'Question ${i + 1} sans 4 choix');
      }
      final strChoices = choices.map((e) => e.toString().trim()).toList();
      final verdict = ItemQualityGate.checkMcq(
        question: (q['question'] as String?) ?? '',
        choices: strChoices,
        answer: ans,
      );
      if (!verdict.passed) {
        return (
          valid: false,
          reason: 'Q${i + 1} : ${verdict.blockers.join(", ")}'
        );
      }
      ItemQualityGate.shuffleMcqMap(q as Map<String, dynamic>);
    }
    return (valid: true, reason: 'OK');
  }

  /// Independent blind verification: sends ONLY questions + choices (NO answers)
  /// and checks whether an independent solver agrees with every answer key.
  Future<({bool passed, double score, String notes})> _runBlindQuizVerification(
    List<dynamic> quiz,
  ) async {
    final blindItems = <Map<String, dynamic>>[];
    final expectedAnswers = <String>[];
    for (int i = 0; i < quiz.length; i++) {
      final q = quiz[i] as Map;
      blindItems.add({
        'index': i,
        'question': q['question'],
        'choices': q['choices'],
      });
      expectedAnswers.add((q['answer'] as String).trim());
    }

    final prompt = '''
Solve these TOEFL multiple-choice questions independently.
Return ONLY a raw JSON array of the exact chosen answer strings in order (same length as input, no commentary).

Questions:
${json.encode(blindItems)}
''';

    final raw = await AiCoachService.instance.generateStructuredText(
      prompt,
      maxOutputTokens: 512,
      temperature: 0.0,
    );
    if (raw == null || raw.isEmpty) {
      return (
        passed: false,
        score: 0.80,
        notes: 'Solveur aveugle indisponible — vérification manuelle recommandée.',
      );
    }

    try {
      final cleaned = raw
          .trim()
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
      final start = cleaned.indexOf('[');
      final end = cleaned.lastIndexOf(']');
      if (start == -1 || end <= start) {
        return (
          passed: false,
          score: 0.80,
          notes: 'Format solveur aveugle non reconnu — vérification manuelle.',
        );
      }
      final solved = (json.decode(cleaned.substring(start, end + 1)) as List)
          .map((e) => e.toString().trim())
          .toList();

      int matches = 0;
      for (int i = 0; i < expectedAnswers.length && i < solved.length; i++) {
        if (solved[i].toLowerCase() == expectedAnswers[i].toLowerCase()) {
          matches++;
        }
      }
      final agreement = matches / expectedAnswers.length;
      final passed = matches == expectedAnswers.length;
      final score = double.parse((0.65 + agreement * 0.32).toStringAsFixed(2));
      return (
        passed: passed,
        score: score,
        notes: passed
            ? 'Contrôle aveugle validé : $matches/${expectedAnswers.length} réponses concordantes.'
            : 'Divergence détectée ($matches/${expectedAnswers.length}) — vérifie les questions avant publication.',
      );
    } catch (e) {
      return (
        passed: false,
        score: 0.78,
        notes: 'Contrôle aveugle incomplet ($e).',
      );
    }
  }

  Map<String, dynamic> _buildDeterministicFallbackCourse({
    required String courseId,
    required SubskillMastery subskill,
  }) {
    return {
      'id': courseId,
      'level': subskill.cefrLevel,
      'target_band': 4.5,
      'skill': subskill.domain,
      'subskill_key': subskill.subskillKey,
      'title': 'Atelier ciblé : ${subskill.labelFr}',
      'duration_min': 8,
      'summary':
          'Fiche de remédiation hors-ligne ciblant ta sous-compétence prioritaire (${subskill.labelFr}).',
      'objectives': [
        'Identifier les structures clés attendues au TOEFL 2026 sur ${subskill.labelFr}',
        'Éviter les erreurs de précision les plus fréquentes',
      ],
      'prerequisites': ['Bases ${subskill.cefrLevel}'],
      'rule_fr':
          'Pour progresser rapidement sur « ${subskill.labelFr} », procède toujours en 3 temps : repère d\'abord les mots-clés ou marqueurs logiques (however, despite, since/for), élimine les distracteurs hors-sujet, puis relis la phrase complète pour vérifier la cohérence grammaticale et le registre académique.',
      'examples_en': [
        'Despite the limited timeframe, the research team delivered accurate findings. (connecteur de contraste + groupe nominal)',
        'Students have been preparing for the revised TOEFL format for several months. (durée en cours → Present Perfect Continuous)',
        'Furthermore, citing a concrete example strengthens your argument to band 5/6. (connecteur d\'addition C1)',
      ],
      'toefl_trap':
          'Ne choisis jamais une réponse uniquement parce qu\'elle reprend un mot du texte : vérifie toujours la relation logique exacte (cause, contraste, condition).',
      'quiz': [
        {
          'question': '_____ the strict deadline, the group completed the experiment on schedule.',
          'choices': ['Although', 'Despite', 'However', 'Because'],
          'answer': 'Despite',
          'explanation': 'Devant un groupe nominal ("the strict deadline"), on utilise la préposition "Despite".',
        },
        {
          'question': 'She has been studying academic English _____ two years.',
          'choices': ['since', 'for', 'during', 'ago'],
          'answer': 'for',
          'explanation': 'Devant une durée ("two years"), on utilise "for" avec le Present Perfect Continuous.',
        },
        {
          'question': 'Which connector best introduces an additional supporting argument in an Academic Discussion?',
          'choices': ['Furthermore', 'Meanwhile', 'Whereas', 'Unless'],
          'answer': 'Furthermore',
          'explanation': '"Furthermore" introduit un argument supplémentaire au registre académique C1.',
        },
      ],
    };
  }
}
