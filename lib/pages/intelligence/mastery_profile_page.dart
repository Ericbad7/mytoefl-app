import 'package:flutter/material.dart';
import 'package:toefl/core/intelligence/adaptive_ranker_service.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/intelligence/readiness_evaluator_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/pages/adaptive/adaptive_practice_page.dart';
import 'package:toefl/pages/courses/courses_page.dart';
import 'package:toefl/pages/placement/placement_test_page.dart';
import 'package:toefl/pages/resources/enriched_resources_page.dart';
import 'package:toefl/pages/skills2026/listening_2026_page.dart';
import 'package:toefl/pages/skills2026/reading_2026_page.dart';
import 'package:toefl/pages/skills2026/speaking_2026_page.dart';
import 'package:toefl/pages/skills2026/writing_2026_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/progress_trend_chart.dart';

class MasteryProfilePage extends StatefulWidget {
  const MasteryProfilePage({super.key});

  @override
  State<MasteryProfilePage> createState() => _MasteryProfilePageState();
}

class _MasteryProfilePageState extends State<MasteryProfilePage> {
  final _analyst = LearnerAnalystService.instance;
  MasteryProfileSnapshot? _snapshot;
  ExamReadinessReport? _readiness;
  List<TrendPoint> _trendPoints = [];
  ({SubskillMastery subskill, double predictedGain})? _topRankedSubskill;
  int _rankerUpdates = 0;
  bool _loading = true;
  bool _adapting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final snap = await _analyst.analyzeLearner(persist: true);
    final readiness =
        await ReadinessEvaluatorService.instance.evaluateReadiness();
    final sessions =
        await StudyRepository.instance.getRecentSessions(limit: 12);
    final points = sessions.reversed.map((s) {
      final lbl = s.createdAt.length >= 10
          ? s.createdAt.substring(5, 10)
          : s.createdAt;
      return TrendPoint(label: lbl, valuePct: s.scorePercent.toDouble());
    }).toList();

    final allSubskills = snap.domains.expand((d) => d.subskills).toList();
    final ranked = await AdaptiveRankerService.instance.rankSubskills(
      subskills: allSubskills,
      userLevel: snap.estimatedCefr,
    );
    final rankerState = await AdaptiveRankerService.instance.loadWeights();

    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _readiness = readiness;
      _trendPoints = points;
      _topRankedSubskill = ranked.isNotEmpty ? ranked.first : null;
      _rankerUpdates = rankerState.updatesCount;
      _loading = false;
    });
  }

  Future<void> _adaptTodayPlan() async {
    setState(() => _adapting = true);
    await StudyRepository.instance.getOrGenerateTodayPlan(forceRegenerate: true);
    await _load();
    if (!mounted) return;
    setState(() => _adapting = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Programme du jour recalculé selon tes lacunes prioritaires !'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openRecommendation(LearningRecommendation rec) async {
    Widget target;
    if (rec.actionType == 'adaptive') {
      target = const AdaptivePracticePage();
    } else if (rec.actionType == 'course') {
      target = const CoursesPage();
    } else if (rec.actionType == 'resources') {
      target = const EnrichedResourcesPage();
    } else {
      target = switch (rec.actionTarget) {
        'reading' => const Reading2026Page(),
        'listening' => const Listening2026Page(),
        'writing' => const Writing2026Page(),
        'speaking' => const Speaking2026Page(),
        _ => const CoursesPage(),
      };
    }

    await Navigator.push(context, MaterialPageRoute(builder: (_) => target));
    if (mounted) await _load();
  }

  Color _colorForPct(double pct) {
    if (pct < 50) return const Color(0xFFD84315);
    if (pct < 70) return const Color(0xFFEF6C00);
    return const Color(0xFF2E7D32);
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final snap = _snapshot;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Profil de Compétences',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
        ),
        actions: [
          IconButton(
            tooltip: 'Actualiser l\'analyse',
            icon: Icon(Icons.refresh_rounded, color: primary),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _loading || snap == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Hero Summary Card
                  Container(
                    width: double.infinity,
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
                        const Text(
                          'MYTOEFL Intelligence • Learner Analyst',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    snap.estimatedCefr,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 32,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const Text(
                                    'Niveau estimé',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 44,
                              color: Colors.white24,
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${ToeflScoreScale.formatBand(snap.estimatedBand)} / ${ToeflScoreScale.formatBand(snap.targetBand)}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    'Maîtrise globale : ${snap.overallMasteryPct.round()} %',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Estimation pédagogique d\'entraînement (non officielle ETS).',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Phase 4: Objective Exam Readiness Gate Card
                  if (_readiness != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: _readiness!.isReady
                            ? const Color(0xFFE8F5E9)
                            : const Color(0xFFF6F5FF),
                        borderRadius: BorderRadius.circular(16),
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
                                    : Icons.shield_outlined,
                                color: _readiness!.isReady
                                    ? const Color(0xFF1B5E20)
                                    : const Color(0xFF4527A0),
                                size: 21,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Maturité Examen : ${_readiness!.statusLabelFr}',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                    color: HexColor(neutral90),
                                  ),
                                ),
                              ),
                              Text(
                                '${_readiness!.readinessPercent} %',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: _readiness!.isReady
                                      ? const Color(0xFF1B5E20)
                                      : const Color(0xFF4527A0),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: _readiness!.readinessPercent / 100.0,
                              minHeight: 7,
                              backgroundColor: Colors.white,
                              valueColor: AlwaysStoppedAnimation(
                                _readiness!.isReady
                                    ? const Color(0xFF2E7D32)
                                    : const Color(0xFF5E35B1),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _readiness!.verdictFr,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: HexColor(neutral70),
                            ),
                          ),
                          const SizedBox(height: 10),
                          ..._readiness!.checklist.map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    item.met
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    size: 16,
                                    color: item.met
                                        ? const Color(0xFF2E7D32)
                                        : HexColor(neutral50),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${item.labelFr} — ${item.detailFr}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: item.met
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: HexColor(neutral90),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Phase 5: Longitudinal Progress Trend Chart + On-device ML Ranker card
                  ProgressTrendChart(
                    points: _trendPoints,
                    targetPct: (snap.targetBand / 6.0 * 100.0).clamp(50.0, 98.0),
                    title: 'Courbe de progression (12 dernières séances)',
                  ),
                  if (_topRankedSubskill != null) ...[
                    const SizedBox(height: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        final sub = _topRankedSubskill!.subskill;
                        final dom = sub.domain;
                        _openRecommendation(
                          LearningRecommendation(
                            domain: dom,
                            subskillKey: sub.subskillKey,
                            priority: 1,
                            titleFr: sub.labelFr,
                            reasonFr: 'Cible optimale Ranker ML',
                            actionType: (dom == MasteryDomain.reading ||
                                    dom == MasteryDomain.listening ||
                                    dom == MasteryDomain.writing ||
                                    dom == MasteryDomain.speaking)
                                ? 'skill2026'
                                : (dom == MasteryDomain.vocabulary
                                    ? 'resources'
                                    : 'course'),
                            actionTarget: dom,
                            createdAt: DateTime.now().toIso8601String(),
                          ),
                        );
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
                            Icon(Icons.auto_graph_rounded,
                                color: primary, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Ranker ML embarqué · Gain max estimé (${(_topRankedSubskill!.predictedGain * 100).round()} %)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: HexColor(mariner900),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Cible optimale : « ${_topRankedSubskill!.subskill.labelFr} » (${_topRankedSubskill!.subskill.cefrLevel}) · $_rankerUpdates mise(s) à jour apprises.',
                                    style: TextStyle(
                                      fontSize: 11.8,
                                      color: HexColor(neutral70),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.play_arrow_rounded, color: primary),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),

                  // Adapt Today's Plan + Retake Placement Test Buttons
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: _adapting ? null : _adaptTodayPlan,
                          icon: _adapting
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.auto_fix_high_rounded,
                                  size: 17),
                          label: const Text(
                            'Adapter mon plan',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () async {
                            final done = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const PlacementTestPage(),
                              ),
                            );
                            if (done == true && mounted) await _load();
                          },
                          icon: Icon(Icons.assignment_turned_in_rounded,
                              size: 17, color: primary),
                          label: Text(
                            'Test de niveau',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: primary),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // 6 Domain Mastery Gauges
                  Text(
                    'Maîtrise par domaine (6 piliers)',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: HexColor(neutral90),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...snap.domains.map((d) {
                    final col = _colorForPct(d.masteryPct);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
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
                                  d.labelFr,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: HexColor(neutral90),
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: col.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  d.statusLabelFr,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: col,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${d.masteryPct.round()} %',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: col,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: (d.masteryPct / 100.0).clamp(0.0, 1.0),
                              minHeight: 8,
                              backgroundColor: HexColor(neutral20),
                              valueColor: AlwaysStoppedAnimation(col),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Point à travailler : ${d.weakestSubskill.labelFr} (${d.weakestSubskill.masteryPct.round()} %)',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: HexColor(neutral60),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 18),

                  // Trainer Recommendations
                  Text(
                    'Recommandations du Formateur',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: HexColor(neutral90),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...snap.recommendations.map((rec) {
                    final isCritical = rec.priority == 1;
                    final badgeColor = isCritical
                        ? const Color(0xFFD84315)
                        : (rec.priority == 2
                            ? const Color(0xFFEF6C00)
                            : primary);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _openRecommendation(rec),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: badgeColor.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isCritical
                                    ? Icons.priority_high_rounded
                                    : Icons.lightbulb_rounded,
                                color: badgeColor,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      rec.titleFr,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: HexColor(neutral90),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      rec.reasonFr,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.35,
                                        color: HexColor(neutral70),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded,
                                  color: badgeColor),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 18),

                  // Dynamic Subskills Detail
                  Text(
                    'Détail des ${snap.domains.fold<int>(0, (acc, d) => acc + d.subskills.length)} sous-compétences',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: HexColor(neutral90),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...snap.domains.map(
                    (d) => Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: HexColor(neutral40)),
                      ),
                      child: ExpansionTile(
                        title: Text(
                          '${d.labelFr} (${d.masteryPct.round()} %)',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        children: d.subskills.map((s) {
                          final sc = _colorForPct(s.masteryPct);
                          return ListTile(
                            dense: true,
                            title: Text(
                              s.labelFr,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              'Niveau ${s.cefrLevel} • ${s.attempts} essais',
                              style: TextStyle(
                                  fontSize: 11, color: HexColor(neutral60)),
                            ),
                            trailing: Text(
                              '${s.masteryPct.round()} %',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: sc,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
