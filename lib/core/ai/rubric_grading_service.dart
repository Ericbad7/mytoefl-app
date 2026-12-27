import 'dart:convert';

import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/audio/speaking_recorder_service.dart';
import 'package:toefl/core/local/local_models.dart';

class AnalyticalCriterion {
  final String labelFr;
  final double band; // 1.0..6.0
  final String noteFr;

  const AnalyticalCriterion({
    required this.labelFr,
    required this.band,
    required this.noteFr,
  });
}

class AnalyticalRubricReport {
  final double overallBand;
  final bool isOnline;
  final bool acousticEvaluated;
  final List<AnalyticalCriterion> criteria;
  final List<String> corrections;
  final String nextStepFr;
  final String summaryFr;
  final String? heardTranscript;

  const AnalyticalRubricReport({
    required this.overallBand,
    required this.isOnline,
    required this.acousticEvaluated,
    required this.criteria,
    required this.corrections,
    required this.nextStepFr,
    required this.summaryFr,
    this.heardTranscript,
  });
}

/// Phase 3: Calibrated 4-Criteria Analytical Grading for Speaking (Multimodal Audio)
/// and Writing (TOEFL iBT 2026 1.0..6.0 pedagogical estimate, non-official ETS).
class RubricGradingService {
  RubricGradingService._();
  static final RubricGradingService instance = RubricGradingService._();

  /// Evaluates Speaking using genuine `.m4a` recordings sent to Gemini Multimodal Audio
  /// whenever online + audio clips exist; falls back transparently to acoustic/text
  /// local rubric when offline.
  Future<AnalyticalRubricReport> gradeSpeaking({
    required String topic,
    required List<String> questions,
    required List<String> transcripts,
    required List<SpeakingRecordingClip?> audioClips,
  }) async {
    final encodedAudio = <String>[];
    double totalSeconds = 0.0;
    double sumSpeechRatio = 0.0;
    int validClips = 0;
    int totalLongPauses = 0;

    for (final clip in audioClips) {
      if (clip != null && clip.hasValidAudio) {
        final b64 = await clip.toBase64();
        if (b64 != null) {
          encodedAudio.add(b64);
          totalSeconds += clip.durationSeconds;
          sumSpeechRatio += clip.activeSpeechRatio;
          totalLongPauses += clip.longPauseCount;
          validClips++;
        }
      }
    }

    final avgSpeechRatio = validClips == 0 ? 0.0 : sumSpeechRatio / validClips;
    final qaBuf = StringBuffer();
    int totalWords = 0;
    for (int i = 0; i < questions.length; i++) {
      final ans = i < transcripts.length ? transcripts[i].trim() : '';
      totalWords += ans.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
      qaBuf
        ..writeln('Q${i + 1}: ${questions[i]}')
        ..writeln('Transcription locale Q${i + 1}: ${ans.isEmpty ? "(audio uniquement)" : ans}');
    }

    final hasAudio = encodedAudio.isNotEmpty;
    final prompt = '''
Tu es un examinateur pédagogique TOEFL iBT 2026 (estimation pédagogique MYTOEFL, non officielle ETS).
Évalue cet entretien "Take an Interview" (sujet : $topic) sur l'échelle 1.0 à 6.0 (incréments de 0.5).
${hasAudio ? 'DES ENREGISTREMENTS AUDIO RÉELS (.m4a) SONT JOINTS DANS L\'ORDRE DES QUESTIONS : écoute-les attentivement pour évaluer la PRONONCIATION réelle (sons TH, H, voyelles, -ed), l\'accent tonique, l\'intonation, les hésitations et le débit.' : 'Aucun audio fourni : évalue uniquement le texte transcrit et précise que la prononciation acoustique n\'a pas pu être évaluée.'}

Métriques acoustiques mesurées : durée totale ${totalSeconds.toStringAsFixed(1)}s, parole active ${(avgSpeechRatio * 100).round()} %, pauses longues (>=1.2s) : $totalLongPauses.

Questions & transcriptions :
${qaBuf.toString()}

Retourne UNIQUEMENT un objet JSON valide (sans markdown) de ce format exact :
{
  "overall_band": 4.0,
  "heard_transcript": "Courte synthèse de ce qui a été entendu",
  "summary_fr": "Bilan concis et bienveillant en français (2 phrases).",
  "criteria": [
    {"label_fr": "Prononciation & Prosodie", "band": 4.0, "note_fr": "Observation précise sur les sons / rythme / clarté"},
    {"label_fr": "Fluidité & Débit", "band": 4.0, "note_fr": "Observation sur les pauses, hésitations et enchaînement"},
    {"label_fr": "Grammaire & Vocabulaire", "band": 4.0, "note_fr": "Précision grammaticale et variété lexicale"},
    {"label_fr": "Développement des idées", "band": 4.0, "note_fr": "Réponse directe + raisons + exemples concrets"}
  ],
  "corrections": [
    "Ta formulation → Version naturelle C1 (pourquoi)",
    "Ta formulation 2 → Version naturelle C1 (pourquoi)"
  ],
  "next_step_fr": "1 action concrète à travailler dès demain pour progresser de +0,5."
}
''';

    final raw = await AiCoachService.instance.generateMultimodalAudioText(
      prompt: prompt,
      base64AudioClips: encodedAudio,
      mimeType: 'audio/mp4',
      maxOutputTokens: 1600,
      temperature: 0.25,
    );

    if (raw != null) {
      final parsed = parseRubricJson(
        raw,
        isOnline: true,
        acousticEvaluated: hasAudio,
      );
      if (parsed != null) return parsed;
    }

    return _offlineSpeakingFallback(
      totalWords: totalWords,
      questionCount: questions.length,
      totalSeconds: totalSeconds,
      avgSpeechRatio: avgSpeechRatio,
      longPauses: totalLongPauses,
      hasAudio: hasAudio,
    );
  }

  /// Evaluates TOEFL iBT 2026 Writing (Email or Academic Discussion) on 4 explicit
  /// analytical criteria (1.0..6.0).
  Future<AnalyticalRubricReport> gradeWriting({
    required String taskName,
    required String title,
    required String promptContext,
    required String userText,
    required int minWords,
  }) async {
    final words = userText
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();

    final prompt = '''
Tu es un correcteur pédagogique TOEFL iBT 2026 (estimation pédagogique MYTOEFL, non officielle ETS).
Évalue cette production Writing ($taskName — "$title") sur 4 critères de 1.0 à 6.0 (incréments de 0.5).

CONSIGNE :
$promptContext

RÉPONSE DE L'ÉLÈVE (${words.length} mots, objectif $minWords+) :
$userText

Retourne UNIQUEMENT un objet JSON valide (sans markdown) de ce format exact :
{
  "overall_band": 4.0,
  "summary_fr": "Bilan clair en français (2 phrases) précisant les points forts et le principal levier.",
  "criteria": [
    {"label_fr": "Complétude de la tâche", "band": 4.0, "note_fr": "Respect de tous les points de la consigne et du registre"},
    {"label_fr": "Organisation & Cohérence", "band": 4.0, "note_fr": "Paragraphes, progression logique et connecteurs"},
    {"label_fr": "Précision grammaticale", "band": 4.0, "note_fr": "Temps verbaux, syntaxe, pièges francophones"},
    {"label_fr": "Richesse lexicale", "band": 4.0, "note_fr": "Précision du vocabulaire académique ou professionnel"}
  ],
  "corrections": [
    "Ta phrase → Version naturelle C1 (pourquoi)",
    "Ta phrase 2 → Version naturelle C1 (pourquoi)"
  ],
  "next_step_fr": "1 conseil actionnable pour passer au palier supérieur (+0,5)."
}
''';

    final raw = await AiCoachService.instance.generateStructuredText(
      prompt,
      maxOutputTokens: 1600,
      temperature: 0.25,
    );

    if (raw != null) {
      final parsed = parseRubricJson(
        raw,
        isOnline: true,
        acousticEvaluated: false,
      );
      if (parsed != null) return parsed;
    }

    return _offlineWritingFallback(userText, words.length, minWords);
  }

  /// Pure JSON parser (unit-testable) turning LLM JSON into an AnalyticalRubricReport.
  static AnalyticalRubricReport? parseRubricJson(
    String raw, {
    required bool isOnline,
    required bool acousticEvaluated,
  }) {
    try {
      final cleaned = raw
          .trim()
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
      final s = cleaned.indexOf('{');
      final e = cleaned.lastIndexOf('}');
      if (s == -1 || e <= s) return null;
      final decoded = json.decode(cleaned.substring(s, e + 1));
      if (decoded is! Map<String, dynamic>) return null;

      final rawCriteria = decoded['criteria'];
      final criteria = <AnalyticalCriterion>[];
      if (rawCriteria is List) {
        for (final item in rawCriteria) {
          if (item is Map) {
            final label = (item['label_fr'] as String?)?.trim() ?? '';
            final note = (item['note_fr'] as String?)?.trim() ?? '';
            final b = (item['band'] as num?)?.toDouble() ?? 3.5;
            if (label.isNotEmpty) {
              criteria.add(AnalyticalCriterion(
                labelFr: label,
                band: ToeflScoreScale.roundToHalf(b.clamp(1.0, 6.0)),
                noteFr: note,
              ));
            }
          }
        }
      }
      if (criteria.isEmpty) return null;

      final avgBand = criteria.map((c) => c.band).reduce((a, b) => a + b) /
          criteria.length;
      final rawOverall =
          (decoded['overall_band'] as num?)?.toDouble() ?? avgBand;
      final overall = ToeflScoreScale.roundToHalf(rawOverall.clamp(1.0, 6.0));

      final corrections = (decoded['corrections'] as List? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();

      return AnalyticalRubricReport(
        overallBand: overall,
        isOnline: isOnline,
        acousticEvaluated: acousticEvaluated,
        criteria: criteria,
        corrections: corrections,
        summaryFr: (decoded['summary_fr'] as String?)?.trim() ??
            'Évaluation analytique terminée.',
        nextStepFr: (decoded['next_step_fr'] as String?)?.trim() ??
            'Continue la pratique régulière pour consolider ton niveau.',
        heardTranscript: (decoded['heard_transcript'] as String?)?.trim(),
      );
    } catch (_) {
      return null;
    }
  }

  AnalyticalRubricReport _offlineSpeakingFallback({
    required int totalWords,
    required int questionCount,
    required double totalSeconds,
    required double avgSpeechRatio,
    required int longPauses,
    required bool hasAudio,
  }) {
    final avgWords = questionCount == 0 ? 0.0 : totalWords / questionCount;
    double fluency = 2.5;
    if (avgSpeechRatio >= 0.45 && longPauses <= 2) fluency += 1.0;
    if (avgWords >= 28 || totalSeconds >= questionCount * 18) fluency += 0.5;
    fluency = ToeflScoreScale.roundToHalf(fluency.clamp(1.5, 5.0));

    double dev = 2.5;
    if (avgWords >= 20) dev += 0.5;
    if (avgWords >= 40) dev += 1.0;
    dev = ToeflScoreScale.roundToHalf(dev.clamp(1.5, 5.0));

    final delivery = ToeflScoreScale.roundToHalf((fluency - 0.5).clamp(1.5, 4.5));
    final overall = ToeflScoreScale.roundToHalf((delivery + fluency + dev + dev) / 4.0);

    return AnalyticalRubricReport(
      overallBand: overall,
      isOnline: false,
      acousticEvaluated: false,
      summaryFr: hasAudio
          ? 'Estimation locale hors-ligne (audio enregistré et réécoutable). Configure ta clé Gemini dans Coach IA pour activer l\'analyse acoustique complète de ta prononciation.'
          : 'Estimation locale hors-ligne sur texte uniquement. Enregistre ta voix avec une clé Gemini active pour évaluer prononciation et intonation.',
      criteria: [
        AnalyticalCriterion(
          labelFr: 'Prononciation & Prosodie',
          band: delivery,
          noteFr:
              'Non mesurable acoustiquement hors-ligne (réécoute ton audio pour vérifier TH, H et rythme).',
        ),
        AnalyticalCriterion(
          labelFr: 'Fluidité & Débit',
          band: fluency,
          noteFr: hasAudio
              ? 'Parole active ${(avgSpeechRatio * 100).round()} % · $longPauses pause(s) longue(s) (>= 1,2s).'
              : 'Moyenne de ${avgWords.round()} mots par question.',
        ),
        AnalyticalCriterion(
          labelFr: 'Grammaire & Vocabulaire',
          band: dev,
          noteFr: 'Vérifie l\'accord des temps et varie tes connecteurs oraux.',
        ),
        AnalyticalCriterion(
          labelFr: 'Développement des idées',
          band: dev,
          noteFr: 'Applique la structure P-R-E : Point direct → Raison → Exemple concret.',
        ),
      ],
      corrections: const [
        'Utilise des transitions naturelles : "Personally,...", "For instance,...", "On top of that,..."',
      ],
      nextStepFr:
          'Réécoute ton enregistrement et répète une réponse en visant moins de pauses longues.',
    );
  }

  AnalyticalRubricReport _offlineWritingFallback(
    String text,
    int wordCount,
    int minWords,
  ) {
    final lower = text.toLowerCase();
    double task = wordCount >= minWords ? 4.0 : (wordCount >= minWords * 0.6 ? 3.0 : 2.0);
    const connectors = [
      'however', 'furthermore', 'moreover', 'therefore',
      'consequently', 'although', 'despite', 'for instance', 'for example',
    ];
    final connHits = connectors.where((c) => lower.contains(c)).length;
    double org = (2.5 + connHits * 0.5).clamp(2.0, 5.0);

    final trapHits = RegExp(
      r'\b(informations|advices|i am agree|depend of|despite of|since \d+ (years|months|weeks))\b',
    ).allMatches(lower).length;
    double gram = (4.0 - trapHits * 0.5).clamp(2.0, 4.5);

    final uniqueWords = lower
        .split(RegExp(r'[^a-z]+'))
        .where((w) => w.length >= 4)
        .toSet()
        .length;
    double vocab = uniqueWords >= 35 ? 4.0 : (uniqueWords >= 20 ? 3.5 : 2.5);

    final overall = ToeflScoreScale.roundToHalf((task + org + gram + vocab) / 4.0);
    return AnalyticalRubricReport(
      overallBand: overall,
      isOnline: false,
      acousticEvaluated: false,
      summaryFr:
          'Estimation locale hors-ligne ($wordCount mots). Ajoute ta clé Gemini pour une correction grammaticale détaillée phrase par phrase.',
      criteria: [
        AnalyticalCriterion(
          labelFr: 'Complétude de la tâche',
          band: ToeflScoreScale.roundToHalf(task),
          noteFr: wordCount >= minWords
              ? 'Longueur attendue atteinte ($wordCount / $minWords+ mots).'
              : 'Texte un peu court ($wordCount / $minWords+ mots recommandés).',
        ),
        AnalyticalCriterion(
          labelFr: 'Organisation & Cohérence',
          band: ToeflScoreScale.roundToHalf(org),
          noteFr: '$connHits connecteur(s) académique(s) détecté(s).',
        ),
        AnalyticalCriterion(
          labelFr: 'Précision grammaticale',
          band: ToeflScoreScale.roundToHalf(gram),
          noteFr: trapHits == 0
              ? 'Aucun piège francophone classique détecté.'
              : '$trapHits piège(s) francophone(s) classique(s) repéré(s).',
        ),
        AnalyticalCriterion(
          labelFr: 'Richesse lexicale',
          band: ToeflScoreScale.roundToHalf(vocab),
          noteFr: '$uniqueWords mots distincts de 4+ lettres utilisés.',
        ),
      ],
      corrections: trapHits > 0
          ? const [
              'Relis les pièges classiques : pas de -s à information/advice, "I agree" (sans am), "depend on", "despite" (sans of).',
            ]
          : const [
              'Ajoute une structure C1 (ex. "Although...", "Not only did..., but...") pour viser 5/6.',
            ],
      nextStepFr:
          'Vérifie chaque point de la checklist ci-dessus puis relis tes temps verbaux.',
    );
  }
}
