import 'dart:convert';

import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/audio/speaking_recorder_service.dart';
import 'package:toefl/core/local/local_models.dart';

class AnalyticalCriterion {
  final String labelFr;
  final double? band; // 1.0..6.0, or null when not evaluated
  final bool evaluated;
  final String noteFr;

  const AnalyticalCriterion({
    required this.labelFr,
    required this.band,
    this.evaluated = true,
    required this.noteFr,
  });
}

class AnalyticalRubricReport {
  final double? overallBand; // null when score /6 cannot be honestly estimated
  final bool isOnline;
  final bool acousticEvaluated;
  final bool audioConsentDeclined;
  final List<AnalyticalCriterion> criteria;
  final List<String> corrections;
  final String nextStepFr;
  final String summaryFr;
  final String? heardTranscript;

  const AnalyticalRubricReport({
    required this.overallBand,
    required this.isOnline,
    required this.acousticEvaluated,
    this.audioConsentDeclined = false,
    required this.criteria,
    required this.corrections,
    required this.nextStepFr,
    required this.summaryFr,
    this.heardTranscript,
  });

  bool get hasOverallBand => overallBand != null;
}

/// Phase 3: Calibrated 4-Criteria Analytical Grading for Speaking (Multimodal Audio)
/// and Writing (TOEFL iBT 2026 1.0..6.0 pedagogical estimate, non-official ETS).
class RubricGradingService {
  RubricGradingService._();
  static final RubricGradingService instance = RubricGradingService._();

  /// Evaluates Speaking using genuine `.m4a` recordings sent to MYTOEFL AI ENGINE
  /// (Render) or local Gemini Multimodal Audio whenever online + consented + audio clips exist;
  /// falls back transparently without fabricating a pronunciation score when offline or refused.
  Future<AnalyticalRubricReport> gradeSpeaking({
    required String topic,
    required List<String> questions,
    required List<String> transcripts,
    required List<SpeakingRecordingClip?> audioClips,
    bool allowAudioUpload = true,
    void Function(String status)? onStatus,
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
    if (hasAudio && !allowAudioUpload) {
      return buildOfflineSpeakingFallback(
        totalWords: totalWords,
        questionCount: questions.length,
        totalSeconds: totalSeconds,
        avgSpeechRatio: avgSpeechRatio,
        longPauses: totalLongPauses,
        hasAudio: true,
        audioConsentDeclined: true,
      );
    }

    final prompt = '''
Tu es un examinateur pédagogique TOEFL iBT 2026 (estimation pédagogique MYTOEFL, non officielle ETS).
Évalue cet entretien "Take an Interview" (sujet : $topic) sur l'échelle 1.0 à 6.0 (incréments de 0.5).
${hasAudio ? 'DES ENREGISTREMENTS AUDIO RÉELS (.m4a) SONT JOINTS DANS L\'ORDRE DES QUESTIONS : écoute-les attentivement pour évaluer la PRONONCIATION réelle (sons TH, H, voyelles, -ed), l\'accent tonique, l\'intonation, les hésitations et le débit.' : 'Aucun audio fourni : évalue uniquement le texte transcrit et précise que la prononciation acoustique n\'a pas pu être évaluée.'}

Métriques acoustiques mesurées : durée totale ${totalSeconds.toStringAsFixed(1)}s, parole active ${(avgSpeechRatio * 100).round()} %, pauses longues (>=1.2s) : $totalLongPauses.

Questions & transcriptions :
${qaBuf.toString()}

Retourne UNIQUEMENT un objet JSON valide (sans markdown, sans guillemets doubles " à l'intérieur des valeurs texte : utilise « » ou ') de ce format exact :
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
      maxOutputTokens: 2400,
      temperature: 0.25,
      onStatus: onStatus,
    );

    if (raw != null) {
      final parsed = parseRubricJson(
        raw,
        isOnline: true,
        acousticEvaluated: hasAudio,
      );
      if (parsed != null) return parsed;
    }

    return buildOfflineSpeakingFallback(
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

RÈGLES STRICTES DE NOTATION TOEFL iBT 2026 (À APPLIQUER IMPÉRATIVEMENT) :
1. Hors-sujet : si la réponse ne traite pas réellement le sujet de la consigne (même si l'anglais est excellent ou contient de beaux connecteurs), attribue overall_band = 1.0 et Complétude de la tâche = 1.0.
2. Recopie ou paraphrase de la consigne sans apport personnel : si l'élève recopie des phrases de la consigne ou se contente de résumer/reformuler les propos du professeur ou des autres intervenants SANS prendre position ni apporter d'argument/exemple personnel original, attribue overall_band = 1.0 (ou 1.5 maximum s'il y a un début de reformulation très limité). Ne récompense PAS la grammaire ni le vocabulaire copiés depuis la consigne : plafonne aussi les critères concernés à 1.5 maximum.
3. Réponse mémorisée / template générique passe-partout : si le texte enchaîne des formules générales applicables à n'importe quel débat sans référence précise au sujet ni argument concret, attribue overall_band <= 1.5 (1.0 si aucun ancrage réel).
4. Copie authentique répondant au sujet : si l'élève prend une position claire et ajoute ses propres arguments ou exemples (même en citant brièvement un intervenant de la consigne), évalue normalement sans sévérité excessive selon l'échelle :
   - 5.0–6.0 (C1–C2) : position claire, développement nuancé, exemple concret original, syntaxe variée et quasi sans faute (attribue 5.5–6.0 pour une copie C1 solide).
   - 3.5–4.5 (B1–B2) : répond au sujet avec apport personnel, organisation lisible, erreurs grammaticales simples n'empêchant pas la compréhension.
   - 2.0–3.0 (A2–B1 faible) : développement insuffisant ou erreurs fréquentes gênant la lecture.

CONSIGNE :
$promptContext

RÉPONSE DE L'ÉLÈVE (${words.length} mots, objectif $minWords+) :
$userText

Retourne UNIQUEMENT un objet JSON valide (sans markdown, sans guillemets doubles " à l'intérieur des valeurs texte : utilise « » ou ') de ce format exact :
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
      maxOutputTokens: 2400,
      temperature: 0.0,
    );

    if (raw != null) {
      final parsed = parseRubricJson(
        raw,
        isOnline: true,
        acousticEvaluated: false,
      );
      if (parsed != null) return parsed;
    }

    return buildOfflineWritingFallback(userText, words.length, minWords);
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

      final evaluatedBands =
          criteria.where((c) => c.evaluated && c.band != null).map((c) => c.band!).toList();
      final avgBand = evaluatedBands.isEmpty
          ? 3.5
          : evaluatedBands.reduce((a, b) => a + b) / evaluatedBands.length;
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

  /// Pure helper (unit-testable): honest offline Speaking report.
  /// NEVER invents a Pronunciation /6 score when no acoustic AI analysis occurred,
  /// and returns `overallBand = null` ("score non estimable") when audio was not
  /// analyzed and no text transcript exists.
  static AnalyticalRubricReport buildOfflineSpeakingFallback({
    required int totalWords,
    required int questionCount,
    required double totalSeconds,
    required double avgSpeechRatio,
    required int longPauses,
    required bool hasAudio,
    bool audioConsentDeclined = false,
  }) {
    final avgWords = questionCount == 0 ? 0.0 : totalWords / questionCount;
    final bool hasText = totalWords > 0;

    double? fluencyBand;
    if (hasText) {
      double fluency = 2.5;
      if (avgSpeechRatio >= 0.45 && longPauses <= 2) fluency += 1.0;
      if (avgWords >= 28 || totalSeconds >= questionCount * 18) fluency += 0.5;
      fluencyBand = ToeflScoreScale.roundToHalf(fluency.clamp(1.5, 5.0));
    }

    double? devBand;
    if (hasText) {
      double dev = 2.5;
      if (avgWords >= 20) dev += 0.5;
      if (avgWords >= 40) dev += 1.0;
      devBand = ToeflScoreScale.roundToHalf(dev.clamp(1.5, 5.0));
    }

    // Without acoustic AI analysis and without text transcript, a /6 band cannot
    // be honestly estimated (only raw acoustic timing/pause telemetry is known).
    final double? overall = hasText && fluencyBand != null && devBand != null
        ? ToeflScoreScale.roundToHalf((fluencyBand + devBand + devBand) / 3.0)
        : null;

    final String summary = audioConsentDeclined
        ? 'Envoi audio refusé : tes enregistrements restent 100 % sur ton téléphone. Aucune analyse vocale n\'a été effectuée (prononciation et score /6 non évalués).'
        : (hasAudio
            ? 'Aucune analyse audio n\'a pu être effectuée (serveur Render ou clé Gemini indisponible). Tes enregistrements restent réécoutables en local, mais aucun score /6 fiable n\'est calculé sans écoute IA.'
            : 'Estimation partielle hors-ligne sur texte uniquement. Enregistre ta voix et autorise l\'envoi pour évaluer ta prononciation et ton intonation.');

    return AnalyticalRubricReport(
      overallBand: overall,
      isOnline: false,
      acousticEvaluated: false,
      audioConsentDeclined: audioConsentDeclined,
      summaryFr: summary,
      criteria: [
        const AnalyticalCriterion(
          labelFr: 'Prononciation & Prosodie',
          band: null,
          evaluated: false,
          noteFr:
              'Aucune analyse audio effectuée — prononciation, accent et intonation non évalués.',
        ),
        AnalyticalCriterion(
          labelFr: 'Fluidité & Débit',
          band: fluencyBand,
          evaluated: fluencyBand != null,
          noteFr: hasAudio
              ? 'Mesure locale uniquement : ${totalSeconds.toStringAsFixed(0)} s enregistrées · parole active ${(avgSpeechRatio * 100).round()} % · $longPauses pause(s) longue(s) (>= 1,2s).'
              : 'Moyenne de ${avgWords.round()} mots saisis par question.',
        ),
        AnalyticalCriterion(
          labelFr: 'Grammaire & Vocabulaire',
          band: devBand,
          evaluated: devBand != null,
          noteFr: hasText
              ? 'Estimation locale basique sur le texte saisi (non vérifiée par IA).'
              : 'Non évalué sans analyse audio ou transcription.',
        ),
        AnalyticalCriterion(
          labelFr: 'Développement des idées',
          band: devBand,
          evaluated: devBand != null,
          noteFr: hasText
              ? 'Applique la structure P-R-E : Point direct → Raison → Exemple concret.'
              : 'Non évalué sans analyse audio ou transcription.',
        ),
      ],
      corrections: const [
        'Utilise des transitions naturelles : "Personally,...", "For instance,...", "On top of that,..."',
      ],
      nextStepFr: audioConsentDeclined
          ? 'Réécoute tes clips localement, ou accepte l\'envoi audio pour obtenir un diagnostic de prononciation.'
          : 'Réessaie l\'envoi audio une fois la connexion rétablie (Render peut mettre jusqu\'à 50 s à se réveiller).',
    );
  }

  /// Pure helper (unit-testable): honest offline Writing fallback.
  /// NEVER fabricates a /6 band without an LLM because local heuristics cannot
  /// detect off-topic answers, copied prompts, or memorized generic templates.
  static AnalyticalRubricReport buildOfflineWritingFallback(
    String text,
    int wordCount,
    int minWords,
  ) {
    final lower = text.toLowerCase();
    const connectors = [
      'however', 'furthermore', 'moreover', 'therefore',
      'consequently', 'although', 'despite', 'for instance', 'for example',
    ];
    final connHits = connectors.where((c) => lower.contains(c)).length;

    final trapHits = RegExp(
      r'\b(informations|advices|i am agree|depend of|despite of|since \d+ (years|months|weeks))\b',
    ).allMatches(lower).length;

    final uniqueWords = lower
        .split(RegExp(r'[^a-z]+'))
        .where((w) => w.length >= 4)
        .toSet()
        .length;

    return AnalyticalRubricReport(
      overallBand: null,
      isOnline: false,
      acousticEvaluated: false,
      summaryFr:
          'Mode hors-ligne sans IA ($wordCount mots) : aucune note /6 n\'est attribuée car la vérification locale ne peut évaluer ni la pertinence au sujet ni l\'originalité. Connecte le serveur Render ou une clé Gemini pour obtenir une estimation /6.',
      criteria: [
        AnalyticalCriterion(
          labelFr: 'Complétude de la tâche',
          band: null,
          evaluated: false,
          noteFr: wordCount >= minWords
              ? 'Indicateur brut uniquement : $wordCount / $minWords+ mots atteints (pertinence au sujet non vérifiable hors-ligne).'
              : 'Indicateur brut uniquement : $wordCount / $minWords+ mots recommandés (pertinence au sujet non vérifiable hors-ligne).',
        ),
        AnalyticalCriterion(
          labelFr: 'Organisation & Cohérence',
          band: null,
          evaluated: false,
          noteFr:
              'Indicateur brut uniquement : $connHits connecteur(s) repéré(s) (logique réelle non évaluée hors-ligne).',
        ),
        AnalyticalCriterion(
          labelFr: 'Précision grammaticale',
          band: null,
          evaluated: false,
          noteFr: trapHits == 0
              ? 'Indicateur brut uniquement : 0 piège regex classique détecté (grammaire complète non vérifiée hors-ligne).'
              : '$trapHits piège(s) francophone(s) classique(s) repéré(s) localement.',
        ),
        AnalyticalCriterion(
          labelFr: 'Richesse lexicale',
          band: null,
          evaluated: false,
          noteFr:
              'Indicateur brut uniquement : $uniqueWords mots distincts de 4+ lettres utilisés.',
        ),
      ],
      corrections: trapHits > 0
          ? const [
              'Relis les pièges classiques détectés : pas de -s à information/advice, "I agree" (sans am), "depend on", "despite" (sans of).',
            ]
          : const [
              'Vérifie manuellement chaque point de la consigne puis relance l\'évaluation en ligne dès que possible.',
            ],
      nextStepFr:
          'Utilise la checklist de la consigne pour t\'auto-relire, ou connecte le moteur IA pour une correction détaillée.',
    );
  }
}
