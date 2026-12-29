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
    this.isOffline = false,
  });

  final Map<String, dynamic> data;
  final bool isOffline;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final title = (data['title'] as String?) ?? 'Estimation TOEFL 2026';
    final rawBandNum = (data['estimated_band'] ?? data['band']) as num?;
    final band = rawBandNum != null
        ? ToeflScoreScale.roundToHalf(rawBandNum.toDouble())
        : null;
    final offline =
        isOffline || data['is_offline'] == true || data['is_online'] == false;
    final rubric = data['rubric'] is Map
        ? (data['rubric'] as Map).map((k, v) => MapEntry(k.toString(), v))
        : const <String, dynamic>{};
    final summaryFr = ((data['summary_fr'] as String?)?.trim().isNotEmpty == true)
        ? (data['summary_fr'] as String).trim()
        : ((rubric['feedback_fr'] as String?)?.trim() ?? '');
    final rawTips = (data['tips'] is List && (data['tips'] as List).isNotEmpty)
        ? (data['tips'] as List)
        : (rubric['improvements'] is List
            ? rubric['improvements'] as List
            : const []);
    final tips = rawTips.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: HexColor(mariner50),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: offline ? const Color(0xFFFFB74D) : HexColor(mariner200),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (offline) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFFB74D)),
              ),
              child: const Text(
                '📡 Mode hors-ligne — estimation IA indisponible',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFE65100),
                ),
              ),
            ),
          ],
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
                  color: band != null ? primary : const Color(0xFFEF6C00),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  band != null
                      ? '${ToeflScoreScale.formatBand(band)}/6 · ${ToeflScoreScale.cefrForBand(band)}'
                      : 'Non estimable',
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
