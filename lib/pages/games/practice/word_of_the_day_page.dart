import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Proper full-screen Word of the Day & Academic Flashcards page.
/// Loads `assets/json/word.json` once into a static cache (no 11 MB re-parse lag)
/// and adds offline TTS English pronunciation.
class WordOfTheDayPage extends StatefulWidget {
  const WordOfTheDayPage({super.key});

  @override
  State<WordOfTheDayPage> createState() => _WordOfTheDayPageState();
}

class _WordOfTheDayPageState extends State<WordOfTheDayPage> {
  static List<Map<String, dynamic>>? _cachedWords;

  final NaturalTtsService _tts = NaturalTtsService.instance;
  final Random _rng = Random();

  int _index = 0;
  int _wordsExplored = 0;
  bool _showMeaning = false;
  bool _loading = true;
  final Set<String> _savedSrsWords = {};
  final DateTime _startedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _tts.ensureInitialized();

    if (_cachedWords == null) {
      try {
        final raw = await rootBundle.loadString('assets/json/word.json');
        final decoded = json.decode(raw) as List<dynamic>;
        _cachedWords = decoded
            .whereType<Map>()
            .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
            .toList();
      } catch (_) {
        _cachedWords = const [
          {
            'Word': 'Ubiquitous',
            'Meaning': 'Present, appearing, or found everywhere (omniprésent).',
          },
          {
            'Word': 'Mitigate',
            'Meaning': 'Make less severe, serious, or painful (atténuer).',
          },
          {
            'Word': 'Pragmatic',
            'Meaning': 'Dealing with things sensibly and realistically (pragmatique).',
          },
        ];
      }
    }

    final list = _cachedWords!;
    final now = DateTime.now();
    final daySeed = now.year * 10000 + now.month * 100 + now.day;
    final startIdx = list.isEmpty ? 0 : Random(daySeed).nextInt(list.length);

    if (!mounted) return;
    setState(() {
      _index = startIdx;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _tts.stop();
    if (_wordsExplored > 0) {
      final elapsedSec =
          DateTime.now().difference(_startedAt).inSeconds.toDouble();
      StudyRepository.instance.logStudySession(
        skill: 'vocabulary',
        topic: 'Word of the Day ($_wordsExplored mots)',
        durationMinutes: (elapsedSec / 60.0).ceil().clamp(1, 20),
        scorePercent: 80,
        measuredSeconds: elapsedSec.clamp(10.0, 1200.0),
      );
    }
    super.dispose();
  }

  void _nextWord({bool random = false}) {
    final list = _cachedWords;
    if (list == null || list.isEmpty) return;
    _wordsExplored++;
    setState(() {
      _showMeaning = false;
      _index = random ? _rng.nextInt(list.length) : (_index + 1) % list.length;
    });
  }

  Future<void> _addWordToSrs(String word, String meaning) async {
    if (word.isEmpty) return;
    final slug = 'wotd_${word.toLowerCase()}';
    await StudyRepository.instance.recordVocabReview(
      wordId: slug,
      known: false,
    );
    await StudyRepository.instance.recordMistake(
      skill: 'vocabulary',
      topic: 'Vocabulaire Word of the Day',
      question: 'Que signifie le mot anglais "$word" ?',
      userAnswer: 'À mémoriser',
      correctAnswer: word,
      explanation: meaning.isNotEmpty ? meaning : 'Mot ajouté à ta révision espacée.',
    );
    _wordsExplored++;
    if (!mounted) return;
    setState(() => _savedSrsWords.add(word));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('🧠 "$word" ajouté à ta révision espacée !'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pronounce(String word) async {
    await _tts.speak(word, forceLanguage: 'en-US');
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final list = _cachedWords ?? const [];
    final current = list.isNotEmpty ? list[_index % list.length] : const {};
    final word = (current['Word'] ?? current['word'] ?? '').toString().trim();
    final meaning =
        (current['Meaning'] ?? current['meaning'] ?? '').toString().trim();

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Word of the Day & Vocabulaire'),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MyToeflLoader(size: 38),
                    SizedBox(height: 12),
                    Text('Chargement de la banque lexicale hors-ligne…'),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: HexColor(mariner100),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '${list.length} mots académiques hors-ligne • Touche la carte pour retourner',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: HexColor(mariner900),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Expanded(
                      child: GestureDetector(
                        onTap: () =>
                            setState(() => _showMeaning = !_showMeaning),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: _showMeaning
                                ? HexColor(mariner50)
                                : const Color(0xFFFFF8EE),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: _showMeaning
                                  ? HexColor(mariner300)
                                  : const Color(0xFFFFCC80),
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                _showMeaning ? 'DÉFINITION' : 'MOT DU JOUR',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.0,
                                  color: _showMeaning
                                      ? primary
                                      : const Color(0xFFE65100),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                word,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w900,
                                  color: HexColor(neutral90),
                                ),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () => _pronounce(word),
                                icon: Icon(Icons.volume_up_rounded,
                                    color: primary, size: 19),
                                label: Text(
                                  'Écouter la prononciation',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: primary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextButton.icon(
                                onPressed: _savedSrsWords.contains(word)
                                    ? null
                                    : () => _addWordToSrs(word, meaning),
                                icon: Icon(
                                  _savedSrsWords.contains(word)
                                      ? Icons.check_circle_rounded
                                      : Icons.add_task_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  _savedSrsWords.contains(word)
                                      ? 'Ajouté aux révisions SRS'
                                      : 'Ajouter à mes révisions SRS',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (_showMeaning) ...[
                                const Divider(height: 28),
                                Flexible(
                                  child: SingleChildScrollView(
                                    child: Text(
                                      meaning.isNotEmpty
                                          ? meaning
                                          : 'Définition non disponible.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 16,
                                        height: 1.45,
                                        color: HexColor(neutral90),
                                      ),
                                    ),
                                  ),
                                ),
                              ] else ...[
                                const SizedBox(height: 24),
                                Text(
                                  'Touche la carte pour voir la définition',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: HexColor(neutral60),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _nextWord(random: true),
                            icon: const Icon(Icons.shuffle_rounded, size: 18),
                            label: const Text('Aléatoire'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primary,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => _nextWord(),
                            icon: const Icon(Icons.arrow_forward_rounded,
                                size: 18),
                            label: const Text('Mot suivant'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
