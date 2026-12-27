import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toefl/core/ai/ai_engine_client.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/resources/resource_repository.dart';

class SyncResult {
  final bool ok;
  final String message;
  final int added;
  final int updated;

  const SyncResult({
    required this.ok,
    required this.message,
    this.added = 0,
    this.updated = 0,
  });
}

/// Manages Option A (centralized static manifest/bundle sync) and
/// Option B (optional on-demand FastAPI lookup) while keeping MYTOEFL offline-first.
class ResourceSyncService {
  ResourceSyncService._();
  static final ResourceSyncService instance = ResourceSyncService._();

  static const _prefManifestUrl = 'mytoefl_resource_manifest_url';
  static const _prefOnDemandApiUrl = 'mytoefl_resource_ondemand_url';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 25),
    ),
  );

  Future<String> getManifestUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefManifestUrl) ?? '';
  }

  Future<void> setManifestUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefManifestUrl, url.trim());
  }

  Future<String> getOnDemandApiUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefOnDemandApiUrl) ?? '';
  }

  Future<void> setOnDemandApiUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefOnDemandApiUrl, url.trim());
  }

  /// Option A: downloads a `manifest.json` (or direct `bundle.json`) and imports
  /// validated documents into local SQLite v5 for full offline availability.
  Future<SyncResult> syncFromConfiguredManifest() async {
    final repo = ResourceRepository.instance;
    final url = (await getManifestUrl()).trim();
    if (url.isEmpty) {
      return const SyncResult(
        ok: false,
        message:
            'Aucune URL de manifeste configurée. Ajoute l\'URL de ton manifest.json (GitHub Pages / Releases / serveur local).',
      );
    }

    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return const SyncResult(
        ok: false,
        message: 'URL invalide (doit commencer par https:// ou http://).',
      );
    }

    try {
      final res = await _dio.get(url);
      final dynamic decoded =
          res.data is String ? json.decode(res.data as String) : res.data;
      if (decoded is! Map<String, dynamic>) {
        return const SyncResult(
          ok: false,
          message: 'Format JSON non reconnu.',
        );
      }

      Map<String, dynamic> bundleMap = decoded;
      // If this is a manifest pointing to a bundle_url, fetch the bundle.
      if (decoded['documents'] == null && decoded['bundle_url'] is String) {
        final bundleUrl = (decoded['bundle_url'] as String).trim();
        final bundleRes = await _dio.get(bundleUrl);
        final dynamic bundleDecoded = bundleRes.data is String
            ? json.decode(bundleRes.data as String)
            : bundleRes.data;
        if (bundleDecoded is! Map<String, dynamic>) {
          return const SyncResult(
            ok: false,
            message: 'Le fichier bundle référencé n\'est pas un JSON valide.',
          );
        }
        bundleMap = bundleDecoded;
      }

      final imported = await repo.importBundleMap(
        bundleMap,
        syncType: 'bundle_sync',
      );

      // Phase 6: also import approved courses & exam items from nightly MYTOEFL Intelligence bundles
      int extraIntel = 0;
      final intelRepo = IntelligenceRepository.instance;
      final now = DateTime.now().toIso8601String();
      final approvedCourses = bundleMap['approved_courses'];
      if (approvedCourses is List) {
        for (final raw in approvedCourses) {
          if (raw is! Map) continue;
          final map = raw.map((k, v) => MapEntry(k.toString(), v));
          final id = (map['id'] as String?) ?? '';
          if (id.isEmpty) continue;
          await intelRepo.enqueueForReview(
            ContentReviewItem(
              id: id,
              itemType: 'course',
              domain: (map['skill'] as String?) ?? MasteryDomain.grammar,
              cefrLevel: (map['level'] as String?) ?? 'B2',
              title: (map['title'] as String?) ?? 'Cours TOEFL 2026',
              payloadJson: json.encode(map),
              evaluatorScore: (map['quality_score'] as num?)?.toDouble() ?? 0.9,
              blindCheckPassed: true,
              evaluatorNotes: 'Importé depuis la bibliothèque validée.',
              status: 'pending_review',
              createdAt: now,
            ),
          );
          await intelRepo.approveReviewItem(id);
          extraIntel++;
        }
      }

      final approvedExams = bundleMap['approved_exam_items'];
      if (approvedExams is List) {
        for (final raw in approvedExams) {
          if (raw is! Map) continue;
          final map = raw.map((k, v) => MapEntry(k.toString(), v));
          final id = (map['id'] as String?) ?? '';
          final section = (map['section'] as String?) ?? '';
          if (id.isEmpty || section.isEmpty) continue;
          await repo.saveHarvestedExamItem(
            id: id,
            section: section,
            title: (map['title'] as String?) ?? 'TOEFL 2026',
            sourceUrl: (map['source_url'] as String?) ?? '',
            sourceTitle: 'MYTOEFL Intelligence',
            payload: map,
          );
          extraIntel++;
        }
      }

      return SyncResult(
        ok: true,
        message:
            'Synchronisation réussie (${imported.version}) : +${imported.added} docs, ${imported.updated} maj${extraIntel > 0 ? ", +$extraIntel cours/épreuves" : ""}.',
        added: imported.added + extraIntel,
        updated: imported.updated,
      );
    } on DioException catch (e) {
      final msg = 'Erreur réseau (${e.response?.statusCode ?? "hors-ligne"}) : ${e.message}';
      await repo.logSyncFailure(syncType: 'bundle_sync', errorMessage: msg);
      return SyncResult(ok: false, message: msg);
    } catch (e) {
      final msg = 'Erreur de synchronisation : $e';
      await repo.logSyncFailure(syncType: 'bundle_sync', errorMessage: msg);
      return SyncResult(ok: false, message: msg);
    }
  }

  /// Option B: optional on-demand lookup via FastAPI when local SQLite has no match.
  /// Automatically inherits MYTOEFL AI ENGINE URL + Bearer token when configured.
  Future<bool> fetchOnDemandTopic({
    required String query,
    required String cefrLevel,
  }) async {
    var baseUrl = (await getOnDemandApiUrl()).trim();
    String bearerToken = '';
    if (baseUrl.isEmpty) {
      final engineCfg = await AiEngineClient.instance.loadConfig();
      if (engineCfg.isConfigured) {
        baseUrl = engineCfg.baseUrl;
        bearerToken = engineCfg.apiToken;
      }
    }
    if (baseUrl.isEmpty) return false;

    try {
      final endpoint = baseUrl.endsWith('/')
          ? '${baseUrl}v1/lookup'
          : '$baseUrl/v1/lookup';
      final res = await _dio.post(
        endpoint,
        options: Options(
          receiveTimeout: const Duration(seconds: 10),
          headers: bearerToken.isNotEmpty
              ? {'Authorization': 'Bearer $bearerToken'}
              : null,
        ),
        data: {
          'query': query,
          'cefr_level': cefrLevel,
        },
      );
      final dynamic decoded =
          res.data is String ? json.decode(res.data as String) : res.data;
      if (decoded is Map<String, dynamic> && decoded['documents'] is List) {
        final imported = await ResourceRepository.instance.importBundleMap(
          decoded,
          syncType: 'on_demand',
        );
        return (imported.added + imported.updated) > 0;
      }
    } catch (e) {
      debugPrint('[ResourceSync] On-demand lookup skipped/failed: $e');
    }
    return false;
  }
}
