import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'package:toefl/core/resources/resource_models.dart';
import 'package:toefl/remote/local_database_service.dart';

class ResourceRepository {
  ResourceRepository._();
  static final ResourceRepository instance = ResourceRepository._();

  final LocalDatabaseService _dbService = LocalDatabaseService();
  bool _seededChecked = false;
  static String _ftsMode = 'bm25_dart'; // fts5 | fts4 | bm25_dart

  static String get ftsMode => _ftsMode;

  Future<Database> get _db async => _dbService.database;

  static Future<void> createTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS resource_sources (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        base_url TEXT NOT NULL,
        category TEXT NOT NULL,
        license_mode TEXT NOT NULL,
        license_name TEXT NOT NULL DEFAULT '',
        is_enabled INTEGER NOT NULL DEFAULT 1,
        trust_score REAL NOT NULL DEFAULT 0.85,
        last_crawled_at TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS resource_documents (
        id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        title TEXT NOT NULL,
        url TEXT NOT NULL,
        content_hash TEXT NOT NULL,
        category TEXT NOT NULL,
        cefr_level TEXT NOT NULL,
        target_band REAL NOT NULL DEFAULT 4.5,
        summary_fr TEXT NOT NULL DEFAULT '',
        content_body TEXT NOT NULL DEFAULT '',
        external_ref TEXT NOT NULL DEFAULT '',
        license_mode TEXT NOT NULL DEFAULT 'metadata_only',
        attribution TEXT NOT NULL DEFAULT '',
        validation_status TEXT NOT NULL DEFAULT 'approved',
        collected_at TEXT NOT NULL,
        last_verified_at TEXT NOT NULL,
        is_offline_cached INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_res_docs_cat_lvl
      ON resource_documents(category, cefr_level, validation_status)
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS resource_chunks (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        chunk_index INTEGER NOT NULL,
        heading TEXT NOT NULL DEFAULT '',
        chunk_text TEXT NOT NULL,
        keywords TEXT NOT NULL DEFAULT '',
        embedding_json TEXT NOT NULL DEFAULT '',
        token_count INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_res_chunks_doc
      ON resource_chunks(document_id)
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS resource_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        group_type TEXT NOT NULL DEFAULT 'topic'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS resource_document_tags (
        document_id TEXT NOT NULL,
        tag_id INTEGER NOT NULL,
        PRIMARY KEY (document_id, tag_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS resource_validation (
        document_id TEXT PRIMARY KEY,
        quality_score REAL NOT NULL DEFAULT 0.9,
        toefl_relevance REAL NOT NULL DEFAULT 0.9,
        rights_verified INTEGER NOT NULL DEFAULT 1,
        reviewer TEXT NOT NULL DEFAULT 'auto_gemini',
        notes TEXT NOT NULL DEFAULT '',
        validated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS resource_sync_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_type TEXT NOT NULL,
        bundle_version TEXT NOT NULL DEFAULT '',
        docs_added INTEGER NOT NULL DEFAULT 0,
        docs_updated INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        error_message TEXT NOT NULL DEFAULT '',
        synced_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS resource_usage_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        document_id TEXT NOT NULL,
        chunk_id TEXT NOT NULL DEFAULT '',
        used_in TEXT NOT NULL,
        user_query TEXT NOT NULL DEFAULT '',
        relevance_score REAL NOT NULL DEFAULT 0.0,
        used_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS harvested_exam_items (
        id TEXT PRIMARY KEY,
        section TEXT NOT NULL,
        title TEXT NOT NULL,
        source_url TEXT NOT NULL DEFAULT '',
        source_title TEXT NOT NULL DEFAULT '',
        payload_json TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_harvested_exam_section
      ON harvested_exam_items(section, created_at DESC)
    ''');

    await _ensureFtsTable(db);
  }

  static Future<void> _ensureFtsTable(Database db) async {
    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS resource_chunks_fts USING fts5(
          chunk_id UNINDEXED,
          document_id UNINDEXED,
          title,
          heading,
          chunk_text,
          keywords
        )
      ''');
      _ftsMode = 'fts5';
      return;
    } catch (_) {
      // Android system SQLite may not include FTS5; fall back to FTS4.
    }

    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS resource_chunks_fts USING fts4(
          chunk_id,
          document_id,
          title,
          heading,
          chunk_text,
          keywords
        )
      ''');
      _ftsMode = 'fts4';
      return;
    } catch (e) {
      debugPrint('[ResourceRepo] FTS unavailable, using Dart BM25 fallback: $e');
      _ftsMode = 'bm25_dart';
    }
  }

  /// Ensures the offline seed knowledge pack is loaded into SQLite v5.
  Future<void> ensureSeeded() async {
    if (_seededChecked) return;
    final db = await _db;
    await createTables(db);

    final countRows =
        await db.rawQuery('SELECT COUNT(*) as cnt FROM resource_documents');
    final existing = (countRows.first['cnt'] as num?)?.toInt() ?? 0;
    if (existing == 0) {
      try {
        final raw =
            await rootBundle.loadString('assets/json/resources_seed_2026.json');
        final decoded = json.decode(raw);
        if (decoded is Map<String, dynamic>) {
          await importBundleMap(decoded, syncType: 'seed');
        }
      } catch (e) {
        debugPrint('[ResourceRepo] Seed load error: $e');
      }
    }
    _seededChecked = true;
  }

  static String _simpleStableHash(String input) {
    // Fast deterministic 64-bit FNV-1a hex digest for local deduplication.
    int hash = 0xcbf29ce484222325;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  /// Imports a validated resource bundle JSON (from seed, Option A manifest, or Option B API).
  Future<({int added, int updated, String version})> importBundleMap(
    Map<String, dynamic> bundle, {
    String syncType = 'bundle_sync',
  }) async {
    final db = await _db;
    await createTables(db);

    final now = DateTime.now().toIso8601String();
    final version = (bundle['bundle_version'] as String?) ??
        (bundle['published_at'] as String?) ??
        now;
    int added = 0;
    int updated = 0;

    final sources = bundle['sources'];
    if (sources is List) {
      for (final raw in sources) {
        if (raw is! Map) continue;
        final map = raw.map((k, v) => MapEntry(k.toString(), v));
        final src = ResourceSource(
          id: (map['id'] as String?) ?? 'src-custom',
          name: (map['name'] as String?) ?? 'Source TOEFL',
          baseUrl: (map['base_url'] as String?) ?? '',
          category:
              (map['category'] as String?) ?? ResourceCategory.englishLearning,
          licenseMode: (map['license_mode'] as String?) ?? 'metadata_only',
          licenseName: (map['license_name'] as String?) ?? '',
          isEnabled: true,
          trustScore: (map['trust_score'] as num?)?.toDouble() ?? 0.85,
          lastCrawledAt: (map['last_crawled_at'] as String?) ?? now,
        );
        await db.insert(
          'resource_sources',
          src.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }

    final documents = bundle['documents'];
    if (documents is List) {
      for (final raw in documents) {
        if (raw is! Map) continue;
        final docMap = raw.map((k, v) => MapEntry(k.toString(), v));
        final docId = (docMap['id'] as String?) ?? '';
        final title = (docMap['title'] as String?) ?? '';
        if (docId.isEmpty || title.isEmpty) continue;

        final body = (docMap['content_body'] as String?) ?? '';
        final summaryFr = (docMap['summary_fr'] as String?) ?? '';
        final contentHash = (docMap['content_hash'] as String?) ??
            _simpleStableHash('$title|$summaryFr|$body');

        final existing = await db.query(
          'resource_documents',
          columns: ['id', 'content_hash'],
          where: 'id = ?',
          whereArgs: [docId],
        );

        final doc = ResourceDocument(
          id: docId,
          sourceId: (docMap['source_id'] as String?) ?? 'src-custom',
          title: title,
          url: (docMap['url'] as String?) ?? '',
          contentHash: contentHash,
          category: (docMap['category'] as String?) ??
              ResourceCategory.englishLearning,
          cefrLevel: (docMap['cefr_level'] as String?) ?? 'B2',
          targetBand: (docMap['target_band'] as num?)?.toDouble() ?? 4.5,
          summaryFr: summaryFr,
          contentBody: body,
          externalRef: (docMap['external_ref'] as String?) ?? '',
          licenseMode: (docMap['license_mode'] as String?) ?? 'metadata_only',
          attribution: (docMap['attribution'] as String?) ?? '',
          validationStatus:
              (docMap['validation_status'] as String?) ?? 'approved',
          collectedAt: (docMap['collected_at'] as String?) ?? now,
          lastVerifiedAt: (docMap['last_verified_at'] as String?) ?? now,
          isOfflineCached: true,
        );

        if (existing.isEmpty) {
          added++;
        } else {
          updated++;
        }

        await db.insert(
          'resource_documents',
          doc.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        await db.insert(
          'resource_validation',
          {
            'document_id': docId,
            'quality_score':
                (docMap['quality_score'] as num?)?.toDouble() ?? 0.9,
            'toefl_relevance':
                (docMap['toefl_relevance'] as num?)?.toDouble() ?? 0.9,
            'rights_verified': 1,
            'reviewer': (docMap['reviewer'] as String?) ?? 'pipeline_v1',
            'notes': (docMap['validation_notes'] as String?) ?? '',
            'validated_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        // Tags
        await db.delete(
          'resource_document_tags',
          where: 'document_id = ?',
          whereArgs: [docId],
        );
        final tags = docMap['tags'];
        if (tags is List) {
          for (final t in tags) {
            final tagName = t.toString().trim().toLowerCase();
            if (tagName.isEmpty) continue;
            await db.insert(
              'resource_tags',
              {'name': tagName, 'group_type': 'topic'},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            final tagRows = await db.query(
              'resource_tags',
              columns: ['id'],
              where: 'name = ?',
              whereArgs: [tagName],
            );
            if (tagRows.isNotEmpty) {
              final tagId = (tagRows.first['id'] as num).toInt();
              await db.insert(
                'resource_document_tags',
                {'document_id': docId, 'tag_id': tagId},
                conflictAlgorithm: ConflictAlgorithm.ignore,
              );
            }
          }
        }

        // Replace chunks for this document
        await db.delete(
          'resource_chunks',
          where: 'document_id = ?',
          whereArgs: [docId],
        );
        if (_ftsMode != 'bm25_dart') {
          try {
            await db.delete(
              'resource_chunks_fts',
              where: 'document_id = ?',
              whereArgs: [docId],
            );
          } catch (_) {}
        }

        final rawChunks = docMap['chunks'];
        final chunksList = <Map<String, dynamic>>[];
        if (rawChunks is List && rawChunks.isNotEmpty) {
          for (final item in rawChunks) {
            if (item is Map) {
              chunksList.add(item.map((k, v) => MapEntry(k.toString(), v)));
            }
          }
        } else if (body.isNotEmpty || summaryFr.isNotEmpty) {
          chunksList.add({
            'heading': title,
            'text': body.isNotEmpty ? body : summaryFr,
            'keywords': tags is List ? tags.join(' ') : '',
          });
        }

        for (int i = 0; i < chunksList.length; i++) {
          final c = chunksList[i];
          final chunkId = (c['id'] as String?) ?? '${docId}_c$i';
          final heading = (c['heading'] as String?) ?? title;
          final text = (c['text'] as String?) ?? (c['chunk_text'] as String?) ?? '';
          if (text.trim().isEmpty) continue;
          final keywords = (c['keywords'] as String?) ?? '';
          final emb = c['embedding'] is List ? json.encode(c['embedding']) : '';

          final chunk = ResourceChunk(
            id: chunkId,
            documentId: docId,
            chunkIndex: i,
            heading: heading,
            chunkText: text,
            keywords: keywords,
            embeddingJson: emb,
            tokenCount: text.split(RegExp(r'\s+')).length,
          );
          await db.insert(
            'resource_chunks',
            chunk.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );

          if (_ftsMode != 'bm25_dart') {
            try {
              await db.insert('resource_chunks_fts', {
                'chunk_id': chunkId,
                'document_id': docId,
                'title': title,
                'heading': heading,
                'chunk_text': text,
                'keywords': keywords,
              });
            } catch (_) {}
          }
        }
      }
    }

    await db.insert('resource_sync_logs', {
      'sync_type': syncType,
      'bundle_version': version,
      'docs_added': added,
      'docs_updated': updated,
      'status': 'success',
      'error_message': '',
      'synced_at': now,
    });

    return (added: added, updated: updated, version: version);
  }

  Future<void> logSyncFailure({
    required String syncType,
    required String errorMessage,
  }) async {
    final db = await _db;
    await db.insert('resource_sync_logs', {
      'sync_type': syncType,
      'bundle_version': '',
      'docs_added': 0,
      'docs_updated': 0,
      'status': 'failed',
      'error_message': errorMessage,
      'synced_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> logUsage({
    required String documentId,
    required String chunkId,
    required String usedIn,
    required String userQuery,
    required double relevanceScore,
  }) async {
    final db = await _db;
    await db.insert('resource_usage_logs', {
      'document_id': documentId,
      'chunk_id': chunkId,
      'used_in': usedIn,
      'user_query': userQuery.length > 200
          ? userQuery.substring(0, 200)
          : userQuery,
      'relevance_score': relevanceScore,
      'used_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<ResourceSource>> getSources() async {
    await ensureSeeded();
    final db = await _db;
    final rows = await db.query('resource_sources', orderBy: 'trust_score DESC');
    return rows.map(ResourceSource.fromMap).toList();
  }

  Future<void> toggleSourceEnabled(String sourceId, bool enabled) async {
    final db = await _db;
    await db.update(
      'resource_sources',
      {'is_enabled': enabled ? 1 : 0},
      where: 'id = ?',
      whereArgs: [sourceId],
    );
  }

  Future<List<ResourceDocument>> getDocuments({
    String? category,
    String? cefrLevel,
    String? searchQuery,
    bool onlyApproved = true,
  }) async {
    await ensureSeeded();
    final db = await _db;

    final whereParts = <String>[];
    final args = <Object?>[];

    if (onlyApproved) {
      whereParts.add("d.validation_status = 'approved'");
    }
    whereParts.add('(s.is_enabled IS NULL OR s.is_enabled = 1)');

    if (category != null && category.isNotEmpty && category != 'ALL') {
      whereParts.add('d.category = ?');
      args.add(category);
    }
    if (cefrLevel != null && cefrLevel.isNotEmpty && cefrLevel != 'TOUS') {
      whereParts.add("(d.cefr_level = ? OR d.cefr_level = 'ALL')");
      args.add(cefrLevel);
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final like = '%${searchQuery.trim().toLowerCase()}%';
      whereParts.add(
        '(LOWER(d.title) LIKE ? OR LOWER(d.summary_fr) LIKE ? OR LOWER(d.content_body) LIKE ?)',
      );
      args.addAll([like, like, like]);
    }

    final rows = await db.rawQuery('''
      SELECT d.*, COALESCE(v.quality_score, 0.9) AS quality_score
      FROM resource_documents d
      LEFT JOIN resource_sources s ON d.source_id = s.id
      LEFT JOIN resource_validation v ON d.id = v.document_id
      WHERE ${whereParts.join(' AND ')}
      ORDER BY quality_score DESC, d.last_verified_at DESC
    ''', args);

    final docs = <ResourceDocument>[];
    for (final row in rows) {
      final id = row['id'] as String;
      final tagRows = await db.rawQuery('''
        SELECT t.name
        FROM resource_tags t
        INNER JOIN resource_document_tags dt ON t.id = dt.tag_id
        WHERE dt.document_id = ?
      ''', [id]);
      final tags = tagRows.map((r) => r['name'] as String).toList();
      docs.add(ResourceDocument.fromMap(row, tags: tags));
    }
    return docs;
  }

  Future<ResourceDocument?> getDocumentById(String id) async {
    await ensureSeeded();
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT d.*, COALESCE(v.quality_score, 0.9) AS quality_score
      FROM resource_documents d
      LEFT JOIN resource_validation v ON d.id = v.document_id
      WHERE d.id = ?
      LIMIT 1
    ''', [id]);
    if (rows.isEmpty) return null;
    final tagRows = await db.rawQuery('''
      SELECT t.name
      FROM resource_tags t
      INNER JOIN resource_document_tags dt ON t.id = dt.tag_id
      WHERE dt.document_id = ?
    ''', [id]);
    return ResourceDocument.fromMap(
      rows.first,
      tags: tagRows.map((r) => r['name'] as String).toList(),
    );
  }

  Future<List<ResourceChunk>> getChunksForDocument(String documentId) async {
    await ensureSeeded();
    final db = await _db;
    final rows = await db.query(
      'resource_chunks',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'chunk_index ASC',
    );
    return rows.map(ResourceChunk.fromMap).toList();
  }

  Future<List<Map<String, dynamic>>> getAllSearchableChunks({
    String? category,
  }) async {
    await ensureSeeded();
    final db = await _db;
    final args = <Object?>[];
    final catFilter = (category != null && category.isNotEmpty)
        ? 'AND d.category = ?'
        : '';
    if (catFilter.isNotEmpty) args.add(category);

    return db.rawQuery('''
      SELECT c.*, d.title, d.category, d.cefr_level, d.attribution, d.url,
             COALESCE(v.quality_score, 0.9) AS quality_score
      FROM resource_chunks c
      INNER JOIN resource_documents d ON c.document_id = d.id
      LEFT JOIN resource_sources s ON d.source_id = s.id
      LEFT JOIN resource_validation v ON d.id = v.document_id
      WHERE d.validation_status = 'approved'
        AND (s.is_enabled IS NULL OR s.is_enabled = 1)
        $catFilter
    ''', args);
  }

  Future<List<String>> searchChunkIdsWithFts(String ftsQuery, {int limit = 12}) async {
    if (_ftsMode == 'bm25_dart' || ftsQuery.trim().isEmpty) return const [];
    final db = await _db;
    try {
      final rows = await db.rawQuery(
        'SELECT chunk_id FROM resource_chunks_fts WHERE resource_chunks_fts MATCH ? LIMIT ?',
        [ftsQuery, limit],
      );
      return rows.map((r) => (r['chunk_id'] as String?) ?? '').where((e) => e.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<ResourceSyncLog>> getSyncLogs({int limit = 12}) async {
    await ensureSeeded();
    final db = await _db;
    final rows = await db.query(
      'resource_sync_logs',
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(ResourceSyncLog.fromMap).toList();
  }

  Future<void> saveHarvestedExamItem({
    required String id,
    required String section,
    required String title,
    required String sourceUrl,
    required String sourceTitle,
    required Map<String, dynamic> payload,
  }) async {
    final db = await _db;
    await createTables(db);
    await db.insert(
      'harvested_exam_items',
      {
        'id': id,
        'section': section,
        'title': title,
        'source_url': sourceUrl,
        'source_title': sourceTitle,
        'payload_json': json.encode(payload),
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getHarvestedExamItems(
    String section, {
    int limit = 20,
  }) async {
    final db = await _db;
    await createTables(db);
    final rows = await db.query(
      'harvested_exam_items',
      where: 'section = ?',
      whereArgs: [section],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    final result = <Map<String, dynamic>>[];
    for (final row in rows) {
      try {
        final decoded = json.decode((row['payload_json'] as String?) ?? '');
        if (decoded is Map) {
          result.add(decoded.map((k, v) => MapEntry(k.toString(), v)));
        }
      } catch (_) {}
    }
    return result;
  }

  Future<int> getHarvestedExamCount() async {
    final db = await _db;
    await createTables(db);
    final rows =
        await db.rawQuery('SELECT COUNT(*) as c FROM harvested_exam_items');
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  Future<Set<String>> getHarvestedSourceUrls() async {
    final db = await _db;
    await createTables(db);
    final rows = await db.rawQuery(
      'SELECT DISTINCT source_url FROM harvested_exam_items WHERE source_url != ""',
    );
    return rows.map((r) => (r['source_url'] as String?) ?? '').toSet();
  }

  Future<ResourceStats> getStats() async {
    await ensureSeeded();
    final db = await _db;
    final docCnt = ((await db.rawQuery(
                "SELECT COUNT(*) as c FROM resource_documents WHERE validation_status = 'approved'"))
            .first['c'] as num?)
        ?.toInt() ??
        0;
    final chunkCnt = ((await db
                .rawQuery('SELECT COUNT(*) as c FROM resource_chunks'))
            .first['c'] as num?)
        ?.toInt() ??
        0;
    final srcTotal = ((await db
                .rawQuery('SELECT COUNT(*) as c FROM resource_sources'))
            .first['c'] as num?)
        ?.toInt() ??
        0;
    final srcEnabled = ((await db.rawQuery(
                'SELECT COUNT(*) as c FROM resource_sources WHERE is_enabled = 1'))
            .first['c'] as num?)
        ?.toInt() ??
        0;
    final usageCnt = ((await db
                .rawQuery('SELECT COUNT(*) as c FROM resource_usage_logs'))
            .first['c'] as num?)
        ?.toInt() ??
        0;
    final lastSync = await db.query(
      'resource_sync_logs',
      where: "status = 'success'",
      orderBy: 'id DESC',
      limit: 1,
    );

    return ResourceStats(
      totalDocuments: docCnt,
      totalChunks: chunkCnt,
      enabledSources: srcEnabled,
      totalSources: srcTotal,
      usageCount: usageCnt,
      ftsMode: _ftsMode,
      lastSyncedAt: lastSync.isNotEmpty
          ? (lastSync.first['synced_at'] as String?) ?? ''
          : '',
      latestBundleVersion: lastSync.isNotEmpty
          ? (lastSync.first['bundle_version'] as String?) ?? ''
          : '',
    );
  }
}
