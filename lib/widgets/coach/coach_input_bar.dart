import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class CoachInputBar extends StatelessWidget {
  const CoachInputBar({
    super.key,
    required this.controller,
    required this.isListening,
    required this.isSending,
    required this.hasApiKey,
    this.isEngineConnected = false,
    this.micLocale = 'fr_FR',
    this.onToggleMicLocale,
    this.lastFailedPrompt,
    required this.onToggleMic,
    required this.onSend,
    this.onRetryLast,
  });

  final TextEditingController controller;
  final bool isListening;
  final bool isSending;
  final bool hasApiKey;
  final bool isEngineConnected;
  final String micLocale;
  final VoidCallback? onToggleMicLocale;
  final String? lastFailedPrompt;
  final VoidCallback onToggleMic;
  final VoidCallback onSend;
  final VoidCallback? onRetryLast;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: HexColor(neutral40))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (lastFailedPrompt != null && onRetryLast != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded,
                      size: 15, color: Colors.orange.shade800),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isEngineConnected
                          ? 'Réponse hors-ligne — réessayer avec MYTOEFL AI Engine ?'
                          : 'Réponse hors-ligne — réessayer avec Gemini ?',
                      style: TextStyle(
                          fontSize: 11.5, color: Colors.orange.shade900),
                    ),
                  ),
                  TextButton(
                    onPressed: isSending ? null : onRetryLast,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28),
                    ),
                    child: const Text('Réessayer',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (onToggleMicLocale != null)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onToggleMicLocale,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    decoration: BoxDecoration(
                      color: HexColor(mariner50),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: HexColor(mariner200)),
                    ),
                    child: Text(
                      micLocale.startsWith('fr') ? 'FR' : 'EN',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        color: HexColor(mariner900),
                      ),
                    ),
                  ),
                ),
              IconButton(
                tooltip:
                    'Dicter un message (${micLocale.startsWith("fr") ? "Français" : "Anglais"})',
                onPressed: onToggleMic,
                icon: Icon(
                  isListening ? LucideIcons.circleStop : LucideIcons.mic,
                  color: isListening ? Colors.red : primary,
                  size: 22,
                ),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  decoration: InputDecoration(
                    hintText: isListening
                        ? 'Parle en anglais ou en français…'
                        : 'Ask your TOEFL coach anything…',
                    hintStyle:
                        TextStyle(fontSize: 13.5, color: HexColor(neutral50)),
                    filled: true,
                    fillColor: HexColor(neutral20),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CircleAvatar(
                radius: 20,
                backgroundColor: isSending ? HexColor(neutral40) : primary,
                child: IconButton(
                  icon: const Icon(LucideIcons.arrowUp,
                      color: Colors.white, size: 19),
                  onPressed: isSending ? null : onSend,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${isEngineConnected ? "MYTOEFL AI Engine connecté" : (hasApiKey ? "Coach intelligent hybride" : "Mode hors-ligne local")} · Le Coach peut faire des erreurs. Vérifiez les informations importantes.',
            style: TextStyle(fontSize: 10, color: HexColor(neutral50)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
