import 'package:flutter/material.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Opens an instant contextual AI Coach explanation sheet from any exercise/mistake.
Future<void> showCoachExplanationSheet(
  BuildContext context, {
  required String topic,
  required String question,
  required String userAnswer,
  required String correctAnswer,
}) async {
  final prompt =
      'Explique-moi clairement en français pourquoi ma réponse "$userAnswer" est fausse sur cette question TOEFL 2026 ($topic) et pourquoi "$correctAnswer" est correcte :\n"$question"\nDonne un autre exemple C1 court.';

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _CoachQuickSheetContent(
      topic: topic,
      prompt: prompt,
    ),
  );
}

class _CoachQuickSheetContent extends StatefulWidget {
  const _CoachQuickSheetContent({
    required this.topic,
    required this.prompt,
  });

  final String topic;
  final String prompt;

  @override
  State<_CoachQuickSheetContent> createState() =>
      _CoachQuickSheetContentState();
}

class _CoachQuickSheetContentState extends State<_CoachQuickSheetContent> {
  String? _replyText;
  String? _modelLabel;
  bool _isOnline = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    final repo = StudyRepository.instance;
    final history = await repo.getCoachMessages(limit: 6);
    await repo.addCoachMessage(
      role: 'user',
      content: widget.prompt,
      contextTag: 'rule',
    );

    final reply = await AiCoachService.instance.askCoach(
      userMessage: widget.prompt,
      history: history,
      modeTag: 'rule',
    );

    await repo.addCoachMessage(
      role: 'assistant',
      content: reply.text,
      contextTag: reply.isOnline ? 'gemini' : 'offline',
    );

    if (!mounted) return;
    setState(() {
      _replyText = reply.text;
      _modelLabel = reply.modelUsed;
      _isOnline = reply.isOnline;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      minChildSize: 0.35,
      maxChildSize: 0.85,
      expand: false,
      builder: (_, scrollController) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: HexColor(neutral40),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: primary, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Coach IA — ${widget.topic}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: HexColor(neutral90),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!_loading)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _isOnline
                          ? HexColor('#E8F5E9')
                          : HexColor(mariner100),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _isOnline
                          ? (_modelLabel?.isNotEmpty == true
                              ? _modelLabel!
                              : 'En ligne')
                          : 'Hors-ligne',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _isOnline
                            ? HexColor(colorSuccess)
                            : HexColor(mariner900),
                      ),
                    ),
                  ),
              ],
            ),
            const Divider(height: 20),
            Expanded(
              child: _loading
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MyToeflLoader(size: 36),
                          SizedBox(height: 12),
                          Text('Le Coach analyse ton erreur...'),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      controller: scrollController,
                      child: SelectableText(
                        _replyText ?? '',
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: HexColor(neutral90),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
