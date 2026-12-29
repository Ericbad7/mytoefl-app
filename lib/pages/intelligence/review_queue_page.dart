import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:toefl/core/intelligence/exam_designer_service.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Human-in-the-loop validation screen for "Autonome avec validation".
/// Displays courses/items designed & blind-checked by MYTOEFL Intelligence
/// so the learner can inspect, approve (publish offline), or reject them.
class ReviewQueuePage extends StatefulWidget {
  const ReviewQueuePage({super.key});

  @override
  State<ReviewQueuePage> createState() => _ReviewQueuePageState();
}

class _ReviewQueuePageState extends State<ReviewQueuePage> {
  final _repo = IntelligenceRepository.instance;
  List<ContentReviewItem> _items = [];
  String _filter = 'pending_review';
  bool _loading = true;
  bool _designingExam = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await _repo.getReviewQueue(status: _filter);
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  Future<void> _approve(ContentReviewItem item) async {
    await _repo.approveReviewItem(item.id);
    _changed = true;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✅ « ${item.title} » validé et publié hors-ligne !'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _reject(ContentReviewItem item) async {
    await _repo.rejectReviewItem(item.id);
    _changed = true;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Contenu « ${item.title} » rejeté.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _approveAllVerified() async {
    final passed = _items
        .where((i) =>
            i.status == 'pending_review' &&
            i.blindCheckPassed &&
            i.evaluatorScore >= 0.80)
        .toList();
    if (passed.isEmpty) return;
    for (final item in passed) {
      await _repo.approveReviewItem(item.id);
    }
    _changed = true;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✅ ${passed.length} contenus vérifiés publiés hors-ligne !'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _designExamPack() async {
    setState(() => _designingExam = true);
    final report =
        await ExamDesignerService.instance.designTargetedExamPack();
    await _load();
    if (!mounted) return;
    setState(() => _designingExam = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(report.message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _typeLabel(String t) {
    switch (t) {
      case 'course':
        return 'Cours';
      case 'reading':
        return 'Reading 2026';
      case 'listening':
        return 'Listening TTS';
      case 'writing':
        return 'Writing 2026';
      case 'speaking':
        return 'Speaking 2026';
      default:
        return t;
    }
  }

  Map<String, dynamic> _decodePayload(String raw) {
    try {
      final d = json.decode(raw);
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          foregroundColor: HexColor(neutral90),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.pop(context, _changed),
          ),
          title: const Text(
            'Validation des Contenus',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          actions: [
            if (_filter == 'pending_review' &&
                _items.any(
                    (i) => i.blindCheckPassed && i.evaluatorScore >= 0.80))
              TextButton(
                onPressed: _approveAllVerified,
                child: const Text(
                  'Tout valider',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
        body: Column(
          children: [
            // Exam Designer quick trigger
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _designingExam ? null : _designExamPack,
                  icon: _designingExam
                      ? MyToeflInlineLoader(size: 15, color: primary)
                      : Icon(Icons.assignment_add, color: primary, size: 18),
                  label: Text(
                    _designingExam
                        ? 'Exam Designer & Évaluateur aveugle...'
                        : 'Concevoir un pack d\'épreuves TOEFL 2026 (R·L·W·S)',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: primary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
            // Mode info
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: HexColor(mariner50),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: HexColor(mariner200)),
              ),
              child: Row(
                children: [
                  Icon(Icons.verified_user_rounded, color: primary, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Mode Autonome avec validation : vérifie la qualité et le contrôle aveugle avant de publier dans ta bibliothèque hors-ligne.',
                      style: TextStyle(
                        fontSize: 12,
                        color: HexColor(mariner900),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Status filter chips
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  ('pending_review', 'En attente'),
                  ('approved', 'Validés'),
                  ('rejected', 'Rejetés'),
                ].map((opt) {
                  final (key, label) = opt;
                  final sel = _filter == key;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: sel ? Colors.white : HexColor(neutral90),
                        ),
                      ),
                      selected: sel,
                      selectedColor: primary,
                      onSelected: (_) {
                        setState(() => _filter = key);
                        _load();
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const Divider(height: 16),

            Expanded(
              child: _loading
                  ? const MyToeflSkeletonPage(cardCount: 4)
                  : _items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _filter == 'pending_review'
                                  ? 'Aucun contenu en attente de validation.\nVa dans Cours Progressifs → « Concevoir un cours ciblé » pour en générer un !'
                                  : 'Aucun élément dans cette catégorie.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: HexColor(neutral60),
                              ),
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: _items.length,
                          itemBuilder: (_, i) {
                            final item = _items[i];
                            final payload = _decodePayload(item.payloadJson);
                            final ruleFr =
                                (payload['rule_fr'] as String?) ?? '';
                            final passage =
                                (payload['passage'] as String?) ??
                                    (payload['script'] as String?) ??
                                    (payload['professor'] as String?) ??
                                    '';
                            final question =
                                (payload['question'] as String?) ?? '';
                            final answer =
                                (payload['answer'] as String?) ?? '';
                            final examples =
                                (payload['examples_en'] as List?) ?? const [];
                            final quiz =
                                (payload['quiz'] as List?) ?? const [];
                            final speakQs =
                                (payload['questions'] as List?) ?? const [];
                            final hasPreview = ruleFr.isNotEmpty ||
                                passage.isNotEmpty ||
                                speakQs.isNotEmpty;

                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: HexColor(neutral40)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      _badge(
                                        '${_typeLabel(item.itemType)} · ${item.cefrLevel}',
                                        HexColor(mariner100),
                                        HexColor(mariner900),
                                      ),
                                      _badge(
                                        'Qualité ${(item.evaluatorScore * 100).round()} %',
                                        const Color(0xFFEDE7F6),
                                        const Color(0xFF4527A0),
                                      ),
                                      _badge(
                                        item.blindCheckPassed
                                            ? '✅ Contrôle aveugle OK'
                                            : '⚠️ À vérifier',
                                        item.blindCheckPassed
                                            ? const Color(0xFFE8F5E9)
                                            : const Color(0xFFFFF3E0),
                                        item.blindCheckPassed
                                            ? const Color(0xFF1B5E20)
                                            : const Color(0xFFE65100),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    item.title,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: HexColor(neutral90),
                                    ),
                                  ),
                                  if (item.evaluatorNotes.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      item.evaluatorNotes,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: HexColor(neutral60),
                                      ),
                                    ),
                                  ],
                                  if (hasPreview) ...[
                                    const SizedBox(height: 10),
                                    ExpansionTile(
                                      tilePadding: EdgeInsets.zero,
                                      childrenPadding:
                                          const EdgeInsets.only(bottom: 8),
                                      title: Text(
                                        item.itemType == 'course'
                                            ? 'Aperçu du cours (${examples.length} ex. · ${quiz.length} questions)'
                                            : 'Aperçu de l\'épreuve',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: primary,
                                        ),
                                      ),
                                      children: [
                                        if (ruleFr.isNotEmpty)
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              ruleFr,
                                              style: const TextStyle(
                                                  fontSize: 13, height: 1.4),
                                            ),
                                          ),
                                        if (passage.isNotEmpty)
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              passage,
                                              style: const TextStyle(
                                                  fontSize: 12.8, height: 1.4),
                                            ),
                                          ),
                                        if (question.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              'Q : $question\n✅ Réponse : $answer',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: HexColor(mariner900),
                                              ),
                                            ),
                                          ),
                                        ],
                                        if (speakQs.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          ...speakQs.take(4).map(
                                                (sq) => Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          bottom: 4),
                                                  child: Align(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    child: Text(
                                                      '• $sq',
                                                      style: const TextStyle(
                                                          fontSize: 12.5),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                        ],
                                        if (examples.isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          ...examples.take(3).map(
                                                (ex) => Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          bottom: 4),
                                                  child: Align(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    child: Text(
                                                      '• $ex',
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        fontStyle:
                                                            FontStyle.italic,
                                                        color:
                                                            HexColor(neutral70),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                        ],
                                      ],
                                    ),
                                  ],
                                  if (item.status == 'pending_review') ...[
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            onPressed: () => _reject(item),
                                            icon: const Icon(
                                                Icons.close_rounded,
                                                size: 18,
                                                color: Colors.red),
                                            label: const Text(
                                              'Rejeter',
                                              style:
                                                  TextStyle(color: Colors.red),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF2E7D32),
                                              foregroundColor: Colors.white,
                                            ),
                                            onPressed: () => _approve(item),
                                            icon: const Icon(
                                                Icons.check_circle_rounded,
                                                size: 18),
                                            label:
                                                const Text('Valider & Publier'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }
}
