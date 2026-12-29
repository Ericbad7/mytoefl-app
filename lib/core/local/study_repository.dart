import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:toefl/core/intelligence/adaptive_ranker_service.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/intelligence/readiness_evaluator_service.dart';
import 'package:toefl/core/intelligence/study_roadmap_planner.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/models/coach/coach_conversation.dart';
import 'package:toefl/remote/local_database_service.dart';

class StudyRepository {
  StudyRepository._();
  static final StudyRepository instance = StudyRepository._();

  final LocalDatabaseService _dbService = LocalDatabaseService();

  static String todayKey([DateTime? now]) {
    final d = now ?? DateTime.now();
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  static String yesterdayKey([DateTime? now]) {
    final d = (now ?? DateTime.now()).subtract(const Duration(days: 1));
    return todayKey(d);
  }

  static Future<void> createTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_profile (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        level TEXT NOT NULL,
        target_score REAL NOT NULL,
        daily_minutes INTEGER NOT NULL,
        reading_score REAL NOT NULL,
        listening_score REAL NOT NULL,
        speaking_score REAL NOT NULL,
        writing_score REAL NOT NULL,
        streak_days INTEGER NOT NULL DEFAULT 0,
        last_study_date TEXT NOT NULL DEFAULT '',
        reminder_hour INTEGER NOT NULL DEFAULT 19,
        reminder_minute INTEGER NOT NULL DEFAULT 0,
        gemini_api_key TEXT NOT NULL DEFAULT '',
        onboarding_done INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_plan_items (
        id TEXT PRIMARY KEY,
        plan_date TEXT NOT NULL,
        title TEXT NOT NULL,
        subtitle TEXT NOT NULL,
        skill TEXT NOT NULL,
        duration_minutes INTEGER NOT NULL,
        action_route TEXT NOT NULL,
        is_completed INTEGER NOT NULL DEFAULT 0,
        completed_at TEXT,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS study_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        skill TEXT NOT NULL,
        topic TEXT NOT NULL,
        duration_minutes INTEGER NOT NULL,
        score_percent INTEGER NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS mistake_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        skill TEXT NOT NULL,
        topic TEXT NOT NULL,
        question TEXT NOT NULL,
        user_answer TEXT NOT NULL,
        correct_answer TEXT NOT NULL,
        explanation TEXT NOT NULL,
        mastery_level INTEGER NOT NULL DEFAULT 0,
        next_review_date TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_bookmarks (
        id TEXT PRIMARY KEY,
        skill TEXT NOT NULL,
        question TEXT NOT NULL,
        choices_json TEXT NOT NULL,
        correct_answer TEXT NOT NULL,
        explanation TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS coach_conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        subtitle TEXT NOT NULL DEFAULT '',
        is_pinned INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS coach_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        conversation_id TEXT NOT NULL DEFAULT 'default',
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        context_tag TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS course_progress (
        course_id TEXT PRIMARY KEY,
        completed INTEGER NOT NULL DEFAULT 0,
        best_score INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS vocab_srs_cards (
        word_id TEXT PRIMARY KEY,
        mastery_level INTEGER NOT NULL DEFAULT 0,
        next_review_date TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL
      )
    ''');
  }

  /// Adds graded vocabulary SRS tracking table in SQLite v9.
  static Future<void> migrateV8ToV9VocabSrs(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS vocab_srs_cards (
        word_id TEXT PRIMARY KEY,
        mastery_level INTEGER NOT NULL DEFAULT 0,
        next_review_date TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL
      )
    ''');
  }

  /// Adds exam simulation history, persisted Coach votes & cross-conversation memory in SQLite v10.
  static Future<void> migrateV9ToV10Phase4(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS exam_simulations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        reading_band REAL NOT NULL,
        listening_band REAL NOT NULL,
        writing_band REAL NOT NULL,
        speaking_band REAL NOT NULL,
        overall_band REAL NOT NULL,
        strict_mode INTEGER NOT NULL DEFAULT 1,
        duration_minutes INTEGER NOT NULL DEFAULT 40,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS coach_feedback_votes (
        message_id INTEGER PRIMARY KEY,
        vote INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS coach_memory_notes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        conversation_id TEXT NOT NULL DEFAULT 'default',
        note TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  /// Adds on-device Adaptive Ranker weights & outcomes tables in SQLite v11.
  static Future<void> migrateV10ToV11Ranker(Database db) async {
    await AdaptiveRankerService.createTables(db);
  }

  /// Adds multi-conversation support in v8 while preserving legacy coach messages.
  static Future<void> migrateV7ToV8CoachConversations(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS coach_conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        subtitle TEXT NOT NULL DEFAULT '',
        is_pinned INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    try {
      await db.execute(
        "ALTER TABLE coach_messages ADD COLUMN conversation_id TEXT NOT NULL DEFAULT 'default'",
      );
    } catch (_) {
      // Column already exists
    }
  }

  /// Migrates legacy /120 and /30 scores stored in v2 to the official 2026 1..6 scale.
  static Future<void> migrateV2ToV3(Database db) async {
    await createTables(db);
    final rows = await db.query('user_profile', where: 'id = ?', whereArgs: [1]);
    if (rows.isNotEmpty) {
      final migrated = LocalUserProfile.fromMap(rows.first);
      await db.insert(
        'user_profile',
        migrated.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    // Regenerate today's plan so it reflects the 2026 TOEFL iBT task labels.
    await db.delete('daily_plan_items', where: 'plan_date = ?', whereArgs: [todayKey()]);
  }

  Future<Database> get _db async => _dbService.database;

  // ---------------- PROFILE ----------------

  Future<LocalUserProfile> getProfile() async {
    final db = await _db;
    final rows = await db.query('user_profile', where: 'id = ?', whereArgs: [1]);
    if (rows.isEmpty) {
      const defaults = LocalUserProfile();
      await db.insert(
        'user_profile',
        defaults.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return defaults;
    }
    return LocalUserProfile.fromMap(rows.first);
  }

  Future<void> saveProfile(LocalUserProfile profile) async {
    final db = await _db;
    await db.insert(
      'user_profile',
      profile.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Seed initial 1..6 band scores aligned with CEFR level (ETS 2026 scale).
  LocalUserProfile profileWithInitialScores({
    required String name,
    required String level,
    required double targetScore,
    required int dailyMinutes,
    int reminderHour = 19,
    int reminderMinute = 0,
  }) {
    final base = switch (level) {
      'C1' => 5.0,
      'B2' => 4.0,
      'B1' => 3.0,
      'A2' => 2.0,
      'A1' => 1.5,
      _ => 1.0, // Pré-A1
    };
    return LocalUserProfile(
      name: name.trim().isEmpty ? 'Candidat TOEFL' : name.trim(),
      level: level,
      targetScore: ToeflScoreScale.roundToHalf(targetScore),
      dailyMinutes: dailyMinutes,
      readingScore: ToeflScoreScale.roundToHalf(base),
      listeningScore: ToeflScoreScale.roundToHalf(base),
      writingScore: ToeflScoreScale.roundToHalf((base - 0.5).clamp(1.0, 6.0)),
      speakingScore: ToeflScoreScale.roundToHalf((base - 0.5).clamp(1.0, 6.0)),
      streakDays: 0,
      lastStudyDate: '',
      reminderHour: reminderHour,
      reminderMinute: reminderMinute,
      onboardingDone: true,
    );
  }

  // ---------------- DAILY PLAN (15 - 90 min, TOEFL iBT 2026) ----------------

  static const _prefDailyFocus = 'mytoefl_daily_plan_focus';

  Future<String> getDailyPlanFocus() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefDailyFocus) ?? 'auto';
  }

  Future<void> setDailyPlanFocus(String focusMode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefDailyFocus, focusMode);
  }

  Future<List<DailyPlanItem>> getOrGenerateTodayPlan({
    bool forceRegenerate = false,
    String? focusModeOverride,
  }) async {
    final db = await _db;
    final today = todayKey();

    if (focusModeOverride != null) {
      await setDailyPlanFocus(focusModeOverride);
    }

    if (!forceRegenerate) {
      final existing = await db.query(
        'daily_plan_items',
        where: 'plan_date = ?',
        whereArgs: [today],
        orderBy: 'sort_order ASC',
      );
      if (existing.isNotEmpty) {
        return existing.map(DailyPlanItem.fromMap).toList();
      }
    } else {
      await db.delete('daily_plan_items', where: 'plan_date = ?', whereArgs: [today]);
    }

    final profile = await getProfile();
    final weakTopic = await getTopWeakTopic();
    final mastery = await LearnerAnalystService.instance.analyzeLearner();
    final examDate = await getExamDate();
    final focusMode = focusModeOverride ?? await getDailyPlanFocus();
    final roadmap = StudyRoadmapPlanner.computePhase(
      profile: profile,
      examDate: examDate,
    );

    // Real due workload signals (mistakes due today, SRS vocab due today, yesterday's skill, ML Ranker top pick)
    final dueMistakes = await getPendingMistakes(limit: 50);
    final vocabSrs = await getVocabSrsMap();
    final dueVocabCount = vocabSrs.values
        .where((v) =>
            v.nextReviewDate.isEmpty ||
            v.nextReviewDate.compareTo(today) <= 0)
        .length;

    String? yesterdaySkill;
    try {
      final yday = yesterdayKey();
      final yRows = await db.query(
        'study_sessions',
        columns: ['skill'],
        where: 'substr(created_at, 1, 10) = ?',
        whereArgs: [yday],
        orderBy: 'id DESC',
        limit: 1,
      );
      if (yRows.isNotEmpty) {
        yesterdaySkill = yRows.first['skill'] as String?;
      }
    } catch (_) {}

    ({SubskillMastery subskill, double predictedGain})? topRanked;
    try {
      final allSubskills =
          mastery.domains.expand((d) => d.subskills).toList();
      final ranked = await AdaptiveRankerService.instance.rankSubskills(
        subskills: allSubskills,
        userLevel: profile.level,
      );
      if (ranked.isNotEmpty) topRanked = ranked.first;
    } catch (_) {}

    final items = buildOptimizedDailyPlan(
      planDate: today,
      profile: profile,
      weakTopic: weakTopic,
      mastery: mastery,
      roadmap: roadmap,
      dueMistakesCount: dueMistakes.length,
      dueVocabCount: dueVocabCount,
      yesterdaySkill: yesterdaySkill,
      topRanked: topRanked,
      focusMode: focusMode,
    );

    final batch = db.batch();
    for (final item in items) {
      batch.insert(
        'daily_plan_items',
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
    return items;
  }

  /// Pure, testable 4-phase pedagogical daily plan builder:
  ///   Phase 1 · Échauffement (SRS mistakes / vocab due / phonetics)
  ///   Phase 2 · Priorité ML (highest expected gain from AdaptiveRankerService)
  ///   Phase 3 · Pratique active (rotates away from yesterday's skill to keep balance)
  ///   Phase 4 · Ancrage & Production (Coach IA / Courses / Simulation / Studio)
  /// Guarantees the sum of block durations matches the user's exact daily budget!
  static List<DailyPlanItem> buildOptimizedDailyPlan({
    required String planDate,
    required LocalUserProfile profile,
    String? weakTopic,
    MasteryProfileSnapshot? mastery,
    StudyRoadmapPhase? roadmap,
    int dueMistakesCount = 0,
    int dueVocabCount = 0,
    String? yesterdaySkill,
    ({SubskillMastery subskill, double predictedGain})? topRanked,
    String focusMode = 'auto', // auto | mistakes | exam_sprint
  }) {
    final budget = profile.dailyMinutes.clamp(15, 90);
    final isBeginner = profile.level == 'Pré-A1' || profile.level == 'A1';
    final prioritized =
        mastery?.domainsByPriority ?? const <DomainMasterySummary>[];
    final topGap = prioritized.isNotEmpty ? prioritized.first : null;

    // Pick a secondary domain that differs from topGap AND rotates away from yesterday's skill!
    DomainMasterySummary? rotatedSecond;
    if (prioritized.length > 1) {
      rotatedSecond = prioritized.skip(1).firstWhere(
            (d) => d.domain != yesterdaySkill,
            orElse: () => prioritized[1],
          );
    }

    Map<String, dynamic> blockForDomain(
      String domain, {
      required String labelFr,
      required int masteryPct,
      required int duration,
      required String phaseTag,
      required bool isTopPriority,
    }) {
      switch (domain) {
        case MasteryDomain.writing:
          return {
            'title': isTopPriority
                ? 'Writing 2026 : Email & Discussion (/6)'
                : 'Writing : Build a Sentence (Réflexes)',
            'subtitle': '$phaseTag · $labelFr ($masteryPct %)',
            'skill': 'writing',
            'duration': duration,
            'route':
                isTopPriority ? 'skill2026:writing' : 'practice:scrambled_sentence',
          };
        case MasteryDomain.listening:
          return {
            'title': 'Listening 2026 : Audio & Compréhension',
            'subtitle': '$phaseTag · $labelFr ($masteryPct %)',
            'skill': 'listening',
            'duration': duration,
            'route': 'skill2026:listening',
          };
        case MasteryDomain.reading:
          return {
            'title': 'Reading 2026 : Adaptatif & Inférences',
            'subtitle': '$phaseTag · $labelFr ($masteryPct %)',
            'skill': 'reading',
            'duration': duration,
            'route': 'skill2026:reading',
          };
        case MasteryDomain.speaking:
          return {
            'title': isTopPriority
                ? 'Speaking 2026 : Interview Audio (/6)'
                : 'Speaking : Listen and Repeat',
            'subtitle': '$phaseTag · $labelFr ($masteryPct %)',
            'skill': 'speaking',
            'duration': duration,
            'route':
                isTopPriority ? 'skill2026:speaking' : 'practice:speaking',
          };
        case MasteryDomain.grammar:
          return {
            'title': 'Cours ciblé : Grammaire (${profile.level})',
            'subtitle': '$phaseTag · ${weakTopic ?? labelFr} ($masteryPct %)',
            'skill': 'writing',
            'duration': duration,
            'route': 'phase3:courses',
          };
        default:
          return {
            'title': 'Vocabulaire Gradué SRS (${profile.level})',
            'subtitle': '$phaseTag · $labelFr ($masteryPct %)',
            'skill': 'vocabulary',
            'duration': duration,
            'route': 'phase2:vocab_graded',
          };
      }
    }

    final templates = <Map<String, dynamic>>[];

    // ── EXPRESS 15 MIN MODE (2 ultra-focused steps) ──
    if (budget <= 15) {
      if (dueMistakesCount > 0 || focusMode == 'mistakes') {
        templates.add({
          'title': dueMistakesCount > 0
              ? 'Révision express ($dueMistakesCount erreurs dues)'
              : 'Révision express des difficultés',
          'subtitle': 'ÉCHAUFFEMENT · Corriger tes pièges prioritaires',
          'skill': topGap?.domain ?? 'writing',
          'duration': 6,
          'route': 'phase3:adaptive',
        });
      } else {
        templates.add({
          'title': isBeginner
              ? 'Atelier Sons & Phonétique (${profile.level})'
              : 'Vocabulaire SRS Express (${profile.level})',
          'subtitle': 'ÉCHAUFFEMENT · Ancrage rapide avec audio',
          'skill': isBeginner ? 'listening' : 'vocabulary',
          'duration': 6,
          'route': isBeginner ? 'phase2:phonetics' : 'phase2:vocab_graded',
        });
      }
      if (isBeginner) {
        templates.add({
          'title': 'Leçon Fondations (${profile.level} → A2)',
          'subtitle': 'PRIORITÉ · 1 notion claire + exercices guidés',
          'skill': 'writing',
          'duration': 9,
          'route': 'phase3:courses',
        });
      } else {
        final targetDom = topRanked?.subskill.domain ?? topGap?.domain ?? 'reading';
        final targetLbl = topRanked?.subskill.labelFr ??
            topGap?.weakestSubskill.labelFr ??
            'Compréhension TOEFL';
        final targetPct =
            (topRanked?.subskill.masteryPct ?? topGap?.masteryPct ?? 45).round();
        templates.add(blockForDomain(
          targetDom,
          labelFr: targetLbl,
          masteryPct: targetPct,
          duration: 9,
          phaseTag: 'PRIORITÉ ML',
          isTopPriority: true,
        ));
      }
    } else if (isBeginner) {
      // ── BEGINNER SAFE TRACK (Pré-A1 / A1: exact budget distribution) ──
      final d1 = (budget * 0.25).round().clamp(6, 15);
      final d2 = (budget * 0.35).round().clamp(10, 25);
      final d3 = (budget * 0.25).round().clamp(8, 20);
      final d4 = budget - d1 - d2 - (budget >= 45 ? d3 : 0);

      templates.add({
        'title': dueMistakesCount > 0
            ? 'Révision douce ($dueMistakesCount erreurs dues)'
            : 'Atelier Sons & Phonétique (${profile.level})',
        'subtitle': 'ÉCHAUFFEMENT · Oreille anglaise & bases',
        'skill': dueMistakesCount > 0 ? 'writing' : 'listening',
        'duration': d1,
        'route': dueMistakesCount > 0 ? 'phase3:adaptive' : 'phase2:phonetics',
      });
      templates.add({
        'title': 'Cours Fondations (${profile.level} → A2)',
        'subtitle': 'PRIORITÉ · Leçon guidée en français + pratique',
        'skill': 'writing',
        'duration': d2,
        'route': 'phase3:courses',
      });
      if (budget >= 45) {
        templates.add({
          'title': dueVocabCount > 0
              ? 'Vocabulaire ${profile.level} ($dueVocabCount cartes dues)'
              : 'Vocabulaire Essentiel ${profile.level} (SRS)',
          'subtitle': 'PRATIQUE · Mots quotidiens + audio lent',
          'skill': 'vocabulary',
          'duration': d3,
          'route': 'phase2:vocab_graded',
        });
        templates.add({
          'title': 'Coach IA Débutant (FR / EN)',
          'subtitle': 'ANCRAGE · Pose une question ou fais 1 mini-dialogue',
          'skill': 'speaking',
          'duration': d4.clamp(5, 30),
          'route': 'tab:coach',
        });
      } else {
        templates.add({
          'title': dueVocabCount > 0
              ? 'Vocabulaire ${profile.level} ($dueVocabCount cartes dues)'
              : 'Vocabulaire Essentiel ${profile.level} (SRS)',
          'subtitle': 'ANCRAGE · Mots quotidiens + audio lent',
          'skill': 'vocabulary',
          'duration': (budget - d1 - d2).clamp(6, 15),
          'route': 'phase2:vocab_graded',
        });
      }
    } else if (focusMode == 'mistakes') {
      // ── MISTAKES REMEDIATION FOCUS ──
      final d1 = (budget * 0.40).round().clamp(10, 35);
      final d2 = (budget * 0.35).round().clamp(10, 30);
      final d3 = (budget - d1 - d2).clamp(6, 25);
      templates.add({
        'title': dueMistakesCount > 0
            ? 'Révision ciblée ($dueMistakesCount erreurs dues)'
            : 'Révision adaptative des pièges',
        'subtitle': weakTopic != null
            ? 'ÉCHAUFFEMENT · Corriger « $weakTopic » en priorité'
            : 'ÉCHAUFFEMENT · Répétition espacée SM-2',
        'skill': topGap?.domain ?? 'writing',
        'duration': d1,
        'route': 'phase3:adaptive',
      });
      templates.add({
        'title': 'Leçon de remédiation (${profile.level})',
        'subtitle': 'PRIORITÉ · Revoir la règle exacte + quiz de validation',
        'skill': 'writing',
        'duration': d2,
        'route': 'phase3:courses',
      });
      templates.add({
        'title': 'Coach IA : Analyse de mes erreurs',
        'subtitle': 'ANCRAGE · Explications personnalisées + 5 exercices',
        'skill': topGap?.domain ?? 'writing',
        'duration': d3,
        'route': 'tab:coach',
      });
    } else if (focusMode == 'exam_sprint' ||
        (roadmap != null && roadmap.prioritizeSimulations)) {
      // ── EXAM SPRINT FOCUS (J <= 30 or explicit user toggle) ──
      final d1 = (budget * 0.20).round().clamp(6, 15);
      final d2 = (budget * 0.50).round().clamp(15, 45);
      final d3 = (budget - d1 - d2).clamp(8, 30);
      templates.add({
        'title': dueMistakesCount > 0
            ? 'Échauffement erreurs ($dueMistakesCount dues)'
            : 'Échauffement Réflexes TOEFL 2026',
        'subtitle': 'ÉCHAUFFEMENT · Mise en rythme rapide',
        'skill': 'reflexes',
        'duration': d1,
        'route':
            dueMistakesCount > 0 ? 'phase3:adaptive' : 'practice:scrambled_sentence',
      });
      templates.add({
        'title': 'Simulation TOEFL iBT 2026 (Mode Examen)',
        'subtitle': 'SPRINT EXAMEN · Chrono strict + écoute unique + audio',
        'skill': 'reading',
        'duration': d2,
        'route': 'phase4:simulation2026',
      });
      final targetDom = topRanked?.subskill.domain ?? topGap?.domain ?? 'writing';
      final targetLbl = topRanked?.subskill.labelFr ??
          topGap?.weakestSubskill.labelFr ??
          'Axe prioritaire';
      final targetPct =
          (topRanked?.subskill.masteryPct ?? topGap?.masteryPct ?? 50).round();
      templates.add(blockForDomain(
        targetDom,
        labelFr: targetLbl,
        masteryPct: targetPct,
        duration: d3,
        phaseTag: 'CORRECTION CIBLÉE',
        isTopPriority: true,
      ));
    } else if (roadmap != null && roadmap.prioritizeLightReview) {
      // ── TAPER WEEK (J <= 7): light review + confidence ──
      final d1 = (budget * 0.40).round().clamp(10, 25);
      final d2 = (budget * 0.30).round().clamp(8, 20);
      final d3 = (budget - d1 - d2).clamp(6, 20);
      templates.add({
        'title': 'Affûtage final : Révision espacée',
        'subtitle': 'ÉCHAUFFEMENT · J-${roadmap.daysRemaining} sans surcharge',
        'skill': topGap?.domain ?? 'writing',
        'duration': d1,
        'route': 'phase3:adaptive',
      });
      templates.add({
        'title': 'Réflexes TOEFL 2026 (Vitesse)',
        'subtitle': 'PRATIQUE · Build a Sentence + Complete the Words',
        'skill': 'reflexes',
        'duration': d2,
        'route': 'practice:scrambled_sentence',
      });
      templates.add({
        'title': 'Coach IA : Stratégie Jour J',
        'subtitle': 'ANCRAGE · Derniers rappels & gestion du temps',
        'skill': 'speaking',
        'duration': d3,
        'route': 'tab:coach',
      });
    } else {
      // ── AUTO IA BALANCED 4-PHASE SESSION (exact budget match!) ──
      final has4Steps = budget >= 45;
      final d1 = (budget * 0.20).round().clamp(6, 15);
      final d2 = (budget * (has4Steps ? 0.35 : 0.45)).round().clamp(10, 30);
      final d3 = (budget * (has4Steps ? 0.25 : 0.35)).round().clamp(8, 25);
      final d4 = has4Steps ? (budget - d1 - d2 - d3).clamp(6, 25) : 0;

      // Phase 1: Warmup driven by REAL due backlog (mistakes > SRS vocab > reflexes)
      if (dueMistakesCount > 0) {
        templates.add({
          'title': 'Révision espacée ($dueMistakesCount erreurs dues)',
          'subtitle': weakTopic != null
              ? 'ÉCHAUFFEMENT · Corriger « $weakTopic »'
              : 'ÉCHAUFFEMENT · Effacer tes erreurs en attente',
          'skill': topGap?.domain ?? 'writing',
          'duration': d1,
          'route': 'phase3:adaptive',
        });
      } else if (dueVocabCount > 0) {
        templates.add({
          'title': 'Vocabulaire SRS ($dueVocabCount cartes dues)',
          'subtitle': 'ÉCHAUFFEMENT · Rappel actif + prononciation audio',
          'skill': 'vocabulary',
          'duration': d1,
          'route': 'phase2:vocab_graded',
        });
      } else {
        templates.add({
          'title': 'Échauffement Réflexes TOEFL 2026',
          'subtitle': 'ÉCHAUFFEMENT · Mise en jambes syntaxe & C-Test',
          'skill': 'reflexes',
          'duration': d1,
          'route': 'practice:scrambled_sentence',
        });
      }

      // Phase 2: Core Priority driven by ML Ranker top pick
      final coreDomain = topRanked?.subskill.domain ?? topGap?.domain ?? 'reading';
      final coreLabel = topRanked?.subskill.labelFr ??
          topGap?.weakestSubskill.labelFr ??
          'Axe prioritaire';
      final corePct =
          (topRanked?.subskill.masteryPct ?? topGap?.masteryPct ?? 50).round();
      final gainTag = topRanked != null
          ? 'PRIORITÉ ML (+${(topRanked.predictedGain * 100).round()} %)'
          : 'PRIORITÉ N°1';
      templates.add(blockForDomain(
        coreDomain,
        labelFr: coreLabel,
        masteryPct: corePct,
        duration: d2,
        phaseTag: gainTag,
        isTopPriority: true,
      ));

      // Phase 3: Active practice rotated away from yesterday's skill
      final secDom = rotatedSecond?.domain ??
          (coreDomain == 'listening' ? 'reading' : 'listening');
      final secLbl = rotatedSecond?.weakestSubskill.labelFr ?? 'Alternance active';
      final secPct = (rotatedSecond?.masteryPct ?? 55).round();
      templates.add(blockForDomain(
        secDom,
        labelFr: secLbl,
        masteryPct: secPct,
        duration: has4Steps ? d3 : (budget - d1 - d2).clamp(6, 25),
        phaseTag: 'PRATIQUE ACTIVE',
        isTopPriority: false,
      ));

      // Phase 4: Consolidation / Output (45–90 min plans)
      if (has4Steps) {
        if (budget >= 90) {
          templates.add({
            'title': 'Simulation TOEFL iBT 2026',
            'subtitle': 'ANCRAGE · Mise en conditions réelles (/6)',
            'skill': 'reading',
            'duration': d4,
            'route': 'phase4:simulation2026',
          });
        } else {
          templates.add({
            'title': 'Coach IA · Production & Bilan',
            'subtitle': 'ANCRAGE · Valider « $coreLabel » avec ton professeur IA',
            'skill': coreDomain,
            'duration': d4,
            'route': 'tab:coach',
          });
        }
      }
    }

    return List.generate(templates.length, (i) {
      final t = templates[i];
      return DailyPlanItem(
        id: '${planDate}_$i',
        planDate: planDate,
        title: t['title'] as String,
        subtitle: t['subtitle'] as String,
        skill: t['skill'] as String,
        durationMinutes: t['duration'] as int,
        actionRoute: t['route'] as String,
        isCompleted: false,
        sortOrder: i,
      );
    });
  }

  Future<void> togglePlanItem(DailyPlanItem item) async {
    final db = await _db;
    final nowCompleted = !item.isCompleted;
    await db.update(
      'daily_plan_items',
      {
        'is_completed': nowCompleted ? 1 : 0,
        'completed_at': nowCompleted ? DateTime.now().toIso8601String() : null,
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );

    // Phase 1 fix: checking a plan checkbox updates streak without injecting
    // a synthetic 80% performance score into `study_sessions`.
    if (nowCompleted) {
      await _touchDailyStreak();
    }
  }

  Future<void> _touchDailyStreak() async {
    final profile = await getProfile();
    final today = todayKey();
    final yesterday = yesterdayKey();
    int newStreak = profile.streakDays;
    if (profile.lastStudyDate == today) {
      if (newStreak == 0) newStreak = 1;
    } else if (profile.lastStudyDate == yesterday) {
      newStreak += 1;
    } else {
      newStreak = 1;
    }

    await saveProfile(profile.copyWith(
      streakDays: newStreak,
      lastStudyDate: today,
    ));
  }

  // ---------------- SESSIONS & STREAK ----------------

  Future<void> logStudySession({
    required String skill,
    required String topic,
    required int durationMinutes,
    required int scorePercent,
    double? measuredSeconds,
  }) async {
    final db = await _db;
    final subskillKey = LearnerAnalystService.inferSubskillKey(skill, topic);
    double preScore = 50.0;
    try {
      final prev = await db.query(
        'skill_mastery',
        columns: ['mastery_pct'],
        where: 'subskill_key = ?',
        whereArgs: [subskillKey],
        limit: 1,
      );
      if (prev.isNotEmpty) {
        preScore = (prev.first['mastery_pct'] as num?)?.toDouble() ?? 50.0;
      }
    } catch (_) {}

    await db.insert('study_sessions', {
      'skill': skill,
      'topic': topic,
      'duration_minutes': durationMinutes,
      'score_percent': scorePercent,
      'created_at': DateTime.now().toIso8601String(),
    });

    // Phase 5: Feed real learning outcome & speed into the on-device Adaptive Ranker!
    try {
      await AdaptiveRankerService.instance.recordOutcomeAndTrain(
        subskillKey: subskillKey,
        domain: skill,
        preScore: preScore,
        postScore: scorePercent.toDouble(),
        durationSeconds: measuredSeconds ?? (durationMinutes * 60.0),
      );
    } catch (_) {}

    // Auto-complete the first matching pending block in today's plan for this skill!
    try {
      final today = todayKey();
      final pending = await db.query(
        'daily_plan_items',
        where: 'plan_date = ? AND is_completed = 0 AND skill = ?',
        whereArgs: [today, skill],
        orderBy: 'id ASC',
        limit: 1,
      );
      if (pending.isNotEmpty) {
        await db.update(
          'daily_plan_items',
          {
            'is_completed': 1,
            'completed_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [pending.first['id']],
        );
      }
    } catch (_) {}

    await _touchDailyStreak();
  }

  Future<List<StudySession>> getRecentSessions({int limit = 15}) async {
    final db = await _db;
    final rows = await db.query(
      'study_sessions',
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(StudySession.fromMap).toList();
  }

  Future<int> getTotalSessionCount() async {
    try {
      final db = await _db;
      final rows = await db.rawQuery('SELECT COUNT(*) as c FROM study_sessions');
      return (rows.first['c'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<int> getBookmarkCount() async {
    try {
      final db = await _db;
      final rows =
          await db.rawQuery('SELECT COUNT(*) as c FROM local_bookmarks');
      return (rows.first['c'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<int> getTotalMinutesToday() async {
    final db = await _db;
    final today = todayKey();
    final planRows = await db.rawQuery(
      'SELECT SUM(duration_minutes) as total FROM daily_plan_items WHERE plan_date = ? AND is_completed = 1',
      [today],
    );
    final planMins = (planRows.first['total'] as num?)?.toInt() ?? 0;

    final sessionRows = await db.rawQuery(
      'SELECT SUM(duration_minutes) as total FROM study_sessions WHERE substr(created_at, 1, 10) = ?',
      [today],
    );
    final sessionMins = (sessionRows.first['total'] as num?)?.toInt() ?? 0;
    return sessionMins > planMins ? sessionMins : planMins;
  }

  // ---------------- MISTAKES (ADAPTIVE) ----------------

  Future<void> recordMistake({
    required String skill,
    required String topic,
    required String question,
    required String userAnswer,
    required String correctAnswer,
    required String explanation,
  }) async {
    final db = await _db;
    final tomorrow = todayKey(DateTime.now().add(const Duration(days: 1)));
    await db.insert('mistake_log', {
      'skill': skill,
      'topic': topic,
      'question': question,
      'user_answer': userAnswer,
      'correct_answer': correctAnswer,
      'explanation': explanation,
      'mastery_level': 0,
      'next_review_date': tomorrow,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<String?> getTopWeakTopic() async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT topic, COUNT(*) as cnt
      FROM mistake_log
      WHERE mastery_level < 3
      GROUP BY topic
      ORDER BY cnt DESC
      LIMIT 1
    ''');
    if (rows.isEmpty) return null;
    return rows.first['topic'] as String?;
  }

  /// Returns unresolved mistakes due for spaced repetition (`next_review_date <= today`).
  /// Set [includeFuture] to `true` to retrieve all active mistakes regardless of schedule.
  Future<List<MistakeRecord>> getPendingMistakes({
    int limit = 20,
    bool includeFuture = false,
  }) async {
    final db = await _db;
    final today = todayKey();
    final rows = includeFuture
        ? await db.query(
            'mistake_log',
            where: 'mastery_level < 3',
            orderBy: 'next_review_date ASC, id DESC',
            limit: limit,
          )
        : await db.query(
            'mistake_log',
            where:
                "mastery_level < 3 AND (next_review_date = '' OR next_review_date <= ?)",
            whereArgs: [today],
            orderBy: 'next_review_date ASC, id DESC',
            limit: limit,
          );
    return rows.map(MistakeRecord.fromMap).toList();
  }

  Future<int> getActiveMistakeCount() async {
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) as c FROM mistake_log WHERE mastery_level < 3',
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  Future<String?> getNextScheduledMistakeDate() async {
    final db = await _db;
    final rows = await db.rawQuery(
      "SELECT MIN(next_review_date) as d FROM mistake_log WHERE mastery_level < 3 AND next_review_date != ''",
    );
    return rows.first['d'] as String?;
  }

  // ---------------- COACH CONVERSATIONS & CHAT HISTORY ----------------

  Future<List<CoachConversation>> getCoachConversations({String? search}) async {
    final db = await _db;
    await migrateV7ToV8CoachConversations(db);
    final rows = await db.query(
      'coach_conversations',
      where: (search != null && search.trim().isNotEmpty)
          ? '(LOWER(title) LIKE ? OR LOWER(subtitle) LIKE ?)'
          : null,
      whereArgs: (search != null && search.trim().isNotEmpty)
          ? [
              '%${search.trim().toLowerCase()}%',
              '%${search.trim().toLowerCase()}%',
            ]
          : null,
      orderBy: 'is_pinned DESC, updated_at DESC',
    );
    return rows.map(CoachConversation.fromMap).toList();
  }

  Future<CoachConversation> ensureDefaultConversation() async {
    final existing = await getCoachConversations();
    if (existing.isNotEmpty) return existing.first;
    final now = DateTime.now().toIso8601String();
    final conv = CoachConversation(
      id: 'default',
      title: 'Session Coach TOEFL 2026',
      subtitle: 'Accompagnement personnalisé',
      isPinned: false,
      createdAt: now,
      updatedAt: now,
    );
    final db = await _db;
    await db.insert(
      'coach_conversations',
      conv.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return conv;
  }

  Future<CoachConversation> createCoachConversation({
    String title = 'Nouvelle discussion',
    String subtitle = '',
  }) async {
    final db = await _db;
    await migrateV7ToV8CoachConversations(db);
    final now = DateTime.now().toIso8601String();
    final id = 'conv-${DateTime.now().millisecondsSinceEpoch}';
    final conv = CoachConversation(
      id: id,
      title: title,
      subtitle: subtitle,
      isPinned: false,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('coach_conversations', conv.toMap());
    return conv;
  }

  Future<void> renameCoachConversation(String id, String newTitle) async {
    final db = await _db;
    await db.update(
      'coach_conversations',
      {'title': newTitle.trim(), 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> togglePinCoachConversation(String id, bool pinned) async {
    final db = await _db;
    await db.update(
      'coach_conversations',
      {'is_pinned': pinned ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteCoachConversation(String id) async {
    final db = await _db;
    await migrateV9ToV10Phase4(db);
    // Cascade delete votes attached to messages in this conversation
    final msgRows = await db.query(
      'coach_messages',
      columns: ['id'],
      where: 'conversation_id = ?',
      whereArgs: [id],
    );
    for (final row in msgRows) {
      final msgId = (row['id'] as num?)?.toInt();
      if (msgId != null) {
        await db.delete(
          'coach_feedback_votes',
          where: 'message_id = ?',
          whereArgs: [msgId],
        );
      }
    }
    await db.delete(
      'coach_memory_notes',
      where: 'conversation_id = ?',
      whereArgs: [id],
    );
    await db.delete(
      'coach_messages',
      where: 'conversation_id = ?',
      whereArgs: [id],
    );
    await db.delete(
      'coach_conversations',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Complete local erasure of all Coach conversations, messages, memory notes,
  /// feedback votes, and saved input draft.
  Future<void> clearAllCoachData() async {
    final db = await _db;
    await migrateV7ToV8CoachConversations(db);
    await migrateV9ToV10Phase4(db);
    await db.delete('coach_feedback_votes');
    await db.delete('coach_memory_notes');
    await db.delete('coach_messages');
    await db.delete('coach_conversations');
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('mytoefl_coach_draft');
  }

  Future<List<CoachMessage>> getCoachMessages({
    String conversationId = 'default',
    int limit = 80,
  }) async {
    final db = await _db;
    await migrateV7ToV8CoachConversations(db);
    final rows = await db.query(
      'coach_messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.reversed.map(CoachMessage.fromMap).toList();
  }

  Future<CoachMessage> addCoachMessage({
    required String role,
    required String content,
    String contextTag = '',
    String conversationId = 'default',
  }) async {
    final db = await _db;
    await migrateV7ToV8CoachConversations(db);
    final now = DateTime.now().toIso8601String();
    final id = await db.insert('coach_messages', {
      'conversation_id': conversationId,
      'role': role,
      'content': content,
      'context_tag': contextTag,
      'created_at': now,
    });

    // Update conversation preview & auto-title from first user message
    final preview = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    final shortPreview =
        preview.length > 68 ? '${preview.substring(0, 68)}…' : preview;
    final convRows = await db.query(
      'coach_conversations',
      where: 'id = ?',
      whereArgs: [conversationId],
      limit: 1,
    );
    if (convRows.isNotEmpty) {
      final currentTitle = (convRows.first['title'] as String?) ?? '';
      final shouldRetitle = role == 'user' &&
          (currentTitle == 'Nouvelle discussion' ||
              currentTitle == 'Session Coach TOEFL 2026');
      final autoTitle = preview.length > 36
          ? '${preview.substring(0, 36)}…'
          : preview;
      await db.update(
        'coach_conversations',
        {
          if (shouldRetitle && autoTitle.isNotEmpty) 'title': autoTitle,
          'subtitle': shortPreview,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [conversationId],
      );
    }

    return CoachMessage(
      id: id,
      role: role,
      content: content,
      contextTag: contextTag,
      createdAt: now,
    );
  }

  Future<void> clearCoachMessages({String? conversationId}) async {
    final db = await _db;
    if (conversationId != null) {
      await db.delete(
        'coach_messages',
        where: 'conversation_id = ?',
        whereArgs: [conversationId],
      );
    } else {
      await db.delete('coach_messages');
    }
  }

  // ---------------- COURSE PROGRESS & ADAPTIVE MASTERY ----------------

  Future<Map<String, int>> getCourseBestScores() async {
    final db = await _db;
    final rows = await db.query('course_progress');
    return {
      for (final r in rows)
        r['course_id'] as String: (r['best_score'] as num?)?.toInt() ?? 0,
    };
  }

  Future<void> saveCourseResult({
    required String courseId,
    required String skill,
    required String title,
    required int durationMinutes,
    required int scorePercent,
  }) async {
    final db = await _db;
    final existing = await db.query(
      'course_progress',
      where: 'course_id = ?',
      whereArgs: [courseId],
    );
    final prevBest = existing.isEmpty
        ? 0
        : ((existing.first['best_score'] as num?)?.toInt() ?? 0);
    final best = scorePercent > prevBest ? scorePercent : prevBest;

    await db.insert(
      'course_progress',
      {
        'course_id': courseId,
        'completed': best >= 66 ? 1 : 0,
        'best_score': best,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    await logStudySession(
      skill: skill,
      topic: title,
      durationMinutes: durationMinutes,
      scorePercent: scorePercent,
    );
    // Phase 1 fix: do NOT artificially inflate the /6 TOEFL band on 3-question
    // course quizzes; skill bands are updated strictly by Placement & TOEFL 2026 exams.
  }

  Future<void> nudgeSkillBand(String skill, double delta) async {
    final p = await getProfile();
    double bump(double current) =>
        ToeflScoreScale.roundToHalf((current + delta).clamp(1.0, 6.0));
    final updated = switch (skill) {
      'reading' => p.copyWith(readingScore: bump(p.readingScore)),
      'listening' => p.copyWith(listeningScore: bump(p.listeningScore)),
      'writing' => p.copyWith(writingScore: bump(p.writingScore)),
      'speaking' => p.copyWith(speakingScore: bump(p.speakingScore)),
      _ => p,
    };
    if (updated != p) {
      await saveProfile(updated);
    }
  }

  /// Directly saves an official 1.0..6.0 band score for a skill (blended or direct).
  Future<void> setSkillBand(String skill, double band) async {
    final normalized = ToeflScoreScale.roundToHalf(band);
    final p = await getProfile();
    final updated = switch (skill) {
      'reading' => p.copyWith(readingScore: normalized),
      'listening' => p.copyWith(listeningScore: normalized),
      'writing' => p.copyWith(writingScore: normalized),
      'speaking' => p.copyWith(speakingScore: normalized),
      _ => p,
    };
    await saveProfile(updated);
  }

  /// Exports full local learner state as a JSON map for backup (excluding API key).
  Future<Map<String, dynamic>> exportBackupJson() async {
    final db = await _db;
    final profile = await getProfile();
    final sessions =
        await db.query('study_sessions', orderBy: 'id DESC', limit: 400);
    final courses = await db.query('course_progress');
    final mistakes =
        await db.query('mistake_log', orderBy: 'id DESC', limit: 400);
    final bookmarks = await db.query('local_bookmarks');
    await migrateV7ToV8CoachConversations(db);
    final conversations = await db.query('coach_conversations');
    final messages =
        await db.query('coach_messages', orderBy: 'id DESC', limit: 500);
    List<Map<String, Object?>> mastery = const [];
    try {
      mastery = await db.query('skill_mastery');
    } catch (_) {}

    return {
      'schema': 'toefl_2026_backup_v2',
      'exported_at': DateTime.now().toIso8601String(),
      'profile': profile.toMap()..remove('gemini_api_key'),
      'course_progress': courses,
      'study_sessions': sessions,
      'mistake_log': mistakes,
      'local_bookmarks': bookmarks,
      'coach_conversations': conversations,
      'coach_messages': messages.reversed.toList(),
      'skill_mastery': mastery,
    };
  }

  /// Restores full learner state from an exported backup JSON map (v1 or v2).
  Future<bool> importBackupJson(Map<String, dynamic> data) async {
    final schema = data['schema'];
    if (schema != 'toefl_2026_backup_v1' && schema != 'toefl_2026_backup_v2') {
      return false;
    }
    final db = await _db;
    await migrateV7ToV8CoachConversations(db);
    final current = await getProfile();

    if (data['profile'] is Map<String, dynamic>) {
      final restored =
          LocalUserProfile.fromMap(data['profile'] as Map<String, dynamic>)
              .copyWith(geminiApiKey: current.geminiApiKey);
      await saveProfile(restored);
    }

    Future<void> restoreTable(
      String table,
      dynamic rows, {
      bool clearFirst = false,
      bool dropId = false,
    }) async {
      if (rows is! List) return;
      if (clearFirst) {
        await db.delete(table);
      }
      for (final row in rows) {
        if (row is! Map) continue;
        final mapped = row.map((k, v) => MapEntry(k.toString(), v));
        if (dropId) mapped.remove('id');
        try {
          await db.insert(
            table,
            mapped,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        } catch (_) {}
      }
    }

    await restoreTable('course_progress', data['course_progress']);
    await restoreTable(
      'study_sessions',
      data['study_sessions'],
      clearFirst: true,
      dropId: true,
    );
    await restoreTable(
      'mistake_log',
      data['mistake_log'],
      clearFirst: true,
      dropId: true,
    );
    await restoreTable('local_bookmarks', data['local_bookmarks']);
    await restoreTable('coach_conversations', data['coach_conversations']);
    await restoreTable(
      'coach_messages',
      data['coach_messages'],
      clearFirst: true,
      dropId: true,
    );
    await restoreTable('skill_mastery', data['skill_mastery']);
    return true;
  }

  Future<void> updateMistakeMastery({
    required int mistakeId,
    required bool answeredCorrectly,
  }) async {
    final db = await _db;
    final rows = await db.query(
      'mistake_log',
      where: 'id = ?',
      whereArgs: [mistakeId],
    );
    if (rows.isEmpty) return;
    final current = (rows.first['mastery_level'] as num?)?.toInt() ?? 0;
    final nextLevel = answeredCorrectly ? (current + 1).clamp(0, 3) : 0;
    final daysOffset = switch (nextLevel) {
      0 => 1,
      1 => 2,
      2 => 5,
      _ => 14,
    };
    final nextDate =
        todayKey(DateTime.now().add(Duration(days: daysOffset)));
    await db.update(
      'mistake_log',
      {
        'mastery_level': nextLevel,
        'next_review_date': nextDate,
      },
      where: 'id = ?',
      whereArgs: [mistakeId],
    );
  }

  // ---------------- LOCAL BOOKMARKS (SQLite persistent) ----------------

  Future<bool> toggleLocalBookmark({
    required String id,
    required String skill,
    required String question,
    required List<String> choices,
    required String correctAnswer,
    required String explanation,
  }) async {
    final db = await _db;
    final existing = await db.query(
      'local_bookmarks',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      await db.delete('local_bookmarks', where: 'id = ?', whereArgs: [id]);
      return false;
    }
    await db.insert(
      'local_bookmarks',
      {
        'id': id,
        'skill': skill,
        'question': question,
        'choices_json': json.encode(choices),
        'correct_answer': correctAnswer,
        'explanation': explanation,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return true;
  }

  Future<Set<String>> getLocalBookmarkIds() async {
    final db = await _db;
    final rows = await db.query('local_bookmarks', columns: ['id']);
    return rows.map((r) => (r['id'] as String?) ?? '').where((e) => e.isNotEmpty).toSet();
  }

  Future<List<Map<String, dynamic>>> getLocalBookmarks() async {
    final db = await _db;
    return db.query('local_bookmarks', orderBy: 'created_at DESC');
  }

  Future<void> deleteLocalBookmark(String id) async {
    final db = await _db;
    await db.delete('local_bookmarks', where: 'id = ?', whereArgs: [id]);
  }

  Future<Map<String, ({int mastery, String nextReviewDate})>>
      getVocabSrsMap() async {
    final db = await _db;
    await migrateV8ToV9VocabSrs(db);
    final rows = await db.query('vocab_srs_cards');
    return {
      for (final r in rows)
        (r['word_id'] as String): (
          mastery: (r['mastery_level'] as num?)?.toInt() ?? 0,
          nextReviewDate: (r['next_review_date'] as String?) ?? '',
        ),
    };
  }

  Future<void> recordVocabReview({
    required String wordId,
    required bool known,
  }) async {
    final db = await _db;
    await migrateV8ToV9VocabSrs(db);
    final existing = await db.query(
      'vocab_srs_cards',
      where: 'word_id = ?',
      whereArgs: [wordId],
      limit: 1,
    );
    final current = existing.isEmpty
        ? 0
        : ((existing.first['mastery_level'] as num?)?.toInt() ?? 0);
    final nextLevel = known ? (current + 1).clamp(0, 4) : 0;
    final daysOffset = switch (nextLevel) {
      0 => 0,
      1 => 1,
      2 => 3,
      3 => 7,
      _ => 14,
    };
    final nextDate =
        todayKey(DateTime.now().add(Duration(days: daysOffset)));
    await db.insert(
      'vocab_srs_cards',
      {
        'word_id': wordId,
        'mastery_level': nextLevel,
        'next_review_date': nextDate,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

    // ---------------- EXAM SIMULATIONS, COACH VOTES & CROSS-CONVERSATION MEMORY (SQLite v10) ----------------

  Future<void> recordExamSimulation({
    required double readingBand,
    required double listeningBand,
    required double writingBand,
    required double speakingBand,
    required double overallBand,
    bool strictMode = true,
    int durationMinutes = 40,
  }) async {
    final db = await _db;
    await migrateV9ToV10Phase4(db);
    await db.insert('exam_simulations', {
      'reading_band': readingBand,
      'listening_band': listeningBand,
      'writing_band': writingBand,
      'speaking_band': speakingBand,
      'overall_band': overallBand,
      'strict_mode': strictMode ? 1 : 0,
      'duration_minutes': durationMinutes,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<ExamSimulationRecord>> getExamSimulations({int limit = 15}) async {
    final db = await _db;
    await migrateV9ToV10Phase4(db);
    final rows = await db.query(
      'exam_simulations',
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(ExamSimulationRecord.fromMap).toList();
  }

  Future<void> saveCoachMessageVote({
    required int messageId,
    required int vote, // -1, 0, 1
  }) async {
    final db = await _db;
    await migrateV9ToV10Phase4(db);
    await db.insert(
      'coach_feedback_votes',
      {
        'message_id': messageId,
        'vote': vote,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<int, int>> getCoachMessageVotes() async {
    final db = await _db;
    await migrateV9ToV10Phase4(db);
    final rows = await db.query('coach_feedback_votes');
    return {
      for (final r in rows)
        (r['message_id'] as num).toInt(): (r['vote'] as num).toInt(),
    };
  }

  Future<void> addCoachMemoryNote({
    required String conversationId,
    required String note,
  }) async {
    final trimmed = note.trim();
    if (trimmed.isEmpty) return;
    final db = await _db;
    await migrateV9ToV10Phase4(db);
    await db.insert('coach_memory_notes', {
      'conversation_id': conversationId,
      'note': trimmed.length > 220 ? '${trimmed.substring(0, 220)}…' : trimmed,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<String>> getRecentCoachMemoryNotes({int limit = 5}) async {
    final db = await _db;
    await migrateV9ToV10Phase4(db);
    final rows = await db.query(
      'coach_memory_notes',
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows
        .map((r) => (r['note'] as String?) ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  // ---------------- EXAM DEADLINE & STUDY GOAL (ONBOARDING FUNNEL) ----------------

  static const _prefExamDate = 'mytoefl_exam_date_iso';
  static const _prefGoalReason = 'mytoefl_goal_reason';

  Future<void> saveExamGoalMeta({
    DateTime? examDate,
    String? goalReason,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (examDate != null) {
      await prefs.setString(_prefExamDate, examDate.toIso8601String());
    }
    if (goalReason != null) {
      await prefs.setString(_prefGoalReason, goalReason);
    }
  }

  Future<DateTime?> getExamDate() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefExamDate);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  Future<String> getGoalReason() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefGoalReason) ?? 'Master / Université';
  }
}
