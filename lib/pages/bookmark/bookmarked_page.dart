import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:toefl/core/ai/coach_quick_sheet.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Persistent local SQLite Bookmarks page with skill filtering & interactive Quiz mode.
class BookmarkedPage extends StatefulWidget {
  const BookmarkedPage({super.key});

  @override
  State<BookmarkedPage> createState() => _BookmarkedPageState();
}

class _BookmarkedPageState extends State<BookmarkedPage> {
  final _repo = StudyRepository.instance;
  List<Map<String, dynamic>> _bookmarks = [];
  String _selectedSkill = 'ALL';
  bool _quizMode = false;
  final Set<String> _revealedIds = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _repo.getLocalBookmarks();
    if (!mounted) return;
    setState(() {
      _bookmarks = rows;
      _loading = false;
    });
  }

  Future<void> _delete(String id) async {
    await _repo.deleteLocalBookmark(id);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Question retirée des favoris.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final filtered = _selectedSkill == 'ALL'
        ? _bookmarks
        : _bookmarks
            .where((b) =>
                ((b['skill'] as String?) ?? 'reading').toLowerCase() ==
                _selectedSkill)
            .toList();

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(_bookmarks.isEmpty
            ? 'Questions en favoris'
            : 'Favoris (${filtered.length}/${_bookmarks.length})'),
        actions: [
          if (_bookmarks.isNotEmpty)
            IconButton(
              tooltip: _quizMode
                  ? 'Afficher toutes les réponses'
                  : 'Mode révision (masquer les réponses)',
              icon: Icon(
                _quizMode
                    ? Icons.visibility_off_rounded
                    : Icons.quiz_outlined,
                color: primary,
              ),
              onPressed: () => setState(() {
                _quizMode = !_quizMode;
                _revealedIds.clear();
              }),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _bookmarks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.bookmark_border_rounded,
                            size: 56, color: HexColor(neutral50)),
                        const SizedBox(height: 12),
                        Text(
                          'Aucune question enregistrée',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: HexColor(neutral90),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Appuie sur l\'icône 🔖 pendant une épreuve Reading ou Listening 2026 pour conserver une question difficile ici hors-ligne.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: HexColor(neutral60),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                      child: Row(
                        children: [
                          for (final opt in const [
                            ('ALL', 'Tous'),
                            ('reading', 'Reading'),
                            ('listening', 'Listening'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(
                                  opt.$2,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: _selectedSkill == opt.$1
                                        ? Colors.white
                                        : HexColor(neutral90),
                                  ),
                                ),
                                selected: _selectedSkill == opt.$1,
                                selectedColor: primary,
                                onSelected: (_) =>
                                    setState(() => _selectedSkill = opt.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final row = filtered[i];
                          final id = (row['id'] as String?) ?? '';
                          final skill = (row['skill'] as String?) ?? 'reading';
                          final question = (row['question'] as String?) ?? '';
                          final answer = (row['correct_answer'] as String?) ?? '';
                          final explanation =
                              (row['explanation'] as String?) ?? '';
                          final showAnswer =
                              !_quizMode || _revealedIds.contains(id);
                          List<String> choices = const [];
                          try {
                            final decoded = json.decode(
                                (row['choices_json'] as String?) ?? '[]');
                            if (decoded is List) {
                              choices =
                                  decoded.map((e) => e.toString()).toList();
                            }
                          } catch (_) {}

                          return Card(
                            elevation: 0,
                            margin: const EdgeInsets.only(bottom: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: HexColor(neutral40)),
                            ),
                            child: ExpansionTile(
                              tilePadding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 4),
                              childrenPadding:
                                  const EdgeInsets.fromLTRB(14, 0, 14, 14),
                              title: Text(
                                question,
                                style: TextStyle(
                                  fontSize: 13.8,
                                  fontWeight: FontWeight.w700,
                                  color: HexColor(neutral90),
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  skill.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: primary,
                                  ),
                                ),
                              ),
                              trailing: IconButton(
                                tooltip: 'Supprimer',
                                icon: const Icon(Icons.delete_outline_rounded,
                                    color: Colors.red, size: 20),
                                onPressed: () => _delete(id),
                              ),
                              children: [
                                if (choices.isNotEmpty) ...[
                                  ...choices.map(
                                    (c) => Align(
                                      alignment: Alignment.centerLeft,
                                      child: Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 3),
                                        child: Text(
                                          (showAnswer && c == answer)
                                              ? '✅ $c'
                                              : '• $c',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight:
                                                (showAnswer && c == answer)
                                                    ? FontWeight.w800
                                                    : FontWeight.w500,
                                            color: (showAnswer && c == answer)
                                                ? HexColor(colorSuccess)
                                                : HexColor(neutral70),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                if (!showAnswer)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () =>
                                          setState(() => _revealedIds.add(id)),
                                      icon: const Icon(Icons.visibility_rounded,
                                          size: 16),
                                      label: const Text('Révéler la réponse'),
                                    ),
                                  )
                                else if (explanation.isNotEmpty) ...[
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: HexColor(mariner50),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      explanation,
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          color: HexColor(neutral70)),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => NaturalTtsService
                                          .instance
                                          .speak(question),
                                      icon: const Icon(Icons.volume_up_rounded,
                                          size: 17),
                                      label: const Text('Écouter'),
                                    ),
                                    const SizedBox(width: 8),
                                    TextButton.icon(
                                      onPressed: () =>
                                          showCoachExplanationSheet(
                                        context,
                                        topic: 'Favori $skill',
                                        question: question,
                                        userAnswer: 'Révision favori',
                                        correctAnswer: answer,
                                      ),
                                      icon: const Icon(
                                          Icons.auto_awesome_rounded,
                                          size: 17),
                                      label: const Text('Coach IA'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }
}
