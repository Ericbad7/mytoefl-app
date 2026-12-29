import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/ai/ai_engine_client.dart';
import 'package:toefl/core/intelligence/item_quality_gate.dart';
import 'package:toefl/core/local/study_repository.dart';

class TopicVocabItem {
  final String word;
  final String translationFr;
  final String exampleEn;

  const TopicVocabItem({
    required this.word,
    required this.translationFr,
    required this.exampleEn,
  });

  factory TopicVocabItem.fromJson(Map<String, dynamic> m) => TopicVocabItem(
        word: (m['word'] ?? '').toString().trim(),
        translationFr: (m['translation_fr'] ?? '').toString().trim(),
        exampleEn: (m['example_en'] ?? '').toString().trim(),
      );

  Map<String, dynamic> toJson() => {
        'word': word,
        'translation_fr': translationFr,
        'example_en': exampleEn,
      };
}

class TopicCTestItem {
  final String sentence;
  final String prefix;
  final String answer;
  final String hintFr;

  const TopicCTestItem({
    required this.sentence,
    required this.prefix,
    required this.answer,
    required this.hintFr,
  });

  factory TopicCTestItem.fromJson(Map<String, dynamic> m) => TopicCTestItem(
        sentence: (m['sentence'] ?? '').toString(),
        prefix: (m['prefix'] ?? '').toString(),
        answer: (m['answer'] ?? '').toString().trim(),
        hintFr: (m['hint_fr'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'sentence': sentence,
        'prefix': prefix,
        'answer': answer,
        'hint_fr': hintFr,
      };
}

class TopicMcqItem {
  final String question;
  final List<String> choices;
  final String answer;
  final String explanationFr;

  const TopicMcqItem({
    required this.question,
    required this.choices,
    required this.answer,
    required this.explanationFr,
  });

  factory TopicMcqItem.fromJson(Map<String, dynamic> m) => TopicMcqItem(
        question: (m['question'] ?? '').toString(),
        choices: (m['choices'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        answer: (m['answer'] ?? '').toString(),
        explanationFr: (m['explanation_fr'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'question': question,
        'choices': choices,
        'answer': answer,
        'explanation_fr': explanationFr,
      };
}

class ToeflTopicPack {
  final String id;
  final String titleFr;
  final String titleEn;
  final String cefrLevel;
  final String inputFormat;
  final String provider;
  final bool isOnline;
  final String summaryFr;
  final String summaryEn;
  final List<String> keyIdeasFr;
  final List<TopicVocabItem> vocab;
  final String passageTitle;
  final String passageEn;
  final List<TopicCTestItem> cTestItems;
  final List<TopicMcqItem> readingQuestions;
  final String listeningScenarioFr;
  final String listeningAccent;
  final String listeningScriptEn;
  final List<TopicMcqItem> listeningQuestions;
  final String writingTaskType;
  final String writingPromptEn;
  final int writingMinWords;
  final String writingTipsFr;
  final String speakingTopicEn;
  final List<String> speakingQuestionsEn;
  final String createdAt;

  const ToeflTopicPack({
    required this.id,
    required this.titleFr,
    required this.titleEn,
    required this.cefrLevel,
    required this.inputFormat,
    required this.provider,
    required this.isOnline,
    required this.summaryFr,
    required this.summaryEn,
    required this.keyIdeasFr,
    required this.vocab,
    required this.passageTitle,
    required this.passageEn,
    required this.cTestItems,
    required this.readingQuestions,
    required this.listeningScenarioFr,
    required this.listeningAccent,
    required this.listeningScriptEn,
    required this.listeningQuestions,
    required this.writingTaskType,
    required this.writingPromptEn,
    required this.writingMinWords,
    required this.writingTipsFr,
    required this.speakingTopicEn,
    required this.speakingQuestionsEn,
    required this.createdAt,
  });

  factory ToeflTopicPack.fromJson(Map<String, dynamic> m) {
    final s1 = (m['step1_understand'] as Map?)?.cast<String, dynamic>() ?? {};
    final s2 = (m['step2_reading'] as Map?)?.cast<String, dynamic>() ?? {};
    final s3 = (m['step3_listening'] as Map?)?.cast<String, dynamic>() ?? {};
    final s4 = (m['step4_production'] as Map?)?.cast<String, dynamic>() ?? {};

    return ToeflTopicPack(
      id: (m['id'] ?? 'studio-${DateTime.now().millisecondsSinceEpoch}')
          .toString(),
      titleFr: (m['title_fr'] ?? 'Sujet TOEFL 2026').toString(),
      titleEn: (m['title_en'] ?? 'TOEFL 2026 Topic').toString(),
      cefrLevel: (m['cefr_level'] ?? 'B1').toString(),
      inputFormat: (m['input_format'] ?? 'topic').toString(),
      provider: (m['provider'] ?? 'offline').toString(),
      isOnline: m['is_online'] == true,
      summaryFr: (s1['summary_fr'] ?? '').toString(),
      summaryEn: (s1['summary_en'] ?? '').toString(),
      keyIdeasFr: (s1['key_ideas_fr'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      vocab: (s1['vocab'] as List?)
              ?.whereType<Map>()
              .map((e) => TopicVocabItem.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      passageTitle: (s2['passage_title'] ?? '').toString(),
      passageEn: (s2['passage_en'] ?? '').toString(),
      cTestItems: (s2['c_test'] as List?)
              ?.whereType<Map>()
              .map((e) => TopicCTestItem.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      readingQuestions: (s2['questions'] as List?)
              ?.whereType<Map>()
              .map((e) => TopicMcqItem.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      listeningScenarioFr: (s3['scenario_fr'] ?? '').toString(),
      listeningAccent: (s3['accent'] ?? 'US').toString(),
      listeningScriptEn: (s3['script_en'] ?? '').toString(),
      listeningQuestions: (s3['questions'] as List?)
              ?.whereType<Map>()
              .map((e) => TopicMcqItem.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      writingTaskType:
          (s4['writing_task_type'] ?? 'Write for an Academic Discussion')
              .toString(),
      writingPromptEn: (s4['writing_prompt_en'] ?? '').toString(),
      writingMinWords: (s4['writing_min_words'] as num?)?.toInt() ?? 80,
      writingTipsFr: (s4['writing_tips_fr'] ?? '').toString(),
      speakingTopicEn: (s4['speaking_topic_en'] ?? '').toString(),
      speakingQuestionsEn: (s4['speaking_questions_en'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      createdAt: (m['created_at'] ?? DateTime.now().toIso8601String()).toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title_fr': titleFr,
        'title_en': titleEn,
        'cefr_level': cefrLevel,
        'input_format': inputFormat,
        'provider': provider,
        'is_online': isOnline,
        'created_at': createdAt,
        'step1_understand': {
          'summary_fr': summaryFr,
          'summary_en': summaryEn,
          'key_ideas_fr': keyIdeasFr,
          'vocab': vocab.map((e) => e.toJson()).toList(),
        },
        'step2_reading': {
          'passage_title': passageTitle,
          'passage_en': passageEn,
          'c_test': cTestItems.map((e) => e.toJson()).toList(),
          'questions': readingQuestions.map((e) => e.toJson()).toList(),
        },
        'step3_listening': {
          'scenario_fr': listeningScenarioFr,
          'accent': listeningAccent,
          'script_en': listeningScriptEn,
          'questions': listeningQuestions.map((e) => e.toJson()).toList(),
        },
        'step4_production': {
          'writing_task_type': writingTaskType,
          'writing_prompt_en': writingPromptEn,
          'writing_min_words': writingMinWords,
          'writing_tips_fr': writingTipsFr,
          'speaking_topic_en': speakingTopicEn,
          'speaking_questions_en': speakingQuestionsEn,
        },
      };
}

/// Progressive Topic-to-TOEFL 2026 Studio Service.
/// Priority 1: MYTOEFL AI ENGINE (`POST /v1/studio/transform`).
/// Priority 2: Direct Gemini structured JSON generation (if local key exists).
/// Priority 3: Deterministic offline builder so any topic works even offline.
class TopicStudioService {
  TopicStudioService._();
  static final TopicStudioService instance = TopicStudioService._();

  static const _prefSavedPacks = 'mytoefl_saved_topic_studio_packs_v1';

  Future<ToeflTopicPack> transformInput({
    required String rawInput,
    String inputFormat = 'auto',
    String sourceUrl = '',
  }) async {
    final profile = await StudyRepository.instance.getProfile();
    final trimmed = rawInput.trim();

    // 1. Try MYTOEFL AI ENGINE (/v1/studio/transform) first
    final remoteMap = await AiEngineClient.instance.transformTopicToToefl(
      rawInput: trimmed,
      inputFormat: inputFormat,
      cefrLevel: profile.level,
      targetBand: profile.targetScore,
      sourceUrl: sourceUrl,
    );
    if (remoteMap != null) {
      final pack = ToeflTopicPack.fromJson(remoteMap);
      if (pack.readingQuestions.isNotEmpty) {
        await savePackToHistory(pack);
        return pack;
      }
    }

    // 2. Try direct structured LLM generation (works with local Gemini key or /v1/llm/generate)
    final direct = await _tryDirectLlmTransform(
      rawInput: trimmed,
      cefrLevel: profile.level,
      targetBand: profile.targetScore,
    );
    if (direct != null) {
      await savePackToHistory(direct);
      return direct;
    }

    // 3. Deterministic offline fallback
    final offline = buildOfflinePack(
      rawInput: trimmed,
      cefrLevel: profile.level,
      inputFormat: inputFormat == 'auto'
          ? (trimmed.length > 160 ? 'text' : 'topic')
          : inputFormat,
    );
    await savePackToHistory(offline);
    return offline;
  }

  Future<ToeflTopicPack?> _tryDirectLlmTransform({
    required String rawInput,
    required String cefrLevel,
    required double targetBand,
  }) async {
    final prompt = '''
Tu es le Studio Pédagogique MYTOEFL iBT 2026. Transforme ce contenu (niveau élève $cefrLevel, objectif $targetBand/6) en un parcours progressif en 4 étapes :
CONTENU :
"""
${rawInput.length > 2800 ? rawInput.substring(0, 2800) : rawInput}
"""
Retourne UNIQUEMENT un JSON valide avec exactement ces clés :
{
  "title_fr": "...",
  "title_en": "...",
  "cefr_level": "$cefrLevel",
  "step1_understand": {
    "summary_fr": "Explication progressive claire en 3-4 phrases en français",
    "summary_en": "Clear English summary calibrated for $cefrLevel",
    "key_ideas_fr": ["Idée 1", "Idée 2", "Idée 3"],
    "vocab": [{"word": "...", "translation_fr": "...", "example_en": "..."}]
  },
  "step2_reading": {
    "passage_title": "...",
    "passage_en": "Original TOEFL 2026 academic passage of 120-160 words on this topic.",
    "c_test": [{"sentence": "... pref____ ...", "prefix": "pref", "answer": "fullword", "hint_fr": "..."}],
    "questions": [{"question": "...", "choices": ["A","B","C","D"], "answer": "A", "explanation_fr": "..."}]
  },
  "step3_listening": {
    "scenario_fr": "Mini-conférence ou dialogue campus",
    "accent": "US",
    "script_en": "Natural spoken script of 100-130 words on this topic.",
    "questions": [{"question": "...", "choices": ["A","B","C","D"], "answer": "B", "explanation_fr": "..."}]
  },
  "step4_production": {
    "writing_task_type": "Write for an Academic Discussion",
    "writing_prompt_en": "...",
    "writing_min_words": 80,
    "writing_tips_fr": "...",
    "speaking_topic_en": "...",
    "speaking_questions_en": ["Q1?", "Q2?", "Q3?"]
  }
}
Inclus 5 mots de vocabulaire, 3 c_test, 3 questions Reading (answer exactement dans choices), 2 questions Listening, 3 questions Speaking.
''';

    final raw = await AiCoachService.instance.generateStructuredText(
      prompt,
      maxOutputTokens: 2800,
      temperature: 0.35,
    );
    if (raw == null || raw.isEmpty) return null;

    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start == -1 || end <= start) return null;
    try {
      final decoded = json.decode(raw.substring(start, end + 1));
      if (decoded is Map<String, dynamic>) {
        decoded['provider'] = 'gemini_direct';
        decoded['is_online'] = true;
        decoded['input_format'] = rawInput.length > 160 ? 'text' : 'topic';
        final pack = ToeflTopicPack.fromJson(decoded);
        if (_passesQualityGate(pack)) {
          return pack;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Validates generated Topic Studio packs against the unified psychometric & ETS C-Test gate.
  static bool _passesQualityGate(ToeflTopicPack pack) {
    if (pack.readingQuestions.length < 2 ||
        pack.listeningQuestions.isEmpty ||
        pack.vocab.isEmpty) {
      return false;
    }
    for (final q in pack.readingQuestions) {
      final v = ItemQualityGate.checkMcq(
        question: q.question,
        choices: q.choices,
        answer: q.answer,
        supportText: pack.passageEn,
      );
      if (!v.passed) return false;
    }
    for (final q in pack.listeningQuestions) {
      final v = ItemQualityGate.checkMcq(
        question: q.question,
        choices: q.choices,
        answer: q.answer,
        supportText: pack.listeningScriptEn,
      );
      if (!v.passed) return false;
    }
    for (final ct in pack.cTestItems) {
      final v = ItemQualityGate.checkCTestBlank(
        prefix: ct.prefix,
        answer: ct.answer,
        sentence: ct.sentence,
      );
      if (!v.passed) return false;
    }
    return true;
  }

  /// Deterministic offline fallback so the Studio works 100% even without Internet.
  static ToeflTopicPack buildOfflinePack({
    required String rawInput,
    required String cefrLevel,
    String inputFormat = 'topic',
  }) {
    final cleaned = rawInput.replaceAll(RegExp(r'\s+'), ' ').trim();
    final shortTopic = cleaned.isEmpty
        ? 'Modern Education & Technology'
        : (cleaned.length > 75 ? '${cleaned.substring(0, 75)}…' : cleaned);

    return ToeflTopicPack(
      id: 'studio-offline-${DateTime.now().millisecondsSinceEpoch}',
      titleFr: 'Comprendre & Transformer : $shortTopic',
      titleEn: 'TOEFL 2026 Focus: $shortTopic',
      cefrLevel: cefrLevel,
      inputFormat: inputFormat,
      provider: 'offline_local',
      isOnline: false,
      summaryFr:
          'Ce parcours transforme « $shortTopic » pas à pas en format TOEFL iBT 2026 (niveau $cefrLevel). Commence par maîtriser les idées clés et le vocabulaire ci-dessous, puis entraîne-toi sur Reading, Listening, Writing et Speaking.',
      summaryEn:
          'Understanding "$shortTopic" step by step helps you build academic reading, listening, writing, and speaking skills. Focus on the main argument, supporting evidence, and practical consequences.',
      keyIdeasFr: [
        'Comprendre l\'enjeu principal de « $shortTopic »',
        'Distinguer les avantages concrets et les limites du sujet',
        'Savoir argumenter en anglais avec des connecteurs (However, Although, Therefore)',
      ],
      vocab: const [
        TopicVocabItem(
          word: 'significant',
          translationFr: 'important / significatif',
          exampleEn: 'This topic has a significant effect on modern students.',
        ),
        TopicVocabItem(
          word: 'evidence',
          translationFr: 'preuve / donnée factuelle',
          exampleEn: 'Strong evidence makes academic writing more convincing.',
        ),
        TopicVocabItem(
          word: 'challenge',
          translationFr: 'défi / obstacle',
          exampleEn: 'Although the challenge is real, practical solutions exist.',
        ),
        TopicVocabItem(
          word: 'approach',
          translationFr: 'approche / méthode',
          exampleEn: 'Experts recommend a step-by-step approach to complex subjects.',
        ),
        TopicVocabItem(
          word: 'impact',
          translationFr: 'impact / conséquence',
          exampleEn: 'Researchers analyze the long-term impact on society.',
        ),
      ],
      passageTitle: 'Academic Analysis: $shortTopic',
      passageEn:
          'In academic discussions today, "$shortTopic" is frequently examined from both practical and theoretical perspectives. Although many people initially notice only its immediate advantages, careful studies reveal that lasting progress requires clear methodology and reliable evidence. Universities therefore encourage students to evaluate both opportunities and challenges before defending a conclusion.',
      cTestItems: const [
        TopicCTestItem(
          sentence: 'Many people notice only its immediate advan_____.',
          prefix: 'advan',
          answer: 'advantages',
          hintFr: 'avantages (pluriel)',
        ),
        TopicCTestItem(
          sentence: 'Lasting progress requires clear methodology and reliable evid____.',
          prefix: 'evid',
          answer: 'evidence',
          hintFr: 'preuves / données',
        ),
        TopicCTestItem(
          sentence: 'Students evaluate both opportunities and chall_____.',
          prefix: 'chall',
          answer: 'challenges',
          hintFr: 'défis (pluriel)',
        ),
      ],
      readingQuestions: [
        TopicMcqItem(
          question: 'What is the main purpose of this passage?',
          choices: [
            'To show that "$shortTopic" raises few practical concerns for students',
            'To explain why "$shortTopic" requires weighing benefits alongside evidence',
            'To argue that university seminars should focus on historical dates',
            'To suggest that theoretical perspectives matter more than field trials',
          ],
          answer:
              'To explain why "$shortTopic" requires weighing benefits alongside evidence',
          explanationFr:
              'Le texte insiste sur une analyse équilibrée mêlant avantages, preuves fiables et défis.',
        ),
        const TopicMcqItem(
          question: 'According to the passage, what does lasting progress require?',
          choices: [
            'Rapid policy shifts without empirical review',
            'Informal debates focused on early opinions',
            'Clear methodology and reliable evidence',
            'Memorizing isolated case summaries quickly',
          ],
          answer: 'Clear methodology and reliable evidence',
          explanationFr:
              'La 2e phrase indique explicitement : "clear methodology and reliable evidence".',
        ),
        const TopicMcqItem(
          question: 'The word "reliable" in the passage is closest in meaning to:',
          choices: ['trustworthy', 'temporary', 'unusual', 'partial'],
          answer: 'trustworthy',
          explanationFr: '"reliable" signifie fiable / digne de confiance ("trustworthy").',
        ),
      ],
      listeningScenarioFr: 'Mini-conférence universitaire sur : $shortTopic',
      listeningAccent: 'US',
      listeningScriptEn:
          'Good morning class. Today we are looking closely at $shortTopic. Many articles focus only on fast results. However, recent campus studies show that real improvement comes from step-by-step habits and careful reflection. For Friday, prepare one concrete example showing both an advantage and a limitation of this topic.',
      listeningQuestions: const [
        TopicMcqItem(
          question: 'What does the speaker highlight after "However"?',
          choices: [
            'Short-term articles predict campus results with high precision',
            'Real improvement comes from steady habits and careful reflection',
            'Recent campus studies are scheduled for revision next semester',
            'Students should rely on broad summaries instead of case examples',
          ],
          answer:
              'Real improvement comes from steady habits and careful reflection',
          explanationFr:
              'Le marqueur "However" introduit l\'idée centrale du professeur.',
        ),
        TopicMcqItem(
          question: 'What must students prepare for Friday?',
          choices: [
            'A concrete example showing both an advantage and a limitation',
            'A detailed historical bibliography covering twenty peer articles',
            'A written reading summary comparing three unrelated textbooks',
            'A technical vocabulary glossary prepared without course notes',
          ],
          answer: 'A concrete example showing both an advantage and a limitation',
          explanationFr:
              'À la fin de l\'audio, le professeur demande un exemple concret avec avantage et limite.',
        ),
      ],
      writingTaskType: 'Write for an Academic Discussion',
      writingPromptEn:
          'Professor: Today we discussed "$shortTopic". Do you believe its long-term advantages outweigh its main challenges? State your opinion clearly and support it with at least one concrete example.',
      writingMinWords:
          (cefrLevel == 'Pré-A1' || cefrLevel == 'A1' || cefrLevel == 'A2')
              ? 60
              : 90,
      writingTipsFr:
          'Commence par ta position claire, développe 2 arguments avec "First / However / Therefore", puis donne un exemple concret.',
      speakingTopicEn: shortTopic,
      speakingQuestionsEn: [
        'Why does "$shortTopic" interest you or matter in your daily life?',
        'What is the biggest advantage of "$shortTopic" in your opinion?',
        'What challenge or risk should people pay attention to regarding "$shortTopic"?',
      ],
      createdAt: DateTime.now().toIso8601String(),
    );
  }

  Future<List<ToeflTopicPack>> loadSavedHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefSavedPacks);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = json.decode(raw) as List<dynamic>;
      return list
          .whereType<Map>()
          .map((e) => ToeflTopicPack.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> savePackToHistory(ToeflTopicPack pack) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await loadSavedHistory();
    final updated = [
      pack,
      ...current.where((p) => p.id != pack.id),
    ].take(12).toList();
    await prefs.setString(
      _prefSavedPacks,
      json.encode(updated.map((e) => e.toJson()).toList()),
    );
  }
}
