import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class CoachHeader extends StatelessWidget {
  const CoachHeader({
    super.key,
    required this.profile,
    required this.hasApiKey,
    this.isEngineConnected = false,
    this.lastReplyWasOffline = false,
    required this.conversationTitle,
    this.priorityHint,
    required this.onOpenHistory,
    required this.onNewConversation,
    required this.onOpenSettings,
  });

  final LocalUserProfile profile;
  final bool hasApiKey;
  final bool isEngineConnected;
  final bool lastReplyWasOffline;
  final String conversationTitle;
  final String? priorityHint;
  final VoidCallback onOpenHistory;
  final VoidCallback onNewConversation;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final isOnlineCapable = (isEngineConnected || hasApiKey) && !lastReplyWasOffline;
    final statusColor = isOnlineCapable ? const Color(0xFF2E7D32) : const Color(0xFFEF6C00);
    final statusLabel = lastReplyWasOffline
        ? 'Hors-ligne (repli)'
        : (isEngineConnected
            ? 'AI Engine'
            : (hasApiKey ? 'Gemini' : 'Hors ligne'));

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: HexColor(neutral40))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar with online/offline dot
              Stack(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [HexColor(mariner800), HexColor(mariner500)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.sparkles,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.8),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'MYTOEFL Coach',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: HexColor(neutral90),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      conversationTitle.isNotEmpty &&
                              conversationTitle != 'MYTOEFL Coach'
                          ? conversationTitle
                          : 'Ton professeur personnel TOEFL',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: HexColor(neutral60),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Historique des conversations',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(6),
                icon: Icon(LucideIcons.history, color: HexColor(neutral70), size: 20),
                onPressed: onOpenHistory,
              ),
              IconButton(
                tooltip: 'Nouvelle conversation',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(6),
                icon: Icon(Icons.add_comment_outlined, color: primary, size: 20),
                onPressed: onNewConversation,
              ),
              IconButton(
                tooltip: 'Paramètres & Clé Gemini',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(6),
                icon: Icon(Icons.tune_rounded, color: primary, size: 20),
                onPressed: onOpenSettings,
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Subtle learner pedagogical context pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.school_rounded, size: 13, color: primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '${profile.level} · Objectif ${ToeflScoreScale.formatBand(profile.targetScore)}/6 · TOEFL iBT 2026${priorityHint != null ? " · Focus $priorityHint" : ""}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: HexColor(mariner900),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
