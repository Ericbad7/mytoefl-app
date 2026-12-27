import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/intelligence/readiness_evaluator_service.dart';
import 'package:toefl/core/intelligence/study_roadmap_planner.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/pages/adaptive/adaptive_practice_page.dart';
import 'package:toefl/pages/courses/courses_page.dart';
import 'package:toefl/pages/courses/graded_vocab_page.dart';
import 'package:toefl/pages/courses/phonetics_lab_page.dart';
import 'package:toefl/pages/games/practice/pairing_game.dart';
import 'package:toefl/pages/games/practice/scrambled_word.dart';
import 'package:toefl/pages/games/practice/word_of_the_day_page.dart';
import 'package:toefl/pages/intelligence/mastery_profile_page.dart';
import 'package:toefl/pages/reflexes/reflexes_2026_page.dart';
import 'package:toefl/pages/simulation2026/full_simulation_2026_page.dart';
import 'package:toefl/pages/skills2026/listening_2026_page.dart';
import 'package:toefl/pages/skills2026/reading_2026_page.dart';
import 'package:toefl/pages/skills2026/speaking_2026_page.dart';
import 'package:toefl/pages/skills2026/writing_2026_page.dart';
import 'package:toefl/pages/studio/topic_to_toefl_page.dart';
import 'package:toefl/routes/route_key.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Optimized Tab 1 — Programme du jour (Fond + Forme):
/// 1. Compact Header with unified CEFR level, streak, clickable J-XX & live Bookmarks badge.
/// 2. Merged Score & Readiness Hero Card (replaces 3 redundant stacked banners).
/// 3. Above-the-fold "Prochaine étape" Hero CTA launching the exact active step in 1 tap.
/// 4. Focus Mode selector (Auto IA · Erreurs · Sprint TOEFL) + exact budget (15–90 min).
/// 5. Connected Vertical Timeline (Échauffement → Priorité ML → Pratique → Ancrage).
/// 6. Studio Sujet → TOEFL quick launch card.
class TodayDashboardPage extends StatefulWidget {
  const TodayDashboardPage({super.key, this.onSwitchTab, this.refreshSignal});

  final ValueChanged<int>? onSwitchTab;
  final ValueNotifier<int>? refreshSignal;

  @override
  State<TodayDashboardPage> createState() => _TodayDashboardPageState();
}

class _TodayDashboardPageState extends State<TodayDashboardPage> {
  final _repo = StudyRepository.instance;
  LocalUserProfile _profile = const LocalUserProfile();
  List<DailyPlanItem> _planItems = [];
  MasteryProfileSnapshot? _mastery;
  ExamReadinessReport? _readiness;
  StudyRoadmapPhase? _roadmap;
  DateTime? _examDate;
  String _focusMode = 'auto';
  int _completedMinutes = 0;
  int _bookmarkCount = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_loadData);
    _loadData();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_loadData);
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final profile = await _repo.getProfile();
      final focusMode = await _repo.getDailyPlanFocus();
      final items = await _repo.getOrGenerateTodayPlan();
      final doneMins = await _repo.getTotalMinutesToday();
      final bookmarks = await _repo.getBookmarkCount();
      final mastery = await LearnerAnalystService.instance.analyzeLearner();
      final examDate = await _repo.getExamDate();
      final readiness =
          await ReadinessEvaluatorService.instance.evaluateReadiness();
      final roadmap = StudyRoadmapPlanner.computePhase(
        profile: profile,
        examDate: examDate,
      );
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _focusMode = focusMode;
        _planItems = items;
        _completedMinutes = doneMins;
        _bookmarkCount = bookmarks;
        _mastery = mastery;
        _readiness = readiness;
        _roadmap = roadmap;
        _examDate = examDate;
        _loading = false;
      });
    } catch (e) {
      debugPrint('[TodayDashboard] _loadData error: $e');
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _toggleItem(DailyPlanItem item) async {
    await _repo.togglePlanItem(item);
    await _loadData();
  }

  Future<void> _selectFocusMode(String mode) async {
    if (mode == _focusMode) return;
    setState(() => _focusMode = mode);
    await _repo.getOrGenerateTodayPlan(
      forceRegenerate: true,
      focusModeOverride: mode,
    );
    await _loadData();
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
    await _loadData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '📅 Date d\'examen enregistrée (J-${picked.difference(now).inDays.clamp(0, 730)}) — plan recalibré !',
        ),
      ),
    );
  }

  Future<void> _changeDailyDuration() async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Durée du programme quotidien',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Le moteur ajuste exactement la durée des étapes à ton budget.',
                style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
              ),
              const SizedBox(height: 12),
              ...[
                (15, '15 min — Express (2 étapes clés)'),
                (30, '30 min — Essentiel (3 étapes)'),
                (45, '45 min — Équilibré (4 étapes · Recommandé)'),
                (60, '60 min — Soutenu (4 étapes approfondies)'),
                (90, '90 min — Intensif (4 étapes + Simulation)'),
              ].map((opt) {
                final (mins, label) = opt;
                final selected = _profile.dailyMinutes == mins;
                return ListTile(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  tileColor: selected ? HexColor(mariner50) : null,
                  leading: Icon(
                    LucideIcons.clock,
                    size: 20,
                    color: selected ? HexColor(mariner700) : HexColor(neutral60),
                  ),
                  title: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  trailing: selected
                      ? Icon(LucideIcons.circleCheck,
                          size: 20, color: HexColor(mariner700))
                      : null,
                  onTap: () => Navigator.pop(ctx, mins),
                );
              }),
            ],
          ),
        ),
      ),
    );

    if (chosen != null && chosen != _profile.dailyMinutes) {
      await _repo.saveProfile(_profile.copyWith(dailyMinutes: chosen));
      await _repo.getOrGenerateTodayPlan(forceRegenerate: true);
      await _loadData();
    }
  }

  Future<void> _launchAction(String route) async {
    if (route == 'tab:coach') {
      widget.onSwitchTab?.call(2);
      return;
    }
    Widget? dest;
    switch (route) {
      case 'practice:word_of_day':
        dest = const WordOfTheDayPage();
      case 'practice:pairing':
        dest = const PairingGame();
      case 'practice:scrambled_word':
        dest = const WordScramblePage();
      case 'practice:scrambled_sentence':
        dest = const Reflexes2026Page(initialTab: 0);
      case 'practice:speaking':
        dest = const Reflexes2026Page(initialTab: 2);
      case 'phase2:phonetics':
        dest = const PhoneticsLabPage();
      case 'phase2:vocab_graded':
        dest = const GradedVocabPage();
      case 'phase3:courses':
        dest = const CoursesPage();
      case 'phase3:adaptive':
        dest = const AdaptivePracticePage();
      case 'skill2026:reading':
        dest = const Reading2026Page();
      case 'skill2026:listening':
        dest = const Listening2026Page();
      case 'skill2026:writing':
        dest = const Writing2026Page();
      case 'skill2026:speaking':
        dest = const Speaking2026Page();
      case 'phase4:simulation2026':
      case RouteKey.simulationpage:
        dest = const FullSimulation2026Page();
      case RouteKey.miniSimulationTest:
        dest = const Reading2026Page();
    }
    if (dest != null) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => dest!));
    } else if (route.startsWith('/')) {
      await Navigator.of(context).pushNamed(route);
    }
    if (mounted) _loadData();
  }

  Color _skillColor(String skill) {
    switch (skill) {
      case 'reading':
        return HexColor('#6A5AE0');
      case 'listening':
        return HexColor('#FB8A00');
      case 'writing':
        return HexColor('#FD7366');
      case 'speaking':
        return HexColor('#24CE85');
      case 'reflexes':
        return HexColor(mariner700);
      default:
        return HexColor('#0288D1');
    }
  }

  IconData _skillIcon(String skill) {
    switch (skill) {
      case 'reading':
        return LucideIcons.bookOpen;
      case 'listening':
        return LucideIcons.headphones;
      case 'writing':
        return LucideIcons.penTool;
      case 'speaking':
        return LucideIcons.mic;
      case 'reflexes':
        return LucideIcons.zap;
      default:
        return LucideIcons.layers;
    }
  }

  (String phaseTag, String detail) _splitSubtitle(String subtitle) {
    final idx = subtitle.indexOf('·');
    if (idx > 0 && idx < 28) {
      return (
        subtitle.substring(0, idx).trim(),
        subtitle.substring(idx + 1).trim(),
      );
    }
    return ('ÉTAPE', subtitle);
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final totalPlanMins =
        _planItems.fold<int>(0, (s, e) => s + e.durationMinutes);
    final completedSteps = _planItems.where((e) => e.isCompleted).length;
    final progress = totalPlanMins == 0
        ? 0.0
        : (_completedMinutes / totalPlanMins).clamp(0.0, 1.0);

    // First uncompleted step = active Hero CTA!
    final nextIdx = _planItems.indexWhere((e) => !e.isCompleted);
    final DailyPlanItem? nextStep =
        nextIdx >= 0 ? _planItems[nextIdx] : null;
    final allDone = _planItems.isNotEmpty && nextStep == null;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      body: SafeArea(
        child: _loading
            ? const MyToeflSkeletonPage(cardCount: 4)
            : RefreshIndicator(
                onRefresh: _loadData,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Compact Header
                      _buildHeader(primary),
                      const SizedBox(height: 14),

                      // 2. Unified Score + Roadmap + Readiness Card (compact!)
                      _buildUnifiedScoreCard(primary),
                      const SizedBox(height: 14),

                      // 3. Above-the-fold Hero Next-Step Card (1-tap launch!)
                      _buildNextStepHero(
                        primary: primary,
                        nextStep: nextStep,
                        nextIdx: nextIdx,
                        allDone: allDone,
                        completedSteps: completedSteps,
                      ),
                      const SizedBox(height: 18),

                      // 4. Plan Controls (Focus mode + exact Duration + Regenerate + Progress)
                      _buildPlanControls(
                        primary: primary,
                        totalPlanMins: totalPlanMins,
                        progress: progress,
                      ),
                      const SizedBox(height: 12),

                      // 5. Connected Vertical Timeline of Today's Steps
                      ...List.generate(
                        _planItems.length,
                        (i) => _buildTimelineStep(
                          item: _planItems[i],
                          index: i,
                          isLast: i == _planItems.length - 1,
                          isCurrent: i == nextIdx,
                          primary: primary,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 6. Studio Sujet → TOEFL Card (custom topic transformer)
                      _buildStudioPromoCard(),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildHeader(Color primary) {
    final daysLeft = _examDate?.difference(DateTime.now()).inDays.clamp(0, 999);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Bonjour, ${_profile.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _pill(
                    'Niveau ${_profile.level}',
                    HexColor(mariner100),
                    HexColor(mariner900),
                  ),
                  _pill(
                    '🔥 ${_profile.streakDays} j',
                    const Color(0xFFFFF3E0),
                    const Color(0xFFE65100),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _pickExamDate,
                    child: _pill(
                      daysLeft != null ? 'J-$daysLeft ✎' : '+ Date examen',
                      const Color(0xFFEDE7F6),
                      const Color(0xFF4527A0),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await Navigator.of(context).pushNamed(RouteKey.bookmarkedpage);
            if (mounted) _loadData();
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE3EBF6)),
                ),
                child: Icon(
                  LucideIcons.bookmark,
                  color: HexColor(mariner900),
                  size: 19,
                ),
              ),
              if (_bookmarkCount > 0)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$_bookmarkCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUnifiedScoreCard(Color primary) {
    final weakest = _mastery?.weakestDomain;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MasteryProfilePage()),
        );
        if (mounted) _loadData();
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [HexColor(mariner900), HexColor(mariner600)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: HexColor(mariner900).withValues(alpha: 0.16),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  ToeflScoreScale.formatBand(_profile.overallScore),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    height: 1,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8, left: 3),
                  child: Text(
                    '/6',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Objectif ${ToeflScoreScale.formatBand(_profile.targetScore)}/6 · ≈ ${_profile.comparableScore120}/120',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _roadmap != null && _readiness != null
                            ? '${_roadmap!.badgeFr} · Maturité ${_readiness!.readinessPercent}%'
                            : 'Estimation pédagogique MYTOEFL (non officielle ETS)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(LucideIcons.chevronRight,
                    color: Colors.white70, size: 18),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _skillScoreChip('R', _profile.readingScore,
                    isWeakest: weakest?.domain == 'reading'),
                const SizedBox(width: 6),
                _skillScoreChip('L', _profile.listeningScore,
                    isWeakest: weakest?.domain == 'listening'),
                const SizedBox(width: 6),
                _skillScoreChip('W', _profile.writingScore,
                    isWeakest: weakest?.domain == 'writing'),
                const SizedBox(width: 6),
                _skillScoreChip('S', _profile.speakingScore,
                    isWeakest: weakest?.domain == 'speaking'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNextStepHero({
    required Color primary,
    required DailyPlanItem? nextStep,
    required int nextIdx,
    required bool allDone,
    required int completedSteps,
  }) {
    if (allDone) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFEAF7EE),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: HexColor(softGreen)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: HexColor(colorSuccess),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(LucideIcons.trophy,
                  color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Programme du jour terminé !',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Série maintenue (${_profile.streakDays} j). Envie d\'un bonus ? Essaie le Studio Sujet → TOEFL.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF2E7D32),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (nextStep == null) return const SizedBox.shrink();
    final stepColor = _skillColor(nextStep.skill);
    final (phaseTag, detail) = _splitSubtitle(nextStep.subtitle);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: primary.withValues(alpha: 0.25), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: 0.07),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: stepColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'ÉTAPE ${nextIdx + 1}/${_planItems.length} · $phaseTag',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: stepColor,
                  ),
                ),
              ),
              const Spacer(),
              Icon(LucideIcons.clock, size: 13, color: HexColor(neutral60)),
              const SizedBox(width: 4),
              Text(
                '${nextStep.durationMinutes} min',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: HexColor(neutral70),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            nextStep.title,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: HexColor(neutral60),
            ),
          ),
          const SizedBox(height: 13),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _launchAction(nextStep.actionRoute),
              icon: const Icon(LucideIcons.play, size: 17),
              label: Text(
                completedSteps == 0
                    ? 'Démarrer ma séance maintenant'
                    : 'Continuer — Étape ${nextIdx + 1}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanControls({
    required Color primary,
    required int totalPlanMins,
    required double progress,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Parcours du jour',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: HexColor(neutral90),
                    ),
                  ),
                  Text(
                    '$_completedMinutes / $totalPlanMins min · ${(progress * 100).round()} % accompli',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: HexColor(neutral60),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Recalculer le programme',
              icon: Icon(LucideIcons.refreshCw, size: 17, color: primary),
              onPressed: () async {
                await _repo.getOrGenerateTodayPlan(forceRegenerate: true);
                await _loadData();
              },
            ),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _changeDailyDuration,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFDCE5F2)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.slidersHorizontal,
                        size: 14, color: primary),
                    const SizedBox(width: 5),
                    Text(
                      '${_profile.dailyMinutes} min',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            backgroundColor: const Color(0xFFE3ECF8),
            valueColor: AlwaysStoppedAnimation<Color>(
              progress >= 1.0 ? HexColor(colorSuccess) : primary,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final opt in const [
                ('auto', 'Auto IA (Optimal)', LucideIcons.sparkles),
                ('mistakes', 'Corriger mes erreurs', LucideIcons.brain),
                ('exam_sprint', 'Sprint Examen', LucideIcons.timer),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: Icon(
                      opt.$3,
                      size: 14,
                      color: _focusMode == opt.$1
                          ? Colors.white
                          : HexColor(neutral70),
                    ),
                    label: Text(
                      opt.$2,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _focusMode == opt.$1
                            ? Colors.white
                            : HexColor(neutral90),
                      ),
                    ),
                    selected: _focusMode == opt.$1,
                    selectedColor: primary,
                    onSelected: (_) => _selectFocusMode(opt.$1),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTimelineStep({
    required DailyPlanItem item,
    required int index,
    required bool isLast,
    required bool isCurrent,
    required Color primary,
  }) {
    final color = _skillColor(item.skill);
    final (phaseTag, detail) = _splitSubtitle(item.subtitle);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left timeline rail + interactive step indicator
          SizedBox(
            width: 30,
            child: Column(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _toggleItem(item),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: item.isCompleted
                          ? HexColor(colorSuccess)
                          : (isCurrent ? primary : Colors.white),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: item.isCompleted
                            ? HexColor(colorSuccess)
                            : (isCurrent ? primary : const Color(0xFFCBD5E1)),
                        width: 2,
                      ),
                    ),
                    child: Center(
                      child: item.isCompleted
                          ? const Icon(LucideIcons.check,
                              size: 14, color: Colors.white)
                          : Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: isCurrent
                                    ? Colors.white
                                    : HexColor(neutral60),
                              ),
                            ),
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: item.isCompleted
                          ? HexColor(colorSuccess).withValues(alpha: 0.45)
                          : const Color(0xFFDCE4F0),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // Right step card
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _launchAction(item.actionRoute),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: item.isCompleted
                        ? const Color(0xFFF3FBF5)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: item.isCompleted
                          ? HexColor(softGreen)
                          : (isCurrent
                              ? primary.withValues(alpha: 0.45)
                              : const Color(0xFFE5ECF5)),
                      width: isCurrent ? 1.4 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.11),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(_skillIcon(item.skill),
                            color: color, size: 18),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  phaseTag,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: item.isCompleted
                                        ? HexColor(colorSuccess)
                                        : color,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${item.durationMinutes} min',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: HexColor(neutral60),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.title,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                decoration: item.isCompleted
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: HexColor(neutral90),
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              detail,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: HexColor(neutral60),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 17,
                        color: HexColor(neutral50),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudioPromoCard() {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const TopicToToeflPage()),
        );
        if (mounted) _loadData();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF3EEFF),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFF4527A0).withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF4527A0),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(LucideIcons.wandSparkles,
                  color: Colors.white, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Studio Sujet → TOEFL 2026',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: HexColor(neutral90),
                    ),
                  ),
                  Text(
                    'Transforme n\'importe quel sujet, texte ou fichier en 4 étapes TOEFL',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: HexColor(neutral60),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(LucideIcons.chevronRight,
                color: Color(0xFF4527A0), size: 18),
          ],
        ),
      ),
    );
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _skillScoreChip(
    String code,
    double score, {
    bool isWeakest = false,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        decoration: BoxDecoration(
          color: isWeakest
              ? Colors.amber.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
          border: isWeakest
              ? Border.all(color: Colors.amberAccent.withValues(alpha: 0.7))
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$code ',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              ToeflScoreScale.formatBand(score),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
