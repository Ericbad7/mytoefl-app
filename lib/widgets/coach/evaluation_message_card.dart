import 'package:flutter/material.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Phase 4: Structured Evaluation card rendered inside MYTOEFL Coach chat
/// when the AI returns `{"type": "evaluation", ...}`.
class EvaluationMessageCard extends StatelessWidget {
  const EvaluationMessageCard({
    super.key,
    required this.data,
  });

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final title = (data['title'] as String?) ?? 'Estimation TOEFL 2026';
    final rawBand = (data['band'] as num?)?.toDouble() ?? 3.5;
    final band = ToeflScoreScale.roundToHalf(rawBand);
    final summaryFr = (data['summary_fr'] as String?) ?? '';
    final tips = (data['tips'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: HexColor(mariner50),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: HexColor(mariner200)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        color: HexColor(mariner900),
                      ),
                    ),
                    Text(
                      'Estimation pédagogique MYTOEFL — non officielle ETS',
                      style: TextStyle(fontSize: 10.5, color: HexColor(neutral60)),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${ToeflScoreScale.formatBand(band)}/6 · ${ToeflScoreScale.cefrForBand(band)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
          if (summaryFr.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              summaryFr,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: HexColor(neutral90),
              ),
            ),
          ],
          if (tips.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...tips.map(
              (t) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• $t',
                  style: TextStyle(fontSize: 12.5, color: HexColor(neutral70)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
