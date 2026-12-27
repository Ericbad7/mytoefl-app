import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:string_similarity/string_similarity.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/models/games/game_tense.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Cleaned & modernised Speaking Pronunciation trainer:
/// - Cached tenses bank, Neural TTS model playback (normal + slow),
/// - Real similarity threshold (>= 75% = réussi, never hardcoded true!),
/// - 100% SQLite logging (zero legacy MockDioApi), zero overflow!
class SpeakingGame extends StatefulWidget {
  const SpeakingGame({super.key});

  @override
  State<SpeakingGame> createState() => _SpeakingGameState();
}

class _SpeakingGameState extends State<SpeakingGame> {
  static List<GameTense>? _cachedTenses;
  static final Random _rng = Random();

  final SpeechToText _stt = SpeechToText();
  final NaturalTtsService _tts = NaturalTtsService.instance;

  bool _loading = true;
  bool _speechReady = false;
  bool _listening = false;
  String _tenseName = '';
  String _targetSentence = '';
  String _spoken = '';
  bool _checked = false;
  int _scorePct = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _tts.stop();
    _stt.stop();
    super.dispose();
  }

  Future<void> _init() async {
    await _tts.ensureInitialized();
    try {
      _speechReady = await _stt.initialize();
    } catch (_) {
      _speechReady = false;
    }
    await _pickSentence();
  }

  Future<List<GameTense>> _loadBank() async {
    if (_cachedTenses != null) return _cachedTenses!;
    final raw = await rootBundle.loadString('assets/json/tenses.json');
    final decoded = json.decode(raw) as List<dynamic>;
    _cachedTenses = decoded
        .map((j) => GameTense.fromJson(j as Map<String, dynamic>))
        .where((g) => (g.sentence ?? '').trim().isNotEmpty)
        .toList();
    return _cachedTenses!;
  }

  Future<void> _pickSentence() async {
    final bank = await _loadBank();
    if (bank.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final item = bank[_rng.nextInt(bank.length)];
    if (!mounted) return;
    setState(() {
      _tenseName = (item.tense ?? 'Expression orale').trim();
      _targetSentence = item.sentence!.trim();
      _spoken = '';
      _checked = false;
      _scorePct = 0;
      _loading = false;
    });
  }

  Future<void> _toggleMic() async {
    if (!_speechReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Micro indisponible (vérifie la permission micro).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_listening) {
      await _stt.stop();
      if (mounted) setState(() => _listening = false);
      if (_spoken.trim().isNotEmpty) {
        await _evaluate();
      }
      return;
    }
    await _tts.stop();
    setState(() {
      _spoken = '';
      _checked = false;
      _listening = true;
    });
    await _stt.listen(
      listenOptions: SpeechListenOptions(partialResults: true),
      localeId: 'en_US',
      onResult: _onResult,
    );
  }

  void _onResult(SpeechRecognitionResult res) {
    if (!mounted) return;
    setState(() => _spoken = res.recognizedWords);
    if (res.finalResult) {
      setState(() => _listening = false);
      if (_spoken.trim().isNotEmpty) {
        _evaluate();
      }
    }
  }

  Future<void> _evaluate() async {
    final cleanTarget =
        _targetSentence.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '').trim();
    final cleanSpoken =
        _spoken.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '').trim();
    final sim = cleanTarget.similarityTo(cleanSpoken);
    final pct = (sim * 100).round().clamp(0, 100);

    await StudyRepository.instance.logStudySession(
      skill: 'speaking',
      topic: 'Prononciation guidée ($_tenseName)',
      durationMinutes: 2,
      scorePercent: pct,
    );
    if (pct < 75) {
      await StudyRepository.instance.recordMistake(
        skill: 'speaking',
        topic: 'Prononciation ($_tenseName)',
        question: 'Répéter la phrase : $_targetSentence',
        userAnswer: _spoken.trim(),
        correctAnswer: _targetSentence,
        explanation:
            'Fidélité orale $pct % (< 75 %). Réécoute à vitesse lente (0.75x) puis articule chaque mot clé.',
      );
    }

    if (!mounted) return;
    setState(() {
      _scorePct = pct;
      _checked = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final accent = HexColor('#24CE85');
    final passed = _scorePct >= 75;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Prononciation Guidée',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const MyToeflLoader(label: 'Préparation de l\'exercice vocal…')
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: HexColor(mariner50),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: HexColor(mariner200)),
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: HexColor(mariner100),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _tenseName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: HexColor(mariner900),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _targetSentence,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 18,
                              height: 1.4,
                              fontWeight: FontWeight.w800,
                              color: HexColor(mariner900),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _tts.speak(
                                  _targetSentence,
                                  forceLanguage: 'en-US',
                                  rate: 0.47,
                                ),
                                icon: const Icon(Icons.volume_up_rounded,
                                    size: 18),
                                label: const Text('Écouter modèle'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () => _tts.speak(
                                  _targetSentence,
                                  forceLanguage: 'en-US',
                                  rate: 0.37,
                                ),
                                icon: const Icon(
                                    Icons.slow_motion_video_rounded,
                                    size: 18),
                                label: const Text('Lent'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    Center(
                      child: GestureDetector(
                        onTap: _toggleMic,
                        child: CircleAvatar(
                          radius: 42,
                          backgroundColor: _listening ? Colors.red : accent,
                          child: Icon(
                            _listening ? Icons.stop_rounded : Icons.mic_rounded,
                            color: Colors.white,
                            size: 40,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        _listening
                            ? 'Parle clairement en anglais… Appuie pour arrêter'
                            : 'Appuie sur le micro et lis la phrase à voix haute',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
                      ),
                    ),
                    const SizedBox(height: 18),

                    if (_spoken.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: HexColor(neutral20),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Ce que le micro a entendu :',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 12.5),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _spoken,
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),

                    if (_checked) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: passed
                              ? const Color(0xFFE8F5E9)
                              : const Color(0xFFFFF3E0),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          passed
                              ? '✅ Fidélité : $_scorePct % — Très bonne prononciation !'
                              : '🔁 Fidélité : $_scorePct % (objectif ≥ 75 %) — Réécoute le modèle lent et réessaie.',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: passed
                                ? const Color(0xFF1B5E20)
                                : const Color(0xFFE65100),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _pickSentence,
                        child: const Text(
                          'Phrase suivante',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
