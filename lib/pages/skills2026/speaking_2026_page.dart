import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/ai/rubric_grading_service.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/audio/speaking_recorder_service.dart';
import 'package:toefl/core/intelligence/exam_variety_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';
import 'package:toefl/widgets/rubric_report_card.dart';

/// Phase 3: TOEFL iBT 2026 Speaking — Take an Interview with GENUINE AAC (.m4a)
/// voice recording, local self-playback, real pause/energy acoustic telemetry,
/// strict exam lock (no typing cheat), and Gemini Multimodal Audio grading on 4 criteria!
class Speaking2026Page extends StatefulWidget {
  const Speaking2026Page({
    super.key,
    this.returnBandOnFinish = false,
    this.strictExamMode = false,
  });

  final bool returnBandOnFinish;
  final bool strictExamMode;

  @override
  State<Speaking2026Page> createState() => _Speaking2026PageState();
}

class _Speaking2026PageState extends State<Speaking2026Page> {
  final NaturalTtsService _tts = NaturalTtsService.instance;
  final SpeakingRecorderService _recorder = SpeakingRecorderService.instance;
  final TextEditingController _notesController = TextEditingController();

  List<Map<String, dynamic>> _interviews = [];
  int _interviewIdx = 0;
  int _qIdx = 0;

  final List<String> _savedNotes = [];
  final List<SpeakingRecordingClip?> _savedClips = [];
  SpeakingRecordingClip? _currentClip;

  late bool _strictMode;
  bool _loading = true;
  bool _recording = false;
  bool _playingSelf = false;
  bool _grading = false;
  String _gradingStatus =
      'Préparation de l\'analyse acoustique & pédagogique…';
  AnalyticalRubricReport? _report;

  Timer? _timer;
  int _secondsLeft = 45;

  @override
  void initState() {
    super.initState();
    _strictMode = widget.strictExamMode || widget.returnBandOnFinish;
    _init();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tts.stop();
    _recorder.stopPlayback();
    if (_recorder.isRecording) {
      _recorder.stopRecording();
    }
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    await _tts.ensureInitialized();
    final raw = await rootBundle.loadString('assets/json/exam_bank_2026.json');
    final map = json.decode(raw) as Map<String, dynamic>;
    final speaking = map['speaking'] as Map<String, dynamic>;
    final harvestedInterviews = await ResourceRepository.instance
        .getHarvestedExamItems('speaking_interview', limit: 20);
    _interviews = [
      ...harvestedInterviews,
      ...List<Map<String, dynamic>>.from(speaking['interviews'] as List),
    ];
    _interviewIdx = await ExamVarietyService.instance.pickVariedStartIndex(
      bucket: 'speaking_interview',
      pool: _interviews,
    );
    if (_interviews.isNotEmpty) {
      await ExamVarietyService.instance.markSeen(
        'speaking_interview',
        [(_interviews[_interviewIdx]['id'] as String?) ?? ''],
      );
    }

    if (!mounted) return;
    setState(() => _loading = false);
  }

  List<String> get _questions =>
      List<String>.from(_interviews[_interviewIdx]['questions'] as List);

  Future<void> _speakQuestion() async {
    await _recorder.stopPlayback();
    await _tts.speak(_questions[_qIdx], forceLanguage: 'en-US');
  }

  Future<void> _toggleRecord() async {
    if (_recording) {
      _timer?.cancel();
      final clip = await _recorder.stopRecording();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _currentClip = clip;
      });
      return;
    }

    await _tts.stop();
    await _recorder.stopPlayback();
    final started = await _recorder.startRecording(prefix: 'toefl_q${_qIdx + 1}');
    if (!mounted) return;
    if (!started) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Permission micro refusée ou micro indisponible — vérifie les paramètres.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _recording = true;
      _playingSelf = false;
      _currentClip = null;
      _secondsLeft = 45;
    });

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted) return;
      if (_secondsLeft > 1) {
        setState(() => _secondsLeft--);
      } else {
        _timer?.cancel();
        final clip = await _recorder.stopRecording();
        if (mounted) {
          setState(() {
            _recording = false;
            _currentClip = clip;
          });
        }
      }
    });
  }

  Future<void> _togglePlaybackOwnVoice() async {
    final clip = _currentClip;
    if (clip == null || !clip.hasValidAudio) return;
    if (_playingSelf) {
      await _recorder.stopPlayback();
      if (mounted) setState(() => _playingSelf = false);
      return;
    }
    setState(() => _playingSelf = true);
    await _recorder.playRecording(
      clip.filePath,
      onComplete: () {
        if (mounted) setState(() => _playingSelf = false);
      },
    );
  }

  Future<void> _saveAndNext() async {
    if (_recording) {
      _timer?.cancel();
      _currentClip = await _recorder.stopRecording();
      if (mounted) setState(() => _recording = false);
    }
    await _recorder.stopPlayback();
    if (mounted) setState(() => _playingSelf = false);

    final hasAudio = _currentClip != null && _currentClip!.hasValidAudio;
    final typedNote = _notesController.text.trim();

    if (_strictMode && !hasAudio) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Mode Examen : enregistre ta réponse au micro avant de continuer.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (!hasAudio && typedNote.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Enregistre ta voix au micro (ou saisis ta réponse en mode Entraînement).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    _savedClips.add(_currentClip);
    _savedNotes.add(typedNote);
    _currentClip = null;
    _notesController.clear();

    if (_qIdx + 1 < _questions.length) {
      setState(() {
        _qIdx++;
        _secondsLeft = 45;
      });
      return;
    }

    await _evaluateInterview();
  }

  Future<bool> _askAudioUploadConsent() async {
    final validClips =
        _savedClips.where((c) => c != null && c.hasValidAudio).cast<SpeakingRecordingClip>().toList();
    if (validClips.isEmpty) return false;
    final totalBytes =
        validClips.fold<int>(0, (sum, c) => sum + c.sizeBytes);
    final kb = (totalBytes / 1024).ceil();
    final sizeLabel = kb >= 1024
        ? '${(kb / 1024).toStringAsFixed(2)} Mo'
        : '$kb Ko';

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.mic_external_on_rounded, color: Color(0xFF1565C0)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Envoyer votre voix pour analyse ?',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: Text(
          'Vos ${validClips.length} enregistrement(s) audio (~$sizeLabel, AAC 24 kbps) vont être envoyés au serveur MYTOEFL AI Engine (Render) puis à Gemini uniquement pour évaluer votre prononciation, votre fluidité et vos réponses.\n\n'
          '• Sur l\'offre gratuite Render, le réveil du serveur peut prendre jusqu\'à 50 secondes.\n'
          '• Si vous refusez, vos fichiers restent 100 % sur votre téléphone, mais aucune analyse de prononciation ni note /6 vocale ne sera effectuée.',
          style: const TextStyle(fontSize: 13.2, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Refuser (hors-ligne)'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Accepter et envoyer'),
          ),
        ],
      ),
    );
    return accepted == true;
  }

  Future<void> _evaluateInterview({bool forceConsentPrompt = true}) async {
    final hasValidClips =
        _savedClips.any((c) => c != null && c.hasValidAudio);
    bool allowUpload = false;
    if (hasValidClips) {
      allowUpload = forceConsentPrompt ? await _askAudioUploadConsent() : true;
    }

    if (!mounted) return;
    setState(() {
      _grading = true;
      _gradingStatus = allowUpload
          ? 'Connexion au serveur Render (réveil possible jusqu\'à 50 s)…'
          : 'Génération du bilan local sans envoi vocal…';
    });
    final topic = _interviews[_interviewIdx]['topic'] as String;
    final report = await RubricGradingService.instance.gradeSpeaking(
      topic: topic,
      questions: _questions,
      transcripts: _savedNotes,
      audioClips: _savedClips,
      allowAudioUpload: allowUpload,
      onStatus: (status) {
        if (mounted) {
          setState(() => _gradingStatus = status);
        }
      },
    );

    final totalAudioSec = _savedClips.fold<double>(
      0.0,
      (sum, c) => sum + (c?.durationSeconds.toDouble() ?? 20.0),
    );
    final elapsedMin = (totalAudioSec / 60.0).ceil().clamp(2, 15);

    if (report.overallBand != null) {
      await StudyRepository.instance.setSkillBand('speaking', report.overallBand!);
    }
    await StudyRepository.instance.logStudySession(
      skill: 'speaking',
      topic: 'Take an Interview ($topic)',
      durationMinutes: elapsedMin,
      scorePercent: report.overallBand != null
          ? ((report.overallBand! / 6.0) * 100).round()
          : 0,
      measuredSeconds: totalAudioSec.clamp(20.0, 600.0),
    );
    for (final c in report.corrections.take(2)) {
      await StudyRepository.instance.recordMistake(
        skill: 'speaking',
        topic: 'Speaking Interview ($topic)',
        question: 'Axe d\'amélioration oral : $c',
        userAnswer: 'Réponse orale enregistrée',
        correctAnswer: c,
        explanation: report.summaryFr,
      );
    }

    if (!mounted) return;
    setState(() {
      _report = report;
      _grading = false;
    });
  }

  void _switchInterviewTopic() {
    if (_interviews.length < 2) return;
    _timer?.cancel();
    _tts.stop();
    _recorder.stopPlayback();
    if (_recorder.isRecording) _recorder.stopRecording();
    _notesController.clear();
    final nextIdx = (_interviewIdx + 1) % _interviews.length;
    ExamVarietyService.instance.markSeen(
      'speaking_interview',
      [(_interviews[nextIdx]['id'] ?? _interviews[nextIdx]['topic'] ?? '').toString()],
    );
    setState(() {
      _interviewIdx = nextIdx;
      _qIdx = 0;
      _savedNotes.clear();
      _savedClips.clear();
      _currentClip = null;
      _recording = false;
      _playingSelf = false;
      _secondsLeft = 45;
      _report = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = HexColor('#24CE85');
    final primary = HexColor(mariner700);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Speaking 2026 • Audio',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          if (!_loading && _interviews.length > 1 && _report == null)
            TextButton.icon(
              onPressed: _switchInterviewTopic,
              icon: Icon(Icons.shuffle_rounded, size: 17, color: primary),
              label: Text(
                'Sujet',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: primary),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const MyToeflLoader(label: 'Préparation de l\'épreuve Speaking…')
            : _grading
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const MyToeflLoader(size: 42),
                          const SizedBox(height: 14),
                          Text(
                            _gradingStatus,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  )
                : _report != null
                    ? _buildResult(accent)
                    : _buildInterviewView(accent, primary),
      ),
    );
  }

  Widget _buildInterviewView(Color accent, Color primary) {
    final topic = _interviews[_interviewIdx]['topic'] as String;
    final question = _questions[_qIdx];
    final clip = _currentClip;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Q${_qIdx + 1}/${_questions.length} • $topic',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: HexColor('#1B5E20'),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (!widget.returnBandOnFinish)
                InkWell(
                  onTap: () => setState(() => _strictMode = !_strictMode),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _strictMode
                          ? const Color(0xFFFFEBEE)
                          : HexColor(neutral20),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _strictMode ? '🔒 Examen' : '🎓 Pratique',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: _strictMode
                            ? Colors.red.shade800
                            : HexColor(neutral70),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              Text(
                '⏱ ${_secondsLeft}s',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: _secondsLeft <= 10 ? Colors.red : HexColor(neutral70),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Interviewer question card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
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
                    Icon(Icons.record_voice_over_rounded,
                        color: primary, size: 22),
                    const SizedBox(width: 8),
                    const Text(
                      'Examinateur TOEFL',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _speakQuestion,
                      icon: const Icon(Icons.volume_up_rounded, size: 18),
                      label: const Text('Écouter'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  question,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                    color: HexColor(neutral90),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Genuine AAC Voice Recorder control + live level meter
          Center(
            child: GestureDetector(
              onTap: _toggleRecord,
              child: CircleAvatar(
                radius: 42,
                backgroundColor: _recording ? Colors.red : accent,
                child: Icon(
                  _recording ? Icons.stop_rounded : Icons.mic_rounded,
                  color: Colors.white,
                  size: 40,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (_recording)
            ValueListenableBuilder<double>(
              valueListenable: _recorder.liveLevel,
              builder: (_, level, __) => Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: level.clamp(0.06, 1.0),
                      minHeight: 8,
                      backgroundColor: const Color(0xFFFFEBEE),
                      valueColor: const AlwaysStoppedAnimation(Colors.red),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '🎙️ Enregistrement audio réel en cours… Appuie sur Stop pour finir.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.red),
                  ),
                ],
              ),
            )
          else
            Center(
              child: Text(
                clip != null && clip.hasValidAudio
                    ? '✅ Audio enregistré (${clip.durationSeconds.toStringAsFixed(1)}s) — réécoute ta voix ou valide !'
                    : 'Appuie sur le micro pour enregistrer ta vraie voix (45s max)',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: clip != null && clip.hasValidAudio
                      ? const Color(0xFF1B5E20)
                      : HexColor(neutral60),
                ),
              ),
            ),

          if (clip != null && clip.hasValidAudio) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: HexColor(softGreen)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Parole active : ${(clip.activeSpeechRatio * 100).round()} % · Pauses longues : ${clip.longPauseCount}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1B5E20),
                          ),
                        ),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              _playingSelf ? Colors.orange : primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                        ),
                        onPressed: _togglePlaybackOwnVoice,
                        icon: Icon(
                          _playingSelf
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _playingSelf ? 'Stop' : 'Réécouter ma voix',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          if (!_strictMode) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _notesController,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: 'Notes / texte optionnel (mode Entraînement)',
                hintText: 'Laisse vide si tu réponds uniquement au micro…',
                filled: true,
                fillColor: HexColor(neutral20),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _saveAndNext,
              child: Text(
                _qIdx + 1 < _questions.length
                    ? 'Valider et passer à la question ${_qIdx + 2}'
                    : 'Terminer et analyser ma voix (/6)',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResult(Color accent) {
    final report = _report!;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(Icons.mic_rounded, size: 54, color: accent),
          const SizedBox(height: 8),
          const Text(
            'Entretien Speaking 2026 terminé',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 14),
          RubricReportCard(
            skillLabel: 'Speaking',
            report: report,
            onRetryAudio: _savedClips.any((c) => c != null && c.hasValidAudio)
                ? () => _evaluateInterview(forceConsentPrompt: true)
                : null,
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: HexColor(mariner700),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                if (widget.returnBandOnFinish) {
                  Navigator.pop(
                    context,
                    report.overallBand ?? ExamScoreEstimator.nonEstimableSentinel,
                  );
                } else {
                  Navigator.pop(context);
                }
              },
              child: Text(
                widget.returnBandOnFinish
                    ? 'Voir mon Estimation TOEFL 2026 →'
                    : 'Terminer',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
