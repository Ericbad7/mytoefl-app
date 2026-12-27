class MasteryDomain {
  const MasteryDomain._();

  static const String reading = 'reading';
  static const String listening = 'listening';
  static const String writing = 'writing';
  static const String speaking = 'speaking';
  static const String grammar = 'grammar';
  static const String vocabulary = 'vocabulary';

  static const List<String> all = [
    reading,
    listening,
    writing,
    speaking,
    grammar,
    vocabulary,
  ];

  static String labelFr(String domain) {
    switch (domain) {
      case reading:
        return 'Reading';
      case listening:
        return 'Listening';
      case writing:
        return 'Writing';
      case speaking:
        return 'Speaking';
      case grammar:
        return 'Grammar';
      case vocabulary:
        return 'Vocabulary';
      default:
        return domain;
    }
  }
}

class SubskillMastery {
  final String subskillKey;
  final String domain;
  final String labelFr;
  final String cefrLevel;
  final double masteryPct; // 0..100
  final int attempts;
  final int correctCount;
  final double avgSeconds;
  final double confidence; // 0..1
  final String lastPracticedAt;

  const SubskillMastery({
    required this.subskillKey,
    required this.domain,
    required this.labelFr,
    required this.cefrLevel,
    required this.masteryPct,
    this.attempts = 0,
    this.correctCount = 0,
    this.avgSeconds = 0.0,
    this.confidence = 0.25,
    this.lastPracticedAt = '',
  });

  SubskillMastery copyWith({
    double? masteryPct,
    int? attempts,
    int? correctCount,
    double? avgSeconds,
    double? confidence,
    String? lastPracticedAt,
  }) {
    return SubskillMastery(
      subskillKey: subskillKey,
      domain: domain,
      labelFr: labelFr,
      cefrLevel: cefrLevel,
      masteryPct: masteryPct ?? this.masteryPct,
      attempts: attempts ?? this.attempts,
      correctCount: correctCount ?? this.correctCount,
      avgSeconds: avgSeconds ?? this.avgSeconds,
      confidence: confidence ?? this.confidence,
      lastPracticedAt: lastPracticedAt ?? this.lastPracticedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'subskill_key': subskillKey,
        'domain': domain,
        'label_fr': labelFr,
        'cefr_level': cefrLevel,
        'mastery_pct': masteryPct,
        'attempts': attempts,
        'correct_count': correctCount,
        'avg_seconds': avgSeconds,
        'confidence': confidence,
        'last_practiced_at': lastPracticedAt,
      };

  factory SubskillMastery.fromMap(Map<String, dynamic> map) => SubskillMastery(
        subskillKey: (map['subskill_key'] as String?) ?? '',
        domain: (map['domain'] as String?) ?? MasteryDomain.reading,
        labelFr: (map['label_fr'] as String?) ?? '',
        cefrLevel: (map['cefr_level'] as String?) ?? 'B1',
        masteryPct: (map['mastery_pct'] as num?)?.toDouble() ?? 50.0,
        attempts: (map['attempts'] as num?)?.toInt() ?? 0,
        correctCount: (map['correct_count'] as num?)?.toInt() ?? 0,
        avgSeconds: (map['avg_seconds'] as num?)?.toDouble() ?? 0.0,
        confidence: (map['confidence'] as num?)?.toDouble() ?? 0.25,
        lastPracticedAt: (map['last_practiced_at'] as String?) ?? '',
      );
}

class DomainMasterySummary {
  final String domain;
  final String labelFr;
  final double masteryPct;
  final SubskillMastery weakestSubskill;
  final List<SubskillMastery> subskills;

  const DomainMasterySummary({
    required this.domain,
    required this.labelFr,
    required this.masteryPct,
    required this.weakestSubskill,
    required this.subskills,
  });

  String get statusLabelFr {
    if (masteryPct < 50) return 'Prioritaire';
    if (masteryPct < 70) return 'À renforcer';
    return 'Solide';
  }
}

class LearningRecommendation {
  final int? id;
  final String domain;
  final String subskillKey;
  final int priority; // 1 = critique, 2 = important, 3 = consolidation
  final String titleFr;
  final String reasonFr;
  final String actionType; // course | adaptive | skill2026 | reflexes | coach | resources
  final String actionTarget;
  final String createdAt;

  const LearningRecommendation({
    this.id,
    required this.domain,
    required this.subskillKey,
    required this.priority,
    required this.titleFr,
    required this.reasonFr,
    required this.actionType,
    required this.actionTarget,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'domain': domain,
        'subskill_key': subskillKey,
        'priority': priority,
        'title_fr': titleFr,
        'reason_fr': reasonFr,
        'action_type': actionType,
        'action_target': actionTarget,
        'is_dismissed': 0,
        'created_at': createdAt,
      };

  factory LearningRecommendation.fromMap(Map<String, dynamic> map) =>
      LearningRecommendation(
        id: (map['id'] as num?)?.toInt(),
        domain: (map['domain'] as String?) ?? MasteryDomain.writing,
        subskillKey: (map['subskill_key'] as String?) ?? '',
        priority: (map['priority'] as num?)?.toInt() ?? 2,
        titleFr: (map['title_fr'] as String?) ?? '',
        reasonFr: (map['reason_fr'] as String?) ?? '',
        actionType: (map['action_type'] as String?) ?? 'course',
        actionTarget: (map['action_target'] as String?) ?? '',
        createdAt: (map['created_at'] as String?) ?? '',
      );
}

class MasteryProfileSnapshot {
  final String estimatedCefr;
  final double estimatedBand;
  final double targetBand;
  final double overallMasteryPct;
  final List<DomainMasterySummary> domains;
  final List<LearningRecommendation> recommendations;
  final int pendingReviewCount;
  final int activeMistakeCount;

  const MasteryProfileSnapshot({
    required this.estimatedCefr,
    required this.estimatedBand,
    required this.targetBand,
    required this.overallMasteryPct,
    required this.domains,
    required this.recommendations,
    required this.pendingReviewCount,
    required this.activeMistakeCount,
  });

  DomainMasterySummary get weakestDomain {
    final sorted = List<DomainMasterySummary>.from(domains)
      ..sort((a, b) => a.masteryPct.compareTo(b.masteryPct));
    return sorted.first;
  }

  List<DomainMasterySummary> get domainsByPriority {
    final sorted = List<DomainMasterySummary>.from(domains)
      ..sort((a, b) => a.masteryPct.compareTo(b.masteryPct));
    return sorted;
  }
}

class ContentReviewItem {
  final String id;
  final String itemType; // course | reading | listening | writing | speaking | resource
  final String domain;
  final String cefrLevel;
  final String title;
  final String payloadJson;
  final double evaluatorScore;
  final bool blindCheckPassed;
  final String evaluatorNotes;
  final String status; // pending_review | approved | rejected
  final String createdAt;
  final String reviewedAt;

  const ContentReviewItem({
    required this.id,
    required this.itemType,
    required this.domain,
    required this.cefrLevel,
    required this.title,
    required this.payloadJson,
    required this.evaluatorScore,
    required this.blindCheckPassed,
    this.evaluatorNotes = '',
    this.status = 'pending_review',
    required this.createdAt,
    this.reviewedAt = '',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'item_type': itemType,
        'domain': domain,
        'cefr_level': cefrLevel,
        'title': title,
        'payload_json': payloadJson,
        'evaluator_score': evaluatorScore,
        'blind_check_passed': blindCheckPassed ? 1 : 0,
        'evaluator_notes': evaluatorNotes,
        'status': status,
        'created_at': createdAt,
        'reviewed_at': reviewedAt,
      };

  factory ContentReviewItem.fromMap(Map<String, dynamic> map) =>
      ContentReviewItem(
        id: (map['id'] as String?) ?? '',
        itemType: (map['item_type'] as String?) ?? 'course',
        domain: (map['domain'] as String?) ?? MasteryDomain.grammar,
        cefrLevel: (map['cefr_level'] as String?) ?? 'B1',
        title: (map['title'] as String?) ?? '',
        payloadJson: (map['payload_json'] as String?) ?? '{}',
        evaluatorScore: (map['evaluator_score'] as num?)?.toDouble() ?? 0.0,
        blindCheckPassed: ((map['blind_check_passed'] as num?)?.toInt() ?? 0) == 1,
        evaluatorNotes: (map['evaluator_notes'] as String?) ?? '',
        status: (map['status'] as String?) ?? 'pending_review',
        createdAt: (map['created_at'] as String?) ?? '',
        reviewedAt: (map['reviewed_at'] as String?) ?? '',
      );
}
