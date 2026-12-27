import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Cleaned & modernised Scrambled Word trainer (100% SQLite + static JSON cache + Neural TTS).
class WordScramblePage extends StatefulWidget {
  const WordScramblePage({super.key});

  @override
  State<WordScramblePage> createState() => _WordScramblePageState();
}

class _WordScramblePageState extends State<WordScramblePage> {
  static List<Map<String, dynamic>>? _cachedWords;
  static final Random _rng = Random();

  final _tts = NaturalTtsService.instance;
  bool _loading = true;
  String _targetWord = '';
  String _maskedSentence = '';
  String _fullSentence = '';
  String _definition = '';
  List<String> _poolLetters = [];
  List<String> _chosenLetters = [];
  bool _checked = false;
  bool _isCorrect = false;
  int _streak = 0;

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

  Future<List<Map<String, dynamic>>> _loadCachedBank() async {
    if (_cachedWords != null) return _cachedWords!;
    final raw = await rootBundle.loadString('assets/json/word.json');
    final decoded = json.decode(raw) as List<dynamic>;
    final clean = <Map<String, dynamic>>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final word = (item['Word'] as String?)?.trim() ?? '';
      final ex = (item['Examples/0'] as String?)?.trim() ?? '';
      if (word.length >= 4 &&
          word.length <= 10 &&
          RegExp(r'^[a-zA-Z]+$').hasMatch(word) &&
          ex.toLowerCase().contains(word.toLowerCase())) {
        clean.add({
          'word': word,
          'example': ex,
          'definition': ((item['Meaning'] ?? item['Definition']) as String?)
                  ?.trim() ??
              '',
        });
      }
    }
    _cachedWords = clean;
    return clean;
  }

  Future<void> _initAndPick() async {
    await _tts.ensureInitialized();
    final bank = await _loadCachedBank();
    if (bank.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    final item = bank[_rng.nextInt(bank.length)];
    final word = (item['word'] as String).toLowerCase();
    final example = item['example'] as String;
    final masked = example.replaceAll(
      RegExp(word, caseSensitive: false),
      '_' * word.length,
    );

    final letters = word.toUpperCase().split('');
    // Add 2 extra distractor letters max for balanced challenge
    for (int i = 0; i < 2; i++) {
      letters.add(String.fromCharCode(65 + _rng.nextInt(26)));
    }
    letters.shuffle(_rng);

    if (!mounted) return;
    setState(() {
      _targetWord = word;
      _fullSentence = example;
      _maskedSentence = masked;
      _definition = (item['definition'] as String?) ?? '';
      _poolLetters = letters;
      _chosenLetters = [];
      _checked = false;
      _isCorrect = false;
      _loading = false;
    });
  }

  Future<void> _check() async {
    final attempt = _chosenLetters.join().toLowerCase();
    final ok = attempt == _targetWord;
    setState(() {
      _checked = true;
      _isCorrect = ok;
      if (ok) {
        _streak++;
      } else {
        _streak = 0;
      }
    });

    await StudyRepository.instance.logStudySession(
      skill: 'vocabulary',
      topic: 'Scrambled Word ($_targetWord)',
      durationMinutes: 2,
      scorePercent: ok ? 100 : 0,
    );

    if (!ok) {
      await StudyRepository.instance.recordMistake(
        skill: 'vocabulary',
        topic: 'Orthographe & Vocabulaire',
        question: 'Compléter la phrase : $_maskedSentence',
        userAnswer: attempt,
        correctAnswer: _targetWord,
        explanation: _definition.isNotEmpty
            ? 'Le mot attendu est "$_targetWord" ($_definition).'
            : 'Le mot attendu dans cette phrase est "$_targetWord".',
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
          'Orthographe · Scrambled Word',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          if (_streak > 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '🔥 $_streak',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFE65100),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const MyToeflLoader(label: 'Préparation du mot mystère…')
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
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Mot manquant (${_targetWord.length} lettres)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: primary,
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: 'Écouter le mot',
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(4),
                                icon: Icon(Icons.volume_up_rounded,
                                    color: primary, size: 22),
                                onPressed: () => _tts.speak(
                                  _targetWord,
                                  forceLanguage: 'en-US',
                                  rate: 0.44,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _checked ? _fullSentence : _maskedSentence,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.45,
                              fontWeight: FontWeight.w700,
                              color: HexColor(mariner900),
                            ),
                          ),
                          if (_definition.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Indice : $_definition',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontStyle: FontStyle.italic,
                                color: HexColor(neutral60),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Touche les lettres dans le bon ordre :',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    const SizedBox(height: 10),

                    // Selected letters box
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(minHeight: 68),
                      padding: const EdgeInsets.all(10),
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
                      child: _chosenLetters.isEmpty
                          ? Center(
                              child: Text(
                                'Ton mot apparaîtra ici…',
                                style: TextStyle(color: HexColor(neutral50)),
                              ),
                            )
                          : Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: List.generate(_chosenLetters.length, (i) {
                                return InkWell(
                                  onTap: _checked
                                      ? null
                                      : () {
                                          setState(() {
                                            _poolLetters
                                                .add(_chosenLetters.removeAt(i));
                                          });
                                        },
                                  child: Container(
                                    width: 42,
                                    height: 44,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: _checked
                                          ? (_isCorrect
                                              ? const Color(0xFF2E7D32)
                                              : Colors.red.shade600)
                                          : primary,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      _chosenLetters[i],
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Available letter tiles
                    Center(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: List.generate(_poolLetters.length, (i) {
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: _checked
                                ? null
                                : () {
                                    setState(() {
                                      _chosenLetters
                                          .add(_poolLetters.removeAt(i));
                                    });
                                  },
                            child: Container(
                              width: 42,
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: HexColor(mariner100),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: HexColor(mariner200)),
                              ),
                              child: Text(
                                _poolLetters[i],
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: HexColor(mariner900),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 22),

                    if (!_checked)
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: _chosenLetters.isEmpty
                                ? null
                                : () {
                                    setState(() {
                                      _poolLetters.addAll(_chosenLetters);
                                      _chosenLetters.clear();
                                    });
                                  },
                            child: const Text('Effacer'),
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
                                onPressed: _chosenLetters.isEmpty ? null : _check,
                                child: const Text(
                                  'Vérifier',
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
                              ? '✅ Exact ! « $_targetWord » est bien orthographié.'
                              : '❌ Le mot attendu était : « $_targetWord » (ajouté à ta révision espacée).',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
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
                            'Mot suivant',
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
