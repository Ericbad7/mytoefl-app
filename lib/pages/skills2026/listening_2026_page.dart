import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/ai/coach_quick_sheet.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/intelligence/exam_variety_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Official TOEFL iBT 2026 Adaptive 2-Stage Listening module (100% offline via TTS).
/// Covers: Listen & Choose a Response, Announcement, Conversation, Academic Talk.
class Listening2026Page extends StatefulWidget {
  const Listening2026Page({
    super.key,
    this.returnBandOnFinish = false,
    this.strictExamMode = false,
  });

  final bool returnBandOnFinish;
  final bool strictExamMode;

  @override
  State<Listening2026Page> createState() => _Listening2026PageState();
}

class _Listening2026PageState extends State<Listening2026Page> {
  final NaturalTtsService _tts = NaturalTtsService.instance;
  final TextEditingController _notesController = TextEditingController();

  List<Map<String, dynamic>> _stage1 = [];
  List<Map<String, dynamic>> _stage2Standard = [];
  List<Map<String, dynamic>> _stage2Advanced = [];
  List<Map<String, dynamic>> _currentItems = [];

  int _stage = 1;
  bool _isAdvancedStage2 = false;
  int _index = 0;
  int _stage1Correct = 0;
  int _stage2Correct = 0;

  late bool _strictMode;
  double _speechRate = 0.48;
  bool _isSpeaking = false;
  int _playCount = 0;
  bool _showTranscript = false;
  String? _selectedChoice;
  bool _answered = false;
  bool _loading = true;
  bool _showStageTransition = false;
  bool _finished = false;
  double? _finalBand;
  Set<String> _bookmarkedIds = {};
  Timer? _timer;
  int _remainingSeconds = 12 * 60;

  @override
  void initState() {
    super.initState();
    _strictMode = widget.strictExamMode || widget.returnBandOnFinish;
    _initAudioAndBank();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tts.stop();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _initAudioAndBank() async {
    await _tts.ensureInitialized();
    _speechRate = _tts.defaultRate;

    final raw = await rootBundle.loadString('assets/json/exam_bank_2026.json');
    final map = json.decode(raw) as Map<String, dynamic>;
    final listening = map['listening'] as Map<String, dynamic>;

    final harvestedL1 =
        await ResourceRepository.instance.getHarvestedExamItems('listening_s1', limit: 20);
    final harvestedL2A =
        await ResourceRepository.instance.getHarvestedExamItems('listening_s2a', limit: 20);

    final variety = ExamVarietyService.instance;
    _stage1 = await variety.pickVariedItems(
      bucket: 'listening_s1',
      pool: [
        ...harvestedL1,
        ...List<Map<String, dynamic>>.from(listening['stage1'] as List),
      ],
      count: 3,
    );
    _stage2Standard = await variety.pickVariedItems(
      bucket: 'listening_s2s',
      pool: List<Map<String, dynamic>>.from(listening['stage2_standard'] as List),
      count: 3,
    );
    _stage2Advanced = await variety.pickVariedItems(
      bucket: 'listening_s2a',
      pool: [
        ...harvestedL2A,
        ...List<Map<String, dynamic>>.from(listening['stage2_advanced'] as List),
      ],
      count: 3,
    );
    _currentItems = _stage1;
    await variety.markSeen(
      'listening_s1',
      _stage1.map((e) => (e['id'] as String?) ?? ''),
    );
    _bookmarkedIds = await StudyRepository.instance.getLocalBookmarkIds();

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finished) return;
      if (_remainingSeconds > 0) {
        setState(() => _remainingSeconds--);
      } else if (_strictMode) {
        _finishListening();
      }
    });

    if (!mounted) return;
    setState(() => _loading = false);
  }

  String _formatTimer(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _accentBadge(String accent) {
    switch (accent.toUpperCase()) {
      case 'UK':
        return '🇬🇧 Accent UK';
      case 'AU':
        return '🇦🇺 Accent AU';
      default:
        return '🇺🇸 Accent US';
    }
  }

  Future<void> _playAudio() async {
    if (_strictMode && _playCount >= 1) return;
    final item = _currentItems[_index];
    final script = item['script'] as String;
    final accent = (item['accent'] as String?) ?? 'US';
    setState(() {
      _isSpeaking = true;
      _playCount++;
    });
    await _tts.speak(
      script,
      forceLanguage: 'en-US',
      accentHint: accent,
      rate: _strictMode ? 0.49 : _speechRate,
      onComplete: () {
        if (mounted) setState(() => _isSpeaking = false);
      },
    );
  }

  Future<void> _stopAudio() async {
    await _tts.stop();
    if (mounted) setState(() => _isSpeaking = false);
  }

  Future<void> _select(String choice) async {
    if (_answered) return;
    await _stopAudio();
    final item = _currentItems[_index];
    final correct = choice == item['answer'];

    setState(() {
      _selectedChoice = choice;
      _answered = true;
      _showTranscript = true;
      if (correct) {
        if (_stage == 1) {
          _stage1Correct++;
        } else {
          _stage2Correct++;
        }
      }
    });

    if (!correct) {
      await StudyRepository.instance.recordMistake(
        skill: 'listening',
        topic: '${item['task_type']} — ${item['title']}',
        question: item['question'] as String,
        userAnswer: choice,
        correctAnswer: item['answer'] as String,
        explanation: item['explanation'] as String,
      );
    }
  }

  Future<void> _next() async {
    await _stopAudio();
    _notesController.clear();
    if (_index + 1 < _currentItems.length) {
      setState(() {
        _index++;
        _selectedChoice = null;
        _answered = false;
        _playCount = 0;
        _showTranscript = false;
      });
      return;
    }

    if (_stage == 1) {
      final ratio = _stage1.isEmpty ? 0.0 : _stage1Correct / _stage1.length;
      setState(() {
        _isAdvancedStage2 = ratio >= 0.66;
        _showStageTransition = true;
      });
      return;
    }

    await _finishListening();
  }

  void _startStage2() {
    final s2Items = _isAdvancedStage2 ? _stage2Advanced : _stage2Standard;
    ExamVarietyService.instance.markSeen(
      _isAdvancedStage2 ? 'listening_s2a' : 'listening_s2s',
      s2Items.map((e) => (e['id'] ?? e['title'] ?? '').toString()).toList(),
    );
    setState(() {
      _stage = 2;
      _currentItems = s2Items;
      _index = 0;
      _selectedChoice = null;
      _answered = false;
      _playCount = 0;
      _showTranscript = false;
      _showStageTransition = false;
    });
  }

  Future<void> _finishListening() async {
    _timer?.cancel();
    final stage2Len =
        _isAdvancedStage2 ? _stage2Advanced.length : _stage2Standard.length;
    final total = _stage1.length + stage2Len;
    final totalCorrect = _stage1Correct + _stage2Correct;
    final accuracy = total == 0 ? 0.0 : totalCorrect / total;
    final elapsedSec = (12 * 60 - _remainingSeconds).clamp(20, 12 * 60).toDouble();
    final elapsedMin = (elapsedSec / 60.0).ceil().clamp(1, 15);

    final band = ExamScoreEstimator.estimateAdaptiveBand(
      stage1Correct: _stage1Correct,
      stage1Total: _stage1.length,
      stage2Correct: _stage2Correct,
      stage2Total: stage2Len,
      isAdvancedStage2: _isAdvancedStage2,
    );

    if (band != null) {
      await StudyRepository.instance.setSkillBand('listening', band);
    }
    await StudyRepository.instance.logStudySession(
      skill: 'listening',
      topic:
          'Listening Adaptatif 2026 (${_isAdvancedStage2 ? "Avancé" : "Standard"})',
      durationMinutes: elapsedMin,
      scorePercent: (accuracy * 100).round(),
      measuredSeconds: elapsedSec,
    );

    if (!mounted) return;
    setState(() {
      _finalBand = band;
      _finished = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = HexColor('#FB8A00');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: Text(
          'Listening 2026 • Étape $_stage/2',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        actions: [
          if (!_finished)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '⏱ ${_formatTimer(_remainingSeconds)}',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const MyToeflLoader(label: 'Préparation de l\'épreuve Listening…')
            : _finished
                ? _buildResult(accent)
                : _showStageTransition
                    ? _buildTransition(accent)
                    : _buildQuestion(accent),
      ),
    );
  }

  Widget _buildTransition(Color accent) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.headphones_rounded, size: 62, color: accent),
            const SizedBox(height: 14),
            const Text(
              'Routage Adaptatif — Étape 2',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text(
              'Étape 1 : $_stage1Correct / ${_stage1.length} réussies.',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: accent),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _isAdvancedStage2
                    ? '🚀 Parcours Avancé C1–C2 débloqué !\nConversations idiomatiques & Academic Talk complexe (jusqu\'à 6/6).'
                    : '📘 Parcours Consolidation B1–B2.\nQuestions claires pour renforcer ta compréhension orale (jusqu\'à 4,5/6).',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, height: 1.45),
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _startStage2,
                child: const Text(
                  'Démarrer l\'Étape 2',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleBookmark(Map<String, dynamic> item) async {
    final id = (item['id'] as String?) ?? 'l-${item['title']}';
    final saved = await StudyRepository.instance.toggleLocalBookmark(
      id: id,
      skill: 'listening',
      question: '${item['title'] ?? ""}\n${item['question'] ?? ""}'.trim(),
      choices: List<String>.from(item['choices'] as List),
      correctAnswer: (item['answer'] as String?) ?? '',
      explanation: (item['explanation'] as String?) ?? '',
    );
    if (!mounted) return;
    setState(() {
      if (saved) {
        _bookmarkedIds.add(id);
      } else {
        _bookmarkedIds.remove(id);
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(saved ? '🔖 Question ajoutée aux favoris !' : 'Retirée des favoris.'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Widget _buildQuestion(Color accent) {
    final item = _currentItems[_index];
    final itemId = (item['id'] as String?) ?? 'l-${item['title']}';
    final isBookmarked = _bookmarkedIds.contains(itemId);
    final choices = List<String>.from(item['choices'] as List);
    final isCorrect = _selectedChoice == item['answer'];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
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
                    item['task_type'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: isBookmarked ? 'Retirer des favoris' : 'Mettre en favori',
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.all(4),
                icon: Icon(
                  isBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: accent,
                  size: 21,
                ),
                onPressed: () => _toggleBookmark(item),
              ),
              const SizedBox(width: 4),
              Text(
                'Audio ${_index + 1}/${_currentItems.length}',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: HexColor(neutral60)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (_index + 1) / _currentItems.length,
              minHeight: 6,
              backgroundColor: accent.withValues(alpha: 0.14),
              valueColor: AlwaysStoppedAnimation(accent),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            item['title'] as String,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),

          // Audio player card (Multi-accent Neural TTS + Strict Exam Single-Play Mode)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: HexColor('#FFF8E1'),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: HexColor('#FFE082')),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _accentBadge((item['accent'] as String?) ?? 'US'),
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (!widget.returnBandOnFinish)
                      InkWell(
                        onTap: () => setState(() => _strictMode = !_strictMode),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: _strictMode
                                ? const Color(0xFFFFEBEE)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _strictMode
                                ? '🔒 Examen (1 écoute)'
                                : '🎓 Entraînement',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: _strictMode
                                  ? Colors.red.shade800
                                  : HexColor(neutral70),
                            ),
                          ),
                        ),
                      )
                    else
                      Text(
                        '🔒 1 écoute (Examen)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.red.shade800,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isSpeaking ? Colors.red : accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 11),
                      ),
                      onPressed: _isSpeaking
                          ? _stopAudio
                          : ((_strictMode && _playCount >= 1)
                              ? null
                              : _playAudio),
                      icon: Icon(_isSpeaking
                          ? Icons.stop_rounded
                          : ((_strictMode && _playCount >= 1)
                              ? Icons.lock_rounded
                              : Icons.play_arrow_rounded)),
                      label: Text(
                        _isSpeaking
                            ? 'Arrêter'
                            : (_strictMode && _playCount >= 1)
                                ? 'Écoute unique terminée'
                                : (_playCount > 0
                                    ? 'Réécouter'
                                    : 'Écouter l\'audio'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                if (!_strictMode) ...[
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('Vitesse : ', style: TextStyle(fontSize: 12)),
                      ChoiceChip(
                        label: const Text('0.85x'),
                        selected: _speechRate < 0.42,
                        onSelected: (_) => setState(() => _speechRate = 0.38),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('1.0x'),
                        selected: _speechRate >= 0.42 && _speechRate <= 0.52,
                        onSelected: (_) => setState(() => _speechRate = 0.48),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('1.15x'),
                        selected: _speechRate > 0.52,
                        onSelected: (_) => setState(() => _speechRate = 0.56),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Note-taking pad (just like real TOEFL)
          TextField(
            controller: _notesController,
            maxLines: 2,
            decoration: InputDecoration(
              hintText: 'Bloc-notes rapide (mots-clés, dates, pivots...)',
              filled: true,
              fillColor: HexColor(neutral20),
              contentPadding: const EdgeInsets.all(10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 14),

          Text(
            item['question'] as String,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          ...choices.map((c) {
            Color border = HexColor(neutral40);
            Color bg = Colors.white;
            if (_answered) {
              if (c == item['answer']) {
                border = HexColor(colorSuccess);
                bg = HexColor('#E8F5E9');
              } else if (c == _selectedChoice) {
                border = HexColor(colorError);
                bg = HexColor('#FFEBEE');
              }
            }
            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 9),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _select(c),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: border, width: 1.5),
                  ),
                  child: Text(
                    c,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            );
          }),

          if (_showTranscript) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: HexColor(mariner50),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '📝 Transcript révélé :',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: HexColor(mariner900),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item['script'] as String,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ],
              ),
            ),
          ],

          if (_answered) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isCorrect ? HexColor('#E8F5E9') : HexColor('#FFF3E0'),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isCorrect ? '✅ Exact !' : '❌ Explication :',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: isCorrect
                          ? HexColor(colorSuccess)
                          : HexColor('#E65100'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(item['explanation'] as String,
                      style: const TextStyle(fontSize: 13.5, height: 1.4)),
                  if (!isCorrect) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => showCoachExplanationSheet(
                        context,
                        topic: 'Listening 2026 — ${item['task_type']}',
                        question:
                            '${item['question']}\nTranscript : ${item['script']}',
                        userAnswer: _selectedChoice ?? '',
                        correctAnswer: item['answer'] as String,
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                      label: const Text('Demander au Coach IA'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _next,
                child: Text(
                  _index + 1 < _currentItems.length
                      ? 'Audio suivant'
                      : (_stage == 1
                          ? 'Routage vers Étape 2'
                          : 'Voir mon résultat Listening'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResult(Color accent) {
    final stage2Len =
        _isAdvancedStage2 ? _stage2Advanced.length : _stage2Standard.length;
    final total = _stage1.length + stage2Len;
    final totalCorrect = _stage1Correct + _stage2Correct;
    final band = _finalBand;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.headphones_rounded, size: 60, color: accent),
            const SizedBox(height: 12),
            const Text(
              'Épreuve Listening 2026 terminée',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 10),
            if (band != null) ...[
              Text(
                '${ToeflScoreScale.formatBand(band)} / 6',
                style: TextStyle(
                  fontSize: 44,
                  fontWeight: FontWeight.w900,
                  color: accent,
                ),
              ),
              Text(
                'Niveau CECRL : ${ToeflScoreScale.cefrForBand(band)} • Parcours ${_isAdvancedStage2 ? "Avancé" : "Standard"}',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: HexColor(neutral60)),
              ),
            ] else ...[
              Text(
                '$totalCorrect / $total bonnes réponses',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  color: accent,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFFB300)),
                ),
                child: const Text(
                  'Score /6 non estimable',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13.5,
                    color: Color(0xFFE65100),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Trop peu d\'items ($total sur ${ExamScoreEstimator.minReadingListeningItems} minimum requis) pour estimer un score TOEFL /6 fiable.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'Étape 1 : $_stage1Correct/${_stage1.length} • Étape 2 : $_stage2Correct/$stage2Len',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: HexColor(neutral70)),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  if (widget.returnBandOnFinish) {
                    Navigator.pop(
                      context,
                      band ?? ExamScoreEstimator.nonEstimableSentinel,
                    );
                  } else {
                    Navigator.pop(context);
                  }
                },
                child: Text(
                  widget.returnBandOnFinish
                      ? 'Continuer vers 3. Writing →'
                      : 'Retour',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
