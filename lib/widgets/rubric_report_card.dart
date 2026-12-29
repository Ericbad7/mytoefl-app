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
    this.onRetryAudio,
  });

  final String skillLabel;
  final AnalyticalRubricReport report;
  final VoidCallback? onRetryAudio;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final isSpeaking = skillLabel.toLowerCase().contains('speaking');
    final isSpeakingNoAudio = isSpeaking && !report.acousticEvaluated;
    final isWritingNoLlm = !isSpeaking && !report.isOnline && !report.hasOverallBand;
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
                      report.hasOverallBand
                          ? 'Estimation $skillLabel : ${ToeflScoreScale.formatBand(report.overallBand!)}/6 (${ToeflScoreScale.cefrForBand(report.overallBand!)})'
                          : 'Score $skillLabel /6 : non estimable',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w900,
                        color: HexColor(mariner900),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      report.hasOverallBand
                          ? 'Estimation pédagogique MYTOEFL — non officielle ETS'
                          : (isSpeaking
                              ? 'Aucune note /6 fiable sans analyse vocale IA'
                              : 'Aucune note /6 fiable hors-ligne (sans LLM)'),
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
                      : (report.isOnline
                          ? '🟢 IA texte'
                          : (isSpeaking ? '📡 Sans audio IA' : '📡 Hors-ligne')),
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
          if (isSpeakingNoAudio) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFFB300), width: 1.3),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          color: Color(0xFFE65100), size: 20),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Aucune analyse audio effectuée',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFE65100),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    report.audioConsentDeclined
                        ? 'Vous avez choisi de ne pas envoyer votre voix. Votre prononciation, votre accent et votre intonation n\'ont pas été évalués.'
                        : 'Le serveur Render ou la connexion IA n\'a pas pu analyser votre enregistrement. Votre prononciation, votre accent et votre intonation n\'ont pas été évalués.',
                    style: const TextStyle(
                      fontSize: 12.2,
                      height: 1.4,
                      color: Color(0xFF5D4037),
                    ),
                  ),
                  if (onRetryAudio != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFE65100),
                          side: const BorderSide(color: Color(0xFFFFB300)),
                        ),
                        onPressed: onRetryAudio,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text(
                          'Réessayer l\'envoi audio',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (isWritingNoLlm) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFFB300), width: 1.3),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          color: Color(0xFFE65100), size: 20),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Aucune note /6 hors-ligne',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFE65100),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Sans modèle IA connecté, seuls des indicateurs bruts (nombre de mots, connecteurs, pièges classiques) sont affichés. La pertinence au sujet et la qualité rédactionnelle ne sont pas notées hors-ligne.',
                    style: TextStyle(
                      fontSize: 12.2,
                      height: 1.4,
                      color: Color(0xFF5D4037),
                    ),
                  ),
                ],
              ),
            ),
          ],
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
            final isEval = c.evaluated && c.band != null;
            final pct = isEval ? (c.band! / 6.0).clamp(0.0, 1.0) : 0.0;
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
                        isEval
                            ? '${ToeflScoreScale.formatBand(c.band!)}/6'
                            : (isSpeaking
                                ? 'Non évalué (pas d\'audio IA)'
                                : 'Non évalué (hors-ligne)'),
                        style: TextStyle(
                          fontSize: isEval ? 13 : 11.5,
                          fontWeight: FontWeight.w900,
                          color: isEval ? primary : const Color(0xFFE65100),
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
                      backgroundColor:
                          isEval ? HexColor(mariner100) : HexColor(neutral20),
                      valueColor: AlwaysStoppedAnimation(
                        isEval ? primary : HexColor(neutral50),
                      ),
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
