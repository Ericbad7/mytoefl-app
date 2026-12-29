import 'package:flutter/material.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Phase 4: Structured Correction card rendered inside MYTOEFL Coach chat
/// when the AI returns `{"type": "correction", ...}`.
class CorrectionMessageCard extends StatelessWidget {
  const CorrectionMessageCard({
    super.key,
    required this.data,
    required this.onSpeakText,
    this.isOffline = false,
  });

  final Map<String, dynamic> data;
  final void Function(String text, {String? forceLanguage}) onSpeakText;
  final bool isOffline;

  @override
  Widget build(BuildContext context) {
    final title = (data['title'] as String?) ?? 'Correction détaillée';
    final original = (data['original'] as String?) ?? '';
    final corrected = (data['corrected'] as String?) ?? '';
    final explanationFr = (data['explanation_fr'] as String?) ?? '';

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBF2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFE082)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_fix_high_rounded,
                  size: 18, color: Color(0xFFE65100)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: HexColor(neutral90),
                  ),
                ),
              ),
              if (isOffline || data['is_offline'] == true) ...[
                Container(
                  margin: const EdgeInsets.only(right: 6),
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
              if (corrected.isNotEmpty)
                IconButton(
                  tooltip: 'Écouter la version naturelle',
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(4),
                  icon: Icon(Icons.volume_up_rounded,
                      color: HexColor(mariner700), size: 20),
                  onPressed: () =>
                      onSpeakText(corrected, forceLanguage: 'en-US'),
                ),
            ],
          ),
          if (original.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFEBEE),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '❌ $original',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.red.shade900,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
          ],
          if (corrected.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '✅ $corrected',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1B5E20),
                ),
              ),
            ),
          ],
          if (explanationFr.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              explanationFr,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: HexColor(neutral70),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
