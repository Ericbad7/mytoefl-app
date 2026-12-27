import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/remote/local_database_service.dart';

class IntelligenceRepository {
  IntelligenceRepository._();
  static final IntelligenceRepository instance = IntelligenceRepository._();

  final LocalDatabaseService _dbService = LocalDatabaseService();

  Future<Database> get _db async => _dbService.database;

  /// Complete 6 domains × 30 subskills Pré-A1 → C1 + TOEFL iBT 2026 catalog.
  static const List<({String key, String domain, String labelFr, String cefr})>
      curriculumSubskills = [
    // Foundations Pré-A1 → A2 (6)
    (key: 'pre_a1_phonetics', domain: MasteryDomain.listening, labelFr: 'Sons anglais, TH/H & paires minimales', cefr: 'Pré-A1'),
    (key: 'a1_be_have_svo', domain: MasteryDomain.grammar, labelFr: 'Bases BE/HAVE, Present Simple & Do/Does', cefr: 'A1'),
    (key: 'a1_daily_vocab', domain: MasteryDomain.vocabulary, labelFr: 'Vocabulaire survie, articles & horaires', cefr: 'A1'),
    (key: 'a2_past_future_tenses', domain: MasteryDomain.grammar, labelFr: 'Past Simple, Futur & Comparatifs A2', cefr: 'A2'),
    (key: 'a2_daily_dialogues', domain: MasteryDomain.speaking, labelFr: 'Modaux & échanges quotidiens A1–A2', cefr: 'A2'),
    (key: 'a2_short_paragraphs', domain: MasteryDomain.writing, labelFr: 'Construire un paragraphe clair A2→B1', cefr: 'A2'),
    // Reading (4)
    (key: 'complete_the_words', domain: MasteryDomain.reading, labelFr: 'Complete the Words (C-Test)', cefr: 'B1'),
    (key: 'daily_life_scanning', domain: MasteryDomain.reading, labelFr: 'Read in Daily Life (Repérage)', cefr: 'B1'),
    (key: 'academic_main_idea', domain: MasteryDomain.reading, labelFr: 'Idées principales académiques', cefr: 'B2'),
    (key: 'inference_rhetoric', domain: MasteryDomain.reading, labelFr: 'Inférences & fonction rhétorique', cefr: 'C1'),
    // Listening (4)
    (key: 'choose_response', domain: MasteryDomain.listening, labelFr: 'Listen & Choose a Response', cefr: 'B1'),
    (key: 'campus_announcement', domain: MasteryDomain.listening, labelFr: 'Annonces campus & détails', cefr: 'B1'),
    (key: 'academic_conversation', domain: MasteryDomain.listening, labelFr: 'Conversations étudiant–professeur', cefr: 'B2'),
    (key: 'lecture_note_taking', domain: MasteryDomain.listening, labelFr: 'Academic Talk & prise de notes', cefr: 'C1'),
    // Writing (4)
    (key: 'build_a_sentence', domain: MasteryDomain.writing, labelFr: 'Build a Sentence (Syntaxe)', cefr: 'B1'),
    (key: 'write_an_email', domain: MasteryDomain.writing, labelFr: 'Write an Email (Registre & clarté)', cefr: 'B2'),
    (key: 'academic_discussion', domain: MasteryDomain.writing, labelFr: 'Academic Discussion (Argumentation)', cefr: 'C1'),
    (key: 'coherence_connectors', domain: MasteryDomain.writing, labelFr: 'Cohérence & connecteurs logiques', cefr: 'B2'),
    // Speaking (4)
    (key: 'listen_and_repeat', domain: MasteryDomain.speaking, labelFr: 'Listen and Repeat (Fidélité)', cefr: 'B1'),
    (key: 'interview_fluency', domain: MasteryDomain.speaking, labelFr: 'Take an Interview (Fluidité 45s)', cefr: 'B2'),
    (key: 'pronunciation_rhythm', domain: MasteryDomain.speaking, labelFr: 'Prononciation, accent & rythme', cefr: 'B2'),
    (key: 'idea_development', domain: MasteryDomain.speaking, labelFr: 'Développement & exemples P-R-E-C', cefr: 'C1'),
    // Grammar (4)
    (key: 'tenses_aspect', domain: MasteryDomain.grammar, labelFr: 'Temps verbaux (Present Perfect / Past)', cefr: 'B1'),
    (key: 'word_order_syntax', domain: MasteryDomain.grammar, labelFr: 'Ordre des mots & adverbes (SVOPT)', cefr: 'B1'),
    (key: 'prepositions_collocations', domain: MasteryDomain.grammar, labelFr: 'Prépositions & indénombrables', cefr: 'B2'),
    (key: 'c1_inversion_clauses', domain: MasteryDomain.grammar, labelFr: 'Inversions & subordonnées C1', cefr: 'C1'),
    // Vocabulary (4)
    (key: 'academic_word_list', domain: MasteryDomain.vocabulary, labelFr: 'Vocabulaire académique clé', cefr: 'B2'),
    (key: 'synonyms_paraphrase', domain: MasteryDomain.vocabulary, labelFr: 'Synonymes & paraphrases TOEFL', cefr: 'B2'),
    (key: 'french_false_friends', domain: MasteryDomain.vocabulary, labelFr: 'Faux amis francophones', cefr: 'B1'),
    (key: 'context_meaning', domain: MasteryDomain.vocabulary, labelFr: 'Sens en contexte & nuances C1', cefr: 'C1'),
  ];

  static Future<void> createTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS skill_mastery (
        subskill_key TEXT PRIMARY KEY,
        domain TEXT NOT NULL,
        label_fr TEXT NOT NULL,
        cefr_level TEXT NOT NULL DEFAULT 'B1',
        mastery_pct REAL NOT NULL DEFAULT 50.0,
        attempts INTEGER NOT NULL DEFAULT 0,
        correct_count INTEGER NOT NULL DEFAULT 0,
        avg_seconds REAL NOT NULL DEFAULT 0.0,
        confidence REAL NOT NULL DEFAULT 0.25,
        last_practiced_at TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS generated_courses (
        id TEXT PRIMARY KEY,
        level TEXT NOT NULL,
        target_band REAL NOT NULL,
        domain TEXT NOT NULL,
        subskill_key TEXT NOT NULL,
        title TEXT NOT NULL,
        duration_min INTEGER NOT NULL DEFAULT 8,
        payload_json TEXT NOT NULL,
        review_status TEXT NOT NULL DEFAULT 'approved',
        quality_score REAL NOT NULL DEFAULT 0.9,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS learning_recommendations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        domain TEXT NOT NULL,
        subskill_key TEXT NOT NULL,
        priority INTEGER NOT NULL,
        title_fr TEXT NOT NULL,
        reason_fr TEXT NOT NULL,
        action_type TEXT NOT NULL,
        action_target TEXT NOT NULL,
        is_dismissed INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS content_review_queue (
        id TEXT PRIMARY KEY,
        item_type TEXT NOT NULL,
        domain TEXT NOT NULL,
        cefr_level TEXT NOT NULL,
        title TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        evaluator_score REAL NOT NULL DEFAULT 0.0,
        blind_check_passed INTEGER NOT NULL DEFAULT 0,
        evaluator_notes TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'pending_review',
        created_at TEXT NOT NULL,
        reviewed_at TEXT NOT NULL DEFAULT ''
      )
    ''');
  }

  Future<List<SubskillMastery>> getAllSubskills() async {
    final db = await _db;
    await createTables(db);
    final rows = await db.query('skill_mastery');
    return rows.map(SubskillMastery.fromMap).toList();
  }

  Future<void> upsertSubskill(SubskillMastery item) async {
    final db = await _db;
    await createTables(db);
    await db.insert(
      'skill_mastery',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertSubskills(List<SubskillMastery> items) async {
    final db = await _db;
    await createTables(db);
    final batch = db.batch();
    for (final item in items) {
      batch.insert(
        'skill_mastery',
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> replaceRecommendations(
    List<LearningRecommendation> recs,
  ) async {
    final db = await _db;
    await createTables(db);
    await db.delete('learning_recommendations');
    final batch = db.batch();
    for (final r in recs) {
      batch.insert('learning_recommendations', r.toMap());
    }
    await batch.commit(noResult: true);
  }

  Future<List<LearningRecommendation>> getRecommendations() async {
    final db = await _db;
    await createTables(db);
    final rows = await db.query(
      'learning_recommendations',
      where: 'is_dismissed = 0',
      orderBy: 'priority ASC, id ASC',
    );
    return rows.map(LearningRecommendation.fromMap).toList();
  }

  Future<int> getPendingReviewCount() async {
    final db = await _db;
    await createTables(db);
    final rows = await db.rawQuery(
      "SELECT COUNT(*) as c FROM content_review_queue WHERE status = 'pending_review'",
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  Future<void> enqueueForReview(ContentReviewItem item) async {
    final db = await _db;
    await createTables(db);
    await db.insert(
      'content_review_queue',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<ContentReviewItem>> getReviewQueue({String? status}) async {
    final db = await _db;
    await createTables(db);
    final rows = await db.query(
      'content_review_queue',
      where: status != null ? 'status = ?' : null,
      whereArgs: status != null ? [status] : null,
      orderBy: 'created_at DESC',
    );
    return rows.map(ContentReviewItem.fromMap).toList();
  }

  /// Approves a staged item and publishes it into the active offline library
  /// (`generated_courses` for courses, `harvested_exam_items` for exam tasks).
  Future<bool> approveReviewItem(String id) async {
    final db = await _db;
    await createTables(db);
    final rows = await db.query(
      'content_review_queue',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    final item = ContentReviewItem.fromMap(rows.first);
    final now = DateTime.now().toIso8601String();

    await db.update(
      'content_review_queue',
      {'status': 'approved', 'reviewed_at': now},
      where: 'id = ?',
      whereArgs: [id],
    );

    try {
      final decoded = json.decode(item.payloadJson);
      if (decoded is Map<String, dynamic>) {
        if (item.itemType == 'course') {
          await db.insert(
            'generated_courses',
            {
              'id': (decoded['id'] as String?) ?? item.id,
              'level': (decoded['level'] as String?) ?? item.cefrLevel,
              'target_band':
                  (decoded['target_band'] as num?)?.toDouble() ?? 4.5,
              'domain': item.domain,
              'subskill_key': (decoded['subskill_key'] as String?) ?? '',
              'title': (decoded['title'] as String?) ?? item.title,
              'duration_min': (decoded['duration_min'] as num?)?.toInt() ?? 8,
              'payload_json': item.payloadJson,
              'review_status': 'approved',
              'quality_score': item.evaluatorScore,
              'created_at': now,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        } else if (decoded['section'] is String) {
          await ResourceRepository.instance.saveHarvestedExamItem(
            id: item.id,
            section: decoded['section'] as String,
            title: item.title,
            sourceUrl: (decoded['source_url'] as String?) ?? '',
            sourceTitle: 'MYTOEFL Intelligence',
            payload: decoded,
          );
        }
      }
    } catch (_) {}

    return true;
  }

  Future<void> rejectReviewItem(String id) async {
    final db = await _db;
    await createTables(db);
    await db.update(
      'content_review_queue',
      {
        'status': 'rejected',
        'reviewed_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, dynamic>>> getApprovedGeneratedCourses() async {
    final db = await _db;
    await createTables(db);
    final rows = await db.query(
      'generated_courses',
      where: "review_status = 'approved'",
      orderBy: 'created_at DESC',
    );
    final list = <Map<String, dynamic>>[];
    for (final row in rows) {
      try {
        final decoded = json.decode((row['payload_json'] as String?) ?? '');
        if (decoded is Map<String, dynamic>) {
          decoded['is_generated'] = true;
          list.add(decoded);
        }
      } catch (_) {}
    }
    return list;
  }
}
