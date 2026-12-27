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
  int _completedMinutes = 0;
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
    final profile = await _repo.getProfile();
    final items = await _repo.getOrGenerateTodayPlan();
    final doneMins = await _repo.getTotalMinutesToday();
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
      _planItems = items;
      _completedMinutes = doneMins;
      _mastery = mastery;
      _readiness = readiness;
      _roadmap = roadmap;
      _examDate = examDate;
      _loading = false;
    });
  }

  Future<void> _toggleItem(DailyPlanItem item) async {
    await _repo.togglePlanItem(item);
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
          '📅 Date d\'examen mise à jour (J-${picked.difference(now).inDays.clamp(0, 730)}) — plan recalibré !',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _changeDailyDuration() async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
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
              const SizedBox(height: 6),
              Text(
                'Le plan TOEFL iBT 2026 du jour sera automatiquement adapté.',
                style: TextStyle(fontSize: 13, color: HexColor(neutral60)),
              ),
              const SizedBox(height: 16),
              ...[
                (30, '30 min — Essentiel (3 blocs)'),
                (45, '45 min — Équilibré (4 blocs)'),
                (60, '60 min — Soutenu (5 blocs)'),
                (90, '90 min — Intensif (5 blocs + Simulation)'),
              ].map((opt) {
                final (mins, label) = opt;
                final selected = _profile.dailyMinutes == mins;
                return ListTile(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  tileColor: selected ? HexColor(mariner100) : null,
                  leading: Icon(
                    Icons.schedule_rounded,
                    color: selected ? HexColor(mariner700) : HexColor(neutral60),
                  ),
                  title: Text(
                    label,
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  trailing: selected
                      ? Icon(Icons.check_circle, color: HexColor(mariner700))
                      : null,
                  onTap: () => Navigator.pop(ctx, mins),
                );
              }),
            ],
          ),
        );
      },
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
    if (route == 'practice:word_of_day') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const WordOfTheDayPage()),
      );
    } else if (route == 'practice:pairing') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PairingGame()),
      );
    } else if (route == 'practice:scrambled_word') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const WordScramblePage()),
      );
    } else if (route == 'practice:scrambled_sentence') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Reflexes2026Page(initialTab: 0)),
      );
    } else if (route == 'practice:speaking') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Reflexes2026Page(initialTab: 2)),
      );
    } else if (route == 'phase2:phonetics') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PhoneticsLabPage()),
      );
    } else if (route == 'phase2:vocab_graded') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const GradedVocabPage()),
      );
    } else if (route == 'phase3:courses') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CoursesPage()),
      );
    } else if (route == 'phase3:adaptive') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdaptivePracticePage()),
      );
    } else if (route == 'skill2026:reading') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Reading2026Page()),
      );
    } else if (route == 'skill2026:listening') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Listening2026Page()),
      );
    } else if (route == 'skill2026:writing') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Writing2026Page()),
      );
    } else if (route == 'skill2026:speaking') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Speaking2026Page()),
      );
    } else if (route == 'phase4:simulation2026' ||
        route == RouteKey.simulationpage) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const FullSimulation2026Page()),
      );
    } else if (route == RouteKey.miniSimulationTest) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Reading2026Page()),
      );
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
        return HexColor('#2BBDFB');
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
        return LucideIcons.languages;
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final totalPlanMins =
        _planItems.fold<int>(0, (s, e) => s + e.durationMinutes);
    final progress = totalPlanMins == 0
        ? 0.0
        : (_completedMinutes / totalPlanMins).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      body: SafeArea(
        child: _loading
            ? const MyToeflSkeletonPage(cardCount: 5)
            : RefreshIndicator(
                onRefresh: _loadData,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Bonjour, ${_profile.name}',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: HexColor(neutral90),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    _pill(
                                      'CECRL ${_profile.overallCefr}',
                                      HexColor(mariner100),
                                      HexColor(mariner900),
                                    ),
                                    _pill(
                                      '🔥 ${_profile.streakDays} j',
                                      HexColor('#FFF3E0'),
                                      HexColor('#E65100'),
                                    ),
                                    if (_examDate != null)
                                      InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: _pickExamDate,
                                        child: _pill(
                                          '⏳ J-${_examDate!.difference(DateTime.now()).inDays.clamp(0, 999)} ✎',
                                          const Color(0xFFEDE7F6),
                                          const Color(0xFF4527A0),
                                        ),
                                      )
                                    else
                                      InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: _pickExamDate,
                                        child: _pill(
                                          '📅 Fixer date examen',
                                          const Color(0xFFEDE7F6),
                                          const Color(0xFF4527A0),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => Navigator.of(context)
                                .pushNamed(RouteKey.bookmarkedpage),
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: HexColor(mariner100),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.bookmarks_rounded,
                                color: HexColor(mariner900),
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // TOEFL iBT 2026 Score Card (1-6 + /120 equivalent)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [HexColor(mariner800), HexColor(mariner600)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Estimation TOEFL iBT 2026',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Text(
                                    'Objectif : ${ToeflScoreScale.formatBand(_profile.targetScore)}/6 (${ToeflScoreScale.cefrForBand(_profile.targetScore)})',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  ToeflScoreScale.formatBand(
                                      _profile.overallScore),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 40,
                                    fontWeight: FontWeight.w900,
                                    height: 1,
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.only(bottom: 4, left: 4),
                                  child: Text(
                                    '/ 6',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '≈ ${_profile.comparableScore120} / 120',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            // Official 2026 order: Reading -> Listening -> Writing -> Speaking
                            Row(
                              children: [
                                _skillScoreChip('Reading', _profile.readingScore),
                                const SizedBox(width: 8),
                                _skillScoreChip(
                                    'Listening', _profile.listeningScore),
                                const SizedBox(width: 8),
                                _skillScoreChip('Writing', _profile.writingScore),
                                const SizedBox(width: 8),
                                _skillScoreChip(
                                    'Speaking', _profile.speakingScore),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (_readiness != null && _roadmap != null) ...[
                        const SizedBox(height: 12),
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const MasteryProfilePage()),
                            );
                            if (mounted) _loadData();
                          },
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: _readiness!.isReady
                                  ? const Color(0xFFE8F5E9)
                                  : const Color(0xFFF6F5FF),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _readiness!.isReady
                                    ? HexColor(softGreen)
                                    : const Color(0xFFD1C4E9),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      _readiness!.isReady
                                          ? Icons.verified_rounded
                                          : Icons.flag_rounded,
                                      color: _readiness!.isReady
                                          ? const Color(0xFF1B5E20)
                                          : const Color(0xFF4527A0),
                                      size: 18,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        _roadmap!.titleFr,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: HexColor(neutral90),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: _readiness!.isReady
                                            ? const Color(0xFF2E7D32)
                                            : const Color(0xFF5E35B1),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '${_readiness!.statusLabelFr} · ${_readiness!.readinessPercent}%',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _roadmap!.guidanceFr,
                                  style: TextStyle(
                                    fontSize: 11.8,
                                    height: 1.35,
                                    color: HexColor(neutral70),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (_mastery != null) ...[
                        const SizedBox(height: 14),
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const MasteryProfilePage()),
                            );
                            if (mounted) _loadData();
                          },
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: HexColor(mariner50),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: HexColor(mariner200)),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: HexColor(mariner100),
                                  child: Icon(Icons.insights_rounded,
                                      color: primary, size: 20),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Priorité du Formateur : ${_mastery!.weakestDomain.labelFr} (${_mastery!.weakestDomain.masteryPct.round()} %)',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: HexColor(neutral90),
                                        ),
                                      ),
                                      Text(
                                        'Axe ciblé : ${_mastery!.weakestDomain.weakestSubskill.labelFr} • Voir tes 30 compétences',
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
                                Icon(Icons.chevron_right_rounded,
                                    color: primary),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const TopicToToeflPage()),
                          );
                          if (mounted) _loadData();
                        },
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3EEFF),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF4527A0)
                                  .withValues(alpha: 0.28),
                            ),
                          ),
                          child: Row(
                            children: [
                              const CircleAvatar(
                                radius: 18,
                                backgroundColor: Color(0xFF4527A0),
                                child: Icon(Icons.auto_fix_high_rounded,
                                    color: Colors.white, size: 19),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Studio Sujet → TOEFL 2026 (IA)',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: HexColor(neutral90),
                                      ),
                                    ),
                                    Text(
                                      'Donne un sujet, texte, fichier ou lien → parcours R·L·W·S pas à pas',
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
                              const Icon(Icons.chevron_right_rounded,
                                  color: Color(0xFF4527A0)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Daily Plan Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Programme du jour',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: HexColor(neutral90),
                                  ),
                                ),
                                Text(
                                  '$_completedMinutes / $totalPlanMins min complétées',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: HexColor(neutral60),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Régénérer le programme du jour',
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(6),
                                icon: Icon(Icons.refresh_rounded,
                                    size: 19, color: primary),
                                onPressed: () async {
                                  await _repo.getOrGenerateTodayPlan(
                                      forceRegenerate: true);
                                  await _loadData();
                                },
                              ),
                              TextButton.icon(
                                onPressed: _changeDailyDuration,
                                icon: Icon(Icons.tune_rounded,
                                    size: 18, color: primary),
                                label: Text(
                                  '${_profile.dailyMinutes} min',
                                  style: TextStyle(
                                    color: primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 8,
                          backgroundColor: HexColor(mariner100),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            progress >= 1.0
                                ? HexColor(colorSuccess)
                                : primary,
                          ),
                        ),
                      ),
                      if (progress >= 1.0 && _planItems.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: HexColor(softGreen)),
                          ),
                          child: const Text(
                            '🎉 Bravo ! Objectif du jour atteint — ta série continue !',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1B5E20),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),

                      // Plan checklist cards
                      ..._planItems.map((item) {
                        final color = _skillColor(item.skill);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _launchAction(item.actionRoute),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: item.isCompleted
                                    ? HexColor('#F2FBF4')
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: item.isCompleted
                                      ? HexColor(softGreen)
                                      : HexColor(neutral40),
                                ),
                              ),
                              child: Row(
                                children: [
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _toggleItem(item),
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        item.isCompleted
                                            ? Icons.check_circle_rounded
                                            : Icons.radio_button_unchecked_rounded,
                                        color: item.isCompleted
                                            ? HexColor(colorSuccess)
                                            : HexColor(neutral50),
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(_skillIcon(item.skill),
                                        color: color, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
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
                                          '${item.durationMinutes} min • ${item.subtitle}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: HexColor(neutral60),
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: primary,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 6),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    onPressed: () =>
                                        _launchAction(item.actionRoute),
                                    child: const Text(
                                      'Go',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                      const SizedBox(height: 16),

                      // Quick Actions
                      Text(
                        'Accès rapides',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: HexColor(neutral90),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _quickCard(
                              title: 'Cours\nPré-A1→C1',
                              icon: Icons.school_rounded,
                              bg: HexColor(mariner100),
                              fg: HexColor(mariner900),
                              onTap: () => _launchAction('phase3:courses'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _quickCard(
                              title: 'Difficultés\nAdaptatif',
                              icon: Icons.psychology_rounded,
                              bg: HexColor('#EDE7F6'),
                              fg: HexColor('#5E35B1'),
                              onTap: () => _launchAction('phase3:adaptive'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _quickCard(
                              title: 'Coach IA\nFR / EN',
                              icon: Icons.auto_awesome_rounded,
                              bg: HexColor('#E8F5E9'),
                              fg: HexColor('#2E7D32'),
                              onTap: () => widget.onSwitchTab?.call(2),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _skillScoreChip(String label, double score) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              '${ToeflScoreScale.formatBand(score)}/6',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickCard({
    required String title,
    required IconData icon,
    required Color bg,
    required Color fg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: fg, size: 24),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w800,
                fontSize: 13,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
