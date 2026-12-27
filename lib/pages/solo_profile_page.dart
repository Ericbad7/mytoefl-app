import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:toefl/core/ai/ai_engine_client.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/intelligence/readiness_evaluator_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/pages/adaptive/adaptive_practice_page.dart';
import 'package:toefl/pages/intelligence/mastery_profile_page.dart';
import 'package:toefl/pages/intelligence/review_queue_page.dart';
import 'package:toefl/pages/placement/placement_test_page.dart';
import 'package:toefl/pages/resources/resource_sync_sheet.dart';
import 'package:toefl/routes/route_key.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/utils/local_notification.dart';

class SoloProfilePage extends StatefulWidget {
  const SoloProfilePage({super.key, this.refreshSignal});

  final ValueNotifier<int>? refreshSignal;

  @override
  State<SoloProfilePage> createState() => _SoloProfilePageState();
}

class _SoloProfilePageState extends State<SoloProfilePage> {
  final _repo = StudyRepository.instance;
  LocalUserProfile _profile = const LocalUserProfile();
  List<StudySession> _sessions = [];
  DateTime? _examDate;
  ExamReadinessReport? _readiness;
  int _mistakeCount = 0;
  int _totalSessionCount = 0;
  int _bookmarkCount = 0;
  int _pendingReviewCount = 0;
  int _resourceDocCount = 0;
  String _engineUrl = '';
  String _goalReason = '';
  String _voiceSummary = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final profile = await _repo.getProfile();
    final sessions = await _repo.getRecentSessions(limit: 10);
    final totalSessions = await _repo.getTotalSessionCount();
    final bookmarkCount = await _repo.getBookmarkCount();
    final mistakes = await _repo.getPendingMistakes(limit: 100);
    final pendingReviews =
        await IntelligenceRepository.instance.getPendingReviewCount();
    final resStats = await ResourceRepository.instance.getStats();
    final examDate = await _repo.getExamDate();
    final goalReason = await _repo.getGoalReason();
    final readiness =
        await ReadinessEvaluatorService.instance.evaluateReadiness();
    final engineCfg = await AiEngineClient.instance.loadConfig();
    final tts = NaturalTtsService.instance;
    final voiceName = tts.selectedEnglishVoice?.label ?? 'Voix système EN';
    final speedLabel = tts.defaultRate <= 0.45
        ? '0.85x'
        : (tts.defaultRate >= 0.54 ? '1.15x' : '1.0x');
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _sessions = sessions;
      _totalSessionCount = totalSessions;
      _bookmarkCount = bookmarkCount;
      _examDate = examDate;
      _goalReason = goalReason;
      _readiness = readiness;
      _mistakeCount = mistakes.length;
      _pendingReviewCount = pendingReviews;
      _resourceDocCount = resStats.totalDocuments;
      _engineUrl = engineCfg.baseUrl;
      _voiceSummary = '$voiceName · $speedLabel';
      _loading = false;
    });
  }

  Future<void> _pickExamDate() async {
    final now = DateTime.now();
    final initial = _examDate != null && _examDate!.isAfter(now)
        ? _examDate!
        : now.add(const Duration(days: 60));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (picked == null) return;
    await _repo.saveExamGoalMeta(examDate: picked);
    await _repo.getOrGenerateTodayPlan(forceRegenerate: true);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '📅 Date d\'examen enregistrée (J-${picked.difference(now).inDays.clamp(0, 730)}) — programme adapté !',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _confirmReconfigureOnboarding() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reconfigurer ton parcours ?'),
        content: const Text(
          'Tu pourras ajuster ton objectif, ta date d\'examen et repasser le test de placement. Tes cours validés et discussions restent conservés.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continuer'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      Navigator.of(context).pushNamed(RouteKey.onBoarding);
    }
  }

  Future<void> _editNameDialog() async {
    final controller = TextEditingController(text: _profile.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Modifier ton prénom'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ton prénom'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newName != null && newName.isNotEmpty) {
      await _repo.saveProfile(_profile.copyWith(name: newName));
      await _load();
    }
  }

  Future<void> _updateSetting({
    String? level,
    double? targetScore,
    int? dailyMinutes,
  }) async {
    final updated = _profile.copyWith(
      level: level,
      targetScore: targetScore,
      dailyMinutes: dailyMinutes,
    );
    await _repo.saveProfile(updated);
    if (dailyMinutes != null || level != null || targetScore != null) {
      await _repo.getOrGenerateTodayPlan(forceRegenerate: true);
    }
    await _load();
  }

  Future<void> _exportBackup() async {
    final backup = await _repo.exportBackupJson();
    final jsonStr = const JsonEncoder.withIndent('  ').convert(backup);
    await Share.share(jsonStr, subject: 'Sauvegarde TOEFL iBT 2026');
  }

  Future<void> _importBackup() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked == null || picked.files.single.path == null) return;
    try {
      final raw = await File(picked.files.single.path!).readAsString();
      final decoded = json.decode(raw);
      if (decoded is Map<String, dynamic>) {
        final ok = await _repo.importBackupJson(decoded);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ok
                ? 'Sauvegarde restaurée avec succès !'
                : 'Format de fichier non reconnu.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        if (ok) await _load();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur lors de l\'import : $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openVoicePickerSheet() async {
    final tts = NaturalTtsService.instance;
    await tts.ensureInitialized();
    final voices = tts.availableEnglishVoices;
    double speed = tts.defaultRate;
    String selectedName = tts.selectedEnglishVoice?.name ?? '';

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Voix audio & vitesse (TTS Neural)',
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    color: HexColor(neutral90),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Choisis la voix anglaise la plus naturelle installée sur ton téléphone (Google Neural HD).',
                  style: TextStyle(fontSize: 12, color: HexColor(neutral60)),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Vitesse :',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    ...[
                      (0.42, '0.85x'),
                      (0.50, '1.0x'),
                      (0.57, '1.15x'),
                    ].map((opt) {
                      final (r, lbl) = opt;
                      final sel = (speed - r).abs() < 0.03;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(lbl,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: sel
                                      ? Colors.white
                                      : HexColor(neutral90))),
                          selected: sel,
                          selectedColor: HexColor(mariner700),
                          onSelected: (_) async {
                            await tts.setDefaultRate(r);
                            setModalState(() => speed = r);
                          },
                        ),
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 10),
                if (voices.isEmpty)
                  Text(
                    'Aucune liste de voix détaillée retournée par le moteur Android.',
                    style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: voices.length,
                      itemBuilder: (_, i) {
                        final v = voices[i];
                        final isSel = v.name == selectedName;
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            isSel
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            color: isSel
                                ? HexColor(mariner700)
                                : HexColor(neutral50),
                          ),
                          title: Text(
                            v.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  isSel ? FontWeight.w800 : FontWeight.w600,
                            ),
                          ),
                          trailing: IconButton(
                            tooltip: 'Tester cette voix',
                            icon: Icon(Icons.play_circle_outline_rounded,
                                color: HexColor(mariner700)),
                            onPressed: () async {
                              await tts.setPreferredEnglishVoice(v);
                              setModalState(() => selectedName = v.name);
                              await tts.speak(
                                'Welcome to MYTOEFL 2026. Although the lecture was fast, the speaker explained every concept clearly.',
                                forceLanguage: 'en-US',
                                rate: speed,
                              );
                            },
                          ),
                          onTap: () async {
                            await tts.setPreferredEnglishVoice(v);
                            setModalState(() => selectedName = v.name);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tts.stop();
  }

  Future<void> _openAiEngineSheet() async {
    final cfg = await AiEngineClient.instance.loadConfig();
    if (!mounted) return;

    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _AiEngineConfigSheet(initialConfig: cfg),
    );
    if (!mounted) return;
    await _load();
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pickReminderTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _profile.reminderHour,
        minute: _profile.reminderMinute,
      ),
    );
    if (picked == null) return;
    await _repo.saveProfile(_profile.copyWith(
      reminderHour: picked.hour,
      reminderMinute: picked.minute,
    ));
    await NotificationHelper.scheduleDailyStudyReminder(
      hour: picked.hour,
      minute: picked.minute,
    );
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            '🔔 Rappel quotidien programmé à ${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')} !'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Profile header
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 28,
                            backgroundColor: HexColor(mariner100),
                            child: Text(
                              _profile.name.isNotEmpty
                                  ? _profile.name[0].toUpperCase()
                                  : 'T',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: HexColor(mariner900),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _profile.name,
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: HexColor(neutral90),
                                  ),
                                ),
                                Text(
                                  'Niveau ${_profile.level} • Objectif ${ToeflScoreScale.formatBand(_profile.targetScore)}/6 (${ToeflScoreScale.cefrForBand(_profile.targetScore)}) • ${_profile.dailyMinutes} min/j${_goalReason.isNotEmpty ? " • $_goalReason" : ""}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: HexColor(neutral60),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: _editNameDialog,
                            icon: Icon(Icons.edit_rounded, color: primary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Summary stats
                      Row(
                        children: [
                          _statBox('Série', '${_profile.streakDays} j',
                              Icons.local_fire_department_rounded, Colors.orange),
                          const SizedBox(width: 10),
                          _statBox('Sessions', '$_totalSessionCount',
                              Icons.check_circle_rounded, HexColor(colorSuccess)),
                          const SizedBox(width: 10),
                          _statBox('À revoir', '$_mistakeCount',
                              Icons.psychology_rounded, HexColor('#6A5AE0')),
                        ],
                      ),
                      const SizedBox(height: 22),

                      // Parcours settings
                      Text(
                        'Mon Parcours TOEFL iBT 2026',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: HexColor(neutral90),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _sectionLabel('Niveau actuel (CECRL)'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: ['Pré-A1', 'A1', 'A2', 'B1', 'B2', 'C1'].map((lvl) {
                          final sel = _profile.level == lvl;
                          return ChoiceChip(
                            label: Text(lvl,
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: sel
                                        ? Colors.white
                                        : HexColor(neutral90))),
                            selected: sel,
                            selectedColor: primary,
                            onSelected: (_) => _updateSetting(level: lvl),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      _sectionLabel('Objectif TOEFL 2026 (/6)'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [4.0, 4.5, 5.0, 5.5, 6.0].map((band) {
                          final sel = _profile.targetScore == band;
                          return ChoiceChip(
                            label: Text(
                                '${ToeflScoreScale.formatBand(band)}/6 (${ToeflScoreScale.cefrForBand(band)})',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: sel
                                        ? Colors.white
                                        : HexColor(neutral90))),
                            selected: sel,
                            selectedColor: primary,
                            onSelected: (_) =>
                                _updateSetting(targetScore: band),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      _sectionLabel('Programme quotidien'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [30, 45, 60, 90].map((m) {
                          final sel = _profile.dailyMinutes == m;
                          return ChoiceChip(
                            label: Text('$m min',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: sel
                                        ? Colors.white
                                        : HexColor(neutral90))),
                            selected: sel,
                            selectedColor: primary,
                            onSelected: (_) => _updateSetting(dailyMinutes: m),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 20),

                      // Grouped Shortcuts — Intelligence & Bibliothèque
                      _sectionLabel('Intelligence & Bibliothèque'),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: HexColor(neutral40)),
                        ),
                        child: Column(
                          children: [
                            ListTile(
                              leading: Icon(Icons.assignment_turned_in_rounded,
                                  color: HexColor('#FB8A00')),
                              title: const Text(
                                  'Test de niveau complet (~7 min)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              subtitle: Text(
                                'Évalue R·L·W·S + Grammaire et recalibre ton score /6',
                                style: TextStyle(
                                    fontSize: 11.5, color: HexColor(neutral60)),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          const PlacementTestPage()),
                                );
                                if (mounted) _load();
                              },
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading:
                                  Icon(Icons.insights_rounded, color: primary),
                              title: const Text(
                                  'Profil de compétences (30 axes)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              subtitle: Text(
                                _readiness != null
                                    ? 'Maturité examen : ${_readiness!.statusLabelFr} (${_readiness!.readinessPercent} %) · Courbe & Ranker ML'
                                    : 'Diagnostic 6 domaines & recommandations',
                                style: TextStyle(
                                    fontSize: 11.5, color: HexColor(neutral60)),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          const MasteryProfilePage()),
                                );
                                if (mounted) _load();
                              },
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: const Icon(Icons.verified_user_rounded,
                                  color: Color(0xFF2E7D32)),
                              title: const Text('Validation des contenus',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              subtitle: Text(
                                'Mode Autonome avec validation',
                                style: TextStyle(
                                    fontSize: 11.5, color: HexColor(neutral60)),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_pendingReviewCount > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFD84315),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '$_pendingReviewCount',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.chevron_right_rounded),
                                ],
                              ),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => const ReviewQueuePage()),
                                );
                                if (mounted) _load();
                              },
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: Icon(Icons.psychology_rounded,
                                  color: HexColor('#6A5AE0')),
                              title: const Text('Réviser mes difficultés',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          const AdaptivePracticePage()),
                                );
                                if (mounted) _load();
                              },
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: Icon(Icons.hub_rounded, color: primary),
                              title: const Text('Base documentaire & Synchro',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              subtitle: Text(
                                '$_resourceDocCount fiches hors-ligne • Index RAG actif',
                                style: TextStyle(
                                    fontSize: 11.5, color: HexColor(neutral60)),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await showResourceSyncSheet(context);
                                if (mounted) _load();
                              },
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: Icon(
                                Icons.cloud_sync_rounded,
                                color: _engineUrl.isNotEmpty
                                    ? const Color(0xFF2E7D32)
                                    : primary,
                              ),
                              title: const Text(
                                  'Moteur IA Distant (MYTOEFL Engine)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              subtitle: Text(
                                _engineUrl.isNotEmpty
                                    ? 'Connecté : $_engineUrl'
                                    : 'Mode 100 % local SQLite (serveur FastAPI optionnel)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11.5, color: HexColor(neutral60)),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: _openAiEngineSheet,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      _sectionLabel('Réglages & Sauvegarde'),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: HexColor(neutral40)),
                        ),
                        child: Column(
                          children: [
                            ListTile(
                              leading: Icon(Icons.calendar_month_rounded,
                                  color: primary),
                              title: Text(
                                _examDate != null
                                    ? 'Date d\'examen (${_examDate!.day.toString().padLeft(2, '0')}/${_examDate!.month.toString().padLeft(2, '0')}/${_examDate!.year} · J-${_examDate!.difference(DateTime.now()).inDays.clamp(0, 999)})'
                                    : 'Fixer ma date d\'examen TOEFL',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                              subtitle: Text(
                                'Adapte automatiquement les phases de ton programme quotidien',
                                style: TextStyle(
                                    fontSize: 11.5, color: HexColor(neutral60)),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: _pickExamDate,
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading:
                                  Icon(Icons.bookmarks_rounded, color: primary),
                              title: Text(
                                _bookmarkCount > 0
                                    ? 'Questions en favoris ($_bookmarkCount)'
                                    : 'Questions en favoris',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.of(context)
                                    .pushNamed(RouteKey.bookmarkedpage);
                                if (mounted) _load();
                              },
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: Icon(Icons.record_voice_over_rounded,
                                  color: primary),
                              title: const Text('Voix audio & vitesse (TTS)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              subtitle: Text(
                                _voiceSummary.isNotEmpty
                                    ? _voiceSummary
                                    : 'Choisir et tester une voix anglaise naturelle (Neural HD)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11.5, color: HexColor(neutral60)),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await _openVoicePickerSheet();
                                if (mounted) _load();
                              },
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: Icon(Icons.notifications_active_rounded,
                                  color: primary),
                              title: Text(
                                'Rappel quotidien (${_profile.reminderHour.toString().padLeft(2, '0')}:${_profile.reminderMinute.toString().padLeft(2, '0')})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: _pickReminderTime,
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: Icon(Icons.file_upload_rounded,
                                  color: primary),
                              title: const Text('Exporter ma progression (JSON)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: _exportBackup,
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: Icon(Icons.file_download_rounded,
                                  color: primary),
                              title: const Text('Importer une sauvegarde (JSON)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: _importBackup,
                            ),
                            Divider(height: 1, color: HexColor(neutral20)),
                            ListTile(
                              leading: Icon(Icons.restart_alt_rounded,
                                  color: primary),
                              title: const Text('Reconfigurer mon onboarding',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: _confirmReconfigureOnboarding,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Recent sessions
                      Text(
                        'Historique récent (SQLite local)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: HexColor(neutral90),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_sessions.isEmpty)
                        Text(
                          'Aucune séance enregistrée pour l\'instant. Termine un cours, un exercice ou une épreuve pour lancer ton historique !',
                          style:
                              TextStyle(fontSize: 13, color: HexColor(neutral60)),
                        )
                      else
                        ..._sessions.map((s) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: HexColor(neutral20),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.check_circle_rounded,
                                      color: HexColor(colorSuccess), size: 20),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          s.topic,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13),
                                        ),
                                        Text(
                                          '${s.skill} • ${s.durationMinutes} min',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: HexColor(neutral60)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${s.scorePercent}%',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: primary,
                                    ),
                                  ),
                                ],
                              ),
                            )),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: HexColor(neutral60),
        ),
      ),
    );
  }

  Widget _statBox(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: HexColor(neutral90),
              ),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: HexColor(neutral60)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dedicated StatefulWidget so TextEditingControllers are disposed cleanly
/// ONLY after the bottom-sheet close animation finishes (zero disposed-controller crash).
class _AiEngineConfigSheet extends StatefulWidget {
  const _AiEngineConfigSheet({required this.initialConfig});

  final AiEngineConfig initialConfig;

  @override
  State<_AiEngineConfigSheet> createState() => _AiEngineConfigSheetState();
}

class _AiEngineConfigSheetState extends State<_AiEngineConfigSheet> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _tokenCtrl;
  AiEngineHealthResult? _health;
  bool _testing = false;
  bool _saving = false;
  bool _obscureToken = true;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.initialConfig.baseUrl);
    _tokenCtrl = TextEditingController(text: widget.initialConfig.apiToken);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteInto(TextEditingController ctrl) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty || !mounted) return;
    setState(() {
      ctrl.text = raw;
      _errorMsg = null;
    });
  }

  Future<void> _runTest() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _errorMsg = null;
    });
    final res = await AiEngineClient.instance.checkHealth(
      baseUrl: _urlCtrl.text,
      apiToken: _tokenCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _health = res;
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final normUrl = AiEngineClient.normalizeBaseUrl(_urlCtrl.text);
    if (normUrl.isEmpty) {
      setState(() {
        _errorMsg =
            'Saisis l\'URL du serveur (ex. https://mytoefl-ai-engine.onrender.com) ou clique sur Désactiver.';
      });
      return;
    }
    setState(() {
      _saving = true;
      _errorMsg = null;
    });
    try {
      final saved = await AiEngineClient.instance.saveConfig(
        baseUrl: normUrl,
        apiToken: _tokenCtrl.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(
        'Moteur IA enregistré : ${saved.baseUrl}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMsg = 'Impossible d\'enregistrer : $e';
      });
    }
  }

  Future<void> _disable() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await AiEngineClient.instance.clearConfig();
      if (!mounted) return;
      Navigator.of(context).pop(
        'Moteur IA distant désactivé (mode 100 % local actif).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMsg = 'Erreur lors de la désactivation : $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MYTOEFL AI ENGINE (Backend Distant)',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Connecte MYTOEFL à ton serveur FastAPI (clés LLM sécurisées côté serveur, validation de contenu, RAG). Hors ligne, SQLite prend toujours le relais.',
                style: TextStyle(fontSize: 12, color: HexColor(neutral60)),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _urlCtrl,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'URL du serveur',
                  hintText: 'https://mytoefl-ai-engine.onrender.com',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: IconButton(
                    tooltip: 'Coller l\'URL',
                    icon: const Icon(Icons.content_paste_rounded, size: 19),
                    onPressed: () => _pasteInto(_urlCtrl),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _tokenCtrl,
                obscureText: _obscureToken,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'Jeton Bearer (MYTOEFL_API_TOKEN)',
                  hintText: 'Colle le jeton Render ici',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Afficher / masquer',
                        icon: Icon(
                          _obscureToken
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                          size: 19,
                        ),
                        onPressed: () =>
                            setState(() => _obscureToken = !_obscureToken),
                      ),
                      IconButton(
                        tooltip: 'Coller le jeton',
                        icon: const Icon(Icons.content_paste_rounded, size: 19),
                        onPressed: () => _pasteInto(_tokenCtrl),
                      ),
                    ],
                  ),
                ),
              ),
              if (_errorMsg != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _errorMsg!,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFB71C1C),
                    ),
                  ),
                ),
              ],
              if (_health != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _health!.ok
                        ? const Color(0xFFE8F5E9)
                        : const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _health!.message,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _health!.ok
                          ? const Color(0xFF1B5E20)
                          : const Color(0xFFB71C1C),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: (_saving || _testing) ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded, size: 19),
                  label: Text(
                    _saving ? 'Enregistrement...' : 'Enregistrer la configuration',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (_testing || _saving) ? null : _runTest,
                      icon: _testing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wifi_tethering_rounded, size: 18),
                      label: Text(_testing ? 'Test...' : 'Tester'),
                    ),
                  ),
                  if (widget.initialConfig.isConfigured) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (_saving || _testing) ? null : _disable,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB71C1C),
                          side: const BorderSide(color: Color(0xFFE57373)),
                        ),
                        icon: const Icon(Icons.link_off_rounded, size: 18),
                        label: const Text('Désactiver'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
