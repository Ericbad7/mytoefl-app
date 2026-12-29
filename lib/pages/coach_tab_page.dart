import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/ai/ai_engine_client.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/models/coach/coach_content.dart';
import 'package:toefl/models/coach/coach_conversation.dart';
import 'package:toefl/pages/coach/coach_history_sheet.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';
import 'package:toefl/widgets/coach/coach_header.dart';
import 'package:toefl/widgets/coach/coach_input_bar.dart';
import 'package:toefl/widgets/coach/coach_message_bubble.dart';
import 'package:toefl/widgets/coach/coach_quick_actions.dart';
import 'package:toefl/widgets/coach/coach_typing_indicator.dart';
import 'package:toefl/widgets/coach/correction_message_card.dart';
import 'package:toefl/widgets/coach/evaluation_message_card.dart';
import 'package:toefl/widgets/coach/exercise_message_card.dart';
import 'package:toefl/widgets/coach/lesson_message_card.dart';

class CoachTabPage extends StatefulWidget {
  const CoachTabPage({super.key, this.refreshSignal});

  final ValueNotifier<int>? refreshSignal;

  @override
  State<CoachTabPage> createState() => _CoachTabPageState();
}

class _CoachTabPageState extends State<CoachTabPage> {
  static const _prefDraftKey = 'mytoefl_coach_draft';

  final _repo = StudyRepository.instance;
  final _coach = AiCoachService.instance;
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final NaturalTtsService _tts = NaturalTtsService.instance;
  final SpeechToText _stt = SpeechToText();

  LocalUserProfile _profile = const LocalUserProfile();
  MasteryProfileSnapshot? _mastery;
  CoachConversation? _activeConversation;
  List<CoachMessage> _messages = [];
  Map<int, int> _votes = {};

  String _activeMode = '';
  String _micLocale = 'fr_FR';
  int _guidedStep = 0; // 0 = inactive, 1..4 = active guided session
  String _guidedTopic = '';
  DateTime? _guidedStartedAt;
  bool _engineConfigured = false;
  bool _lastReplyWasOffline = false;
  bool _loading = true;
  bool _sending = false;
  int _activeRequestToken = 0;
  bool _listening = false;
  bool _sttReady = false;
  String? _lastFailedPrompt;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_refreshProfileContext);
    _inputController.addListener(_persistDraft);
    _init();
  }

  Future<void> _refreshProfileContext() async {
    if (_loading) return;
    final profile = await _repo.getProfile();
    final mastery =
        await LearnerAnalystService.instance.analyzeLearner(persist: false);
    final engineCfg = await AiEngineClient.instance.loadConfig();
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _mastery = mastery;
      _engineConfigured = engineCfg.isConfigured;
    });
  }

  Future<void> _init() async {
    try {
      await _tts.ensureInitialized();
      try {
        _sttReady = await _stt.initialize();
      } catch (_) {
        _sttReady = false;
      }

      final prefs = await SharedPreferences.getInstance();
      final savedDraft = prefs.getString(_prefDraftKey) ?? '';
      if (savedDraft.isNotEmpty) {
        _inputController.text = savedDraft;
      }

      final profile = await _repo.getProfile();
      final mastery =
          await LearnerAnalystService.instance.analyzeLearner(persist: false);
      final engineCfg = await AiEngineClient.instance.loadConfig();
      _engineConfigured = engineCfg.isConfigured;
      if (_engineConfigured) {
        // Non-blocking warm-up so Render free-tier wakes before turn 1
        AiEngineClient.instance.warmUpEngine();
      }
      final conv = await _repo.ensureDefaultConversation();
      await _loadConversation(conv, profile: profile, mastery: mastery);
    } catch (e) {
      debugPrint('[CoachTab] _init error: $e');
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadConversation(
    CoachConversation conv, {
    LocalUserProfile? profile,
    MasteryProfileSnapshot? mastery,
  }) async {
    final p = profile ?? await _repo.getProfile();
    final m = mastery ??
        await LearnerAnalystService.instance.analyzeLearner(persist: false);
    var messages = await _repo.getCoachMessages(conversationId: conv.id);
    if (messages.isEmpty) {
      final weak = m.weakestDomain;
      final welcome = await _repo.addCoachMessage(
        conversationId: conv.id,
        role: 'assistant',
        content:
            'Bonjour ${p.name} ! Je suis **MYTOEFL Coach**, ton professeur particulier TOEFL iBT 2026.\n\n'
            'D\'après ton profil (**${p.level} · objectif ${ToeflScoreScale.formatBand(p.targetScore)}/6**), ta priorité du moment est **${weak.labelFr} (${weak.masteryPct.round()} %)** — notamment *${weak.weakestSubskill.labelFr}*.\n\n'
            'Demande-moi une **leçon structurée**, un **quiz interactif**, un **exercice Listening audio**, ou colle un texte en anglais à corriger !',
      );
      messages = [welcome];
    }

    final votes = await _repo.getCoachMessageVotes();
    bool lastWasOffline = false;
    for (final m in messages.reversed) {
      if (!m.isUser) {
        final parsedLast = CoachMessageParser.parse(
          content: m.content,
          contextTag: m.contextTag,
        );
        lastWasOffline = parsedLast.isOffline;
        break;
      }
    }
    if (!mounted) return;
    setState(() {
      _profile = p;
      _mastery = m;
      _activeConversation = conv;
      _messages = messages;
      _votes = votes;
      _activeMode = '';
      _lastReplyWasOffline = lastWasOffline;
      _lastFailedPrompt = null;
      _loading = false;
    });
    _scrollToBottom(force: true);
  }

  Future<void> _persistDraft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefDraftKey, _inputController.text);
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_refreshProfileContext);
    _inputController.removeListener(_persistDraft);
    _tts.stop();
    _stt.stop();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    final pos = _scrollController.position;
    return (pos.maxScrollExtent - pos.pixels) < 140;
  }

  void _scrollToBottom({bool force = false}) {
    if (!force && !_isNearBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 140,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? overrideText, String? modeTag]) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty || _sending) return;

    final convId = _activeConversation?.id ?? 'default';
    if (overrideText == null) {
      _inputController.clear();
    }
    final mode = modeTag ?? _activeMode;
    final historySnapshot = List<CoachMessage>.from(_messages);
    final reqToken = ++_activeRequestToken;

    final userMsg = await _repo.addCoachMessage(
      conversationId: convId,
      role: 'user',
      content: text,
      contextTag: mode,
    );

    if (!mounted) return;
    setState(() {
      _messages.add(userMsg);
      _sending = true;
      _lastFailedPrompt = null;
      if (modeTag != null) _activeMode = modeTag;
    });
    _scrollToBottom(force: true);

    final reply = await _coach.askCoach(
      userMessage: text,
      history: historySnapshot,
      modeTag: mode,
    );

    // Ignore response if user hit "Arrêter"
    if (!mounted || reqToken != _activeRequestToken) return;

    final replyMode = reply.isOnline
        ? (_engineConfigured ? 'engine' : 'gemini')
        : 'offline';
    final encodedMeta = CoachMessageParser.encodeMeta(
      mode: replyMode,
      structuredCard: reply.structuredCard,
      citations: reply.citations,
    );

    final botMsg = await _repo.addCoachMessage(
      conversationId: convId,
      role: 'assistant',
      content: reply.text,
      contextTag: encodedMeta,
    );

    // Phase 4: persist concise cross-conversation memory note for future sessions
    if (text.length >= 16) {
      final compactTopic =
          text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final topicShort = compactTopic.length > 160
          ? '${compactTopic.substring(0, 160)}…'
          : compactTopic;
      await _repo.addCoachMemoryNote(
        conversationId: convId,
        note: 'Question élève : "$topicShort" (mode: ${mode.isEmpty ? "tuteur" : mode}).',
      );
    }

    if (!mounted) return;
    final hasOnlineConfig =
        _engineConfigured || _profile.geminiApiKey.trim().isNotEmpty;
    setState(() {
      _messages.add(botMsg);
      _sending = false;
      _lastReplyWasOffline = !reply.isOnline;
      _lastFailedPrompt = (!reply.isOnline && hasOnlineConfig) ? text : null;
    });
    _scrollToBottom();
  }

  Future<void> _startOrAdvanceGuidedSession() async {
    final topic = _guidedTopic.isNotEmpty
        ? _guidedTopic
        : (_mastery?.weakestDomain.weakestSubskill.labelFr ?? 'Grammaire TOEFL');
    final next = _guidedStep + 1;

    if (next == 1) {
      _guidedStartedAt = DateTime.now();
      setState(() {
        _guidedStep = 1;
        _guidedTopic = topic;
      });
      await _sendMessage(
        'Séance guidée (Étape 1/4 — Leçon) : fais-moi une leçon structurée sur « $topic » adaptée à mon niveau.',
        'lesson',
      );
    } else if (next == 2) {
      setState(() => _guidedStep = 2);
      await _sendMessage(
        'Séance guidée (Étape 2/4 — Pratique) : propose-moi un exercice interactif ciblé sur « $topic ».',
        'exercise',
      );
    } else if (next == 3) {
      setState(() => _guidedStep = 3);
      await _sendMessage(
        'Séance guidée (Étape 3/4 — Production) : donne-moi 1 courte consigne de 2–3 phrases en anglais utilisant « $topic » pour que je rédige ma réponse.',
        'sentence',
      );
    } else {
      final elapsedSec = _guidedStartedAt == null
          ? 300.0
          : DateTime.now().difference(_guidedStartedAt!).inSeconds.toDouble();
      final elapsedMin = (elapsedSec / 60.0).ceil().clamp(2, 45);
      _guidedStartedAt = null;
      setState(() => _guidedStep = 0);
      await _repo.logStudySession(
        skill: _mastery?.weakestDomain.domain ?? 'writing',
        topic: 'Séance guidée Coach IA : $topic',
        durationMinutes: elapsedMin,
        scorePercent: 75,
        measuredSeconds: elapsedSec.clamp(30.0, 2700.0),
      );
      await _sendMessage(
        'Séance guidée (Étape 4/4 — Bilan) : résume en 3 points ce que je dois retenir sur « $topic » et propose la prochaine priorité.',
        'rule',
      );
    }
  }

  void _cancelGeneration() {
    _activeRequestToken++;
    setState(() => _sending = false);
  }

  Future<void> _toggleMic() async {
    if (!_sttReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Reconnaissance vocale indisponible (vérifie la permission micro).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_listening) {
      await _stt.stop();
      setState(() => _listening = false);
      return;
    }
    setState(() => _listening = true);
    await _stt.listen(
      localeId: _micLocale,
      onResult: (res) {
        if (!mounted) return;
        setState(() {
          _inputController.text = res.recognizedWords;
        });
      },
    );
  }

  Future<void> _speak(String text, {String? forceLanguage}) async {
    await _tts.speak(text, forceLanguage: forceLanguage);
  }

  Future<void> _stopAudio() async {
    await _tts.stop();
  }

  Future<void> _saveLessonToLibrary(Map<String, dynamic> data) async {
    final now = DateTime.now().toIso8601String();
    final id = 'coach-lesson-${DateTime.now().millisecondsSinceEpoch}';
    final title = (data['title'] as String?) ?? 'Leçon MYTOEFL Coach';
    final level = (data['level'] as String?) ?? _profile.level;
    final examples = (data['examples'] as List?)?.map((e) => e.toString()).toList() ??
        const <String>[];
    final payload = {
      'id': id,
      'level': level,
      'target_band': 4.5,
      'skill': 'grammar',
      'subskill_key': 'coach_saved',
      'title': title,
      'duration_min': (data['duration_min'] as num?)?.toInt() ?? 8,
      'summary': (data['what_is_it'] as String?) ?? title,
      'rule_fr': (data['explanation_fr'] as String?) ?? '',
      'examples_en': examples,
      'toefl_trap': (data['wrong_example'] as String?) != null
          ? 'Évite : "${data['wrong_example']}" → Dis : "${data['right_example'] ?? ''}"'
          : 'Vérifie toujours la structure grammaticale en contexte.',
      'quiz': const [],
    };
    await IntelligenceRepository.instance.enqueueForReview(
      ContentReviewItem(
        id: id,
        itemType: 'course',
        domain: MasteryDomain.grammar,
        cefrLevel: level,
        title: title,
        payloadJson: json.encode(payload),
        evaluatorScore: 0.0,
        blindCheckPassed: false,
        evaluatorNotes: 'Fiche enregistrée depuis MYTOEFL Coach (en attente de validation Studio).',
        status: 'pending_review',
        createdAt: now,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('📚 « $title » ajoutée à la file de révision (Studio).'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openHistory() async {
    final chosen = await showCoachHistorySheet(
      context,
      activeConversationId: _activeConversation?.id ?? 'default',
    );
    if (chosen != null && mounted) {
      await _loadConversation(chosen);
    }
  }

  Future<void> _startNewConversation() async {
    final conv = await _repo.createCoachConversation();
    if (!mounted) return;
    await _loadConversation(conv);
  }

  Future<void> _openApiKeySheet() async {
    final result = await showModalBottomSheet<({String key, String? info})?>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _ApiKeyBottomSheet(
        initialKey: _profile.geminiApiKey,
      ),
    );
    if (result == null) return;
    final cleanKey = AiCoachService.sanitizeApiKey(result.key);
    final updated = _profile.copyWith(geminiApiKey: cleanKey);
    await _repo.saveProfile(updated);
    if (!mounted) return;
    setState(() => _profile = updated);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          cleanKey.isEmpty
              ? 'Mode hors-ligne activé.'
              : (result.info ?? 'Clé Gemini enregistrée et prête !'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = _profile.geminiApiKey.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: _loading
            ? const MyToeflSkeletonPage(cardCount: 4)
            : Column(
                children: [
                  // 1. Personal Tutor Header
                  CoachHeader(
                    profile: _profile,
                    hasApiKey: hasKey,
                    isEngineConnected: _engineConfigured,
                    lastReplyWasOffline: _lastReplyWasOffline,
                    conversationTitle:
                        _activeConversation?.title ?? 'MYTOEFL Coach',
                    priorityHint: _mastery?.weakestDomain.labelFr,
                    onOpenHistory: _openHistory,
                    onNewConversation: _startNewConversation,
                    onOpenSettings: _openApiKeySheet,
                  ),

                  // 1b. Active Guided Session State-Machine Banner (Phase 5)
                  if (_guidedStep > 0)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      color: HexColor(mariner50),
                      child: Row(
                        children: [
                          Icon(Icons.play_lesson_rounded,
                              size: 18, color: HexColor(mariner700)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Séance guidée · Étape $_guidedStep/4 ($_guidedTopic)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: HexColor(mariner900),
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _sending
                                ? null
                                : _startOrAdvanceGuidedSession,
                            style: TextButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              minimumSize: const Size(0, 30),
                            ),
                            child: Text(
                              _guidedStep < 3
                                  ? 'Étape ${_guidedStep + 1}/4 →'
                                  : 'Terminer & Bilan →',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Quitter la séance',
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.all(4),
                            icon: Icon(Icons.close_rounded,
                                size: 17, color: HexColor(neutral60)),
                            onPressed: () => setState(() => _guidedStep = 0),
                          ),
                        ],
                      ),
                    ),

                  // 2. Conversational Workspace (Messages + Interactive Lessons/Exercises)
                  Expanded(
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                      itemCount: _messages.length + (_sending ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _messages.length) {
                          return CoachTypingIndicator(
                            onCancel: _cancelGeneration,
                          );
                        }

                        final msg = _messages[index];
                        if (msg.isUser) {
                          return CoachMessageBubble(
                            isUser: true,
                            content: msg.content,
                            createdAt: msg.createdAt,
                            onSpeak: () => _speak(msg.content),
                            onEditUserMessage: () {
                              _inputController.text = msg.content;
                              _inputController.selection =
                                  TextSelection.collapsed(
                                      offset: msg.content.length);
                            },
                          );
                        }

                        final parsed = CoachMessageParser.parse(
                          content: msg.content,
                          contextTag: msg.contextTag,
                        );

                        if (parsed.isLesson) {
                          return LessonMessageCard(
                            data: parsed.data,
                            isOffline: parsed.isOffline,
                            onSpeakText: _speak,
                            onSaveLesson: () =>
                                _saveLessonToLibrary(parsed.data),
                            onPracticeLesson: () => _sendMessage(
                              'Propose-moi un exercice interactif sur : ${parsed.data['title'] ?? "cette leçon"}',
                              'exercise',
                            ),
                          );
                        }

                        if (parsed.isExercise) {
                          final isAudio = parsed.type == 'audio';
                          return ExerciseMessageCard(
                            data: parsed.data,
                            isOffline: parsed.isOffline,
                            onSpeakAudio: (s) =>
                                _speak(s, forceLanguage: 'en-US'),
                            onStopAudio: _stopAudio,
                            onNextExercise: () => _sendMessage(
                              isAudio
                                  ? 'Donne-moi un autre exercice Listening audio TOEFL 2026.'
                                  : 'Donne-moi un autre exercice interactif TOEFL 2026.',
                              isAudio ? 'listening_quiz' : 'exercise',
                            ),
                          );
                        }

                        if (parsed.type == 'correction') {
                          return CorrectionMessageCard(
                            data: parsed.data,
                            isOffline: parsed.isOffline,
                            onSpeakText: _speak,
                          );
                        }

                        if (parsed.type == 'evaluation') {
                          return EvaluationMessageCard(
                            data: parsed.data,
                            isOffline: parsed.isOffline,
                          );
                        }

                        return CoachMessageBubble(
                          isUser: false,
                          content: parsed.rawText,
                          createdAt: msg.createdAt,
                          citations: parsed.citations,
                          providerMode: parsed.providerMode,
                          initialVote: msg.id != null ? (_votes[msg.id!] ?? 0) : 0,
                          onVoteChanged: msg.id == null
                              ? null
                              : (v) async {
                                  _votes[msg.id!] = v;
                                  await _repo.saveCoachMessageVote(
                                    messageId: msg.id!,
                                    vote: v,
                                  );
                                  // Send real gold feedback signal to MYTOEFL AI ENGINE ML pipeline
                                  AiEngineClient.instance.sendLearningSignal(
                                    profile: _profile,
                                    subskillKey: _mastery?.weakestDomain
                                            .weakestSubskill.subskillKey ??
                                        'coherence_connectors',
                                    actionType: 'coach_explanation',
                                    scoreDelta: v > 0 ? 0.35 : -0.35,
                                    userVote: v,
                                    promptText:
                                        _activeConversation?.title ?? 'Coach',
                                    responseText: parsed.rawText,
                                  );
                                },
                          onSpeak: () => _speak(parsed.rawText),
                        );
                      },
                    ),
                  ),

                  // 3. Dynamic Contextual Quick Actions (3–4 tailored chips)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 6),
                    child: CoachQuickActions(
                      mastery: _mastery,
                      onSelect: (s) {
                        if (s.modeTag == 'guided_session') {
                          _guidedStep = 0;
                          _guidedTopic =
                              _mastery?.weakestDomain.weakestSubskill.labelFr ??
                                  'Grammaire TOEFL';
                          _startOrAdvanceGuidedSession();
                        } else {
                          _sendMessage(s.prompt, s.modeTag);
                        }
                      },
                    ),
                  ),

                  // 4. Sticky Multi-line Input Bar
                  CoachInputBar(
                    controller: _inputController,
                    isListening: _listening,
                    isSending: _sending,
                    hasApiKey: hasKey,
                    isEngineConnected: _engineConfigured,
                    micLocale: _micLocale,
                    onToggleMicLocale: () => setState(() {
                      _micLocale = _micLocale == 'fr_FR' ? 'en_US' : 'fr_FR';
                    }),
                    lastFailedPrompt: _lastFailedPrompt,
                    onToggleMic: _toggleMic,
                    onSend: () => _sendMessage(),
                    onRetryLast: _lastFailedPrompt == null
                        ? null
                        : () => _sendMessage(_lastFailedPrompt, _activeMode),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ApiKeyBottomSheet extends StatefulWidget {
  const _ApiKeyBottomSheet({required this.initialKey});

  final String initialKey;

  @override
  State<_ApiKeyBottomSheet> createState() => _ApiKeyBottomSheetState();
}

class _ApiKeyBottomSheetState extends State<_ApiKeyBottomSheet> {
  late final TextEditingController _controller;
  bool _obscure = false;
  bool _testing = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialKey);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = data?.text ?? '';
      final cleaned = AiCoachService.sanitizeApiKey(raw);
      if (!mounted) return;
      if (cleaned.isEmpty) {
        setState(() {
          _statusIsError = true;
          _statusMessage =
              'Presse-papiers vide. Copie d\'abord ta clé sur aistudio.google.com/apikey.';
        });
        return;
      }
      _controller.value = TextEditingValue(
        text: cleaned,
        selection: TextSelection.collapsed(offset: cleaned.length),
      );
      setState(() {
        _statusIsError = false;
        _statusMessage =
            'Clé collée (${cleaned.length} caractères). Appuie sur "Tester & Enregistrer".';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Impossible de lire le presse-papiers : $e';
      });
    }
  }

  Future<void> _testAndSave() async {
    final cleaned = AiCoachService.sanitizeApiKey(_controller.text);
    if (cleaned.isEmpty) {
      setState(() {
        _statusIsError = true;
        _statusMessage =
            'Colle ta clé Gemini (commence par AIza...) avant d\'enregistrer.';
      });
      return;
    }

    _controller.text = cleaned;
    setState(() {
      _testing = true;
      _statusIsError = false;
      _statusMessage = 'Test rapide de la clé (max 10s)...';
    });

    final result = await AiCoachService.instance.testApiKey(cleaned);
    if (!mounted) return;

    if (result.ok) {
      Navigator.pop(context, (key: cleaned, info: result.message));
      return;
    }

    setState(() {
      _testing = false;
      _statusIsError = true;
      _statusMessage = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Clé API Google Gemini (Gratuite)',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Copie ta clé gratuite depuis aistudio.google.com/apikey puis appuie sur "Coller". Elle reste stockée uniquement sur ton téléphone.',
              style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _testing ? null : _pasteFromClipboard,
                icon:
                    Icon(Icons.content_paste_rounded, color: primary, size: 18),
                label: Text(
                  'Coller la clé depuis le presse-papiers',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: primary,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: primary),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _controller,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              enableInteractiveSelection: true,
              keyboardType: TextInputType.text,
              minLines: 1,
              maxLines: _obscure ? 1 : 2,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'AIzaSy...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_controller.text.isNotEmpty)
                      IconButton(
                        tooltip: 'Effacer',
                        icon: const Icon(Icons.close_rounded, size: 19),
                        onPressed: _testing
                            ? null
                            : () {
                                _controller.clear();
                                setState(() => _statusMessage = null);
                              },
                      ),
                    IconButton(
                      tooltip: _obscure ? 'Afficher' : 'Masquer',
                      icon: Icon(
                        _obscure ? Icons.visibility : Icons.visibility_off,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ],
                ),
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? const Color(0xFFFFEBEE)
                      : HexColor(mariner50),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _statusIsError
                        ? Colors.red.shade300
                        : HexColor(mariner200),
                  ),
                ),
                child: Text(
                  _statusMessage!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _statusIsError
                        ? Colors.red.shade900
                        : HexColor(mariner900),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _testing
                        ? null
                        : () => Navigator.pop(context, (key: '', info: null)),
                    child: const Text('Mode Hors-Ligne'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _testing ? null : _testAndSave,
                    child: _testing
                        ? const MyToeflInlineLoader(
                            size: 18, color: Colors.white)
                        : const Text('Tester & Enregistrer'),
                  ),
                ),
              ],
            ),
            if (_statusIsError &&
                AiCoachService.sanitizeApiKey(_controller.text).isNotEmpty) ...[
              const SizedBox(height: 6),
              Center(
                child: TextButton(
                  onPressed: _testing
                      ? null
                      : () => Navigator.pop(
                            context,
                            (
                              key: AiCoachService.sanitizeApiKey(
                                  _controller.text),
                              info: 'Clé enregistrée (sans test).',
                            ),
                          ),
                  child: Text(
                    'Enregistrer sans tester (si hors-ligne)',
                    style: TextStyle(fontSize: 12, color: HexColor(neutral60)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
