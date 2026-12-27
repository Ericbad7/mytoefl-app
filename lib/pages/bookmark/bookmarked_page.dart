import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:toefl/core/ai/coach_quick_sheet.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Persistent local SQLite Bookmarks page connected to Reading & Listening 2026.
class BookmarkedPage extends StatefulWidget {
  const BookmarkedPage({super.key});

  @override
  State<BookmarkedPage> createState() => _BookmarkedPageState();
}

class _BookmarkedPageState extends State<BookmarkedPage> {
  final _repo = StudyRepository.instance;
  List<Map<String, dynamic>> _bookmarks = [];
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
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Questions en favoris'),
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
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                  itemCount: _bookmarks.length,
                  itemBuilder: (_, i) {
                    final row = _bookmarks[i];
                    final id = (row['id'] as String?) ?? '';
                    final skill = (row['skill'] as String?) ?? 'reading';
                    final question = (row['question'] as String?) ?? '';
                    final answer = (row['correct_answer'] as String?) ?? '';
                    final explanation = (row['explanation'] as String?) ?? '';
                    List<String> choices = const [];
                    try {
                      final decoded =
                          json.decode((row['choices_json'] as String?) ?? '[]');
                      if (decoded is List) {
                        choices = decoded.map((e) => e.toString()).toList();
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
                        tilePadding:
                            const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text(
                                    c == answer ? '✅ $c' : '• $c',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: c == answer
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: c == answer
                                          ? const Color(0xFF1B5E20)
                                          : HexColor(neutral70),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (explanation.isNotEmpty)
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
                                  fontSize: 12.8,
                                  height: 1.4,
                                  color: HexColor(mariner900),
                                ),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => NaturalTtsService.instance
                                    .speak(question, forceLanguage: 'en-US'),
                                icon: const Icon(Icons.volume_up_rounded,
                                    size: 16),
                                label: const Text('Écouter',
                                    style: TextStyle(fontSize: 12)),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () => showCoachExplanationSheet(
                                  context,
                                  topic: 'Favori (${skill.toUpperCase()})',
                                  question: question,
                                  userAnswer: '',
                                  correctAnswer: answer,
                                ),
                                icon: const Icon(Icons.auto_awesome_rounded,
                                    size: 16),
                                label: const Text('Coach IA',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
