import 'package:flutter/material.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Structured interactive Lesson Card rendered directly inside the Coach conversation.
class LessonMessageCard extends StatefulWidget {
  const LessonMessageCard({
    super.key,
    required this.data,
    required this.onPracticeLesson,
    required this.onSpeakText,
    this.onSaveLesson,
    this.isOffline = false,
  });

  final Map<String, dynamic> data;
  final VoidCallback onPracticeLesson;
  final void Function(String text) onSpeakText;
  final VoidCallback? onSaveLesson;
  final bool isOffline;

  @override
  State<LessonMessageCard> createState() => _LessonMessageCardState();
}

class _LessonMessageCardState extends State<LessonMessageCard> {
  bool _saved = false;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final primary = HexColor(mariner700);
    final badge = (data['badge'] as String?) ?? 'TOEFL LESSON';
    final level = (data['level'] as String?) ?? 'B1';
    final duration = (data['duration_min'] as num?)?.toInt() ?? 8;
    final title = (data['title'] as String?) ?? 'Leçon TOEFL 2026';
    final whatIsIt = (data['what_is_it'] as String?) ?? '';
    final structure = (data['structure'] as String?) ?? '';
    final examples = (data['examples'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final explanationFr = (data['explanation_fr'] as String?) ?? '';
    final wrongEx = (data['wrong_example'] as String?) ?? '';
    final rightEx = (data['right_example'] as String?) ?? '';

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: HexColor(mariner200), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top banner
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(17)),
            ),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$level · $duration min',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: HexColor(mariner900),
                  ),
                ),
                if (widget.isOffline || data['is_offline'] == true) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3E0),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '📡 Hors-ligne',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFE65100),
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (widget.onSaveLesson != null)
                  InkWell(
                    onTap: _saved
                        ? null
                        : () {
                            setState(() => _saved = true);
                            widget.onSaveLesson!();
                          },
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        _saved
                            ? Icons.bookmark_added_rounded
                            : Icons.bookmark_add_outlined,
                        size: 19,
                        color: _saved ? const Color(0xFF2E7D32) : primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w900,
                    color: HexColor(neutral90),
                  ),
                ),
                if (whatIsIt.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _sectionTitle('1. What is it?'),
                  Text(
                    whatIsIt,
                    style: TextStyle(
                        fontSize: 13.5, height: 1.4, color: HexColor(neutral90)),
                  ),
                ],
                if (structure.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _sectionTitle('2. Structure'),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE7F6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      structure,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF311B92),
                      ),
                    ),
                  ),
                ],
                if (examples.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _sectionTitle('3. Examples'),
                  ...examples.map(
                    (ex) => Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('• ',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900, color: primary)),
                          Expanded(
                            child: Text(
                              ex,
                              style: TextStyle(
                                fontSize: 13.3,
                                height: 1.35,
                                color: HexColor(neutral90),
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () => widget.onSpeakText(ex),
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Icon(Icons.volume_up_rounded,
                                  size: 16, color: primary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (explanationFr.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _sectionTitle('4. Explication en français'),
                  Text(
                    explanationFr,
                    style: TextStyle(
                        fontSize: 13.5, height: 1.4, color: HexColor(neutral80Or70)),
                  ),
                ],
                if (wrongEx.isNotEmpty || rightEx.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _sectionTitle('5. Common mistakes'),
                  if (wrongEx.isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEBEE),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        '❌  $wrongEx',
                        style: TextStyle(
                          fontSize: 12.8,
                          color: Colors.red.shade900,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (rightEx.isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        '✅  $rightEx',
                        style: TextStyle(
                          fontSize: 12.8,
                          color: Colors.green.shade900,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: widget.onPracticeLesson,
                    icon: const Icon(Icons.quiz_rounded, size: 17),
                    label: const Text(
                      'Faire un exercice sur cette leçon',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const String neutral80Or70 = neutral70;

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          color: HexColor(mariner800),
        ),
      ),
    );
  }
}
