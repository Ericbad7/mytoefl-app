import 'dart:math';

/// Verdict returned by the unified MYTOEFL psychometric item quality gate.
class ItemQualityVerdict {
  final bool passed;
  final List<String> blockers;
  final List<String> warnings;

  const ItemQualityVerdict({
    required this.passed,
    this.blockers = const [],
    this.warnings = const [],
  });

  String get summaryFr {
    if (passed && warnings.isEmpty) return 'Contrôle psychométrique OK.';
    if (passed) return 'OK avec avertissement(s) : ${warnings.join(" · ")}';
    return 'Rejet psychométrique : ${blockers.join(" · ")}';
  }
}

/// Unified pre-publication psychometric & ETS 2026 quality gate for all
/// AI-generated or fallback items (Courses, Exam Designer, Auto-Harvester, Studio).
class ItemQualityGate {
  const ItemQualityGate._();

  static final RegExp _blatantNonWords = RegExp(
    r"\b(despite of|studys|watchs|buyed|seed|badder|easyer|cans|advices|"
    r"informations|i am agree|doesn't watching|don't watching|don't can|"
    r"no can|not can|will to|wills|boxs|boxies|unprecedent|did we observed|"
    r"been publish|if were|hereinafter|notwithstanding)\b",
    caseSensitive: false,
  );

  static final RegExp _extremeQualifiers = RegExp(
    r'\b(never|always|every|all|no one|completely|permanently|exclusively|'
    r'entirely|immediately|impossible|useless)\b',
    caseSensitive: false,
  );

  static const Set<String> _stopwords = {
    'the', 'a', 'an', 'to', 'of', 'in', 'on', 'at', 'for', 'with', 'by', 'from',
    'is', 'are', 'was', 'were', 'be', 'been', 'being', 'it', 'its', 'this',
    'that', 'and', 'or', 'but', 'as', 'if', 'not', 'no', 'so', 'do', 'does',
    'did', 'have', 'has', 'had', 'can', 'could', 'will', 'would', 'should',
    'may', 'might', 'must', 'they', 'them', 'their', 'we', 'our', 'you', 'your',
    'he', 'she', 'his', 'her',
  };

  static Set<String> _contentTokens(String text) {
    return RegExp(r'[a-z]+')
        .allMatches(text.toLowerCase())
        .map((m) => m.group(0)!)
        .where((w) => w.length >= 3 && !_stopwords.contains(w))
        .toSet();
  }

  /// Validates a single 4-choice MCQ against structural and psychometric rules.
  static ItemQualityVerdict checkMcq({
    required String question,
    required List<String> choices,
    required String answer,
    String supportText = '',
    String taskType = '',
  }) {
    final blockers = <String>[];
    final warnings = <String>[];

    final q = question.trim();
    final ans = answer.trim();
    final cleanChoices = choices.map((e) => e.trim()).toList();

    if (taskType.toLowerCase().contains('complete the word')) {
      blockers.add('Faux QCM Complete the Words interdit (format ETS = saisie tapée)');
    }
    if (q.length < 8) {
      blockers.add('Énoncé trop court');
    }
    if (cleanChoices.length != 4 || cleanChoices.any((c) => c.isEmpty)) {
      blockers.add('Exactement 4 choix non vides requis');
      return ItemQualityVerdict(passed: false, blockers: blockers, warnings: warnings);
    }
    if (cleanChoices.map((c) => c.toLowerCase()).toSet().length != 4) {
      blockers.add('Choix dupliqués détectés');
    }
    if (!cleanChoices.contains(ans)) {
      blockers.add('Clé de réponse absente des 4 choix');
      return ItemQualityVerdict(passed: false, blockers: blockers, warnings: warnings);
    }

    final distractors = cleanChoices.where((c) => c != ans).toList();
    final meanDistLen =
        distractors.fold<int>(0, (s, c) => s + c.length) / distractors.length;
    final maxDistLen = distractors.map((c) => c.length).reduce(max);

    // Block severe length bias (key disproportionately longer than distractors)
    if (ans.length > maxDistLen &&
        ans.length >= 25 &&
        ans.length > 1.50 * max(1.0, meanDistLen)) {
      blockers.add(
        'Biais de longueur excessif (${ans.length} car. vs moy. ${meanDistLen.round()})',
      );
    }

    // Block blatant non-words or absurd distractors
    if (_blatantNonWords.hasMatch(distractors.join(' '))) {
      blockers.add('Distracteur non-mot ou grossièrement agrammatical détecté');
    }

    // Block extreme-qualifier giveaway (>= 2 distractors with absolutes, 0 in key)
    final extDist =
        distractors.where((d) => _extremeQualifiers.hasMatch(d)).length;
    final extAns = _extremeQualifiers.hasMatch(ans) ? 1 : 0;
    if (extDist >= 2 && extAns == 0) {
      blockers.add('Biais de qualifieurs extrêmes dans les distracteurs');
    }

    // Warn on heavy lexical copying when a support passage/script is provided
    if (supportText.trim().length > 40) {
      final st = _contentTokens(supportText);
      double overlap(String s) {
        final ct = _contentTokens(s);
        if (ct.isEmpty) return 0.0;
        return ct.intersection(st).length / ct.length;
      }

      final ansOv = overlap(ans);
      final maxDistOv = distractors.map(overlap).reduce(max);
      if (ansOv >= 0.70 && maxDistOv <= 0.35) {
        warnings.add('Recopie lexicale forte dans la clé');
      }
    }

    return ItemQualityVerdict(
      passed: blockers.isEmpty,
      blockers: blockers,
      warnings: warnings,
    );
  }

  /// Validates a Complete-the-Words blank against the official ETS 2026 floor(n/2) split.
  static ItemQualityVerdict checkCTestBlank({
    required String prefix,
    required String answer,
    String sentence = '',
  }) {
    final blockers = <String>[];
    final pref = prefix.trim();
    final full = answer.trim();
    if (full.length < 4 || pref.isEmpty) {
      blockers.add('Mot C-Test trop court ou préfixe vide');
      return ItemQualityVerdict(passed: false, blockers: blockers);
    }
    if (!full.toLowerCase().startsWith(pref.toLowerCase())) {
      blockers.add('Le préfixe "$pref" ne correspond pas au mot "$full"');
    }
    final expectedPrefLen = full.length ~/ 2;
    if (pref.length != expectedPrefLen) {
      blockers.add(
        'Découpe non ETS pour "$full" (${pref.length} lettres montrées, attendu $expectedPrefLen)',
      );
    }
    if (sentence.isNotEmpty) {
      final expectedMissing = full.length - pref.length;
      final token = '$pref${"_" * expectedMissing}';
      if (!sentence.toLowerCase().contains(token.toLowerCase())) {
        blockers.add('Nombre de tirets bas incohérent pour "$full" (attendu $token)');
      }
    }
    return ItemQualityVerdict(passed: blockers.isEmpty, blockers: blockers);
  }

  /// Shuffles the `choices` field of a mutable MCQ map in place (keeping `answer` intact).
  static void shuffleMcqMap(Map<String, dynamic> item, [Random? rng]) {
    if (item['choices'] is List) {
      final r = rng ?? Random();
      final list = (item['choices'] as List).map((e) => e.toString()).toList()
        ..shuffle(r);
      item['choices'] = list;
    }
  }
}
