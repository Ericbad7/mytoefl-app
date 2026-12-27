import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class VoiceOption {
  final String name;
  final String locale;
  final String label;
  final int qualityScore;

  const VoiceOption({
    required this.name,
    required this.locale,
    required this.label,
    required this.qualityScore,
  });
}

/// Unified high-naturalness TTS engine for MYTOEFL:
/// - Automatically picks Google's highest-quality Neural/Network voices on Android
/// - Auto-detects French vs English (so Coach French explanations sound truly French!)
/// - Alternates between 2 distinct natural US English voices for Listening dialogues
///   (e.g., Student vs Professor / Advisor)
/// - Supports user voice & speed preferences persisted in SharedPreferences
class NaturalTtsService {
  NaturalTtsService._();
  static final NaturalTtsService instance = NaturalTtsService._();

  static const _prefVoiceName = 'mytoefl_tts_en_voice_name';
  static const _prefVoiceLocale = 'mytoefl_tts_en_voice_locale';
  static const _prefSpeechRate = 'mytoefl_tts_speech_rate';

  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  bool _cancelled = false;

  VoiceOption? _primaryEnVoice;
  VoiceOption? _secondaryEnVoice;
  VoiceOption? _ukVoice;
  VoiceOption? _auVoice;
  VoiceOption? _primaryFrVoice;
  List<VoiceOption> _availableEnVoices = const [];
  double _defaultRate = 0.50; // ~1.0x natural conversational speed on Android

  double get defaultRate => _defaultRate;
  VoiceOption? get selectedEnglishVoice => _primaryEnVoice;
  List<VoiceOption> get availableEnglishVoices => _availableEnVoices;
  bool get hasMultiAccentVoices => _ukVoice != null || _auVoice != null;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;

    try {
      // Explicitly prefer Google TTS engine on Android when available
      final engines = await _tts.getEngines;
      if (engines is List) {
        final googleEngine = engines
            .map((e) => e.toString())
            .firstWhere((e) => e.contains('google'), orElse: () => '');
        if (googleEngine.isNotEmpty) {
          await _tts.setEngine(googleEngine);
        }
      }
    } catch (_) {}

    await _tts.awaitSpeakCompletion(true);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);

    final prefs = await SharedPreferences.getInstance();
    _defaultRate = prefs.getDouble(_prefSpeechRate) ?? 0.50;
    final savedName = prefs.getString(_prefVoiceName) ?? '';
    final savedLocale = prefs.getString(_prefVoiceLocale) ?? '';

    await _discoverBestVoices(savedName: savedName, savedLocale: savedLocale);
  }

  Future<void> _discoverBestVoices({
    String savedName = '',
    String savedLocale = '',
  }) async {
    try {
      final rawVoices = await _tts.getVoices;
      if (rawVoices is! List) return;

      final enList = <VoiceOption>[];
      final frList = <VoiceOption>[];

      for (final item in rawVoices) {
        if (item is! Map) continue;
        final name = (item['name'] ?? '').toString();
        final locale = (item['locale'] ?? '').toString();
        if (name.isEmpty || locale.isEmpty) continue;
        final lowerLoc = locale.toLowerCase();

        if (lowerLoc.startsWith('en-us') ||
            lowerLoc.startsWith('en_us') ||
            lowerLoc.startsWith('en-gb') ||
            lowerLoc.startsWith('en_gb') ||
            lowerLoc.startsWith('en-au') ||
            lowerLoc.startsWith('en_au') ||
            lowerLoc.startsWith('en-ca') ||
            lowerLoc.startsWith('en_ca') ||
            lowerLoc.startsWith('en-in') ||
            lowerLoc.startsWith('en_in')) {
          final score = _scoreVoiceQuality(name, locale, preferUs: true);
          enList.add(VoiceOption(
            name: name,
            locale: locale,
            label: _friendlyLabel(name, locale),
            qualityScore: score,
          ));
        } else if (lowerLoc.startsWith('fr-fr') || lowerLoc.startsWith('fr_fr')) {
          final score = _scoreVoiceQuality(name, locale, preferUs: false);
          frList.add(VoiceOption(
            name: name,
            locale: locale,
            label: _friendlyLabel(name, locale),
            qualityScore: score,
          ));
        }
      }

      enList.sort((a, b) => b.qualityScore.compareTo(a.qualityScore));
      frList.sort((a, b) => b.qualityScore.compareTo(a.qualityScore));

      _availableEnVoices = enList.take(12).toList();

      if (savedName.isNotEmpty) {
        final match = enList.where((v) => v.name == savedName).toList();
        if (match.isNotEmpty) {
          _primaryEnVoice = match.first;
        } else if (savedLocale.isNotEmpty) {
          _primaryEnVoice = VoiceOption(
            name: savedName,
            locale: savedLocale,
            label: _friendlyLabel(savedName, savedLocale),
            qualityScore: 100,
          );
        }
      }
      _primaryEnVoice ??= enList.isNotEmpty ? enList.first : null;

      // Pick a clearly distinct second English voice + UK & AU voices for multi-accent TOEFL Listening
      if (enList.length >= 2) {
        _secondaryEnVoice = enList.firstWhere(
          (v) => v.name != _primaryEnVoice?.name,
          orElse: () => enList[1],
        );
      }
      final ukCandidates = enList
          .where((v) =>
              v.locale.toLowerCase().contains('gb') ||
              v.locale.toLowerCase().contains('uk'))
          .toList();
      if (ukCandidates.isNotEmpty) _ukVoice = ukCandidates.first;

      final auCandidates = enList
          .where((v) => v.locale.toLowerCase().contains('au'))
          .toList();
      if (auCandidates.isNotEmpty) _auVoice = auCandidates.first;

      _primaryFrVoice = frList.isNotEmpty ? frList.first : null;

      debugPrint(
        '[NaturalTts] EN primary=${_primaryEnVoice?.name}, UK=${_ukVoice?.name}, AU=${_auVoice?.name}, FR=${_primaryFrVoice?.name} (total EN=${enList.length})',
      );
    } catch (e) {
      debugPrint('[NaturalTts] Voice discovery failed: $e');
    }
  }

  /// Ranks Android Google TTS voices so Neural / Studio / Wavenet voices win
  /// over legacy robotic compact voices.
  static int _scoreVoiceQuality(String name, String locale, {required bool preferUs}) {
    final n = name.toLowerCase();
    final loc = locale.toLowerCase();
    int score = 10;

    if (preferUs && (loc.startsWith('en-us') || loc.startsWith('en_us'))) {
      score += 35;
    } else if (loc.startsWith('en-gb') || loc.startsWith('en_gb')) {
      score += 18;
    }

    // Google's most natural Neural/HD voices on Pixel & modern Android
    if (n.contains('studio') || n.contains('neural') || n.contains('wavenet')) {
      score += 90;
    }
    // Google TTS v2 neural voice identifiers (tpd, tpf, tpc, iob, iol, iom, sfg, frb, frc)
    if (RegExp(r'-x-(tpd|tpf|tpc|iob|iol|iom|sfg|frb|frc|frd)-').hasMatch(n)) {
      score += 70;
    }
    // High-definition local neural voices work offline with zero latency!
    if (n.contains('local')) {
      score += 30;
    } else if (n.contains('network')) {
      // Network voices are ultra-natural when online, slightly below local so offline never fails
      score += 22;
    }

    // Penalize robotic legacy engines
    if (n.contains('espeak') || n.contains('pico') || n.contains('compact')) {
      score -= 80;
    }
    return score;
  }

  static String _friendlyLabel(String name, String locale) {
    final lower = name.toLowerCase();
    final lowerLoc = locale.toLowerCase();
    final accent = lowerLoc.contains('gb')
        ? 'Anglais UK'
        : lowerLoc.contains('au')
            ? 'Anglais AU'
            : lowerLoc.contains('ca')
                ? 'Anglais CA'
                : lowerLoc.contains('in')
                    ? 'Anglais IN'
                    : (lowerLoc.contains('fr') ? 'Français' : 'Anglais US');
    final mode = lower.contains('network')
        ? 'HD Réseau'
        : (lower.contains('local') ? 'Neural Hors-ligne' : 'Standard');
    final codeMatch = RegExp(r'-x-([a-z0-9]+)-').firstMatch(lower);
    final code = codeMatch != null ? codeMatch.group(1)!.toUpperCase() : name;
    return '$accent · $code ($mode)';
  }

  Future<void> setPreferredEnglishVoice(VoiceOption voice) async {
    await ensureInitialized();
    _primaryEnVoice = voice;
    if (_availableEnVoices.length >= 2) {
      _secondaryEnVoice = _availableEnVoices.firstWhere(
        (v) => v.name != voice.name,
        orElse: () => _availableEnVoices.first,
      );
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefVoiceName, voice.name);
    await prefs.setString(_prefVoiceLocale, voice.locale);
  }

  Future<void> setDefaultRate(double rate) async {
    _defaultRate = rate.clamp(0.35, 0.65);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefSpeechRate, _defaultRate);
  }

  Future<void> stop() async {
    _cancelled = true;
    await _tts.stop();
  }

  static String _cleanForSpeech(String raw) {
    return raw
        .replaceAll(RegExp(r'[*`#📡🎤✉️✍️🧩📘📊✅🔧👉👋📚❌🎯⏱⚠️🎉🔔]'), '')
        .replaceAll(RegExp(r'_{2,}'), ' blank ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Heuristic detector: returns true if text is predominantly French.
  static bool isPredominantlyFrench(String text) {
    final lower = text.toLowerCase();
    int frHits = 0;
    if (RegExp(r'[éèêëàâçùûôîœ]').hasMatch(lower)) frHits += 3;
    const frMarkers = [
      ' les ', ' des ', ' une ', ' pour ', ' dans ', ' avec ', ' sur ',
      ' est ', ' sont ', ' mais ', ' ton ', ' tes ', ' règle ', ' exemple ',
      ' réponse ', ' bonjour ', ' utilise ', ' jamais ', ' toujours ',
    ];
    for (final m in frMarkers) {
      if (lower.contains(m)) frHits++;
    }
    return frHits >= 4;
  }

  Future<void> _applyVoice(VoiceOption? voice, String fallbackLocale, {double pitch = 1.0}) async {
    if (voice != null) {
      try {
        await _tts.setVoice({'name': voice.name, 'locale': voice.locale});
        await _tts.setPitch(pitch);
        return;
      } catch (_) {}
    }
    await _tts.setLanguage(fallbackLocale);
    await _tts.setPitch(pitch);
  }

  VoiceOption? _voiceForAccent(String? accentHint) {
    final h = (accentHint ?? '').toUpperCase();
    if (h == 'UK' || h == 'GB') return _ukVoice ?? _primaryEnVoice;
    if (h == 'AU') return _auVoice ?? _ukVoice ?? _primaryEnVoice;
    return _primaryEnVoice;
  }

  String _fallbackLocaleForAccent(String? accentHint) {
    final h = (accentHint ?? '').toUpperCase();
    if (h == 'UK' || h == 'GB') return 'en-GB';
    if (h == 'AU') return 'en-AU';
    return 'en-US';
  }

  /// Speaks English or French text naturally (auto-detects language when `forceLanguage` is null).
  /// Pass [accentHint] (`'US'`, `'UK'`, `'AU'`) for multi-accent TOEFL Listening training.
  Future<void> speak(
    String text, {
    String? forceLanguage, // 'en-US' | 'fr-FR' | null (auto)
    String? accentHint, // 'US' | 'UK' | 'AU'
    double? rate,
    VoidCallback? onComplete,
  }) async {
    await ensureInitialized();
    _cancelled = false;
    await _tts.stop();

    final cleaned = _cleanForSpeech(text);
    if (cleaned.isEmpty) {
      onComplete?.call();
      return;
    }

    final useFr = forceLanguage == 'fr-FR' ||
        (forceLanguage == null && isPredominantlyFrench(cleaned));
    final speed = (rate ?? _defaultRate).clamp(0.35, 0.65);

    // Check for multi-speaker dialogue in English scripts (e.g. "Student: ... \nProfessor: ...")
    final hasDialogue = !useFr &&
        RegExp(r'(^|\n)(Student|Professor|Advisor|Librarian|Man|Woman|Speaker\s*\d)\s*:', caseSensitive: false)
            .hasMatch(text);

    if (hasDialogue) {
      await _speakDialogue(text, speed: speed, accentHint: accentHint);
    } else {
      final voice = useFr ? _primaryFrVoice : _voiceForAccent(accentHint);
      final locale = useFr ? 'fr-FR' : _fallbackLocaleForAccent(accentHint);
      await _applyVoice(voice, locale);
      await _tts.setSpeechRate(speed);
      await _tts.speak(cleaned);
    }

    if (!_cancelled) {
      onComplete?.call();
    }
  }

  /// Alternates between 2 distinct natural English voices for Student / Professor dialogues!
  Future<void> _speakDialogue(
    String rawScript, {
    required double speed,
    String? accentHint,
  }) async {
    final lines = rawScript
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final primaryVoice = _voiceForAccent(accentHint);
    final secondaryVoice = (accentHint?.toUpperCase() == 'UK' && _primaryEnVoice != null)
        ? _primaryEnVoice
        : (_ukVoice ?? _secondaryEnVoice ?? primaryVoice);

    for (int i = 0; i < lines.length; i++) {
      if (_cancelled) break;
      final line = lines[i];
      final speakerMatch = RegExp(
        r'^(Student|Professor|Advisor|Librarian|Man|Woman|Speaker\s*\d)\s*:\s*',
        caseSensitive: false,
      ).firstMatch(line);

      final speaker = speakerMatch?.group(1)?.toLowerCase() ?? '';
      final spokenPart = speakerMatch != null
          ? line.substring(speakerMatch.end).trim()
          : line;
      if (spokenPart.isEmpty) continue;

      final useSecondVoice = speaker.contains('professor') ||
          speaker.contains('advisor') ||
          speaker.contains('librarian') ||
          speaker.contains('man') ||
          (speaker.isEmpty && i.isOdd);

      await _applyVoice(
        useSecondVoice ? secondaryVoice : primaryVoice,
        useSecondVoice ? 'en-GB' : _fallbackLocaleForAccent(accentHint),
        pitch: useSecondVoice && secondaryVoice?.name == primaryVoice?.name ? 0.92 : 1.0,
      );
      await _tts.setSpeechRate(speed);
      await _tts.speak(_cleanForSpeech(spokenPart));
      if (!_cancelled && i + 1 < lines.length) {
        await Future.delayed(const Duration(milliseconds: 280));
      }
    }
  }
}
