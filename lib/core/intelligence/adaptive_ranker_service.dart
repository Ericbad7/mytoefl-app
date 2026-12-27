import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/remote/local_database_service.dart';

class RankerCandidate {
  final SubskillMastery subskill;
  final double masteryGap;
  final double mistakePressure;
  final double cefrAlignment;
  final double recencyNovelty;

  const RankerCandidate({
    required this.subskill,
    required this.masteryGap,
    required this.mistakePressure,
    required this.cefrAlignment,
    required this.recencyNovelty,
  });
}

/// Phase 5: On-device Adaptive Content Ranker (closed-loop ML logistic ranker).
/// Persists weights & real learning outcomes (post_score - pre_score) in SQLite v11
/// so MYTOEFL genuinely learns on-device which subskills yield the highest gains
/// for THIS learner.
class AdaptiveRankerService {
  AdaptiveRankerService._();
  static final AdaptiveRankerService instance = AdaptiveRankerService._();

  static const Map<String, double> defaultWeights = {
    'bias': -0.35,
    'mastery_gap': 2.10,
    'mistake_pressure': 1.55,
    'cefr_alignment': 0.85,
    'recency_novelty': 0.65,
  };

  final LocalDatabaseService _dbService = LocalDatabaseService();
  Future<Database> get _db async => _dbService.database;

  static Future<void> createTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ranker_weights (
        id INTEGER PRIMARY KEY,
        weights_json TEXT NOT NULL,
        updates_count INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS learning_outcomes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        subskill_key TEXT NOT NULL,
        domain TEXT NOT NULL,
        pre_score REAL NOT NULL,
        post_score REAL NOT NULL,
        score_delta REAL NOT NULL,
        duration_seconds REAL NOT NULL DEFAULT 0.0,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<({Map<String, double> weights, int updatesCount})> loadWeights() async {
    final db = await _db;
    await createTables(db);
    final rows =
        await db.query('ranker_weights', where: 'id = ?', whereArgs: [1]);
    if (rows.isEmpty) {
      return (weights: Map<String, double>.from(defaultWeights), updatesCount: 0);
    }
    try {
      final decoded = json.decode(rows.first['weights_json'] as String)
          as Map<String, dynamic>;
      final merged = Map<String, double>.from(defaultWeights);
      for (final e in decoded.entries) {
        if (e.value is num) merged[e.key] = (e.value as num).toDouble();
      }
      return (
        weights: merged,
        updatesCount: (rows.first['updates_count'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return (weights: Map<String, double>.from(defaultWeights), updatesCount: 0);
    }
  }

  /// Pure logistic scoring function (unit-testable).
  static double scoreCandidate(
    RankerCandidate c,
    Map<String, double> weights,
  ) {
    final z = (weights['bias'] ?? -0.35) +
        (weights['mastery_gap'] ?? 2.1) * c.masteryGap +
        (weights['mistake_pressure'] ?? 1.55) * c.mistakePressure +
        (weights['cefr_alignment'] ?? 0.85) * c.cefrAlignment +
        (weights['recency_novelty'] ?? 0.65) * c.recencyNovelty;
    return double.parse((1.0 / (1.0 + exp(-z))).toStringAsFixed(4));
  }

  /// Pure online stochastic gradient step (unit-testable).
  static Map<String, double> applyGradientUpdate({
    required Map<String, double> weights,
    required double masteryGap,
    required double mistakePressure,
    required double cefrAlignment,
    required double recencyNovelty,
    required double scoreDelta,
    double lr = 0.08,
  }) {
    final next = Map<String, double>.from(weights);
    final y = scoreDelta >= 8.0 ? 1.0 : 0.0;
    final z = (next['bias'] ?? -0.35) +
        (next['mastery_gap'] ?? 2.1) * masteryGap +
        (next['mistake_pressure'] ?? 1.55) * mistakePressure +
        (next['cefr_alignment'] ?? 0.85) * cefrAlignment +
        (next['recency_novelty'] ?? 0.65) * recencyNovelty;
    final pred = 1.0 / (1.0 + exp(-z));
    final err = y - pred;

    next['bias'] = ((next['bias'] ?? -0.35) + lr * err).clamp(-3.0, 3.0);
    next['mastery_gap'] =
        ((next['mastery_gap'] ?? 2.1) + lr * err * masteryGap).clamp(0.1, 5.0);
    next['mistake_pressure'] =
        ((next['mistake_pressure'] ?? 1.55) + lr * err * mistakePressure)
            .clamp(0.1, 5.0);
    next['cefr_alignment'] =
        ((next['cefr_alignment'] ?? 0.85) + lr * err * cefrAlignment)
            .clamp(0.0, 4.0);
    next['recency_novelty'] =
        ((next['recency_novelty'] ?? 0.65) + lr * err * recencyNovelty)
            .clamp(0.0, 4.0);
    return next;
  }

  /// Logs a real learning outcome & updates on-device weights + subskill `avg_seconds`.
  Future<void> recordOutcomeAndTrain({
    required String subskillKey,
    required String domain,
    required double preScore,
    required double postScore,
    double durationSeconds = 0.0,
    double mistakePressure = 0.25,
    double cefrAlignment = 0.8,
    double recencyNovelty = 0.7,
  }) async {
    final db = await _db;
    await createTables(db);
    final delta = postScore - preScore;
    final now = DateTime.now().toIso8601String();

    await db.insert('learning_outcomes', {
      'subskill_key': subskillKey,
      'domain': domain,
      'pre_score': preScore,
      'post_score': postScore,
      'score_delta': delta,
      'duration_seconds': durationSeconds,
      'created_at': now,
    });

    // Update avg_seconds in skill_mastery when duration was measured
    if (durationSeconds > 0) {
      try {
        final rows = await db.query(
          'skill_mastery',
          columns: ['avg_seconds'],
          where: 'subskill_key = ?',
          whereArgs: [subskillKey],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final prevAvg = (rows.first['avg_seconds'] as num?)?.toDouble() ?? 0.0;
          final nextAvg = prevAvg <= 0
              ? durationSeconds
              : (prevAvg * 0.7 + durationSeconds * 0.3);
          await db.update(
            'skill_mastery',
            {'avg_seconds': double.parse(nextAvg.toStringAsFixed(1))},
            where: 'subskill_key = ?',
            whereArgs: [subskillKey],
          );
        }
      } catch (_) {}
    }

    // Online gradient update on persisted weights
    final state = await loadWeights();
    final updated = applyGradientUpdate(
      weights: state.weights,
      masteryGap: ((100.0 - preScore) / 100.0).clamp(0.0, 1.0),
      mistakePressure: mistakePressure,
      cefrAlignment: cefrAlignment,
      recencyNovelty: recencyNovelty,
      scoreDelta: delta,
    );
    await db.insert(
      'ranker_weights',
      {
        'id': 1,
        'weights_json': json.encode(updated),
        'updates_count': state.updatesCount + 1,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Ranks all subskills by predicted pedagogical gain for this learner.
  Future<List<({SubskillMastery subskill, double predictedGain})>> rankSubskills({
    required List<SubskillMastery> subskills,
    required String userLevel,
  }) async {
    const order = {'Pré-A1': 0, 'A1': 1, 'A2': 2, 'B1': 3, 'B2': 4, 'C1': 5};
    final uRank = order[userLevel] ?? 3;
    final state = await loadWeights();
    final now = DateTime.now();

    final scored = <({SubskillMastery subskill, double predictedGain})>[];
    for (final s in subskills) {
      final gap = ((100.0 - s.masteryPct) / 100.0).clamp(0.0, 1.0);
      final sRank = order[s.cefrLevel] ?? 3;
      final dist = (sRank - uRank).abs();
      final align = (1.0 - dist * 0.25).clamp(0.1, 1.0);

      double novelty = 0.9;
      if (s.lastPracticedAt.isNotEmpty) {
        final dt = DateTime.tryParse(s.lastPracticedAt);
        if (dt != null) {
          final days = now.difference(dt).inDays.clamp(0, 14);
          novelty = (0.2 + days / 14.0 * 0.8).clamp(0.2, 1.0);
        }
      }

      final cand = RankerCandidate(
        subskill: s,
        masteryGap: gap,
        mistakePressure: (s.attempts > 0 ? (1.0 - s.masteryPct / 100.0) : 0.3),
        cefrAlignment: align,
        recencyNovelty: novelty,
      );
      scored.add((
        subskill: s,
        predictedGain: scoreCandidate(cand, state.weights),
      ));
    }

    scored.sort((a, b) => b.predictedGain.compareTo(a.predictedGain));
    return scored;
  }

  Future<int> getOutcomesCount() async {
    final db = await _db;
    await createTables(db);
    final rows = await db.rawQuery('SELECT COUNT(*) as c FROM learning_outcomes');
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }
}
