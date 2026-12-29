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
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 40),
      headers: {'Content-Type': 'application/json'},
    ),
  );

  /// Normalizes a user-supplied URL (strips whitespace/newlines & trailing slash).
  static String normalizeBaseUrl(String raw) {
    var cleaned = raw.replaceAll(RegExp(r'\s+'), '');
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    if (cleaned.isEmpty) return '';
    if (!cleaned.startsWith('http://') && !cleaned.startsWith('https://')) {
      return 'https://$cleaned';
    }
    return cleaned;
  }

  /// Strips accidental spaces, line breaks and surrounding quotes from pasted tokens.
  static String sanitizeToken(String raw) {
    return raw
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('"', '')
        .replaceAll("'", '');
  }

  Future<AiEngineConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return AiEngineConfig(
      baseUrl: prefs.getString(_prefBaseUrl) ?? '',
      apiToken: prefs.getString(_prefToken) ?? '',
    );
  }

  Future<AiEngineConfig> saveConfig({
    required String baseUrl,
    required String apiToken,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final norm = normalizeBaseUrl(baseUrl);
    final tok = sanitizeToken(apiToken);
    if (norm.isEmpty) {
      await prefs.remove(_prefBaseUrl);
      await prefs.remove(_prefToken);
      return const AiEngineConfig();
    }
    await prefs.setString(_prefBaseUrl, norm);
    await prefs.setString(_prefToken, tok);
    return AiEngineConfig(baseUrl: norm, apiToken: tok);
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
            apiToken: sanitizeToken(apiToken ?? ''),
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
        options: Options(
          headers: _authHeaders(cfg.apiToken),
          receiveTimeout: const Duration(seconds: 45),
        ),
      );
      final data = res.data;
      if (res.statusCode == 200 && data is Map<String, dynamic>) {
        // Also verify Bearer token authentication against a protected endpoint!
        try {
          await _dio.get(
            '${cfg.baseUrl}/v1/ml/models',
            options: Options(
              headers: _authHeaders(cfg.apiToken),
              receiveTimeout: const Duration(seconds: 15),
            ),
          );
        } on DioException catch (authErr) {
          if (authErr.response?.statusCode == 401) {
            return const AiEngineHealthResult(
              ok: false,
              message:
                  'Serveur joignable, mais le jeton Bearer est invalide ou manquant (401). Copie exactement MYTOEFL_API_TOKEN depuis Render.',
            );
          }
        }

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
              'MYTOEFL AI ENGINE connecté & authentifié ($providerLabel · validation ${gate ? 'ON' : 'OFF'}).',
        );
      }
      return AiEngineHealthResult(
        ok: false,
        message: 'Réponse inattendue du serveur (HTTP ${res.statusCode}).',
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        return const AiEngineHealthResult(
          ok: false,
          message:
              'Le serveur met du temps à se réveiller (Render gratuit). Réessaie dans 10 secondes.',
        );
      }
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
    String? contextHint,
  }) async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) return null;

    final mappedIntent = switch (modeTag) {
      'lesson' || 'rule' || 'guided_session' => 'lesson',
      'exercise' || 'audio' || 'listening_quiz' => 'exercise_set',
      'email' || 'discussion' || 'sentence' => 'evaluate_open',
      'exam' => 'exam',
      'plan' => 'study_plan',
      _ => null,
    };

    final enrichedMessage = (contextHint != null && contextHint.trim().isNotEmpty)
        ? '$userMessage\n\n[Contexte élève : $contextHint]'
        : userMessage;

    try {
      final res = await _dio.post(
        '${cfg.baseUrl}/v1/orchestrate/turn',
        options: Options(
          headers: _authHeaders(cfg.apiToken),
          receiveTimeout: const Duration(seconds: 35),
        ),
        data: {
          'learner_id':
              'solo-${profile.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
          'name': profile.name,
          'cefr_level': profile.level,
          'target_band': profile.targetScore,
          'message': enrichedMessage,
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

  /// Calls `POST /v1/llm/generate` on MYTOEFL AI ENGINE so Writing/Speaking rubrics,
  /// Course Designer, Exam Designer, AutoTestHarvester and Placement calibration all use
  /// the server-side Gemini/OpenAI key when the backend is configured.
  Future<String?> generateStructuredText(
    String prompt, {
    int maxOutputTokens = 2048,
    double temperature = 0.35,
  }) async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) return null;

    try {
      final res = await _dio.post(
        '${cfg.baseUrl}/v1/llm/generate',
        options: Options(
          headers: _authHeaders(cfg.apiToken),
          receiveTimeout: const Duration(seconds: 40),
        ),
        data: {
          'prompt': prompt,
          'temperature': temperature,
          'max_tokens': maxOutputTokens,
        },
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        final text = (res.data['text'] ?? '').toString().trim();
        if (text.isNotEmpty) return text;
      }
    } catch (e) {
      debugPrint('[AiEngineClient] /v1/llm/generate fallback: $e');
    }
    return null;
  }

  /// Calls `POST /v1/evaluate/speaking-audio` on MYTOEFL AI ENGINE (Render) with
  /// automatic Render cold-start wake-up ping & retry, returning `null` if
  /// unconfigured, offline, or unable to evaluate audio.
  Future<({String text, bool acousticEvaluated})?> evaluateSpeakingAudio({
    required String prompt,
    required List<String> base64AudioClips,
    String mimeType = 'audio/mp4',
    int maxOutputTokens = 1600,
    double temperature = 0.25,
    void Function(String status)? onStatus,
  }) async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) return null;

    // Step 1: Gentle wake-up ping to absorb Render Free Tier cold start (~30-50s)
    onStatus?.call(
      'Connexion au serveur Render (réveil possible jusqu\'à 50 s)…',
    );
    try {
      await _dio.get(
        '${cfg.baseUrl}/v1/health',
        options: Options(
          headers: _authHeaders(cfg.apiToken),
          sendTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 55),
        ),
      );
    } catch (e) {
      debugPrint('[AiEngineClient] Wake-up ping failed: $e');
      // Continue once to POST in case health timed out right before ready
    }

    // Step 2: Send audio clips with 1 retry on cold-start 502/503/504 or timeout
    for (int attempt = 1; attempt <= 2; attempt++) {
      onStatus?.call(
        attempt == 1
            ? 'Envoi et analyse acoustique de ta voix sur Render…'
            : 'Serveur Render en démarrage — nouvelle tentative d\'envoi audio…',
      );
      try {
        final res = await _dio.post(
          '${cfg.baseUrl}/v1/evaluate/speaking-audio',
          options: Options(
            headers: _authHeaders(cfg.apiToken),
            sendTimeout: const Duration(seconds: 45),
            receiveTimeout: const Duration(seconds: 65),
          ),
          data: {
            'prompt': prompt,
            'audio_clips_b64': base64AudioClips,
            'mime_type': mimeType,
            'temperature': temperature,
            'max_tokens': maxOutputTokens,
          },
        );
        if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
          final map = res.data as Map<String, dynamic>;
          final text = (map['text'] ?? '').toString().trim();
          final acoustic = map['acoustic_evaluated'] == true;
          if (text.isNotEmpty) {
            return (text: text, acousticEvaluated: acoustic);
          }
        }
        return null;
      } on DioException catch (e) {
        final code = e.response?.statusCode ?? 0;
        final isColdStartRetryable = code == 502 ||
            code == 503 ||
            code == 504 ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout;
        debugPrint(
          '[AiEngineClient] /v1/evaluate/speaking-audio attempt $attempt failed ($code / ${e.type.name}): $e',
        );
        if (attempt == 1 && isColdStartRetryable) {
          await Future.delayed(const Duration(seconds: 3));
          continue;
        }
        return null;
      } catch (e) {
        debugPrint('[AiEngineClient] /v1/evaluate/speaking-audio error: $e');
        return null;
      }
    }
    return null;
  }

  /// Calls `POST /v1/studio/transform` to turn ANY topic, pasted text, notes or URL
  /// into a 4-step progressive TOEFL iBT 2026 learning pack.
  Future<Map<String, dynamic>?> transformTopicToToefl({
    required String rawInput,
    required String cefrLevel,
    required double targetBand,
    String inputFormat = 'auto',
    String sourceUrl = '',
  }) async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) return null;

    try {
      final res = await _dio.post(
        '${cfg.baseUrl}/v1/studio/transform',
        options: Options(
          headers: _authHeaders(cfg.apiToken),
          receiveTimeout: const Duration(seconds: 55),
        ),
        data: {
          'raw_input': rawInput,
          'input_format': inputFormat,
          'cefr_level': cefrLevel,
          'target_band': targetBand,
          'source_url': sourceUrl,
        },
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return Map<String, dynamic>.from(res.data as Map);
      }
    } catch (e) {
      debugPrint('[AiEngineClient] /v1/studio/transform fallback: $e');
    }
    return null;
  }

  /// Best-effort fire-and-forget gold signal telemetry (`POST /v1/ml/signals`)
  /// when the learner votes 👍/👎 on a Coach explanation or completes a graded drill.
  Future<void> sendLearningSignal({
    required LocalUserProfile profile,
    required String subskillKey,
    required String actionType,
    required double scoreDelta,
    int userVote = 0,
    String promptText = '',
    String responseText = '',
  }) async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) return;
    try {
      await _dio.post(
        '${cfg.baseUrl}/v1/ml/signals',
        options: Options(
          headers: _authHeaders(cfg.apiToken),
          receiveTimeout: const Duration(seconds: 10),
        ),
        data: {
          'learner_id':
              'solo-${profile.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
          'subskill_key': subskillKey,
          'action_type': actionType,
          'cefr_level': profile.level,
          'score_delta': scoreDelta.clamp(-1.0, 1.0),
          'user_vote': userVote.clamp(-1, 1),
          'prompt_text': promptText,
          'response_text': responseText,
        },
      );
    } catch (_) {
      // Never interrupt UX on telemetry failure
    }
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
    final clean = sanitizeToken(token);
    if (clean.isEmpty) return const {};
    return {'Authorization': 'Bearer $clean'};
  }
}
