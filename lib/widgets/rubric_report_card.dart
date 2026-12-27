import 'package:flutter/material.dart';
import 'package:toefl/core/ai/rubric_grading_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Shared 4-criteria analytical evaluation card for TOEFL iBT 2026 Speaking & Writing.
class RubricReportCard extends StatelessWidget {
  const RubricReportCard({
    super.key,
    required this.skillLabel,
    required this.report,
  });

  final String skillLabel;
  final AnalyticalRubricReport report;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F9FF),
        borderRadius: BorderRadius.circular(18),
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
                      'Estimation $skillLabel : ${ToeflScoreScale.formatBand(report.overallBand)}/6 (${ToeflScoreScale.cefrForBand(report.overallBand)})',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w900,
                        color: HexColor(mariner900),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Estimation pédagogique MYTOEFL — non officielle ETS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: HexColor(neutral60),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: report.acousticEvaluated
                      ? const Color(0xFFE8F5E9)
                      : (report.isOnline
                          ? HexColor(mariner100)
                          : const Color(0xFFFFF3E0)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  report.acousticEvaluated
                      ? '🎙️ Audio IA'
                      : (report.isOnline ? '🟢 Gemini' : '📡 Local'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: report.acousticEvaluated
                        ? const Color(0xFF1B5E20)
                        : HexColor(mariner900),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            report.summaryFr,
            style: TextStyle(
              fontSize: 13.2,
              height: 1.4,
              color: HexColor(neutral90),
            ),
          ),
          if (report.heardTranscript != null &&
              report.heardTranscript!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: HexColor(neutral40)),
              ),
              child: Text(
                '🗣️ Synthèse entendue : ${report.heardTranscript}',
                style: TextStyle(
                  fontSize: 12.2,
                  fontStyle: FontStyle.italic,
                  color: HexColor(neutral70),
                ),
              ),
            ),
          ],
          const Divider(height: 20),
          Text(
            'Grille analytique (4 critères /6)',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 8),
          ...report.criteria.map((c) {
            final pct = (c.band / 6.0).clamp(0.0, 1.0);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          c.labelFr,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${ToeflScoreScale.formatBand(c.band)}/6',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 6,
                      backgroundColor: HexColor(mariner100),
                      valueColor: AlwaysStoppedAnimation(primary),
                    ),
                  ),
                  if (c.noteFr.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      c.noteFr,
                      style: TextStyle(
                        fontSize: 12,
                        color: HexColor(neutral60),
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
          if (report.corrections.isNotEmpty) ...[
            const Divider(height: 16),
            Text(
              'Améliorations clés (→ C1)',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90),
              ),
            ),
            const SizedBox(height: 6),
            ...report.corrections.map(
              (corr) => Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  '• $corr',
                  style: const TextStyle(fontSize: 12.8, height: 1.4),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '🎯 Prochaine étape : ${report.nextStepFr}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1B5E20),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
