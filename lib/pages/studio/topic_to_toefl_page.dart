import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/ai/coach_quick_sheet.dart';
import 'package:toefl/core/ai/rubric_grading_service.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/audio/speaking_recorder_service.dart';
import 'package:toefl/core/intelligence/topic_studio_service.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/rubric_report_card.dart';

/// Studio Sujet → TOEFL 2026:
/// Accepts ANY input format (short topic, pasted French/English text, notes,
/// imported .txt/.md file, or public URL) and guides the learner step-by-step:
///   1. Comprendre pas à pas (FR + EN + Vocabulaire SRS)
///   2. Format Reading TOEFL 2026 (C-Test + Passage + 3 QCM)
///   3. Format Listening TOEFL 2026 (Audio TTS + 2 QCM)
///   4. Format Writing & Speaking TOEFL 2026 (Évaluation /6 par RubricGradingService)
class TopicToToeflPage extends StatefulWidget {
  const TopicToToeflPage({super.key, this.initialTopic});

  final String? initialTopic;

  @override
  State<TopicToToeflPage> createState() => _TopicToToeflPageState();
}

class _TopicToToeflPageState extends State<TopicToToeflPage> {
  final _inputCtrl = TextEditingController();
  final _writingCtrl = TextEditingController();
  final _speakingNotesCtrl = TextEditingController();
  final _tts = NaturalTtsService.instance;
  final _recorder = SpeakingRecorderService.instance;

  String _inputFormat = 'auto'; // auto | topic | text | url
  bool _generating = false;
  ToeflTopicPack? _pack;
  List<ToeflTopicPack> _history = [];
  int _activeStep = 0; // 0..3
  DateTime _startedAt = DateTime.now();

  // Step 1 state
  final Set<String> _savedVocabWords = {};

  // Step 2 (Reading) state
  final Map<int, TextEditingController> _cTestCtrls = {};
  bool _cTestChecked = false;
  final Map<int, String> _readingSelected = {};
  final Set<int> _readingValidated = {};

  // Step 3 (Listening) state
  double _audioRate = 0.50;
  bool _isSpeakingAudio = false;
  bool _showListeningScript = false;
  final Map<int, String> _listeningSelected = {};
  final Set<int> _listeningValidated = {};

  // Step 4 (Writing & Speaking) state
  bool _gradingWriting = false;
  AnalyticalRubricReport? _writingReport;
  int _speakingQIdx = 0;
  bool _recording = false;
  bool _playingSelf = false;
  SpeakingRecordingClip? _speakingClip;
  bool _gradingSpeaking = false;
  AnalyticalRubricReport? _speakingReport;
  bool _sessionSaved = false;

  static const _quickSamples = [
    'L\'intelligence artificielle en médecine',
    'Le télétravail et la productivité',
    'Les énergies renouvelables en Afrique',
    'Comment réussir ses études universitaires',
  ];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _tts.ensureInitialized();
    final hist = await TopicStudioService.instance.loadSavedHistory();
    if (!mounted) return;
    setState(() {
      _history = hist;
      if (widget.initialTopic != null && widget.initialTopic!.isNotEmpty) {
        _inputCtrl.text = widget.initialTopic!;
      }
    });
  }

  @override
  void dispose() {
    _tts.stop();
    _recorder.stopPlayback();
    _inputCtrl.dispose();
    _writingCtrl.dispose();
    _speakingNotesCtrl.dispose();
    for (final c in _cTestCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _resetPackState(ToeflTopicPack pack) {
    for (final c in _cTestCtrls.values) {
      c.dispose();
    }
    _cTestCtrls.clear();
    for (int i = 0; i < pack.cTestItems.length; i++) {
      _cTestCtrls[i] = TextEditingController();
    }
    _writingCtrl.clear();
    _speakingNotesCtrl.clear();
    setState(() {
      _pack = pack;
      _activeStep = 0;
      _startedAt = DateTime.now();
      _savedVocabWords.clear();
      _cTestChecked = false;
      _readingSelected.clear();
      _readingValidated.clear();
      _showListeningScript = false;
      _listeningSelected.clear();
      _listeningValidated.clear();
      _writingReport = null;
      _speakingQIdx = 0;
      _speakingClip = null;
      _speakingReport = null;
      _sessionSaved = false;
    });
  }

  Future<void> _importTextFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt', 'md', 'csv'],
    );
    if (picked == null || picked.files.single.path == null) return;
    try {
      final content = await File(picked.files.single.path!).readAsString();
      if (!mounted) return;
      setState(() {
        _inputFormat = 'text';
        _inputCtrl.text =
            content.length > 6000 ? content.substring(0, 6000) : content;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('📄 Fichier importé (${picked.files.single.name}) !'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible de lire ce fichier : $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pasteInput() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = data?.text?.trim() ?? '';
    if (txt.isEmpty || !mounted) return;
    setState(() {
      _inputCtrl.text = txt;
      if (txt.startsWith('http://') || txt.startsWith('https://')) {
        _inputFormat = 'url';
      } else if (txt.length > 160) {
        _inputFormat = 'text';
      }
    });
  }

  Future<void> _transformNow() async {
    FocusScope.of(context).unfocus();
    final raw = _inputCtrl.text.trim();
    if (raw.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Écris un sujet, colle un texte/cours ou importe un fichier avant de lancer.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _generating = true);
    final isUrl =
        _inputFormat == 'url' || raw.startsWith('http://') || raw.startsWith('https://');
    final pack = await TopicStudioService.instance.transformInput(
      rawInput: raw,
      inputFormat: isUrl ? 'url' : _inputFormat,
      sourceUrl: isUrl ? raw : '',
    );
    final hist = await TopicStudioService.instance.loadSavedHistory();
    if (!mounted) return;
    setState(() {
      _generating = false;
      _history = hist;
    });
    _resetPackState(pack);
  }

  Future<void> _addVocabToSrs(TopicVocabItem v) async {
    await StudyRepository.instance.recordVocabReview(
      wordId: 'studio_${v.word.toLowerCase()}',
      known: false,
    );
    await StudyRepository.instance.recordMistake(
      skill: 'vocabulary',
      topic: 'Vocabulaire Studio (${_pack?.titleFr ?? "TOEFL"})',
      question: 'Que signifie "${v.word}" ? (${v.exampleEn})',
      userAnswer: 'À mémoriser',
      correctAnswer: v.word,
      explanation: '${v.word} = ${v.translationFr}. Exemple : ${v.exampleEn}',
    );
    if (!mounted) return;
    setState(() => _savedVocabWords.add(v.word));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('🧠 "${v.word}" ajouté à ta révision espacée !'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _validateMcq({
    required String skill,
    required int index,
    required TopicMcqItem q,
    required Map<int, String> selectedMap,
    required Set<int> validatedSet,
  }) async {
    final chosen = selectedMap[index];
    if (chosen == null) return;
    setState(() => validatedSet.add(index));
    if (chosen != q.answer) {
      await StudyRepository.instance.recordMistake(
        skill: skill,
        topic: 'Studio TOEFL (${_pack?.titleFr ?? skill})',
        question: q.question,
        userAnswer: chosen,
        correctAnswer: q.answer,
        explanation: q.explanationFr,
      );
    }
  }

  Future<void> _playListeningScript() async {
    final pack = _pack;
    if (pack == null) return;
    if (_isSpeakingAudio) {
      await _tts.stop();
      if (mounted) setState(() => _isSpeakingAudio = false);
      return;
    }
    setState(() => _isSpeakingAudio = true);
    await _tts.speak(
      pack.listeningScriptEn,
      forceLanguage: 'en-US',
      rate: _audioRate,
    );
    if (mounted) setState(() => _isSpeakingAudio = false);
  }

  Future<void> _gradeWriting() async {
    final pack = _pack;
    if (pack == null) return;
    final text = _writingCtrl.text.trim();
    if (text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length < 15) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Écris au moins 15 mots en anglais avant l\'évaluation.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _gradingWriting = true);
    final report = await RubricGradingService.instance.gradeWriting(
      taskName: pack.writingTaskType,
      title: pack.titleEn,
      promptContext: pack.writingPromptEn,
      userText: text,
      minWords: pack.writingMinWords,
    );
    await StudyRepository.instance.setSkillBand('writing', report.overallBand);
    if (!mounted) return;
    setState(() {
      _writingReport = report;
      _gradingWriting = false;
    });
  }

  Future<void> _toggleSpeakingRecord() async {
    if (_recording) {
      final clip = await _recorder.stopRecording();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _speakingClip = clip;
      });
    } else {
      await _tts.stop();
      final ok = await _recorder.startRecording(prefix: 'studio_speaking');
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Autorise le micro pour enregistrer ta réponse orale.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      setState(() {
        _recording = true;
        _speakingClip = null;
      });
    }
  }

  Future<void> _gradeSpeaking() async {
    final pack = _pack;
    if (pack == null) return;
    final note = _speakingNotesCtrl.text.trim();
    if (_speakingClip == null && note.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enregistre ta voix (micro) ou saisis une réponse courte.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _gradingSpeaking = true);
    final qText = pack.speakingQuestionsEn.isNotEmpty
        ? pack.speakingQuestionsEn[_speakingQIdx % pack.speakingQuestionsEn.length]
        : pack.speakingTopicEn;
    final report = await RubricGradingService.instance.gradeSpeaking(
      topic: pack.speakingTopicEn,
      questions: [qText],
      transcripts: [note],
      audioClips: [_speakingClip],
    );
    await StudyRepository.instance.setSkillBand('speaking', report.overallBand);
    if (!mounted) return;
    setState(() {
      _speakingReport = report;
      _gradingSpeaking = false;
    });
  }

  Future<void> _completeStudioSession() async {
    final pack = _pack;
    if (pack == null || _sessionSaved) return;
    int totalQ = pack.readingQuestions.length + pack.listeningQuestions.length;
    int correctQ = 0;
    for (int i = 0; i < pack.readingQuestions.length; i++) {
      if (_readingSelected[i] == pack.readingQuestions[i].answer) correctQ++;
    }
    for (int i = 0; i < pack.listeningQuestions.length; i++) {
      if (_listeningSelected[i] == pack.listeningQuestions[i].answer) correctQ++;
    }
    final pct = totalQ == 0 ? 80 : ((correctQ / totalQ) * 100).round();
    final elapsedSec =
        DateTime.now().difference(_startedAt).inSeconds.toDouble();
    final elapsedMin = (elapsedSec / 60.0).ceil().clamp(2, 60);

    await StudyRepository.instance.logStudySession(
      skill: 'reading',
      topic: 'Studio Sujet → TOEFL : ${pack.titleFr}',
      durationMinutes: elapsedMin,
      scorePercent: pct,
      measuredSeconds: elapsedSec.clamp(30.0, 3600.0),
    );
    if (!mounted) return;
    setState(() => _sessionSaved = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '✅ Parcours enregistré ($elapsedMin min · $correctQ/$totalQ QCM réussis) !',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(
          _pack == null ? 'Studio Sujet → TOEFL 2026' : _pack!.titleFr,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_pack != null)
            IconButton(
              tooltip: 'Nouveau sujet',
              icon: const Icon(Icons.add_circle_outline_rounded),
              onPressed: () {
                _tts.stop();
                setState(() => _pack = null);
              },
            ),
        ],
      ),
      body: SafeArea(
        child: _pack == null
            ? _buildInputStudio(primary)
            : _buildProgressiveJourney(primary),
      ),
    );
  }

  Widget _buildInputStudio(Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [HexColor(mariner900), primary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_fix_high_rounded,
                        color: Colors.white, size: 22),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'N\'importe quel format → Parcours TOEFL 2026',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 6),
                Text(
                  'Donne un sujet, colle un texte/cours en français ou en anglais, une URL ou un fichier : l\'IA t\'explique le sujet petit à petit puis te fait pratiquer en Reading, Listening, Writing et Speaking TOEFL 2026.',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12.2,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Format chips
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final opt in const [
                ('auto', 'Auto'),
                ('topic', 'Sujet libre'),
                ('text', 'Texte / Cours'),
                ('url', 'Lien URL'),
              ])
                ChoiceChip(
                  label: Text(
                    opt.$2,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _inputFormat == opt.$1
                          ? Colors.white
                          : HexColor(neutral90),
                    ),
                  ),
                  selected: _inputFormat == opt.$1,
                  selectedColor: primary,
                  onSelected: (_) => setState(() => _inputFormat = opt.$1),
                ),
            ],
          ),
          const SizedBox(height: 12),

          TextField(
            controller: _inputCtrl,
            minLines: 4,
            maxLines: 8,
            decoration: InputDecoration(
              labelText: 'Ton sujet, texte, notes ou URL',
              hintText:
                  'Ex : "L\'intelligence artificielle dans l\'éducation", un paragraphe de cours ou https://...',
              alignLabelWithHint: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _generating ? null : _pasteInput,
                  icon: const Icon(Icons.content_paste_rounded, size: 17),
                  label: const Text('Coller'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _generating ? null : _importTextFile,
                  icon: const Icon(Icons.upload_file_rounded, size: 17),
                  label: const Text('Fichier .txt/.md'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _generating ? null : _transformNow,
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              icon: _generating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.auto_awesome_rounded, size: 20),
              label: Text(
                _generating
                    ? 'Transformation TOEFL 2026 en cours...'
                    : 'Comprendre & Transformer en TOEFL',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(height: 18),

          Text(
            'Idées rapides à tester',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickSamples
                .map(
                  (s) => ActionChip(
                    avatar: Icon(Icons.bolt_rounded, size: 15, color: primary),
                    label: Text(s, style: const TextStyle(fontSize: 12)),
                    onPressed: _generating
                        ? null
                        : () {
                            _inputCtrl.text = s;
                            setState(() => _inputFormat = 'topic');
                          },
                  ),
                )
                .toList(),
          ),

          if (_history.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              'Tes sujets déjà transformés (hors-ligne)',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90),
              ),
            ),
            const SizedBox(height: 8),
            ..._history.map(
              (item) => Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: HexColor(neutral40)),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: HexColor(mariner100),
                    child: Icon(Icons.auto_stories_rounded,
                        color: primary, size: 20),
                  ),
                  title: Text(
                    item.titleFr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  subtitle: Text(
                    '${item.cefrLevel} · ${item.isOnline ? "IA (${item.provider})" : "Hors-ligne"} · 4 étapes TOEFL',
                    style: TextStyle(fontSize: 11.5, color: HexColor(neutral60)),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _resetPackState(item),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProgressiveJourney(Color primary) {
    final pack = _pack!;
    const steps = [
      ('1. Comprendre', Icons.lightbulb_rounded),
      ('2. Reading', Icons.menu_book_rounded),
      ('3. Listening', Icons.headphones_rounded),
      ('4. Produire', Icons.edit_note_rounded),
    ];

    return Column(
      children: [
        // Stepper bar
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: HexColor(mariner50),
            border: Border(bottom: BorderSide(color: HexColor(mariner200))),
          ),
          child: Row(
            children: List.generate(steps.length, (i) {
              final sel = _activeStep == i;
              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _activeStep = i),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: sel ? primary : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: sel ? primary : HexColor(mariner200),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          steps[i].$2,
                          size: 16,
                          color: sel ? Colors.white : primary,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          steps[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: sel ? Colors.white : HexColor(neutral90),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),

        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
            child: switch (_activeStep) {
              0 => _buildStep1Understand(pack, primary),
              1 => _buildStep2Reading(pack, primary),
              2 => _buildStep3Listening(pack, primary),
              _ => _buildStep4Production(pack, primary),
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStep1Understand(ToeflTopicPack pack, Color primary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _pill('${pack.cefrLevel} · Étape 1/4', primary),
            const SizedBox(width: 8),
            _pill(
              pack.isOnline ? 'Généré par IA' : 'Mode hors-ligne',
              pack.isOnline ? const Color(0xFF2E7D32) : const Color(0xFFEF6C00),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          pack.titleFr,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w900,
            color: HexColor(neutral90),
          ),
        ),
        const SizedBox(height: 10),
        _infoCard(
          title: 'Explication progressive (FR)',
          body: pack.summaryFr,
          bg: HexColor(mariner50),
          border: HexColor(mariner200),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: HexColor(neutral40)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Version anglaise (${pack.cefrLevel})',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: primary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Écouter en anglais',
                    icon: Icon(Icons.volume_up_rounded, color: primary),
                    onPressed: () =>
                        _tts.speak(pack.summaryEn, forceLanguage: 'en-US'),
                  ),
                ],
              ),
              Text(
                pack.summaryEn,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.48,
                  color: HexColor(neutral90),
                ),
              ),
            ],
          ),
        ),
        if (pack.keyIdeasFr.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            '3 idées clés à retenir',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 6),
          ...pack.keyIdeasFr.map(
            (idea) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_rounded,
                      size: 18, color: HexColor(colorSuccess)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      idea,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: HexColor(neutral90),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'Vocabulaire académique clé du sujet',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: HexColor(neutral90),
          ),
        ),
        const SizedBox(height: 8),
        ...pack.vocab.map((v) {
          final saved = _savedVocabWords.contains(v.word);
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: HexColor(neutral40)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${v.word}  —  ${v.translationFr}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: HexColor(neutral90),
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.volume_up_rounded,
                          color: primary, size: 20),
                      onPressed: () =>
                          _tts.speak(v.word, forceLanguage: 'en-US'),
                    ),
                    TextButton(
                      onPressed: saved ? null : () => _addVocabToSrs(v),
                      child: Text(
                        saved ? '✓ SRS' : '+ SRS',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                Text(
                  v.exampleEn,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                    color: HexColor(neutral70),
                  ),
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => setState(() => _activeStep = 1),
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const Text('Passer à l\'Étape 2 : Reading TOEFL 2026',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }

  Widget _buildStep2Reading(ToeflTopicPack pack, Color primary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _pill('Étape 2/4 · Reading TOEFL 2026', HexColor('#6A5AE0')),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF7F7FD),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: HexColor('#6A5AE0').withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      pack.passageTitle.isNotEmpty
                          ? pack.passageTitle
                          : pack.titleEn,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: HexColor(neutral90),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.volume_up_rounded, color: primary),
                    onPressed: () =>
                        _tts.speak(pack.passageEn, forceLanguage: 'en-US'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                pack.passageEn,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.52,
                  color: HexColor(neutral90),
                ),
              ),
            ],
          ),
        ),

        if (pack.cTestItems.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Tâche 2A · Complete the Words (C-Test)',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 8),
          ...List.generate(pack.cTestItems.length, (i) {
            final item = pack.cTestItems[i];
            final ctrl = _cTestCtrls.putIfAbsent(i, () => TextEditingController());
            final typed = ctrl.text.trim().toLowerCase();
            final expected = item.answer.toLowerCase();
            final ok = typed == expected ||
                '${item.prefix.toLowerCase()}$typed' == expected;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _cTestChecked
                      ? (ok ? HexColor(colorSuccess) : Colors.redAccent)
                      : HexColor(neutral40),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.sentence,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: HexColor(neutral90),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: ctrl,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText:
                          'Mot complet (indice : ${item.hintFr})',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (_cTestChecked) ...[
                    const SizedBox(height: 6),
                    Text(
                      ok
                          ? '✅ Correct : ${item.answer}'
                          : '❌ Réponse attendue : ${item.answer} (${item.hintFr})',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: ok ? HexColor(colorSuccess) : Colors.red.shade700,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
          OutlinedButton.icon(
            onPressed: () => setState(() => _cTestChecked = true),
            icon: const Icon(Icons.spellcheck_rounded, size: 18),
            label: const Text('Vérifier Complete the Words'),
          ),
        ],

        const SizedBox(height: 16),
        Text(
          'Tâche 2B · Compréhension Reading (${pack.readingQuestions.length} QCM)',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: HexColor(neutral90),
          ),
        ),
        const SizedBox(height: 8),
        ...List.generate(
          pack.readingQuestions.length,
          (i) => _buildMcqCard(
            index: i,
            skill: 'reading',
            q: pack.readingQuestions[i],
            selectedMap: _readingSelected,
            validatedSet: _readingValidated,
            primary: primary,
          ),
        ),

        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => setState(() => _activeStep = 2),
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const Text('Passer à l\'Étape 3 : Listening TOEFL 2026',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }

  Widget _buildStep3Listening(ToeflTopicPack pack, Color primary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _pill(
          'Étape 3/4 · Listening TOEFL 2026 (${pack.listeningAccent})',
          HexColor('#FB8A00'),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF8EE),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFFCC80)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                pack.listeningScenarioFr,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: HexColor('#FB8A00'),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _playListeningScript,
                    icon: Icon(_isSpeakingAudio
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded),
                    label: Text(_isSpeakingAudio ? 'Arrêter' : 'Écouter l\'audio'),
                  ),
                  const SizedBox(width: 8),
                  for (final opt in const [
                    (0.42, '0.85x'),
                    (0.50, '1.0x'),
                    (0.57, '1.15x'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ChoiceChip(
                        label: Text(opt.$2, style: const TextStyle(fontSize: 11)),
                        selected: (_audioRate - opt.$1).abs() < 0.03,
                        onSelected: (_) => setState(() => _audioRate = opt.$1),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () => setState(
                    () => _showListeningScript = !_showListeningScript),
                icon: Icon(
                  _showListeningScript
                      ? Icons.visibility_off_rounded
                      : Icons.subtitles_rounded,
                  size: 17,
                ),
                label: Text(_showListeningScript
                    ? 'Masquer la transcription'
                    : 'Afficher la transcription (aide)'),
              ),
              if (_showListeningScript)
                Text(
                  pack.listeningScriptEn,
                  style: TextStyle(
                    fontSize: 13.2,
                    height: 1.48,
                    color: HexColor(neutral90),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ...List.generate(
          pack.listeningQuestions.length,
          (i) => _buildMcqCard(
            index: i,
            skill: 'listening',
            q: pack.listeningQuestions[i],
            selectedMap: _listeningSelected,
            validatedSet: _listeningValidated,
            primary: primary,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              _tts.stop();
              setState(() => _activeStep = 3);
            },
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const Text('Passer à l\'Étape 4 : Writing & Speaking',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }

  Widget _buildStep4Production(ToeflTopicPack pack, Color primary) {
    final wordCount = _writingCtrl.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final speakingQs = pack.speakingQuestionsEn;
    final currentSpeakingQ = speakingQs.isNotEmpty
        ? speakingQs[_speakingQIdx % speakingQs.length]
        : 'Give your opinion on ${pack.speakingTopicEn}.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _pill('Étape 4A · Writing TOEFL 2026', HexColor('#FD7366')),
        const SizedBox(height: 8),
        _infoCard(
          title: pack.writingTaskType,
          body: '${pack.writingPromptEn}\n\n💡 ${pack.writingTipsFr}',
          bg: const Color(0xFFFFF5F4),
          border: HexColor('#FD7366').withValues(alpha: 0.35),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _writingCtrl,
          minLines: 5,
          maxLines: 9,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Rédige ta réponse en anglais ici...',
            helperText: '$wordCount / ${pack.writingMinWords} mots recommandés',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: HexColor('#FD7366'),
              foregroundColor: Colors.white,
            ),
            onPressed: _gradingWriting ? null : _gradeWriting,
            icon: _gradingWriting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.grading_rounded, size: 19),
            label: Text(
              _gradingWriting
                  ? 'Évaluation analytique en cours...'
                  : 'Évaluer ma rédaction (/6)',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
        if (_writingReport != null) ...[
          const SizedBox(height: 10),
          RubricReportCard(
            skillLabel: 'Writing TOEFL 2026',
            report: _writingReport!,
          ),
        ],

        const Divider(height: 30),

        _pill('Étape 4B · Speaking Interview TOEFL 2026', HexColor('#24CE85')),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF2FBF6),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: HexColor('#24CE85').withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Question ${_speakingQIdx + 1}/${speakingQs.isEmpty ? 1 : speakingQs.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: HexColor('#1B5E20'),
                      ),
                    ),
                  ),
                  if (speakingQs.length > 1)
                    TextButton(
                      onPressed: () => setState(() {
                        _speakingQIdx = (_speakingQIdx + 1) % speakingQs.length;
                        _speakingClip = null;
                        _speakingReport = null;
                      }),
                      child: const Text('Question suivante →',
                          style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
              Text(
                currentSpeakingQ,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        _tts.speak(currentSpeakingQ, forceLanguage: 'en-US'),
                    icon: const Icon(Icons.volume_up_rounded, size: 17),
                    label: const Text('Écouter'),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          _recording ? Colors.red : HexColor('#24CE85'),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _toggleSpeakingRecord,
                    icon: Icon(_recording ? Icons.stop_rounded : Icons.mic_rounded,
                        size: 18),
                    label: Text(_recording ? 'Arrêter' : 'Enregistrer ma voix'),
                  ),
                  if (_speakingClip != null)
                    OutlinedButton.icon(
                      onPressed: () async {
                        if (_playingSelf) {
                          await _recorder.stopPlayback();
                          if (mounted) setState(() => _playingSelf = false);
                        } else {
                          setState(() => _playingSelf = true);
                          await _recorder.playRecording(
                            _speakingClip!.filePath,
                            onComplete: () {
                              if (mounted) setState(() => _playingSelf = false);
                            },
                          );
                        }
                      },
                      icon: Icon(
                          _playingSelf
                              ? Icons.stop_circle_outlined
                              : Icons.play_circle_outline_rounded,
                          size: 18),
                      label: Text(
                          'Réécouter (${_speakingClip!.durationSeconds.round()}s)'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _speakingNotesCtrl,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Transcription / notes orales (optionnel)...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1B5E20),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _gradingSpeaking ? null : _gradeSpeaking,
                  icon: _gradingSpeaking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.graphic_eq_rounded, size: 18),
                  label: Text(
                    _gradingSpeaking
                        ? 'Analyse orale en cours...'
                        : 'Évaluer mon oral (/6)',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_speakingReport != null) ...[
          const SizedBox(height: 10),
          RubricReportCard(
            skillLabel: 'Speaking TOEFL 2026',
            report: _speakingReport!,
          ),
        ],

        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _sessionSaved ? HexColor(colorSuccess) : primary,
              foregroundColor: Colors.white,
            ),
            onPressed: _sessionSaved ? null : _completeStudioSession,
            icon: Icon(_sessionSaved
                ? Icons.check_circle_rounded
                : Icons.task_alt_rounded),
            label: Text(
              _sessionSaved
                  ? 'Progression enregistrée dans MYTOEFL !'
                  : 'Terminer & Enregistrer ma progression',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMcqCard({
    required int index,
    required String skill,
    required TopicMcqItem q,
    required Map<int, String> selectedMap,
    required Set<int> validatedSet,
    required Color primary,
  }) {
    final chosen = selectedMap[index];
    final validated = validatedSet.contains(index);
    final isRight = validated && chosen == q.answer;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: validated
              ? (isRight ? HexColor(colorSuccess) : Colors.redAccent)
              : HexColor(neutral40),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Q${index + 1}. ${q.question}',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 8),
          ...q.choices.map((c) {
            final isSel = chosen == c;
            Color borderColor = HexColor(neutral40);
            Color bg = Colors.white;
            if (validated) {
              if (c == q.answer) {
                borderColor = HexColor(colorSuccess);
                bg = const Color(0xFFE8F5E9);
              } else if (isSel) {
                borderColor = Colors.redAccent;
                bg = const Color(0xFFFFEBEE);
              }
            } else if (isSel) {
              borderColor = primary;
              bg = HexColor(mariner50);
            }
            return GestureDetector(
              onTap: validated
                  ? null
                  : () => setState(() => selectedMap[index] = c),
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Text(
                  c,
                  style: TextStyle(
                    fontSize: 13.2,
                    fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                    color: HexColor(neutral90),
                  ),
                ),
              ),
            );
          }),
          if (!validated)
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: chosen == null
                    ? null
                    : () => _validateMcq(
                          skill: skill,
                          index: index,
                          q: q,
                          selectedMap: selectedMap,
                          validatedSet: validatedSet,
                        ),
                child: const Text('Valider'),
              ),
            )
          else ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: HexColor(mariner50),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${isRight ? "✅ Exact !" : "❌ Réponse : ${q.answer}"}\n${q.explanationFr}',
                style: TextStyle(fontSize: 12.5, color: HexColor(neutral90)),
              ),
            ),
            if (!isRight)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => showCoachExplanationSheet(
                    context,
                    topic: _pack?.titleFr ?? skill,
                    question: q.question,
                    userAnswer: chosen ?? '',
                    correctAnswer: q.answer,
                  ),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                  label: const Text('Expliquer avec le Coach IA'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _pill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  Widget _infoCard({
    required String title,
    required String body,
    required Color bg,
    required Color border,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.48,
              color: HexColor(neutral90),
            ),
          ),
        ],
      ),
    );
  }
}
