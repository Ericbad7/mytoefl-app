/// Official TOEFL iBT 2026 scoring utilities (effective Jan 21, 2026).
/// Scale: 1.0 to 6.0 in 0.5 increments, aligned with CEFR, plus comparable /120.
class ToeflScoreScale {
  const ToeflScoreScale._();

  static double roundToHalf(double value) {
    final halved = (value * 2).round().clamp(2, 12);
    return halved / 2.0;
  }

  /// Safely converts legacy v2 (/30 or /120) values to the 1.0..6.0 scale.
  static double normalizeBand(num? raw, {bool isTotal120 = false, double fallback = 3.0}) {
    if (raw == null) return fallback;
    final d = raw.toDouble();
    if (d <= 6.0 && d >= 1.0) return roundToHalf(d);
    if (isTotal120 && d > 6.0) {
      return roundToHalf(1.0 + (d.clamp(0, 120) / 120.0) * 5.0);
    }
    if (d > 6.0) {
      return roundToHalf(1.0 + (d.clamp(0, 30) / 30.0) * 5.0);
    }
    return fallback;
  }

  static String formatBand(double band) {
    final rounded = roundToHalf(band);
    if (rounded == rounded.roundToDouble()) {
      return rounded.toInt().toString();
    }
    return rounded.toStringAsFixed(1).replaceAll('.', ',');
  }

  static String cefrForBand(double band) {
    final b = roundToHalf(band);
    if (b >= 6.0) return 'C2';
    if (b >= 5.5) return 'C1–C2';
    if (b >= 5.0) return 'C1';
    if (b >= 4.5) return 'B2–C1';
    if (b >= 4.0) return 'B2';
    if (b >= 3.5) return 'B1–B2';
    if (b >= 3.0) return 'B1';
    if (b >= 2.5) return 'A2–B1';
    if (b >= 2.0) return 'A2';
    if (b >= 1.5) return 'A1';
    return 'Pré-A1';
  }

  /// Comparable /120 score provided by ETS during the 2-year transition.
  static int comparable120(double band) {
    final b = roundToHalf(band);
    if (b >= 6.0) return 117;
    if (b >= 5.5) return 109;
    if (b >= 5.0) return 98;
    if (b >= 4.5) return 88;
    if (b >= 4.0) return 76;
    if (b >= 3.5) return 64;
    if (b >= 3.0) return 52;
    if (b >= 2.5) return 40;
    if (b >= 2.0) return 30;
    if (b >= 1.5) return 20;
    return 10;
  }
}

/// Honest score guardrails: never fabricate a /6 TOEFL band when the sample of
/// items or recordings is too small to be meaningful.
class ExamScoreEstimator {
  const ExamScoreEstimator._();

  static const int minReadingListeningItems = 12;
  static const int minBuildSentenceItems = 8;
  static const int minListenRepeatRecordings = 7;

  /// Sentinel values used when returning results from sub-pages to FullSimulation2026Page.
  static const double nonEstimableSentinel = -1.0;
  static const double noRecordingSentinel = -2.0;

  /// Returns `null` ("score non estimable") whenever total items < 12.
  /// When >= 12 items exist, avoids the floor-inflation bug (0% -> 1.0/6, and
  /// Stage 2 Advanced depends directly on Stage 2 accuracy).
  static double? estimateAdaptiveBand({
    required int stage1Correct,
    required int stage1Total,
    required int stage2Correct,
    required int stage2Total,
    required bool isAdvancedStage2,
  }) {
    final total = stage1Total + stage2Total;
    if (total < minReadingListeningItems || total <= 0) return null;
    final overallAcc = ((stage1Correct + stage2Correct) / total).clamp(0.0, 1.0);
    final stage2Acc =
        stage2Total > 0 ? (stage2Correct / stage2Total).clamp(0.0, 1.0) : 0.0;
    final double raw = isAdvancedStage2
        ? 1.0 + overallAcc * 3.5 + stage2Acc * 1.5
        : 1.0 + overallAcc * 3.5;
    return ToeflScoreScale.roundToHalf(raw);
  }

  /// Returns `null` when fewer than 8 Build a Sentence items were completed.
  static double? estimateBuildSentenceBand({
    required int correct,
    required int total,
  }) {
    if (total < minBuildSentenceItems || total <= 0) return null;
    final ratio = (correct / total).clamp(0.0, 1.0);
    return ToeflScoreScale.roundToHalf(1.0 + ratio * 5.0);
  }

  /// Returns `null` if zero recordings exist (aucune note) OR if fewer than 7
  /// sentences were actually recorded (score /6 non estimable).
  static double? estimateListenRepeatBand({
    required List<double> recordedSimilarities,
  }) {
    if (recordedSimilarities.isEmpty) return null;
    if (recordedSimilarities.length < minListenRepeatRecordings) return null;
    final avg = recordedSimilarities.reduce((a, b) => a + b) /
        recordedSimilarities.length;
    return ToeflScoreScale.roundToHalf(1.0 + avg.clamp(0.0, 1.0) * 5.0);
  }
}

class LocalUserProfile {
  final String name;
  final String level; // 'Pré-A1', 'A1', 'A2', 'B1', 'B2', 'C1'
  final double targetScore; // TOEFL iBT 2026: 1.0..6.0 (e.g. 5.0 = C1)
  final int dailyMinutes; // 30, 45, 60, 90
  final double readingScore; // 1.0..6.0
  final double listeningScore; // 1.0..6.0
  final double writingScore; // 1.0..6.0
  final double speakingScore; // 1.0..6.0
  final int streakDays;
  final String lastStudyDate; // YYYY-MM-DD
  final int reminderHour;
  final int reminderMinute;
  final String geminiApiKey;
  final bool onboardingDone;

  const LocalUserProfile({
    this.name = 'Candidat TOEFL',
    this.level = 'B1',
    this.targetScore = 5.0,
    this.dailyMinutes = 45,
    this.readingScore = 3.5,
    this.listeningScore = 3.0,
    this.writingScore = 3.0,
    this.speakingScore = 3.0,
    this.streakDays = 0,
    this.lastStudyDate = '',
    this.reminderHour = 19,
    this.reminderMinute = 0,
    this.geminiApiKey = '',
    this.onboardingDone = false,
  });

  /// Official 2026 overall score: average of 4 skills rounded to nearest 0.5.
  double get overallScore => ToeflScoreScale.roundToHalf(
        (readingScore + listeningScore + writingScore + speakingScore) / 4.0,
      );

  String get overallCefr => ToeflScoreScale.cefrForBand(overallScore);
  int get comparableScore120 => ToeflScoreScale.comparable120(overallScore);

  String get weakestSkill {
    final map = {
      'reading': readingScore,
      'listening': listeningScore,
      'writing': writingScore,
      'speaking': speakingScore,
    };
    return map.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
  }

  LocalUserProfile copyWith({
    String? name,
    String? level,
    double? targetScore,
    int? dailyMinutes,
    double? readingScore,
    double? listeningScore,
    double? writingScore,
    double? speakingScore,
    int? streakDays,
    String? lastStudyDate,
    int? reminderHour,
    int? reminderMinute,
    String? geminiApiKey,
    bool? onboardingDone,
  }) {
    return LocalUserProfile(
      name: name ?? this.name,
      level: level ?? this.level,
      targetScore: targetScore ?? this.targetScore,
      dailyMinutes: dailyMinutes ?? this.dailyMinutes,
      readingScore: readingScore ?? this.readingScore,
      listeningScore: listeningScore ?? this.listeningScore,
      writingScore: writingScore ?? this.writingScore,
      speakingScore: speakingScore ?? this.speakingScore,
      streakDays: streakDays ?? this.streakDays,
      lastStudyDate: lastStudyDate ?? this.lastStudyDate,
      reminderHour: reminderHour ?? this.reminderHour,
      reminderMinute: reminderMinute ?? this.reminderMinute,
      geminiApiKey: geminiApiKey ?? this.geminiApiKey,
      onboardingDone: onboardingDone ?? this.onboardingDone,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': 1,
        'name': name,
        'level': level,
        'target_score': targetScore,
        'daily_minutes': dailyMinutes,
        'reading_score': readingScore,
        'listening_score': listeningScore,
        'writing_score': writingScore,
        'speaking_score': speakingScore,
        'streak_days': streakDays,
        'last_study_date': lastStudyDate,
        'reminder_hour': reminderHour,
        'reminder_minute': reminderMinute,
        'gemini_api_key': geminiApiKey,
        'onboarding_done': onboardingDone ? 1 : 0,
      };

  factory LocalUserProfile.fromMap(Map<String, dynamic> map) {
    return LocalUserProfile(
      name: (map['name'] as String?) ?? 'Candidat TOEFL',
      level: (map['level'] as String?) ?? 'B1',
      targetScore: ToeflScoreScale.normalizeBand(
        map['target_score'] as num?,
        isTotal120: true,
        fallback: 5.0,
      ),
      dailyMinutes: (map['daily_minutes'] as num?)?.toInt() ?? 45,
      readingScore: ToeflScoreScale.normalizeBand(
        map['reading_score'] as num?,
        fallback: 3.5,
      ),
      listeningScore: ToeflScoreScale.normalizeBand(
        map['listening_score'] as num?,
        fallback: 3.0,
      ),
      writingScore: ToeflScoreScale.normalizeBand(
        map['writing_score'] as num?,
        fallback: 3.0,
      ),
      speakingScore: ToeflScoreScale.normalizeBand(
        map['speaking_score'] as num?,
        fallback: 3.0,
      ),
      streakDays: (map['streak_days'] as num?)?.toInt() ?? 0,
      lastStudyDate: (map['last_study_date'] as String?) ?? '',
      reminderHour: (map['reminder_hour'] as num?)?.toInt() ?? 19,
      reminderMinute: (map['reminder_minute'] as num?)?.toInt() ?? 0,
      geminiApiKey: (map['gemini_api_key'] as String?) ?? '',
      onboardingDone: ((map['onboarding_done'] as num?)?.toInt() ?? 0) == 1,
    );
  }
}

class DailyPlanItem {
  final String id;
  final String planDate;
  final String title;
  final String subtitle;
  final String skill; // reading, listening, writing, speaking, reflexes, vocabulary
  final int durationMinutes;
  final String actionRoute;
  final bool isCompleted;
  final String? completedAt;
  final int sortOrder;

  const DailyPlanItem({
    required this.id,
    required this.planDate,
    required this.title,
    required this.subtitle,
    required this.skill,
    required this.durationMinutes,
    required this.actionRoute,
    this.isCompleted = false,
    this.completedAt,
    this.sortOrder = 0,
  });

  DailyPlanItem copyWith({
    bool? isCompleted,
    String? completedAt,
  }) {
    return DailyPlanItem(
      id: id,
      planDate: planDate,
      title: title,
      subtitle: subtitle,
      skill: skill,
      durationMinutes: durationMinutes,
      actionRoute: actionRoute,
      isCompleted: isCompleted ?? this.isCompleted,
      completedAt: completedAt ?? this.completedAt,
      sortOrder: sortOrder,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'plan_date': planDate,
        'title': title,
        'subtitle': subtitle,
        'skill': skill,
        'duration_minutes': durationMinutes,
        'action_route': actionRoute,
        'is_completed': isCompleted ? 1 : 0,
        'completed_at': completedAt,
        'sort_order': sortOrder,
      };

  factory DailyPlanItem.fromMap(Map<String, dynamic> map) {
    return DailyPlanItem(
      id: map['id'] as String,
      planDate: map['plan_date'] as String,
      title: map['title'] as String,
      subtitle: (map['subtitle'] as String?) ?? '',
      skill: (map['skill'] as String?) ?? 'vocabulary',
      durationMinutes: (map['duration_minutes'] as num?)?.toInt() ?? 10,
      actionRoute: (map['action_route'] as String?) ?? '',
      isCompleted: ((map['is_completed'] as num?)?.toInt() ?? 0) == 1,
      completedAt: map['completed_at'] as String?,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class StudySession {
  final int? id;
  final String skill;
  final String topic;
  final int durationMinutes;
  final int scorePercent;
  final String createdAt;

  const StudySession({
    this.id,
    required this.skill,
    required this.topic,
    required this.durationMinutes,
    required this.scorePercent,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'skill': skill,
        'topic': topic,
        'duration_minutes': durationMinutes,
        'score_percent': scorePercent,
        'created_at': createdAt,
      };

  factory StudySession.fromMap(Map<String, dynamic> map) {
    return StudySession(
      id: (map['id'] as num?)?.toInt(),
      skill: (map['skill'] as String?) ?? 'general',
      topic: (map['topic'] as String?) ?? '',
      durationMinutes: (map['duration_minutes'] as num?)?.toInt() ?? 10,
      scorePercent: (map['score_percent'] as num?)?.toInt() ?? 0,
      createdAt: (map['created_at'] as String?) ?? '',
    );
  }
}

class MistakeRecord {
  final int? id;
  final String skill;
  final String topic;
  final String question;
  final String userAnswer;
  final String correctAnswer;
  final String explanation;
  final int masteryLevel;
  final String nextReviewDate;
  final String createdAt;

  const MistakeRecord({
    this.id,
    required this.skill,
    required this.topic,
    required this.question,
    required this.userAnswer,
    required this.correctAnswer,
    required this.explanation,
    this.masteryLevel = 0,
    required this.nextReviewDate,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'skill': skill,
        'topic': topic,
        'question': question,
        'user_answer': userAnswer,
        'correct_answer': correctAnswer,
        'explanation': explanation,
        'mastery_level': masteryLevel,
        'next_review_date': nextReviewDate,
        'created_at': createdAt,
      };

  factory MistakeRecord.fromMap(Map<String, dynamic> map) {
    return MistakeRecord(
      id: (map['id'] as num?)?.toInt(),
      skill: (map['skill'] as String?) ?? 'grammar',
      topic: (map['topic'] as String?) ?? '',
      question: (map['question'] as String?) ?? '',
      userAnswer: (map['user_answer'] as String?) ?? '',
      correctAnswer: (map['correct_answer'] as String?) ?? '',
      explanation: (map['explanation'] as String?) ?? '',
      masteryLevel: (map['mastery_level'] as num?)?.toInt() ?? 0,
      nextReviewDate: (map['next_review_date'] as String?) ?? '',
      createdAt: (map['created_at'] as String?) ?? '',
    );
  }
}

class CoachMessage {
  final int? id;
  final String role; // 'user' | 'assistant'
  final String content;
  final String contextTag;
  final String createdAt;

  const CoachMessage({
    this.id,
    required this.role,
    required this.content,
    this.contextTag = '',
    required this.createdAt,
  });

  bool get isUser => role == 'user';

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'role': role,
        'content': content,
        'context_tag': contextTag,
        'created_at': createdAt,
      };

  factory CoachMessage.fromMap(Map<String, dynamic> map) {
    return CoachMessage(
      id: (map['id'] as num?)?.toInt(),
      role: (map['role'] as String?) ?? 'assistant',
      content: (map['content'] as String?) ?? '',
      contextTag: (map['context_tag'] as String?) ?? '',
      createdAt: (map['created_at'] as String?) ?? '',
    );
  }
}
