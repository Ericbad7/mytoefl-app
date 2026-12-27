import 'dart:math';

import 'package:toefl/core/resources/resource_models.dart';
import 'package:toefl/core/resources/resource_repository.dart';

/// Local hybrid RAG retriever for MYTOEFL:
/// - Queries SQLite FTS5/FTS4 when available + Dart BM25/keyword & CEFR scoring
/// - Zero network calls required (100% offline-first)
/// - Logs usage in `resource_usage_logs`
class ResourceRagService {
  ResourceRagService._();
  static final ResourceRagService instance = ResourceRagService._();

  final _repo = ResourceRepository.instance;

  static const _stopWords = {
    'the', 'and', 'for', 'with', 'that', 'this', 'from', 'have', 'are', 'was',
    'were', 'been', 'what', 'when', 'where', 'which', 'about', 'into', 'your',
    'les', 'des', 'une', 'pour', 'dans', 'avec', 'sur', 'par', 'plus', 'pas',
    'est', 'sont', 'que', 'qui', 'quoi', 'comment', 'difference', 'différence',
    'entre', 'donne', 'moi', 'explique', 'peux', 'veux', 'understand', 'between',
    'can', 'you', 'help', 'how', 'use', 'toefl', 'anglais', 'english',
  };

  static const _levelOrder = {'A2': 1, 'B1': 2, 'B2': 3, 'C1': 4};

  static List<String> _tokenize(String input) {
    final normalized = input
        .toLowerCase()
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[àâä]'), 'a')
        .replaceAll(RegExp(r'[îï]'), 'i')
        .replaceAll(RegExp(r'[ôö]'), 'o')
        .replaceAll(RegExp(r'[ùûü]'), 'u')
        .replaceAll('ç', 'c');

    return normalized
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 2 && !_stopWords.contains(t))
        .toSet()
        .toList();
  }

  /// Retrieves top-K validated local resource chunks matching `query`.
  Future<List<ResourceCitation>> retrieve({
    required String query,
    String userLevel = 'B1',
    String? preferredCategory,
    String usedIn = 'coach',
    int limit = 3,
    bool logUsage = true,
  }) async {
    final tokens = _tokenize(query);
    if (tokens.isEmpty) return const [];

    await _repo.ensureSeeded();

    // 1. Optional FTS boost (FTS5 or FTS4 when supported by Android SQLite)
    final ftsQuery = tokens.take(6).map((t) => '$t*').join(' OR ');
    final ftsIds = (await _repo.searchChunkIdsWithFts(ftsQuery, limit: 12)).toSet();

    // 2. Score all approved chunks locally (fast for hundreds/thousands of chunks)
    final rows = await _repo.getAllSearchableChunks();
    if (rows.isEmpty) return const [];

    final scored = <({ResourceCitation citation, double score})>[];
    final userRank = _levelOrder[userLevel] ?? 2;

    for (final row in rows) {
      final chunkId = (row['id'] as String?) ?? '';
      final docId = (row['document_id'] as String?) ?? '';
      final title = (row['title'] as String?) ?? '';
      final heading = (row['heading'] as String?) ?? '';
      final text = (row['chunk_text'] as String?) ?? '';
      final keywords = (row['keywords'] as String?) ?? '';
      final category = (row['category'] as String?) ?? '';
      final cefr = (row['cefr_level'] as String?) ?? 'B2';
      final attribution = (row['attribution'] as String?) ?? '';
      final url = (row['url'] as String?) ?? '';
      final quality = (row['quality_score'] as num?)?.toDouble() ?? 0.9;

      final hayTitle = title.toLowerCase();
      final hayHeading = heading.toLowerCase();
      final hayKeywords = keywords.toLowerCase();
      final hayText = text.toLowerCase();

      double lexical = 0.0;
      int matchedTokens = 0;
      for (final tok in tokens) {
        bool hit = false;
        if (hayKeywords.contains(tok)) {
          lexical += 3.0;
          hit = true;
        }
        if (hayTitle.contains(tok)) {
          lexical += 2.6;
          hit = true;
        }
        if (hayHeading.contains(tok)) {
          lexical += 2.2;
          hit = true;
        }
        if (hayText.contains(tok)) {
          lexical += 1.4;
          hit = true;
        }
        if (hit) matchedTokens++;
      }

      if (matchedTokens == 0 && !ftsIds.contains(chunkId)) continue;

      final coverage = matchedTokens / max(1, tokens.length);
      double score = lexical * (0.6 + 0.4 * coverage);

      if (ftsIds.contains(chunkId)) score += 2.0;
      if (preferredCategory != null &&
          preferredCategory.isNotEmpty &&
          category == preferredCategory) {
        score += 1.5;
      }

      // CEFR proximity boost
      if (cefr == 'ALL') {
        score += 0.4;
      } else {
        final docRank = _levelOrder[cefr] ?? 2;
        final dist = (docRank - userRank).abs();
        score += max(0.0, 1.0 - dist * 0.35);
      }

      score *= (0.75 + 0.25 * quality);

      if (score >= 1.8) {
        scored.add((
          citation: ResourceCitation(
            documentId: docId,
            chunkId: chunkId,
            title: title,
            heading: heading,
            category: category,
            cefrLevel: cefr,
            excerpt: text,
            attribution: attribution,
            url: url,
            relevanceScore: double.parse(score.toStringAsFixed(2)),
          ),
          score: score,
        ));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    // Keep at most 1 top chunk per document for cleaner diversity
    final selected = <ResourceCitation>[];
    final seenDocs = <String>{};
    for (final item in scored) {
      if (seenDocs.contains(item.citation.documentId)) continue;
      seenDocs.add(item.citation.documentId);
      selected.add(item.citation);
      if (selected.length >= limit) break;
    }

    if (logUsage && selected.isNotEmpty) {
      for (final c in selected) {
        await _repo.logUsage(
          documentId: c.documentId,
          chunkId: c.chunkId,
          usedIn: usedIn,
          userQuery: query,
          relevanceScore: c.relevanceScore,
        );
      }
    }

    return selected;
  }

  /// Formats retrieved local chunks as a compact grounding block for Gemini.
  String formatRagContextForPrompt(List<ResourceCitation> citations) {
    if (citations.isEmpty) return '';
    final buf = StringBuffer()
      ..writeln('RESSOURCES PÉDAGOGIQUES VALIDÉES (Base locale MYTOEFL) :');
    for (int i = 0; i < citations.length; i++) {
      final c = citations[i];
      buf.writeln(
          '[R${i + 1}] ${c.title} (${ResourceCategory.labelFr(c.category)} • ${c.cefrLevel}) — ${c.heading}');
      buf.writeln(c.excerpt);
      if (c.attribution.isNotEmpty) {
        buf.writeln('Source : ${c.attribution}');
      }
      buf.writeln();
    }
    buf.writeln(
        'Consigne RAG : appuie-toi en priorité sur ces ressources validées, adapte ton explication au niveau de l\'élève, et propose 2 à 5 mini-exercices pratiques si l\'élève pose une question de règle ou de difficulté.');
    return buf.toString().trim();
  }
}
