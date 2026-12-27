import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class CoachTypingIndicator extends StatelessWidget {
  const CoachTypingIndicator({super.key, this.onCancel});

  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: HexColor(mariner50),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: HexColor(mariner200)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LoadingAnimationWidget.waveDots(
              color: primary,
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'MYTOEFL Coach réfléchit…',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: HexColor(mariner900),
              ),
            ),
            if (onCancel != null) ...[
              const SizedBox(width: 10),
              InkWell(
                onTap: onCancel,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.square,
                          size: 11, color: Colors.red.shade700),
                      const SizedBox(width: 4),
                      Text(
                        'Arrêter',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.red.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
