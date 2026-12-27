import 'dart:convert';

class ResourceCategory {
  const ResourceCategory._();

  static const String officialToefl = 'official_toefl';
  static const String reading = 'reading';
  static const String listening = 'listening';
  static const String writing = 'writing';
  static const String speaking = 'speaking';
  static const String englishLearning = 'english_learning';

  static const List<String> all = [
    officialToefl,
    reading,
    listening,
    writing,
    speaking,
    englishLearning,
  ];

  static String labelFr(String category) {
    switch (category) {
      case officialToefl:
        return 'TOEFL Officiel';
      case reading:
        return 'Reading';
      case listening:
        return 'Listening';
      case writing:
        return 'Writing';
      case speaking:
        return 'Speaking';
      case englishLearning:
        return 'Grammaire & Vocab';
      default:
        return category;
    }
  }
}

class ResourceSource {
  final String id;
  final String name;
  final String baseUrl;
  final String category;
  final String licenseMode; // open_full | excerpt_and_link | metadata_only
  final String licenseName;
  final bool isEnabled;
  final double trustScore;
  final String lastCrawledAt;

  const ResourceSource({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.category,
    required this.licenseMode,
    this.licenseName = '',
    this.isEnabled = true,
    this.trustScore = 0.85,
    this.lastCrawledAt = '',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'base_url': baseUrl,
        'category': category,
        'license_mode': licenseMode,
        'license_name': licenseName,
        'is_enabled': isEnabled ? 1 : 0,
        'trust_score': trustScore,
        'last_crawled_at': lastCrawledAt,
      };

  factory ResourceSource.fromMap(Map<String, dynamic> map) => ResourceSource(
        id: (map['id'] as String?) ?? '',
        name: (map['name'] as String?) ?? '',
        baseUrl: (map['base_url'] as String?) ?? '',
        category: (map['category'] as String?) ?? ResourceCategory.englishLearning,
        licenseMode: (map['license_mode'] as String?) ?? 'metadata_only',
        licenseName: (map['license_name'] as String?) ?? '',
        isEnabled: ((map['is_enabled'] as num?)?.toInt() ?? 1) == 1,
        trustScore: (map['trust_score'] as num?)?.toDouble() ?? 0.85,
        lastCrawledAt: (map['last_crawled_at'] as String?) ?? '',
      );
}

class ResourceDocument {
  final String id;
  final String sourceId;
  final String title;
  final String url;
  final String contentHash;
  final String category;
  final String cefrLevel; // A2 | B1 | B2 | C1 | ALL
  final double targetBand;
  final String summaryFr;
  final String contentBody;
  final String externalRef;
  final String licenseMode;
  final String attribution;
  final String validationStatus; // pending | approved | rejected | stale
  final String collectedAt;
  final String lastVerifiedAt;
  final bool isOfflineCached;
  final List<String> tags;
  final double qualityScore;

  const ResourceDocument({
    required this.id,
    required this.sourceId,
    required this.title,
    required this.url,
    required this.contentHash,
    required this.category,
    required this.cefrLevel,
    this.targetBand = 4.5,
    this.summaryFr = '',
    this.contentBody = '',
    this.externalRef = '',
    this.licenseMode = 'metadata_only',
    this.attribution = '',
    this.validationStatus = 'approved',
    required this.collectedAt,
    required this.lastVerifiedAt,
    this.isOfflineCached = true,
    this.tags = const [],
    this.qualityScore = 0.9,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'source_id': sourceId,
        'title': title,
        'url': url,
        'content_hash': contentHash,
        'category': category,
        'cefr_level': cefrLevel,
        'target_band': targetBand,
        'summary_fr': summaryFr,
        'content_body': contentBody,
        'external_ref': externalRef,
        'license_mode': licenseMode,
        'attribution': attribution,
        'validation_status': validationStatus,
        'collected_at': collectedAt,
        'last_verified_at': lastVerifiedAt,
        'is_offline_cached': isOfflineCached ? 1 : 0,
      };

  factory ResourceDocument.fromMap(
    Map<String, dynamic> map, {
    List<String> tags = const [],
    double? qualityScore,
  }) =>
      ResourceDocument(
        id: (map['id'] as String?) ?? '',
        sourceId: (map['source_id'] as String?) ?? '',
        title: (map['title'] as String?) ?? '',
        url: (map['url'] as String?) ?? '',
        contentHash: (map['content_hash'] as String?) ?? '',
        category: (map['category'] as String?) ?? ResourceCategory.englishLearning,
        cefrLevel: (map['cefr_level'] as String?) ?? 'B2',
        targetBand: (map['target_band'] as num?)?.toDouble() ?? 4.5,
        summaryFr: (map['summary_fr'] as String?) ?? '',
        contentBody: (map['content_body'] as String?) ?? '',
        externalRef: (map['external_ref'] as String?) ?? '',
        licenseMode: (map['license_mode'] as String?) ?? 'metadata_only',
        attribution: (map['attribution'] as String?) ?? '',
        validationStatus: (map['validation_status'] as String?) ?? 'approved',
        collectedAt: (map['collected_at'] as String?) ?? '',
        lastVerifiedAt: (map['last_verified_at'] as String?) ?? '',
        isOfflineCached: ((map['is_offline_cached'] as num?)?.toInt() ?? 1) == 1,
        tags: tags,
        qualityScore: qualityScore ??
            (map['quality_score'] as num?)?.toDouble() ??
            0.9,
      );
}

class ResourceChunk {
  final String id;
  final String documentId;
  final int chunkIndex;
  final String heading;
  final String chunkText;
  final String keywords;
  final String embeddingJson;
  final int tokenCount;

  const ResourceChunk({
    required this.id,
    required this.documentId,
    required this.chunkIndex,
    this.heading = '',
    required this.chunkText,
    this.keywords = '',
    this.embeddingJson = '',
    this.tokenCount = 0,
  });

  List<double> get embedding {
    if (embeddingJson.isEmpty) return const [];
    try {
      final decoded = json.decode(embeddingJson);
      if (decoded is List) {
        return decoded.map((e) => (e as num).toDouble()).toList();
      }
    } catch (_) {}
    return const [];
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'document_id': documentId,
        'chunk_index': chunkIndex,
        'heading': heading,
        'chunk_text': chunkText,
        'keywords': keywords,
        'embedding_json': embeddingJson,
        'token_count': tokenCount,
      };

  factory ResourceChunk.fromMap(Map<String, dynamic> map) => ResourceChunk(
        id: (map['id'] as String?) ?? '',
        documentId: (map['document_id'] as String?) ?? '',
        chunkIndex: (map['chunk_index'] as num?)?.toInt() ?? 0,
        heading: (map['heading'] as String?) ?? '',
        chunkText: (map['chunk_text'] as String?) ?? '',
        keywords: (map['keywords'] as String?) ?? '',
        embeddingJson: (map['embedding_json'] as String?) ?? '',
        tokenCount: (map['token_count'] as num?)?.toInt() ?? 0,
      );
}

class ResourceCitation {
  final String documentId;
  final String chunkId;
  final String title;
  final String heading;
  final String category;
  final String cefrLevel;
  final String excerpt;
  final String attribution;
  final String url;
  final double relevanceScore;

  const ResourceCitation({
    required this.documentId,
    required this.chunkId,
    required this.title,
    required this.heading,
    required this.category,
    required this.cefrLevel,
    required this.excerpt,
    required this.attribution,
    required this.url,
    required this.relevanceScore,
  });

  Map<String, dynamic> toJson() => {
        'documentId': documentId,
        'chunkId': chunkId,
        'title': title,
        'heading': heading,
        'category': category,
        'cefrLevel': cefrLevel,
        'excerpt': excerpt,
        'attribution': attribution,
        'url': url,
        'relevanceScore': relevanceScore,
      };

  factory ResourceCitation.fromJson(Map<String, dynamic> json) =>
      ResourceCitation(
        documentId: (json['documentId'] as String?) ?? '',
        chunkId: (json['chunkId'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        heading: (json['heading'] as String?) ?? '',
        category: (json['category'] as String?) ?? '',
        cefrLevel: (json['cefrLevel'] as String?) ?? '',
        excerpt: (json['excerpt'] as String?) ?? '',
        attribution: (json['attribution'] as String?) ?? '',
        url: (json['url'] as String?) ?? '',
        relevanceScore: (json['relevanceScore'] as num?)?.toDouble() ?? 0.0,
      );
}

class ResourceSyncLog {
  final int? id;
  final String syncType;
  final String bundleVersion;
  final int docsAdded;
  final int docsUpdated;
  final String status;
  final String errorMessage;
  final String syncedAt;

  const ResourceSyncLog({
    this.id,
    required this.syncType,
    required this.bundleVersion,
    required this.docsAdded,
    required this.docsUpdated,
    required this.status,
    this.errorMessage = '',
    required this.syncedAt,
  });

  factory ResourceSyncLog.fromMap(Map<String, dynamic> map) => ResourceSyncLog(
        id: (map['id'] as num?)?.toInt(),
        syncType: (map['sync_type'] as String?) ?? 'seed',
        bundleVersion: (map['bundle_version'] as String?) ?? '',
        docsAdded: (map['docs_added'] as num?)?.toInt() ?? 0,
        docsUpdated: (map['docs_updated'] as num?)?.toInt() ?? 0,
        status: (map['status'] as String?) ?? 'success',
        errorMessage: (map['error_message'] as String?) ?? '',
        syncedAt: (map['synced_at'] as String?) ?? '',
      );
}

class ResourceStats {
  final int totalDocuments;
  final int totalChunks;
  final int enabledSources;
  final int totalSources;
  final int usageCount;
  final String ftsMode; // fts5 | fts4 | bm25_dart
  final String lastSyncedAt;
  final String latestBundleVersion;

  const ResourceStats({
    required this.totalDocuments,
    required this.totalChunks,
    required this.enabledSources,
    required this.totalSources,
    required this.usageCount,
    required this.ftsMode,
    required this.lastSyncedAt,
    required this.latestBundleVersion,
  });
}
