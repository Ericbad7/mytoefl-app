import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/models/word_synonym.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Cleaned & modernised Synonym Pairing game:
/// - Static JSON cache (no 7.1 MB freeze), French UI, overflow-proof cards,
/// - TTS audio tap, clean Navigator.pop on quit, 100% SQLite logging!
class PairingGame extends StatefulWidget {
  const PairingGame({super.key});

  @override
  State<PairingGame> createState() => _PairingGameState();
}

class _PairingGameState extends State<PairingGame> {
  static List<WordSynonym>? _cachedSynonyms;
  static final Random _rng = Random();

  final _tts = NaturalTtsService.instance;
  List<WordSynonym> _words = [];
  List<String> _shuffledWords = [];
  List<int> _selectedIndices = [];
  List<int> _matchedIndices = [];
  int _lives = 5;
  bool _loading = true;
  bool _roundEnded = false;

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Future<void> _initAndLoad() async {
    await _tts.ensureInitialized();
    await _loadWords();
  }

  Future<List<WordSynonym>> _getCachedBank() async {
    if (_cachedSynonyms != null) return _cachedSynonyms!;
    final jsonData = await rootBundle.loadString('assets/json/synonym.json');
    final List<dynamic> parsedJson = jsonDecode(jsonData) as List<dynamic>;
    _cachedSynonyms = parsedJson
        .map((j) => WordSynonym.fromJson(j as Map<String, dynamic>))
        .where((w) => w.synonyms.isNotEmpty)
        .toList();
    return _cachedSynonyms!;
  }

  Future<void> _loadWords() async {
    setState(() {
      _words = [];
      _shuffledWords = [];
      _selectedIndices = [];
      _matchedIndices = [];
      _lives = 5;
      _roundEnded = false;
      _loading = true;
    });

    final bank = await _getCachedBank();
    final picked = <WordSynonym>[];
    final usedIdx = <int>{};
    while (picked.length < 3 && usedIdx.length < bank.length) {
      final idx = _rng.nextInt(bank.length);
      if (usedIdx.add(idx)) picked.add(bank[idx]);
    }

    final cards = <String>[];
    for (final w in picked) {
      cards.add(w.word);
      cards.add(w.synonyms[_rng.nextInt(w.synonyms.length)]);
    }
    cards.shuffle(_rng);

    if (!mounted) return;
    setState(() {
      _words = picked;
      _shuffledWords = cards;
      _loading = false;
    });
  }

  bool _isPair(String a, String b) {
    for (final w in _words) {
      if ((w.word == a && w.synonyms.contains(b)) ||
          (w.word == b && w.synonyms.contains(a))) {
        return true;
      }
    }
    return false;
  }

  Future<void> _onCardTap(int index) async {
    if (_roundEnded ||
        _matchedIndices.contains(index) ||
        _selectedIndices.contains(index) ||
        _selectedIndices.length >= 2) {
      return;
    }

    _tts.speak(_shuffledWords[index], forceLanguage: 'en-US', rate: 0.48);

    setState(() => _selectedIndices.add(index));
    if (_selectedIndices.length < 2) return;

    final i1 = _selectedIndices[0];
    final i2 = _selectedIndices[1];
    final match = _isPair(_shuffledWords[i1], _shuffledWords[i2]);

    if (match) {
      setState(() {
        _matchedIndices.addAll([i1, i2]);
        _selectedIndices.clear();
      });
    } else {
      final w1 = _shuffledWords[i1];
      final w2 = _shuffledWords[i2];
      String expectedSyn = '';
      for (final w in _words) {
        if (w.word == w1 && w.synonyms.isNotEmpty) {
          expectedSyn = w.synonyms.first;
          break;
        }
        if (w.synonyms.contains(w1)) {
          expectedSyn = w.word;
          break;
        }
      }
      if (expectedSyn.isNotEmpty) {
        await StudyRepository.instance.recordMistake(
          skill: 'vocabulary',
          topic: 'Synonymes (Pairing)',
          question: 'Quel est le synonyme anglais de "$w1" ?',
          userAnswer: w2,
          correctAnswer: expectedSyn,
          explanation: '"$w1" s\'associe au synonyme "$expectedSyn" (et non "$w2").',
        );
      }
      setState(() => _lives = (_lives - 1).clamp(0, 5));
      await Future.delayed(const Duration(milliseconds: 550));
      if (!mounted) return;
      setState(() => _selectedIndices.clear());
    }

    if (_lives <= 0 || _matchedIndices.length == _shuffledWords.length) {
      _roundEnded = true;
      final pct = ((_lives / 5.0) * 100).round();
      await StudyRepository.instance.logStudySession(
        skill: 'vocabulary',
        topic: 'Synonym Pairing',
        durationMinutes: 3,
        scorePercent: pct,
      );
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final won = _matchedIndices.length == _shuffledWords.length &&
        _shuffledWords.isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Synonymes · Pairing',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: HexColor(mariner100),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '❤️ $_lives / 5',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: HexColor(mariner900),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const MyToeflLoader(label: 'Chargement des synonymes…')
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  children: [
                    Text(
                      'Associe chaque mot anglais avec son synonyme (clique pour écouter la prononciation) :',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: HexColor(neutral60),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 14,
                          mainAxisSpacing: 14,
                          childAspectRatio: 1.35,
                        ),
                        itemCount: _shuffledWords.length,
                        itemBuilder: (_, i) {
                          final isMatched = _matchedIndices.contains(i);
                          final isSelected = _selectedIndices.contains(i);
                          return InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => _onCardTap(i),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isMatched
                                    ? const Color(0xFF2E7D32)
                                    : (isSelected
                                        ? HexColor(mariner100)
                                        : Colors.white),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isMatched
                                      ? const Color(0xFF2E7D32)
                                      : (isSelected
                                          ? primary
                                          : HexColor(neutral40)),
                                  width: isSelected ? 2 : 1.3,
                                ),
                              ),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _shuffledWords[i],
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: isMatched
                                          ? Colors.white
                                          : (isSelected
                                              ? HexColor(mariner900)
                                              : HexColor(neutral90)),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_roundEnded) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: won
                              ? const Color(0xFFE8F5E9)
                              : const Color(0xFFFFF3E0),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          won
                              ? '🎉 Manche réussie ! Score : $_lives / 5'
                              : 'Manche terminée — revois les paires :\n${_words.map((w) => "• ${w.word} = ${w.synonyms.first}").join("\n")}',
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Quitter'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: _loadWords,
                              child: const Text('Nouvelle manche'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
