import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/models/games/game_tense.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Cleaned & modernised Listening Sentence Scramble trainer (100% SQLite + static cache + Neural TTS).
class SentenceScramblePage extends StatefulWidget {
  const SentenceScramblePage({super.key});

  @override
  State<SentenceScramblePage> createState() => _SentenceScramblePageState();
}

class _SentenceScramblePageState extends State<SentenceScramblePage> {
  static List<GameTense>? _cachedTenses;
  static final Random _rng = Random();

  final _tts = NaturalTtsService.instance;
  bool _loading = true;
  String _tenseName = '';
  String _targetSentence = '';
  List<String> _targetWords = [];
  List<String> _poolWords = [];
  List<String> _chosenWords = [];
  bool _checked = false;
  bool _isCorrect = false;
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    _initAndPick();
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Future<List<GameTense>> _loadBank() async {
    if (_cachedTenses != null) return _cachedTenses!;
    final raw = await rootBundle.loadString('assets/json/tenses.json');
    final decoded = json.decode(raw) as List<dynamic>;
    _cachedTenses = decoded
        .map((j) => GameTense.fromJson(j as Map<String, dynamic>))
        .where((g) => (g.sentence ?? '').trim().split(' ').length >= 4)
        .toList();
    return _cachedTenses!;
  }

  Future<void> _initAndPick() async {
    await _tts.ensureInitialized();
    final bank = await _loadBank();
    if (bank.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    final item = bank[_rng.nextInt(bank.length)];
    final sentence = item.sentence!.trim().replaceAll(RegExp(r'\s+'), ' ');
    final words = sentence.split(' ');
    final pool = List<String>.from(words)..shuffle(_rng);

    if (!mounted) return;
    setState(() {
      _tenseName = (item.tense ?? 'Grammaire anglaise').trim();
      _targetSentence = sentence;
      _targetWords = words;
      _poolWords = pool;
      _chosenWords = [];
      _checked = false;
      _isCorrect = false;
      _loading = false;
    });
  }

  Future<void> _playSentence({double rate = 0.46}) async {
    setState(() => _speaking = true);
    await _tts.speak(
      _targetSentence,
      forceLanguage: 'en-US',
      rate: rate,
      onComplete: () {
        if (mounted) setState(() => _speaking = false);
      },
    );
  }

  Future<void> _check() async {
    final attempt = _chosenWords.join(' ');
    final ok = attempt.toLowerCase() == _targetSentence.toLowerCase();
    setState(() {
      _checked = true;
      _isCorrect = ok;
    });

    await StudyRepository.instance.logStudySession(
      skill: 'listening',
      topic: 'Phrases & Temps ($_tenseName)',
      durationMinutes: 3,
      scorePercent: ok ? 100 : 0,
    );

    if (!ok) {
      await StudyRepository.instance.recordMistake(
        skill: 'writing',
        topic: 'Phrases & Temps — $_tenseName',
        question: 'Reconstruire la phrase entendue (${_targetWords.length} mots)',
        userAnswer: attempt,
        correctAnswer: _targetSentence,
        explanation: 'Phrase exacte ($_tenseName) : "$_targetSentence".',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Phrases & Temps (Audio)',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const MyToeflLoader(label: 'Préparation de la phrase audio…')
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: HexColor(mariner50),
                        borderRadius: BorderRadius.circular(16),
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
                          const SizedBox(height: 10),
                          const Text(
                            'Écoute la phrase puis reconstitue l\'ordre exact des mots :',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor:
                                      _speaking ? Colors.red : primary,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _speaking
                                    ? () async {
                                        await _tts.stop();
                                        if (mounted) {
                                          setState(() => _speaking = false);
                                        }
                                      }
                                    : () => _playSentence(rate: 0.47),
                                icon: Icon(_speaking
                                    ? Icons.stop_rounded
                                    : Icons.volume_up_rounded),
                                label: Text(
                                    _speaking ? 'Stop' : 'Écouter la phrase'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () => _playSentence(rate: 0.37),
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
                    const SizedBox(height: 18),

                    // Built sentence area
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(minHeight: 84),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: HexColor(neutral20),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _checked
                              ? (_isCorrect
                                  ? HexColor(colorSuccess)
                                  : HexColor(colorError))
                              : HexColor(neutral40),
                          width: 1.5,
                        ),
                      ),
                      child: _chosenWords.isEmpty
                          ? Center(
                              child: Text(
                                'Touche les mots ci-dessous dans l\'ordre…',
                                style: TextStyle(color: HexColor(neutral50)),
                              ),
                            )
                          : Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: List.generate(_chosenWords.length, (i) {
                                return InputChip(
                                  backgroundColor: primary,
                                  label: Text(
                                    _chosenWords[i],
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onPressed: _checked
                                      ? null
                                      : () {
                                          setState(() {
                                            _poolWords
                                                .add(_chosenWords.removeAt(i));
                                          });
                                        },
                                );
                              }),
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Word pool
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: List.generate(_poolWords.length, (i) {
                        return ActionChip(
                          backgroundColor: Colors.white,
                          side: BorderSide(color: HexColor(mariner200)),
                          label: Text(
                            _poolWords[i],
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: HexColor(neutral90),
                            ),
                          ),
                          onPressed: _checked
                              ? null
                              : () {
                                  setState(() {
                                    _chosenWords.add(_poolWords.removeAt(i));
                                  });
                                },
                        );
                      }),
                    ),
                    const SizedBox(height: 22),

                    if (!_checked)
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: _chosenWords.isEmpty
                                ? null
                                : () {
                                    setState(() {
                                      _poolWords.addAll(_chosenWords);
                                      _chosenWords.clear();
                                    });
                                  },
                            child: const Text('Réinitialiser'),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              height: 48,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: primary,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _poolWords.isEmpty ? _check : null,
                                child: const Text(
                                  'Vérifier la phrase',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    else ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _isCorrect
                              ? const Color(0xFFE8F5E9)
                              : const Color(0xFFFFF3E0),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _isCorrect
                              ? '✅ Parfait ! "$_targetSentence"'
                              : '❌ Phrase attendue :\n"$_targetSentence"',
                          style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _initAndPick,
                          child: const Text(
                            'Phrase suivante',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
