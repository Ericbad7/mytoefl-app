class CoachConversation {
  final String id;
  final String title;
  final String subtitle;
  final bool isPinned;
  final String createdAt;
  final String updatedAt;

  const CoachConversation({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.isPinned = false,
    required this.createdAt,
    required this.updatedAt,
  });

  CoachConversation copyWith({
    String? title,
    String? subtitle,
    bool? isPinned,
    String? updatedAt,
  }) {
    return CoachConversation(
      id: id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      isPinned: isPinned ?? this.isPinned,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'is_pinned': isPinned ? 1 : 0,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory CoachConversation.fromMap(Map<String, dynamic> map) =>
      CoachConversation(
        id: (map['id'] as String?) ?? 'default',
        title: (map['title'] as String?) ?? 'Nouvelle discussion',
        subtitle: (map['subtitle'] as String?) ?? '',
        isPinned: ((map['is_pinned'] as num?)?.toInt() ?? 0) == 1,
        createdAt: (map['created_at'] as String?) ?? '',
        updatedAt: (map['updated_at'] as String?) ?? '',
      );
}
