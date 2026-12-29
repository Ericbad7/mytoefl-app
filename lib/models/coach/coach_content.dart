import 'dart:convert';

import 'package:toefl/core/resources/resource_models.dart';

/// Structured conversational payload rendered by CoachMessageRenderer.
/// Supports: `text`, `lesson`, `exercise`, `audio`, `correction`, `evaluation`.
class CoachRichContent {
  final String type;
  final String rawText;
  final Map<String, dynamic> data;
  final List<ResourceCitation> citations;
  final String providerMode;

  const CoachRichContent({
    required this.type,
    required this.rawText,
    this.data = const {},
    this.citations = const [],
    this.providerMode = '',
  });

  bool get isLesson => type == 'lesson';
  bool get isExercise => type == 'exercise' || type == 'audio' || type == 'quiz';
  bool get isCorrection => type == 'correction' || type == 'evaluation';
  bool get isOffline =>
      providerMode == 'offline' ||
      data['is_offline'] == true ||
      data['is_online'] == false;
}

class CoachMessageParser {
  const CoachMessageParser._();

  /// Encodes rich card + citations into `context_tag` cleanly without breaking
  /// legacy `'gemini'` / `'offline'` / `'rag:...'` rows in SQLite.
  static String encodeMeta({
    required String mode,
    Map<String, dynamic>? structuredCard,
    List<ResourceCitation> citations = const [],
  }) {
    if (structuredCard == null && citations.isEmpty) {
      return mode;
    }
    return 'v2:${json.encode({
          'mode': mode,
          if (structuredCard != null) 'card': structuredCard,
          if (citations.isNotEmpty)
            'citations': citations.map((c) => c.toJson()).toList(),
        })}';
  }

  /// Parses a stored `CoachMessage` into a typed `CoachRichContent`.
  static CoachRichContent parse({
    required String content,
    required String contextTag,
  }) {
    List<ResourceCitation> citations = const [];
    Map<String, dynamic>? card;
    String providerMode = '';

    if (contextTag.startsWith('v2:')) {
      try {
        final decoded = json.decode(contextTag.substring(3));
        if (decoded is Map<String, dynamic>) {
          if (decoded['mode'] is String) {
            providerMode = (decoded['mode'] as String).trim();
          }
          if (decoded['card'] is Map) {
            card = (decoded['card'] as Map)
                .map((k, v) => MapEntry(k.toString(), v));
          }
          if (decoded['citations'] is List) {
            citations = (decoded['citations'] as List)
                .whereType<Map>()
                .map((m) => ResourceCitation.fromJson(
                    m.map((k, v) => MapEntry(k.toString(), v))))
                .toList();
          }
        }
      } catch (_) {}
    } else if (contextTag.startsWith('rag:')) {
      try {
        final decoded = json.decode(contextTag.substring(4));
        if (decoded is List) {
          citations = decoded
              .whereType<Map>()
              .map((m) => ResourceCitation.fromJson(
                  m.map((k, v) => MapEntry(k.toString(), v))))
              .toList();
        }
      } catch (_) {}
    } else if (contextTag == 'offline' ||
        contextTag == 'gemini' ||
        contextTag == 'engine') {
      providerMode = contextTag;
    }

    if (card != null && card['type'] is String) {
      return CoachRichContent(
        type: card['type'] as String,
        rawText: content,
        data: card,
        citations: citations,
        providerMode: providerMode,
      );
    }

    return CoachRichContent(
      type: 'text',
      rawText: content,
      citations: citations,
      providerMode: providerMode,
    );
  }

  /// Attempts to extract a structured JSON card from raw LLM text if returned.
  static Map<String, dynamic>? tryExtractStructuredCard(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.contains('"type"')) return null;
    try {
      final cleaned = trimmed
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
      final s = cleaned.indexOf('{');
      final e = cleaned.lastIndexOf('}');
      if (s == -1 || e <= s) return null;
      final decoded = json.decode(cleaned.substring(s, e + 1));
      if (decoded is Map<String, dynamic> && decoded['type'] is String) {
        final t = decoded['type'] as String;
        if (t == 'lesson' ||
            t == 'exercise' ||
            t == 'audio' ||
            t == 'correction' ||
            t == 'evaluation') {
          return decoded;
        }
      }
    } catch (_) {}
    return null;
  }
}
