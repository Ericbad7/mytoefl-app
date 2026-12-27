import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Ensures tests, prompts, and exercises NEVER repeat identically across sessions:
/// - Tracks recently seen item IDs per bucket in SharedPreferences
/// - Always prioritizes unseen items first (shuffled)
/// - Shuffles MCQ choices while keeping the exact answer intact
/// - Provides varied TOEFL theme seeds for online Gemini generation
class ExamVarietyService {
  ExamVarietyService._();
  static final ExamVarietyService instance = ExamVarietyService._();

  static const _prefPrefix = 'mytoefl_seen_items_';
  final Random _rng = Random();
  int _themeCursor = -1;

  static const _toeflThemes = [
    'Urban ecology & sustainable architecture',
    'Cognitive psychology & memory habits',
    'Marine biology & ocean conservation',
    'Behavioral economics & decision-making',
    'Campus library & graduate research advising',
    'Renewable energy & smart power grids',
    'Ancient engineering & historical trade routes',
    'Bilingualism & language acquisition',
    'Public transportation & campus housing policies',
    'Climate paleorecords & atmospheric science',
    'Bio-inspired design & modern materials',
    'Digital classrooms & academic integrity',
  ];

  Future<List<String>> _getSeen(String bucket) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList('$_prefPrefix$bucket') ?? <String>[];
  }

  Future<void> markSeen(String bucket, Iterable<String> ids) async {
    final cleanIds = ids.where((e) => e.trim().isNotEmpty).toList();
    if (cleanIds.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getStringList('$_prefPrefix$bucket') ?? <String>[];
    final updated = <String>[
      ...existing.where((id) => !cleanIds.contains(id)),
      ...cleanIds,
    ];
    // Keep a rolling window of last 120 items
    final trimmed = updated.length > 120
        ? updated.sublist(updated.length - 120)
        : updated;
    await prefs.setStringList('$_prefPrefix$bucket', trimmed);
  }

  /// Picks `count` varied items from `pool`:
  /// 1. Unseen items first (randomly shuffled)
  /// 2. If not enough unseen items remain, fills from least-recently-seen items
  /// 3. Optionally shuffles MCQ `choices` on each returned copy
  Future<List<Map<String, dynamic>>> pickVariedItems({
    required String bucket,
    required List<Map<String, dynamic>> pool,
    required int count,
    bool shuffleChoices = true,
  }) async {
    if (pool.isEmpty) return const [];
    final seenOrder = await _getSeen(bucket);
    final seenSet = seenOrder.toSet();

    String idOf(Map<String, dynamic> item, int fallbackIdx) =>
        (item['id'] as String?) ??
        (item['title'] as String?) ??
        (item['question'] as String?) ??
        'idx_$fallbackIdx';

    final unseen = <Map<String, dynamic>>[];
    final seen = <Map<String, dynamic>>[];

    for (int i = 0; i < pool.length; i++) {
      final copy = Map<String, dynamic>.from(pool[i]);
      final id = idOf(copy, i);
      copy['id'] = id;
      if (seenSet.contains(id)) {
        seen.add(copy);
      } else {
        unseen.add(copy);
      }
    }

    unseen.shuffle(_rng);
    // Sort seen items by oldest-seen first, with light jitter
    seen.sort((a, b) {
      final ia = seenOrder.indexOf(a['id'] as String);
      final ib = seenOrder.indexOf(b['id'] as String);
      return ia.compareTo(ib);
    });

    final ordered = <Map<String, dynamic>>[...unseen, ...seen];
    final chosen = ordered.take(min(count, ordered.length)).toList();

    if (shuffleChoices) {
      for (final item in chosen) {
        if (item['choices'] is List) {
          final choices = List<String>.from(
            (item['choices'] as List).map((e) => e.toString()),
          )..shuffle(_rng);
          item['choices'] = choices;
        }
      }
    }
    return chosen;
  }

  /// Picks the starting index of an unseen prompt (for Writing/Speaking lists).
  Future<int> pickVariedStartIndex({
    required String bucket,
    required List<Map<String, dynamic>> pool,
  }) async {
    if (pool.isEmpty) return 0;
    final seenSet = (await _getSeen(bucket)).toSet();
    final unseenIndices = <int>[];
    for (int i = 0; i < pool.length; i++) {
      final id = (pool[i]['id'] as String?) ??
          (pool[i]['title'] as String?) ??
          (pool[i]['topic'] as String?) ??
          'idx_$i';
      if (!seenSet.contains(id)) {
        unseenIndices.add(i);
      }
    }
    if (unseenIndices.isNotEmpty) {
      return unseenIndices[_rng.nextInt(unseenIndices.length)];
    }
    return _rng.nextInt(pool.length);
  }

  /// Returns a fresh non-repeating TOEFL theme seed for online Coach generation.
  String pickFreshCoachTheme() {
    if (_themeCursor < 0) {
      _themeCursor = _rng.nextInt(_toeflThemes.length);
    } else {
      _themeCursor = (_themeCursor + 1 + _rng.nextInt(3)) % _toeflThemes.length;
    }
    return _toeflThemes[_themeCursor];
  }
}
