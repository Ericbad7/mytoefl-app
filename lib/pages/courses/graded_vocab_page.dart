import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Phase 2: Graded Vocabulary Trainer (Pré-A1 → C1) with French translations,
/// phonetics, contextual sentences, TTS audio & SQLite v9 SRS spaced repetition.
class GradedVocabPage extends StatefulWidget {
  const GradedVocabPage({super.key, this.initialLevel});

  final String? initialLevel;

  @override
  State<GradedVocabPage> createState() => _GradedVocabPageState();
}

class _GradedVocabPageState extends State<GradedVocabPage> {
  final _repo = StudyRepository.instance;
  final _tts = NaturalTtsService.instance;

  List<Map<String, dynamic>> _allWords = [];
  Map<String, ({int mastery, String nextReviewDate})> _srs = {};
  String _selectedLevel = 'TOUS';
  int _cardIndex = 0;
  bool _revealed = false;
  bool _loading = true;
  int _sessionReviewed = 0;
  int _sessionKnown = 0;

  static const _levels = ['TOUS', 'Pré-A1', 'A1', 'A2', 'B1', 'B2', 'C1'];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _tts.ensureInitialized();
    final raw =
        await rootBundle.loadString('assets/json/vocab_graded_a1_c1.json');
    final list = (json.decode(raw) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final srs = await _repo.getVocabSrsMap();
    final profile = await _repo.getProfile();

    if (!mounted) return;
    setState(() {
      _allWords = list;
      _srs = srs;
      _selectedLevel = widget.initialLevel ??
          (_levels.contains(profile.level) ? profile.level : 'TOUS');
      _cardIndex = 0;
      _revealed = false;
      _loading = false;
    });
  }

  final DateTime _startedAt = DateTime.now();
  int _lastLoggedReviewed = 0;

  @override
  void dispose() {
    _tts.stop();
    if (_sessionReviewed > _lastLoggedReviewed) {
      final deltaCount = _sessionReviewed - _lastLoggedReviewed;
      final pct = ((_sessionKnown / _sessionReviewed) * 100).round();
      final elapsedSec =
          DateTime.now().difference(_startedAt).inSeconds.toDouble();
      _repo.logStudySession(
        skill: 'vocabulary',
        topic: 'Vocabulaire gradué ($_selectedLevel · $deltaCount mots)',
        durationMinutes: (elapsedSec / 60.0).ceil().clamp(1, 25),
        scorePercent: pct,
        measuredSeconds: elapsedSec.clamp(10.0, 1500.0),
      );
    }
    super.dispose();
  }

  List<Map<String, dynamic>> get _deck {
    final today = StudyRepository.todayKey();
    final filtered = _selectedLevel == 'TOUS'
        ? List<Map<String, dynamic>>.from(_allWords)
        : _allWords.where((w) => w['level'] == _selectedLevel).toList();
    // Sort due/unseen cards first, mastered future cards last
    filtered.sort((a, b) {
      final sa = _srs[a['id'] as String];
      final sb = _srs[b['id'] as String];
      final aDue = sa == null ||
          sa.nextReviewDate.isEmpty ||
          sa.nextReviewDate.compareTo(today) <= 0;
      final bDue = sb == null ||
          sb.nextReviewDate.isEmpty ||
          sb.nextReviewDate.compareTo(today) <= 0;
      if (aDue != bDue) return aDue ? -1 : 1;
      return (sa?.mastery ?? 0).compareTo(sb?.mastery ?? 0);
    });
    return filtered;
  }

  Future<void> _rateCard({required bool known}) async {
    final deck = _deck;
    if (deck.isEmpty) return;
    final card = deck[_cardIndex % deck.length];
    final wordId = card['id'] as String;

    await _repo.recordVocabReview(wordId: wordId, known: known);
    _sessionReviewed++;
    if (known) _sessionKnown++;

    if (_sessionReviewed % 5 == 0) {
      _lastLoggedReviewed = _sessionReviewed;
      final pct = ((_sessionKnown / _sessionReviewed) * 100).round();
      final elapsedSec =
          DateTime.now().difference(_startedAt).inSeconds.toDouble();
      await _repo.logStudySession(
        skill: 'vocabulary',
        topic: 'Vocabulaire gradué ($_selectedLevel)',
        durationMinutes: (elapsedSec / 60.0).ceil().clamp(1, 25),
        scorePercent: pct,
        measuredSeconds: elapsedSec.clamp(15.0, 1500.0),
      );
    }

    final updatedSrs = await _repo.getVocabSrsMap();
    if (!mounted) return;
    setState(() {
      _srs = updatedSrs;
      _revealed = false;
      _cardIndex = (_cardIndex + 1) % deck.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final deck = _deck;
    final masteredInDeck = deck
        .where((w) => (_srs[w['id'] as String]?.mastery ?? 0) >= 3)
        .length;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Vocabulaire Gradué A1–C1',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: _loading
          ? const MyToeflSkeletonPage(cardCount: 3)
          : Column(
              children: [
                // CEFR filter bar
                SizedBox(
                  height: 42,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: _levels.map((lvl) {
                      final sel = _selectedLevel == lvl;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            lvl,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: sel ? Colors.white : HexColor(neutral90),
                            ),
                          ),
                          selected: sel,
                          selectedColor: primary,
                          onSelected: (_) => setState(() {
                            _selectedLevel = lvl;
                            _cardIndex = 0;
                            _revealed = false;
                          }),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Maîtrisés : $masteredInDeck / ${deck.length} mots',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: HexColor(neutral60),
                        ),
                      ),
                      Text(
                        'Session : $_sessionReviewed revus',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: primary,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: deck.isEmpty
                      ? const Center(child: Text('Aucun mot pour ce niveau.'))
                      : _buildFlashcard(deck[_cardIndex % deck.length], primary),
                ),
              ],
            ),
    );
  }

  Widget _buildFlashcard(Map<String, dynamic> card, Color primary) {
    final word = card['word'] as String;
    final phonetic = card['phonetic'] as String;
    final fr = card['fr'] as String;
    final example = card['example'] as String;
    final theme = card['theme'] as String;
    final level = card['level'] as String;
    final srsState = _srs[card['id'] as String];
    final mastery = srsState?.mastery ?? 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: HexColor(mariner100),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$level · $theme',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: HexColor(mariner900),
                        ),
                      ),
                    ),
                    Text(
                      'SRS : $mastery/4',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  word,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    color: HexColor(mariner900),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  phonetic,
                  style: TextStyle(
                    fontSize: 15,
                    color: HexColor(neutral60),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () =>
                          _tts.speak(word, forceLanguage: 'en-US', rate: 0.45),
                      icon: const Icon(Icons.volume_up_rounded, size: 19),
                      label: const Text('Écouter le mot'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _tts.speak(example,
                          forceLanguage: 'en-US', rate: 0.46),
                      icon: const Icon(Icons.record_voice_over_rounded,
                          size: 18),
                      label: const Text('Phrase'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (!_revealed)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => setState(() => _revealed = true),
                      child: const Text(
                        'Révéler la traduction & l\'exemple',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  )
                else ...[
                  const Divider(height: 20),
                  Text(
                    fr,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '« $example »',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: HexColor(neutral90),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (_revealed)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: HexColor(colorError)),
                    ),
                    onPressed: () => _rateCard(known: false),
                    icon: Icon(Icons.refresh_rounded,
                        color: HexColor(colorError)),
                    label: Text(
                      'À revoir',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: HexColor(colorError),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () => _rateCard(known: true),
                    icon: const Icon(Icons.check_circle_rounded),
                    label: const Text(
                      'Je connais',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
