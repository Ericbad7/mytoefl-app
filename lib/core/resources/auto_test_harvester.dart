import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/intelligence/item_quality_gate.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/core/resources/resource_sync_service.dart';

class HarvestReport {
  final bool ok;
  final int itemsAdded;
  final String topicTitle;
  final String message;

  const HarvestReport({
    required this.ok,
    required this.itemsAdded,
    this.topicTitle = '',
    required this.message,
  });
}

/// Continuously discovers fresh open-licensed (CC-BY-SA) academic articles from
/// public web APIs, converts them into original TOEFL iBT 2026 exam items
/// (Reading, Listening TTS, Writing Discussion, Speaking Interview), and stores
/// them permanently in local SQLite for offline practice.
class AutoTestHarvesterService {
  AutoTestHarvesterService._();
  static final AutoTestHarvesterService instance = AutoTestHarvesterService._();

  static const _prefAutoEnabled = 'mytoefl_auto_harvest_enabled';
  static const _prefLastHarvest = 'mytoefl_last_harvest_iso';
  static const _prefIntervalHours = 'mytoefl_auto_harvest_hours';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: {
        'User-Agent': 'MYTOEFL-StudyApp/1.0 (Educational TOEFL 2026 Trainer)',
        'Accept': 'application/json',
      },
    ),
  );

  bool _isRunning = false;
  bool get isRunning => _isRunning;

  /// Curated TOEFL-authentic academic subjects (Wikipedia CC-BY-SA).
  static const _academicTopics = [
    'Coral_reef',
    'Geothermal_energy',
    'Paleoclimatology',
    'Hydroponics',
    'Swarm_intelligence',
    'Bilingualism',
    'Desalination',
    'Permaculture',
    'Bioplastic',
    'Symbiosis',
    'Memory_consolidation',
    'Plate_tectonics',
    'Urban_planning',
    'Behavioral_economics',
    'Green_roof',
    'Archaeoastronomy',
    'Photosynthesis',
    'Acoustics',
    'Aqueduct_(water_supply)',
    'Ice_core',
    'Mangrove',
    'Tidal_power',
    'Cognitive_bias',
    'Biomimetics',
    'Neuroplasticity',
    'Microplastics',
    'Vertical_farming',
    'Carbon_capture_and_storage',
    'Echolocation',
    'Silk_Road',
    'Pollinator',
    'Ocean_acidification',
    'Passive_solar_building_design',
    'Game_theory',
    'Glaciology',
    'Linguistic_relativity',
    'Soil_erosion',
    'Bioremediation',
    'Metamorphosis',
    'Smart_grid',
  ];

  Future<bool> isAutoHarvestEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefAutoEnabled) ?? true;
  }

  Future<void> setAutoHarvestEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAutoEnabled, enabled);
  }

  Future<int> getIntervalHours() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_prefIntervalHours) ?? 12;
  }

  Future<void> setIntervalHours(int hours) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefIntervalHours, hours);
  }

  Future<DateTime?> getLastHarvestTime() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefLastHarvest);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  Future<void> _markHarvestedNow() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefLastHarvest, DateTime.now().toIso8601String());
  }

  /// Runs silently in the background on app launch when enabled and overdue.
  Future<HarvestReport?> maybeRunScheduledHarvest() async {
    if (_isRunning) return null;
    final enabled = await isAutoHarvestEnabled();
    if (!enabled) return null;

    final last = await getLastHarvestTime();
    final intervalHours = await getIntervalHours();
    final existingCount = await ResourceRepository.instance.getHarvestedExamCount();

    final isDue = existingCount == 0 ||
        last == null ||
        DateTime.now().difference(last).inHours >= intervalHours;
    if (!isDue) return null;

    // Also run Option A manifest sync silently if configured
    final manifestUrl = await ResourceSyncService.instance.getManifestUrl();
    if (manifestUrl.isNotEmpty) {
      await ResourceSyncService.instance.syncFromConfiguredManifest();
    }

    return harvestFreshTestsNow();
  }

  /// Fetches a fresh open-licensed academic article from the web and converts it
  /// into playable TOEFL iBT 2026 Reading, Listening, Writing & Speaking items.
  Future<HarvestReport> harvestFreshTestsNow() async {
    if (_isRunning) {
      return const HarvestReport(
        ok: false,
        itemsAdded: 0,
        message: 'Une collecte est déjà en cours...',
      );
    }

    _isRunning = true;
    try {
      final repo = ResourceRepository.instance;
      final seenUrls = await repo.getHarvestedSourceUrls();
      final article = await _fetchFreshOpenArticle(seenUrls);

      if (article == null) {
        return const HarvestReport(
          ok: false,
          itemsAdded: 0,
          message:
              'Impossible de joindre les sources ouvertes (vérifie ta connexion Internet).',
        );
      }

      int added = 0;
      final now = DateTime.now().toIso8601String();
      final slug = article.title
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final stamp = DateTime.now().millisecondsSinceEpoch;

      // 1. Try Gemini to craft a complete, high-quality TOEFL 2026 pack from the article
      final generated = await _generateExamPackWithGemini(article);

      if (generated != null) {
        added += await _persistGeneratedPack(
          generated: generated,
          article: article,
          slug: slug,
          stamp: stamp,
        );
      } else {
        // Fallback: build a deterministic Reading C-Test + Listening TTS item locally
        added += await _persistOfflineFallbackItem(
          article: article,
          slug: slug,
          stamp: stamp,
        );
      }

      // 2. Also index the article into Resource Intelligence (SQLite v5 RAG + Enriched Resources)
      final summaryFr = (generated?['summary_fr'] as String?)?.trim();
      final rawTags = generated?['tags'];
      final tags = rawTags is List
          ? rawTags.map((e) => e.toString().toLowerCase()).toList()
          : <String>['academic', 'reading', 'auto_harvest'];

      await repo.importBundleMap(
        {
          'schema': 'toefl_resources_v1',
          'bundle_version': 'auto-${stamp.toString().substring(6)}',
          'published_at': now,
          'sources': [
            {
              'id': 'src-wikipedia-open-auto',
              'name': 'Collecte Auto Internet — Articles Académiques (CC-BY-SA)',
              'base_url': 'https://en.wikipedia.org',
              'category': 'reading',
              'license_mode': 'open_full',
              'license_name': 'CC-BY-SA-4.0',
              'trust_score': 0.91,
              'last_crawled_at': now,
            }
          ],
          'documents': [
            {
              'id': 'doc-auto-$slug',
              'source_id': 'src-wikipedia-open-auto',
              'title': 'Article Académique : ${article.title}',
              'url': article.url,
              'category': 'reading',
              'cefr_level': 'B2',
              'target_band': 5.0,
              'summary_fr': (summaryFr != null && summaryFr.isNotEmpty)
                  ? summaryFr
                  : 'Article académique libre (CC-BY-SA) collecté automatiquement sur « ${article.title} » et transformé en exercices TOEFL iBT 2026.',
              'content_body': article.extract,
              'external_ref': article.url,
              'license_mode': 'open_full',
              'attribution': 'Wikipedia Contributors — ${article.title} (CC-BY-SA-4.0)',
              'validation_status': 'approved',
              'quality_score': 0.90,
              'toefl_relevance': 0.92,
              'collected_at': now,
              'last_verified_at': now,
              'tags': tags,
              'chunks': [
                {
                  'heading': article.title,
                  'text': article.extract,
                  'keywords': '${article.title.toLowerCase()} ${tags.join(" ")}',
                }
              ],
            }
          ],
        },
        syncType: 'auto_harvest',
      );

      await _markHarvestedNow();

      return HarvestReport(
        ok: added > 0,
        itemsAdded: added,
        topicTitle: article.title,
        message: added > 0
            ? '+$added nouveaux tests TOEFL 2026 préparés sur « ${article.title} » (en attente de validation) !'
            : 'Article collecté, mais aucun test valide généré.',
      );
    } catch (e) {
      debugPrint('[AutoHarvester] Unexpected error: $e');
      return HarvestReport(
        ok: false,
        itemsAdded: 0,
        message: 'Erreur pendant la collecte : $e',
      );
    } finally {
      _isRunning = false;
    }
  }

  Future<({String title, String extract, String url})?> _fetchFreshOpenArticle(
    Set<String> seenUrls,
  ) async {
    final rng = Random();
    final shuffled = List<String>.from(_academicTopics)..shuffle(rng);

    // Try curated academic TOEFL topics not yet harvested
    for (final topic in shuffled.take(6)) {
      final candidateUrl = 'https://en.wikipedia.org/wiki/$topic';
      if (seenUrls.contains(candidateUrl)) continue;
      try {
        final res = await _dio.get(
          'https://en.wikipedia.org/api/rest_v1/page/summary/$topic',
        );
        final data = res.data;
        if (data is Map) {
          final title = (data['title'] as String?)?.trim() ?? '';
          final extract = (data['extract'] as String?)?.trim() ?? '';
          final pageUrl = (data['content_urls']?['desktop']?['page'] as String?) ??
              candidateUrl;
          if (title.isNotEmpty && extract.length >= 220 && !seenUrls.contains(pageUrl)) {
            return (title: title, extract: extract, url: pageUrl);
          }
        }
      } catch (e) {
        debugPrint('[AutoHarvester] Topic fetch error ($topic): $e');
      }
    }

    // Fallback: Wikipedia random summary API (infinite fresh topics!)
    for (int i = 0; i < 4; i++) {
      try {
        final res = await _dio.get(
          'https://en.wikipedia.org/api/rest_v1/page/random/summary',
        );
        final data = res.data;
        if (data is Map && data['type'] == 'standard') {
          final title = (data['title'] as String?)?.trim() ?? '';
          final extract = (data['extract'] as String?)?.trim() ?? '';
          final pageUrl =
              (data['content_urls']?['desktop']?['page'] as String?) ?? '';
          if (title.isNotEmpty &&
              extract.length >= 240 &&
              pageUrl.isNotEmpty &&
              !seenUrls.contains(pageUrl)) {
            return (title: title, extract: extract, url: pageUrl);
          }
        }
      } catch (e) {
        debugPrint('[AutoHarvester] Random fetch error: $e');
      }
    }

    return null;
  }

  Future<Map<String, dynamic>?> _generateExamPackWithGemini(
    ({String title, String extract, String url}) article,
  ) async {
    final prompt = '''
You are an expert TOEFL iBT 2026 exam author.
Using the open-licensed academic excerpt below, create an original TOEFL iBT 2026 practice mini-pack.
Return ONLY valid raw JSON (no markdown fences, no commentary).

Source title: ${article.title}
Source excerpt:
${article.extract}

Required exact JSON structure:
{
  "summary_fr": "2 sentences in French summarizing this topic for a TOEFL student.",
  "tags": ["tag1", "tag2", "tag3", "tag4"],
  "reading_s1": {
    "task_type": "Read an Academic Passage",
    "title": "${article.title}",
    "passage": "80-110 word original academic TOEFL passage based on the facts above.",
    "question": "Clear factual or vocabulary-in-context question in English.",
    "choices": ["Choice A", "Choice B", "Choice C", "Choice D"],
    "answer": "Exact string matching one of the 4 choices",
    "explanation": "Short clear explanation in French."
  },
  "reading_s2a": {
    "task_type": "Read an Academic Passage (C1)",
    "title": "${article.title} — Advanced Analysis",
    "passage": "90-120 word C1 academic passage with a nuance, contrast or implication.",
    "question": "C1 inference or rhetorical purpose question.",
    "choices": ["Choice A", "Choice B", "Choice C", "Choice D"],
    "answer": "Exact string matching one of the 4 choices",
    "explanation": "Short clear C1 explanation in French."
  },
  "listening_s2a": {
    "task_type": "Listen to an Academic Talk (C1)",
    "title": "Lecture: ${article.title}",
    "script": "85-115 word natural university professor mini-lecture script explaining this topic and an implication.",
    "question": "TOEFL listening comprehension question.",
    "choices": ["Choice A", "Choice B", "Choice C", "Choice D"],
    "answer": "Exact string matching one of the 4 choices",
    "explanation": "Short clear explanation in French."
  },
  "writing_discussion": {
    "title": "Academic Discussion: ${article.title}",
    "time_minutes": 10,
    "min_words": 100,
    "professor": "Professor: A debate question related to ${article.title} (2 sentences).",
    "student1": "Alex: One clear opinion supporting side A (2 sentences).",
    "student2": "Priya: A contrasting opinion supporting side B (2 sentences).",
    "checklist": [
      "Position claire dès la première phrase",
      "Réaction explicite à Alex ou Priya",
      "Argument personnel + exemple concret",
      "Connecteurs C1 (However, Furthermore, Consequently)",
      "100–140 mots relus"
    ]
  },
  "speaking_interview": {
    "topic": "${article.title} & Society",
    "questions": [
      "Question 1 (general opinion about this topic)",
      "Question 2 (personal experience or observation)",
      "Question 3 (pros/cons or trade-off)",
      "Question 4 (future outlook in 10 years)"
    ]
  }
}
''';

    final raw = await AiCoachService.instance.generateStructuredText(
      prompt,
      maxOutputTokens: 2800,
      temperature: 0.45,
    );
    if (raw == null || raw.isEmpty) return null;

    try {
      var cleaned = raw.trim();
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start == -1 || end <= start) return null;
      final decoded = json.decode(cleaned.substring(start, end + 1));
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (e) {
      debugPrint('[AutoHarvester] JSON parse error: $e');
    }
    return null;
  }

  bool _isValidMcq(Map<String, dynamic> item, {required String bodyKey}) {
    final body = (item[bodyKey] as String?)?.trim() ?? '';
    final q = (item['question'] as String?)?.trim() ?? '';
    final answer = (item['answer'] as String?)?.trim() ?? '';
    final choices = item['choices'];
    if (body.length < 40 || choices is! List) return false;
    final strChoices = choices.map((e) => e.toString().trim()).toList();
    final verdict = ItemQualityGate.checkMcq(
      question: q,
      choices: strChoices,
      answer: answer,
      supportText: body,
      taskType: (item['task_type'] as String?) ?? '',
    );
    if (!verdict.passed) return false;
    ItemQualityGate.shuffleMcqMap(item);
    return true;
  }

  /// Phase 1 governance fix: stage all newly harvested items in `content_review_queue`
  /// (`pending_review`) rather than publishing unverified items directly into exams.
  Future<void> _stageHarvestedItem({
    required String id,
    required String itemType,
    required String domain,
    required String cefrLevel,
    required String section,
    required String title,
    required String sourceUrl,
    required Map<String, dynamic> payload,
    required double score,
    required String notes,
  }) async {
    final enriched = Map<String, dynamic>.from(payload)
      ..['id'] = id
      ..['section'] = section
      ..['source_url'] = sourceUrl;

    await IntelligenceRepository.instance.enqueueForReview(
      ContentReviewItem(
        id: id,
        itemType: itemType,
        domain: domain,
        cefrLevel: cefrLevel,
        title: title,
        payloadJson: json.encode(enriched),
        evaluatorScore: score,
        blindCheckPassed: false,
        evaluatorNotes: notes,
        status: 'pending_review',
        createdAt: DateTime.now().toIso8601String(),
      ),
    );
  }

  Future<int> _persistGeneratedPack({
    required Map<String, dynamic> generated,
    required ({String title, String extract, String url}) article,
    required String slug,
    required int stamp,
  }) async {
    int saved = 0;

    Map<String, dynamic>? asMap(dynamic v) => v is Map
        ? v.map((k, val) => MapEntry(k.toString(), val))
        : null;

    // 1. Reading Stage 1
    final r1 = asMap(generated['reading_s1']);
    if (r1 != null && _isValidMcq(r1, bodyKey: 'passage')) {
      final id = 'auto-r1-$slug-$stamp';
      await _stageHarvestedItem(
        id: id,
        itemType: 'reading',
        domain: MasteryDomain.reading,
        cefrLevel: 'B2',
        section: 'reading_s1',
        title: (r1['title'] as String?) ?? article.title,
        sourceUrl: article.url,
        payload: r1,
        score: 0.84,
        notes: 'Collecté depuis Wikipedia CC-BY-SA (« ${article.title} ») — à valider avant publication.',
      );
      saved++;
    }

    // 2. Reading Stage 2 Advanced
    final r2a = asMap(generated['reading_s2a']);
    if (r2a != null && _isValidMcq(r2a, bodyKey: 'passage')) {
      final id = 'auto-r2a-$slug-$stamp';
      await _stageHarvestedItem(
        id: id,
        itemType: 'reading',
        domain: MasteryDomain.reading,
        cefrLevel: 'C1',
        section: 'reading_s2a',
        title: (r2a['title'] as String?) ?? article.title,
        sourceUrl: article.url,
        payload: r2a,
        score: 0.84,
        notes: 'Collecté depuis Wikipedia CC-BY-SA (« ${article.title} ») — à valider avant publication.',
      );
      saved++;
    }

    // 3. Listening Academic Talk (TTS offline)
    final l2a = asMap(generated['listening_s2a']);
    if (l2a != null && _isValidMcq(l2a, bodyKey: 'script')) {
      final id = 'auto-l2a-$slug-$stamp';
      await _stageHarvestedItem(
        id: id,
        itemType: 'listening',
        domain: MasteryDomain.listening,
        cefrLevel: 'C1',
        section: 'listening_s2a',
        title: (l2a['title'] as String?) ?? 'Lecture: ${article.title}',
        sourceUrl: article.url,
        payload: l2a,
        score: 0.84,
        notes: 'Script TTS généré depuis « ${article.title} » — à valider avant publication.',
      );
      saved++;
    }

    // 4. Writing Academic Discussion
    final wd = asMap(generated['writing_discussion']);
    if (wd != null &&
        ((wd['professor'] as String?)?.isNotEmpty ?? false) &&
        ((wd['student1'] as String?)?.isNotEmpty ?? false)) {
      final id = 'auto-wd-$slug-$stamp';
      wd['time_minutes'] = (wd['time_minutes'] as num?)?.toInt() ?? 10;
      wd['min_words'] = (wd['min_words'] as num?)?.toInt() ?? 100;
      await _stageHarvestedItem(
        id: id,
        itemType: 'writing',
        domain: MasteryDomain.writing,
        cefrLevel: 'C1',
        section: 'writing_discussion',
        title: (wd['title'] as String?) ?? article.title,
        sourceUrl: article.url,
        payload: wd,
        score: 0.85,
        notes: 'Sujet Academic Discussion basé sur « ${article.title} » — à valider.',
      );
      saved++;
    }

    // 5. Speaking Interview
    final si = asMap(generated['speaking_interview']);
    if (si != null &&
        si['questions'] is List &&
        (si['questions'] as List).length >= 3) {
      final id = 'auto-si-$slug-$stamp';
      await _stageHarvestedItem(
        id: id,
        itemType: 'speaking',
        domain: MasteryDomain.speaking,
        cefrLevel: 'B2',
        section: 'speaking_interview',
        title: (si['topic'] as String?) ?? article.title,
        sourceUrl: article.url,
        payload: si,
        score: 0.85,
        notes: 'Entretien Speaking basé sur « ${article.title} » — à valider.',
      );
      saved++;
    }

    return saved;
  }

  static const _academicDistractorBank = [
    'significant',
    'environment',
    'development',
    'structure',
    'mechanism',
    'distribution',
    'phenomenon',
    'temperature',
    'population',
    'efficiency',
    'hypothesis',
    'sustainable',
    'atmosphere',
    'experiment',
    'adaptation',
    'alternative',
  ];

  /// Picks 3 real English distractor words (never synthetic non-words)
  /// from the article's own vocabulary or a curated academic bank.
  static List<String> buildRealFallbackDistractors(
    String target,
    String extract,
  ) {
    final targetLower = target.toLowerCase();
    final articleWords = RegExp(r'\b[a-z]{7,14}\b')
        .allMatches(extract.toLowerCase())
        .map((m) => m.group(0)!)
        .where((w) => w != targetLower)
        .toSet()
        .toList();

    final choices = <String>[targetLower];
    for (final w in articleWords) {
      if (choices.length >= 4) break;
      if (!choices.contains(w)) choices.add(w);
    }
    for (final w in _academicDistractorBank) {
      if (choices.length >= 4) break;
      if (w != targetLower && !choices.contains(w)) choices.add(w);
    }
    return choices;
  }

  /// Fallback when no Gemini key or quota reached: creates a valid vocabulary-in-context
  /// Reading item using ONLY real English words and stages it for review.
  Future<int> _persistOfflineFallbackItem({
    required ({String title, String extract, String url}) article,
    required String slug,
    required int stamp,
  }) async {
    final words = RegExp(r'\b[a-z]{8,13}\b').allMatches(article.extract).toList();
    if (words.isEmpty) return 0;
    final target = words[words.length ~/ 2].group(0)!;
    final masked = article.extract.replaceFirst(target, '________');

    final choices = buildRealFallbackDistractors(target, article.extract)
      ..shuffle();

    final id = 'auto-r1-$slug-$stamp';
    await _stageHarvestedItem(
      id: id,
      itemType: 'reading',
      domain: MasteryDomain.reading,
      cefrLevel: 'B2',
      section: 'reading_s1',
      title: '${article.title} (Auto)',
      sourceUrl: article.url,
      score: 0.76,
      notes: 'Item hors-ligne basé sur « ${article.title} » (mots réels) — à vérifier avant publication.',
      payload: {
        'id': id,
        'task_type': 'Vocabulary in Context',
        'title': article.title,
        'passage': masked,
        'question': 'Which word best completes the blank (________) in this academic passage?',
        'choices': choices,
        'answer': target.toLowerCase(),
        'explanation':
            'Le contexte académique de « ${article.title} » attend le mot exact "$target".',
        'source_url': article.url,
      },
    );
    return 1;
  }
}
