import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/resources/resource_models.dart';

class AiEngineConfig {
  final String baseUrl;
  final String apiToken;

  const AiEngineConfig({
    this.baseUrl = '',
    this.apiToken = '',
  });

  bool get isConfigured => baseUrl.trim().isNotEmpty;
}

class AiEngineHealthResult {
  final bool ok;
  final String message;
  final String mode;
  final List<String> activeProviders;
  final bool validationGateEnabled;

  const AiEngineHealthResult({
    required this.ok,
    required this.message,
    this.mode = 'offline',
    this.activeProviders = const [],
    this.validationGateEnabled = true,
  });
}

/// HTTPS bridge connecting Flutter MYTOEFL (offline-first SQLite) to the optional
/// remote Python FastAPI `MYTOEFL AI ENGINE` backend.
/// - Provider API keys live exclusively on the backend.
/// - When unconfigured or unreachable, callers fall back cleanly to offline/local mode.
class AiEngineClient {
  AiEngineClient._();
  static final AiEngineClient instance = AiEngineClient._();

  static const _prefBaseUrl = 'mytoefl_ai_engine_base_url';
  static const _prefToken = 'mytoefl_ai_engine_api_token';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 15),
      headers: {'Content-Type': 'application/json'},
    ),
  );

  /// Normalizes a user-supplied URL (trims spaces & trailing slash).
  static String normalizeBaseUrl(String raw) {
    var cleaned = raw.trim();
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    if (cleaned.isEmpty) return '';
    if (!cleaned.startsWith('http://') && !cleaned.startsWith('https://')) {
      return 'https://$cleaned';
    }
    return cleaned;
  }

  Future<AiEngineConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return AiEngineConfig(
      baseUrl: prefs.getString(_prefBaseUrl) ?? '',
      apiToken: prefs.getString(_prefToken) ?? '',
    );
  }

  Future<void> saveConfig({
    required String baseUrl,
    required String apiToken,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final norm = normalizeBaseUrl(baseUrl);
    await prefs.setString(_prefBaseUrl, norm);
    await prefs.setString(_prefToken, apiToken.trim());
  }

  Future<void> clearConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefBaseUrl);
    await prefs.remove(_prefToken);
  }

  Future<AiEngineHealthResult> checkHealth({
    String? baseUrl,
    String? apiToken,
  }) async {
    final cfg = baseUrl != null
        ? AiEngineConfig(
            baseUrl: normalizeBaseUrl(baseUrl),
            apiToken: (apiToken ?? '').trim(),
          )
        : await loadConfig();

    if (!cfg.isConfigured) {
      return const AiEngineHealthResult(
        ok: false,
        message: 'Aucune URL serveur configurée (mode 100 % local actif).',
      );
    }

    try {
      final res = await _dio.get(
        '${cfg.baseUrl}/v1/health',
        options: Options(headers: _authHeaders(cfg.apiToken)),
      );
      final data = res.data;
      if (res.statusCode == 200 && data is Map<String, dynamic>) {
        final providers = (data['active_llm_providers'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        final mode = (data['mode'] ?? 'hybrid_online').toString();
        final gate = data['validation_gate_enabled'] == true;
        final providerLabel = providers.isEmpty
            ? 'déterministe local serveur'
            : providers.join(', ');
        return AiEngineHealthResult(
          ok: true,
          mode: mode,
          activeProviders: providers,
          validationGateEnabled: gate,
          message:
              'MYTOEFL AI ENGINE connecté ($providerLabel · validation ${gate ? 'ON' : 'OFF'}).',
        );
      }
      return AiEngineHealthResult(
        ok: false,
        message: 'Réponse inattendue du serveur (HTTP ${res.statusCode}).',
      );
    } on DioException catch (e) {
      return AiEngineHealthResult(
        ok: false,
        message: 'Serveur injoignable : ${e.message ?? e.type.name}',
      );
    } catch (e) {
      return AiEngineHealthResult(
        ok: false,
        message: 'Erreur de connexion : $e',
      );
    }
  }

  /// Sends a learner turn to `POST /v1/orchestrate/turn` when the backend URL is configured.
  /// Returns `null` if unconfigured or unreachable so callers fall back seamlessly.
  Future<CoachReply?> orchestrateTurn({
    required LocalUserProfile profile,
    required String userMessage,
    String modeTag = '',
    List<ResourceCitation> localCitations = const [],
  }) async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) return null;

    final mappedIntent = switch (modeTag) {
      'lesson' => 'lesson',
      'exercise' || 'audio' => 'exercise_set',
      'email' || 'discussion' || 'sentence' => 'evaluate_open',
      'exam' => 'exam',
      'plan' => 'study_plan',
      _ => null,
    };

    try {
      final res = await _dio.post(
        '${cfg.baseUrl}/v1/orchestrate/turn',
        options: Options(headers: _authHeaders(cfg.apiToken)),
        data: {
          'learner_id': 'solo-${profile.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
          'name': profile.name,
          'cefr_level': profile.level,
          'target_band': profile.targetScore,
          'message': userMessage,
          if (mappedIntent != null) 'requested_intent': mappedIntent,
        },
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return parseOrchestrateResponse(
          res.data as Map<String, dynamic>,
          localCitations: localCitations,
        );
      }
    } catch (e) {
      debugPrint('[AiEngineClient] Fallback local (${cfg.baseUrl}): $e');
    }
    return null;
  }

  /// Pure parser for `/v1/orchestrate/turn` payloads (unit-testable without network).
  static CoachReply parseOrchestrateResponse(
    Map<String, dynamic> data, {
    List<ResourceCitation> localCitations = const [],
  }) {
    final text = (data['text'] ?? '').toString().trim();
    final provider = (data['provider'] ?? 'mytoefl_ai_engine').toString();
    final isOnline = data['is_online'] == true;
    final rawCard = data['card'];
    Map<String, dynamic>? structuredCard;
    if (rawCard is Map<String, dynamic>) {
      structuredCard = Map<String, dynamic>.from(rawCard);
    }

    final mergedCitations = <ResourceCitation>[...localCitations];
    final rawSources = data['sources'];
    if (rawSources is List) {
      for (final s in rawSources) {
        if (s is Map) {
          final idx = mergedCitations.length;
          mergedCitations.add(
            ResourceCitation(
              documentId: 'remote-$idx',
              chunkId: 'remote-chunk-$idx',
              title: (s['title'] ?? 'Ressource MYTOEFL').toString(),
              heading: 'MYTOEFL AI Engine',
              category: 'english_learning',
              cefrLevel: (data['cefr_level'] ?? 'B1').toString(),
              excerpt: (s['license'] ?? 'Ressource validée').toString(),
              attribution: (s['license'] ?? 'MYTOEFL AI Engine').toString(),
              url: (s['url'] ?? '').toString(),
              relevanceScore: 1.0,
            ),
          );
        }
      }
    }

    return CoachReply(
      text: text.isEmpty ? 'Réponse du moteur pédagogique MYTOEFL.' : text,
      isOnline: isOnline,
      modelUsed: 'MYTOEFL Engine ($provider)',
      citations: mergedCitations,
      structuredCard: structuredCard,
    );
  }

  static Map<String, String> _authHeaders(String token) {
    if (token.trim().isEmpty) return const {};
    return {'Authorization': 'Bearer ${token.trim()}'};
  }
}
