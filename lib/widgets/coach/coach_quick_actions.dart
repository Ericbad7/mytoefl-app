import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class CoachSuggestion {
  final String label;
  final String prompt;
  final String modeTag;
  final IconData icon;

  const CoachSuggestion({
    required this.label,
    required this.prompt,
    required this.modeTag,
    required this.icon,
  });
}

/// Renders 4 dynamic pedagogical suggestions tailored to the learner's real weaknesses.
class CoachQuickActions extends StatelessWidget {
  const CoachQuickActions({
    super.key,
    this.mastery,
    required this.onSelect,
  });

  final MasteryProfileSnapshot? mastery;
  final void Function(CoachSuggestion suggestion) onSelect;

  List<CoachSuggestion> _buildContextualSuggestions() {
    final weak = mastery?.weakestDomain;
    final weakDomain = weak?.domain ?? MasteryDomain.writing;
    final weakSubskill = weak?.weakestSubskill.labelFr ?? 'Present Perfect';

    final primaryAction = switch (weakDomain) {
      MasteryDomain.listening => const CoachSuggestion(
          label: 'Listening audio',
          prompt: 'Lance un exercice Listening audio TOEFL 2026 adapté à mon niveau.',
          modeTag: 'listening_quiz',
          icon: LucideIcons.headphones,
        ),
      MasteryDomain.speaking => const CoachSuggestion(
          label: 'Interview Speaking',
          prompt: 'Lance une simulation Speaking "Take an Interview" TOEFL 2026.',
          modeTag: 'interview',
          icon: LucideIcons.mic,
        ),
      MasteryDomain.writing => const CoachSuggestion(
          label: 'Écrire un Email (/6)',
          prompt: 'Donne-moi un sujet "Write an Email" TOEFL 2026 à rédiger et noter sur 6.',
          modeTag: 'email',
          icon: LucideIcons.penTool,
        ),
      _ => CoachSuggestion(
          label: 'Leçon : ${weak?.labelFr ?? "Grammaire"}',
          prompt: 'Fais-moi une leçon structurée sur : $weakSubskill.',
          modeTag: 'lesson',
          icon: LucideIcons.bookOpen,
        ),
    };

    return [
      CoachSuggestion(
        label: 'Séance guidée (4 étapes)',
        prompt: 'Démarre une séance guidée complète en 4 étapes sur : $weakSubskill.',
        modeTag: 'guided_session',
        icon: LucideIcons.play,
      ),
      primaryAction,
      CoachSuggestion(
        label: 'Quiz interactif',
        prompt: 'Propose-moi un exercice interactif ciblé sur $weakSubskill.',
        modeTag: 'exercise',
        icon: LucideIcons.circleHelp,
      ),
      if (weakDomain != MasteryDomain.listening)
        const CoachSuggestion(
          label: 'Listening audio',
          prompt: 'Propose-moi un exercice interactif Listening avec audio TOEFL 2026.',
          modeTag: 'listening_quiz',
          icon: LucideIcons.headphones,
        )
      else
        CoachSuggestion(
          label: 'Leçon structurée',
          prompt: 'Fais-moi une leçon structurée complète sur : $weakSubskill.',
          modeTag: 'lesson',
          icon: LucideIcons.bookOpen,
        ),
    ].take(4).toList();
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final items = _buildContextualSuggestions();

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final s = items[i];
          return ActionChip(
            avatar: Icon(s.icon, size: 15, color: primary),
            label: Text(
              s.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: HexColor(neutral90),
              ),
            ),
            backgroundColor: Colors.white,
            side: BorderSide(color: HexColor(mariner200)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            onPressed: () => onSelect(s),
          );
        },
      ),
    );
  }
}
