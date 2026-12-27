import 'package:flutter/material.dart';
import 'package:toefl/core/ai/coach_quick_sheet.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/resource_models.dart';
import 'package:toefl/core/resources/resource_rag_service.dart';
import 'package:toefl/pages/resources/resource_detail_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Spaced-repetition trainer that targets the user's real recorded mistakes
/// from SQLite `mistake_log` (mastery 0 -> 3).
class AdaptivePracticePage extends StatefulWidget {
  const AdaptivePracticePage({super.key});

  @override
  State<AdaptivePracticePage> createState() => _AdaptivePracticePageState();
}

class _AdaptivePracticePageState extends State<AdaptivePracticePage> {
  final _repo = StudyRepository.instance;
  final _answerController = TextEditingController();
  List<MistakeRecord> _mistakes = [];
  ResourceCitation? _matchingResource;
  String? _nextReviewDate;
  int _activeTotal = 0;
  int _index = 0;
  bool _loading = true;
  bool _revealed = false;
  bool _lastCorrect = false;
  int _fixedCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _answerController.dispose();
    super.dispose();
  }

  Future<void> _load({bool includeFuture = false}) async {
    setState(() => _loading = true);
    var items = await _repo.getPendingMistakes(
      limit: 20,
      includeFuture: includeFuture,
    );
    var activeTotal = await _repo.getActiveMistakeCount();
    final nextDate = await _repo.getNextScheduledMistakeDate();

    // Seed 3 CEFR-adapted diagnostic traps ONLY if the learner has zero active mistakes at all.
    if (items.isEmpty && activeTotal == 0) {
      final profile = await _repo.getProfile();
      if (profile.level == 'Pré-A1' || profile.level == 'A1') {
        await _repo.recordMistake(
          skill: 'writing',
          topic: 'Verbe BE (am / is / are)',
          question: 'My sister _____ a student in Paris.',
          userAnswer: 'are',
          correctAnswer: 'is',
          explanation:
              'Avec He / She / It (3e personne du singulier), le verbe BE se conjugue "is".',
        );
        await _repo.recordMistake(
          skill: 'writing',
          topic: 'Present Simple (-s)',
          question: 'She _____ English every evening.',
          userAnswer: 'study',
          correctAnswer: 'studies',
          explanation:
              'Au présent simple avec She/He/It, consonne + y devient "-ies" ("studies").',
        );
        await _repo.recordMistake(
          skill: 'writing',
          topic: 'Questions (Do / Does)',
          question: '_____ you speak French and English?',
          userAnswer: 'Are',
          correctAnswer: 'Do',
          explanation:
              'Pour poser une question au présent avec un verbe ordinaire (speak), on utilise "Do" + you.',
        );
      } else {
        await _repo.recordMistake(
          skill: 'writing',
          topic: 'Since vs For (Present Perfect)',
          question: 'I have been preparing for the TOEFL _____ three months.',
          userAnswer: 'since',
          correctAnswer: 'for',
          explanation:
              'Devant une durée (three months), on utilise toujours "for", jamais "since".',
        );
        await _repo.recordMistake(
          skill: 'writing',
          topic: 'Despite vs Although',
          question:
              '_____ the heavy rain, the campus tour continued as planned.',
          userAnswer: 'Although',
          correctAnswer: 'Despite',
          explanation:
              '"the heavy rain" est un groupe nominal → préposition "Despite".',
        );
        await _repo.recordMistake(
          skill: 'writing',
          topic: 'Inversion C1 (Not only)',
          question:
              'Not only _____ clear arguments, but the essay also provides strong evidence.',
          userAnswer: 'it presents',
          correctAnswer: 'does it present',
          explanation:
              'Après "Not only" en début de phrase : auxiliaire + sujet + base verbale.',
        );
      }
      items = await _repo.getPendingMistakes(limit: 20, includeFuture: true);
      activeTotal = items.length;
    }

    if (!mounted) return;
    setState(() {
      _mistakes = items;
      _activeTotal = activeTotal;
      _nextReviewDate = nextDate;
      _index = 0;
      _revealed = false;
      _loading = false;
    });
  }

  Future<void> _checkTypedAnswer() async {
    final current = _mistakes[_index];
    final typed = _answerController.text.trim().toLowerCase();
    final expected = current.correctAnswer.trim().toLowerCase();
    final ok = typed == expected ||
        (typed.isNotEmpty && expected.contains(typed) && typed.length >= expected.length - 1);

    if (current.id != null) {
      await _repo.updateMistakeMastery(
        mistakeId: current.id!,
        answeredCorrectly: ok,
      );
    }

    if (!mounted) return;
    setState(() {
      _revealed = true;
      _lastCorrect = ok;
      if (ok) _fixedCount++;
    });

    final hits = await ResourceRagService.instance.retrieve(
      query: '${current.topic} ${current.question} ${current.correctAnswer}',
      preferredCategory: current.skill,
      usedIn: 'adaptive',
      limit: 1,
    );
    if (!mounted) return;
    setState(() {
      _matchingResource = hits.isNotEmpty ? hits.first : null;
    });
  }

  Future<void> _next() async {
    _answerController.clear();
    if (_index + 1 < _mistakes.length) {
      setState(() {
        _index++;
        _revealed = false;
        _matchingResource = null;
      });
    } else {
      final pct = _mistakes.isEmpty
          ? 100
          : ((_fixedCount / _mistakes.length) * 100).round();
      // Log dominant skill actually practiced across the reviewed mistakes
      final counts = <String, int>{};
      for (final m in _mistakes) {
        counts[m.skill] = (counts[m.skill] ?? 0) + 1;
      }
      final dominantSkill = counts.isEmpty
          ? 'writing'
          : (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
              .first
              .key;
      await _repo.logStudySession(
        skill: dominantSkill,
        topic: 'Révision adaptative des difficultés',
        durationMinutes: (_mistakes.length * 1.5).ceil().clamp(2, 20),
        scorePercent: pct,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Session adaptative terminée : $_fixedCount/${_mistakes.length} maîtrisées !'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context);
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
          'Exercices Adaptatifs',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const MyToeflSkeletonPage(cardCount: 3)
            : _mistakes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.event_available_rounded,
                            size: 62,
                            color: HexColor(colorSuccess),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Révisions du jour terminées !',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: HexColor(neutral90),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _nextReviewDate != null &&
                                    _nextReviewDate!.isNotEmpty
                                ? 'Tu as $_activeTotal carte(s) programmée(s) en répétition espacée.\nProchaine révision prévue le $_nextReviewDate.'
                                : 'Aucune erreur due aujourd\'hui.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: HexColor(neutral60),
                            ),
                          ),
                          if (_activeTotal > 0) ...[
                            const SizedBox(height: 20),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => _load(includeFuture: true),
                              icon: const Icon(Icons.fast_forward_rounded),
                              label: const Text('Réviser en avance'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Point faible ${_index + 1} / ${_mistakes.length}',
                          style: TextStyle(
                            color: primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: HexColor(mariner100),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Maîtrise : ${_mistakes[_index].masteryLevel}/3',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: HexColor(mariner900),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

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
                          Text(
                            _mistakes[_index].topic,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: primary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _mistakes[_index].question,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              height: 1.4,
                              color: HexColor(neutral90),
                            ),
                          ),
                          if (_mistakes[_index].userAnswer.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Piège précédent : "${_mistakes[_index].userAnswer}"',
                              style: TextStyle(
                                fontSize: 12,
                                color: HexColor(colorError),
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    TextField(
                      controller: _answerController,
                      enabled: !_revealed,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) {
                        if (!_revealed) _checkTypedAnswer();
                      },
                      decoration: InputDecoration(
                        labelText: 'Ta réponse en anglais',
                        hintText: 'Tape le mot ou groupe de mots correct...',
                        filled: true,
                        fillColor: HexColor(neutral20),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (!_revealed)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _checkTypedAnswer,
                          child: const Text(
                            'Vérifier ma réponse',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      )
                    else ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _lastCorrect
                              ? HexColor('#E8F5E9')
                              : HexColor('#FFF3E0'),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _lastCorrect
                                  ? '✅ Maîtrise +1 ! Bravo !'
                                  : '❌ Réponse attendue : "${_mistakes[_index].correctAnswer}"',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: _lastCorrect
                                    ? HexColor(colorSuccess)
                                    : HexColor('#E65100'),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _mistakes[_index].explanation,
                              style: const TextStyle(fontSize: 13.5, height: 1.4),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => showCoachExplanationSheet(
                                    context,
                                    topic: _mistakes[_index].topic,
                                    question: _mistakes[_index].question,
                                    userAnswer: _answerController.text.trim(),
                                    correctAnswer:
                                        _mistakes[_index].correctAnswer,
                                  ),
                                  icon: const Icon(Icons.auto_awesome_rounded,
                                      size: 18),
                                  label: const Text('Coach IA'),
                                ),
                                if (_matchingResource != null)
                                  OutlinedButton.icon(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => ResourceDetailPage(
                                          documentId:
                                              _matchingResource!.documentId,
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(Icons.library_books_rounded,
                                        size: 17),
                                    label: const Text('Fiche ressource'),
                                  ),
                              ],
                            ),
                          ],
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
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _next,
                          child: Text(
                            _index + 1 < _mistakes.length
                                ? 'Question suivante'
                                : 'Terminer la session',
                            style: const TextStyle(fontWeight: FontWeight.w800),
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
