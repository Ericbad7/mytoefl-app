import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/resources/resource_models.dart';
import 'package:toefl/pages/resources/resource_detail_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Polished conversational message bubbles for Learner & MYTOEFL Coach:
/// - Renders clean formatted paragraphs, headings, bold text, bullets & numbered lists
/// - Displays Copy / Écouter / Utile / Pas utile actions on Coach messages
/// - Displays clickable RAG citations when resources were consulted
class CoachMessageBubble extends StatefulWidget {
  const CoachMessageBubble({
    super.key,
    required this.isUser,
    required this.content,
    required this.createdAt,
    this.citations = const [],
    this.providerMode = '',
    this.initialVote = 0,
    this.onVoteChanged,
    required this.onSpeak,
    this.onEditUserMessage,
  });

  final bool isUser;
  final String content;
  final String createdAt;
  final List<ResourceCitation> citations;
  final String providerMode;
  final int initialVote;
  final ValueChanged<int>? onVoteChanged;
  final VoidCallback onSpeak;
  final VoidCallback? onEditUserMessage;

  @override
  State<CoachMessageBubble> createState() => _CoachMessageBubbleState();
}

class _CoachMessageBubbleState extends State<CoachMessageBubble> {
  late int _vote; // 0 = none, 1 = helpful, -1 = not helpful

  @override
  void initState() {
    super.initState();
    _vote = widget.initialVote;
  }

  @override
  void didUpdateWidget(covariant CoachMessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialVote != widget.initialVote) {
      _vote = widget.initialVote;
    }
  }

  void _setVote(int next) {
    final value = _vote == next ? 0 : next;
    setState(() => _vote = value);
    widget.onVoteChanged?.call(value);
  }

  String _formatTime(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  /// Parses `**bold**` and `*italic*` inline segments into clean TextSpans.
  List<InlineSpan> _parseInlineMarkdown(String line, TextStyle base) {
    final spans = <InlineSpan>[];
    final exp = RegExp(r'(\*\*[^*]+\*\*|\*[^*]+\*|`[^`]+`)');
    int last = 0;
    for (final m in exp.allMatches(line)) {
      if (m.start > last) {
        spans.add(TextSpan(text: line.substring(last, m.start), style: base));
      }
      final token = m.group(0)!;
      if (token.startsWith('**')) {
        spans.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: base.copyWith(fontWeight: FontWeight.w800),
        ));
      } else if (token.startsWith('`')) {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: base.copyWith(
            fontWeight: FontWeight.w700,
            backgroundColor: HexColor(mariner100),
          ),
        ));
      } else {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: base.copyWith(fontStyle: FontStyle.italic),
        ));
      }
      last = m.end;
    }
    if (last < line.length) {
      spans.add(TextSpan(text: line.substring(last), style: base));
    }
    return spans;
  }

  Widget _buildFormattedText(String text, TextStyle base) {
    final lines = text.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: lines.map((rawLine) {
        final line = rawLine.trimRight();
        if (line.isEmpty) return const SizedBox(height: 6);
        if (line.startsWith('### ') || line.startsWith('## ')) {
          final heading = line.replaceFirst(RegExp(r'^#{2,3}\s+'), '');
          return Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 3),
            child: Text(
              heading,
              style: base.copyWith(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: HexColor(mariner900),
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: RichText(
            text: TextSpan(children: _parseInlineMarkdown(line, base)),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final timeStr = _formatTime(widget.createdAt);

    if (widget.isUser) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.80,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: primary,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(5),
                ),
              ),
              child: SelectableText(
                widget.content,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  timeStr.isNotEmpty ? 'Vous · $timeStr' : 'Vous',
                  style: TextStyle(fontSize: 10.5, color: HexColor(neutral50)),
                ),
                if (widget.onEditUserMessage != null) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: widget.onEditUserMessage,
                    child: Text(
                      'Modifier',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: primary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    }

    // Coach bubble
    final baseStyle = TextStyle(
      fontSize: 13.8,
      height: 1.45,
      color: HexColor(neutral90),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'MYTOEFL Coach',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: HexColor(mariner800),
                ),
              ),
              if (widget.providerMode.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: widget.providerMode == 'offline'
                        ? const Color(0xFFFFF3E0)
                        : const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    widget.providerMode == 'offline'
                        ? '📡 Hors-ligne'
                        : '⚡ IA',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: widget.providerMode == 'offline'
                          ? const Color(0xFFE65100)
                          : const Color(0xFF2E7D32),
                    ),
                  ),
                ),
              ],
              if (timeStr.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  timeStr,
                  style: TextStyle(fontSize: 10.5, color: HexColor(neutral50)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.88,
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF7FAFF),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(5),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(18),
              ),
              border: Border.all(color: HexColor(mariner100)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildFormattedText(widget.content, baseStyle),
                if (widget.citations.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    '📚 Ressources pédagogiques consultées',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: widget.citations.map((c) {
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          if (c.documentId.startsWith('remote-')) {
                            showModalBottomSheet<void>(
                              context: context,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(18)),
                              ),
                              builder: (ctx) => SafeArea(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.title,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: HexColor(neutral90),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Niveau : ${c.cefrLevel} · Source : ${c.attribution}',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: HexColor(neutral60)),
                                      ),
                                      if (c.url.isNotEmpty) ...[
                                        const SizedBox(height: 10),
                                        SelectableText(
                                          c.url,
                                          style: TextStyle(
                                              fontSize: 12.5, color: primary),
                                        ),
                                      ],
                                      const SizedBox(height: 12),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('Fermer'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                            return;
                          }
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  ResourceDetailPage(documentId: c.documentId),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: HexColor(mariner200)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.menu_book_rounded,
                                  size: 12, color: primary),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  '${c.title} (${c.cefrLevel})',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: HexColor(mariner900),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 8),
                // Subtle tutor action row: Copier · Écouter · Utile · Pas utile
                Row(
                  children: [
                    _miniAction(
                      icon: Icons.copy_rounded,
                      label: 'Copier',
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: widget.content));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Réponse copiée !'),
                            duration: Duration(seconds: 1),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 12),
                    _miniAction(
                      icon: Icons.volume_up_rounded,
                      label: 'Écouter',
                      onTap: widget.onSpeak,
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () => _setVote(1),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          _vote == 1
                              ? Icons.thumb_up_rounded
                              : Icons.thumb_up_outlined,
                          size: 15,
                          color: _vote == 1
                              ? const Color(0xFF2E7D32)
                              : HexColor(neutral50),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => _setVote(-1),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          _vote == -1
                              ? Icons.thumb_down_rounded
                              : Icons.thumb_down_outlined,
                          size: 15,
                          color: _vote == -1
                              ? Colors.red.shade600
                              : HexColor(neutral50),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: HexColor(neutral60)),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: HexColor(neutral60),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
