import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:toefl/core/intelligence/intelligence_models.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/intelligence/readiness_evaluator_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/core/resources/auto_test_harvester.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/pages/adaptive/adaptive_practice_page.dart';
import 'package:toefl/pages/courses/courses_page.dart';
import 'package:toefl/pages/courses/graded_vocab_page.dart';
import 'package:toefl/pages/courses/phonetics_lab_page.dart';
import 'package:toefl/pages/games/practice/pairing_game.dart';
import 'package:toefl/pages/games/practice/scrambled_sentence.dart';
import 'package:toefl/pages/games/practice/scrambled_word.dart';
import 'package:toefl/pages/games/practice/speaking_game.dart';
import 'package:toefl/pages/games/practice/word_of_the_day_page.dart';
import 'package:toefl/pages/intelligence/mastery_profile_page.dart';
import 'package:toefl/pages/intelligence/review_queue_page.dart';
import 'package:toefl/pages/placement/placement_test_page.dart';
import 'package:toefl/pages/reflexes/reflexes_2026_page.dart';
import 'package:toefl/pages/resources/enriched_resources_page.dart';
import 'package:toefl/pages/simulation2026/full_simulation_2026_page.dart';
import 'package:toefl/pages/skills2026/listening_2026_page.dart';
import 'package:toefl/pages/skills2026/reading_2026_page.dart';
import 'package:toefl/pages/skills2026/speaking_2026_page.dart';
import 'package:toefl/pages/skills2026/writing_2026_page.dart';
import 'package:toefl/pages/studio/topic_to_toefl_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Restructured Tab 2 — Hub d'Entraînement TOEFL iBT 2026:
/// - Clean category pills (Tout · Épreuves 2026 · Apprendre · Réflexes & Jeux)
/// - Smart Hero row: Priority skill launch + Studio Sujet → TOEFL 2026
/// - Clear 2×2 TOEFL 2026 Exam grid with live /6 bands & priority highlight
/// - Structured Learning path cards with live SQLite badges
/// - Compact 2-column grid for Reflexes & Quick Practice Workshops
/// - Non-intrusive Auto-Harvest card at bottom
class TrainingHubPage extends StatefulWidget {
  const TrainingHubPage({super.key, this.onSwitchTab, this.refreshSignal});

  final ValueChanged<int>? onSwitchTab;
  final ValueNotifier<int>? refreshSignal;

  @override
  State<TrainingHubPage> createState() => _TrainingHubPageState();
}

class _TrainingHubPageState extends State<TrainingHubPage> {
  LocalUserProfile _profile = const LocalUserProfile();
  MasteryProfileSnapshot? _mastery;
  ExamReadinessReport? _readiness;
  int _completedCourses = 0;
  int _generatedCourses = 0;
  int _vocabDue = 0;
  int _mistakesDue = 0;
  int _resourceDocs = 0;
  int _simCount = 0;
  String _activeFilter = 'all'; // all | exams | learn | workshops

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_loadHubStats);
    _loadHubStats();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_loadHubStats);
    super.dispose();
  }

  Future<void> _loadHubStats() async {
    try {
      final repo = StudyRepository.instance;
      final profile = await repo.getProfile();
      final mastery =
          await LearnerAnalystService.instance.analyzeLearner(persist: false);
      final readiness =
          await ReadinessEvaluatorService.instance.evaluateReadiness();
      final courseBest = await repo.getCourseBestScores();
      final genCourses =
          await IntelligenceRepository.instance.getApprovedGeneratedCourses();
      final vocabSrs = await repo.getVocabSrsMap();
      final mistakes = await repo.getPendingMistakes(limit: 100);
      final resStats = await ResourceRepository.instance.getStats();
      final sims = await repo.getExamSimulations(limit: 50);

      final today = StudyRepository.todayKey();
      final dueVocab = vocabSrs.values
          .where((v) =>
              v.nextReviewDate.isEmpty ||
              v.nextReviewDate.compareTo(today) <= 0)
          .length;

      if (!mounted) return;
      setState(() {
        _profile = profile;
        _mastery = mastery;
        _readiness = readiness;
        _completedCourses =
            courseBest.values.where((score) => score >= 70).length;
        _generatedCourses = genCourses.length;
        _vocabDue = dueVocab;
        _mistakesDue = mistakes.length;
        _resourceDocs = resStats.totalDocuments;
        _simCount = sims.length;
      });
    } catch (e) {
      debugPrint('[TrainingHub] _loadHubStats error: $e');
    }
  }

  Future<void> _openAndRefresh(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) _loadHubStats();
  }

  Widget _pageForSkill(String skill) {
    return switch (skill) {
      'reading' => const Reading2026Page(),
      'listening' => const Listening2026Page(),
      'writing' => const Writing2026Page(),
      'speaking' => const Speaking2026Page(),
      _ => const CoursesPage(),
    };
  }

  String _skillLabelFr(String skill) {
    return switch (skill) {
      'reading' => 'Reading',
      'listening' => 'Listening',
      'writing' => 'Writing',
      'speaking' => 'Speaking',
      _ => 'Grammaire',
    };
  }

  double _bandForSkill(String skill) {
    return switch (skill) {
      'reading' => _profile.readingScore,
      'listening' => _profile.listeningScore,
      'writing' => _profile.writingScore,
      'speaking' => _profile.speakingScore,
      _ => _profile.overallScore,
    };
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final totalCourses = 23 + _generatedCourses;
    final weakest = _mastery?.weakestDomain.domain ?? _profile.weakestSkill;
    final showExams = _activeFilter == 'all' || _activeFilter == 'exams';
    final showLearn = _activeFilter == 'all' || _activeFilter == 'learn';
    final showWorkshops =
        _activeFilter == 'all' || _activeFilter == 'workshops';

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadHubStats,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Clean Header
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Entraînement',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: HexColor(neutral90),
                            ),
                          ),
                          Text(
                            'Niveau ${_profile.level} · Objectif ${ToeflScoreScale.formatBand(_profile.targetScore)}/6 · TOEFL iBT 2026',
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
                      tooltip: 'Profil 30 compétences',
                      onPressed: () =>
                          _openAndRefresh(const MasteryProfilePage()),
                      icon: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE3EBF6)),
                        ),
                        child: Icon(LucideIcons.chartLine,
                            size: 18, color: primary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 2. Category Filter Pills (instant focus, zero clutter!)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final tab in const [
                        ('all', 'Tout', LucideIcons.layoutGrid),
                        ('exams', 'Épreuves 2026', LucideIcons.award),
                        ('learn', 'Apprendre', LucideIcons.graduationCap),
                        ('workshops', 'Réflexes & Jeux', LucideIcons.zap),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: Icon(
                              tab.$3,
                              size: 14,
                              color: _activeFilter == tab.$1
                                  ? Colors.white
                                  : HexColor(neutral70),
                            ),
                            label: Text(
                              tab.$2,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _activeFilter == tab.$1
                                    ? Colors.white
                                    : HexColor(neutral90),
                              ),
                            ),
                            selected: _activeFilter == tab.$1,
                            selectedColor: primary,
                            onSelected: (_) =>
                                setState(() => _activeFilter = tab.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 3. Smart Hero Duo: Priority Target + Topic Studio IA
                if (_activeFilter == 'all') ...[
                  Row(
                    children: [
                      Expanded(
                        child: _heroQuickCard(
                          icon: LucideIcons.target,
                          badge: 'PRIORITÉ',
                          title: _skillLabelFr(weakest),
                          subtitle:
                              '${ToeflScoreScale.formatBand(_bandForSkill(weakest))}/6 · Travailler maintenant',
                          gradient: [HexColor(mariner900), primary],
                          onTap: () =>
                              _openAndRefresh(_pageForSkill(weakest)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _heroQuickCard(
                          icon: LucideIcons.wandSparkles,
                          badge: 'STUDIO IA',
                          title: 'Sujet → TOEFL',
                          subtitle: 'Texte, lien ou sujet en 4 étapes',
                          gradient: const [
                            Color(0xFF311B92),
                            Color(0xFF5E35B1),
                          ],
                          onTap: () =>
                              _openAndRefresh(const TopicToToeflPage()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],

                // 4. SECTION 1 — LES 4 ÉPREUVES & SIMULATIONS TOEFL 2026
                if (showExams) ...[
                  _sectionHeader(
                    'Épreuves TOEFL iBT 2026',
                    'Ordre officiel ETS · Estimation /6',
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.05,
                    children: [
                      _skillTile(
                        title: '1. Reading',
                        band: _profile.readingScore,
                        isPriority: weakest == 'reading',
                        tasks: 'Complete Words · Academic',
                        icon: LucideIcons.bookOpen,
                        color: HexColor('#6A5AE0'),
                        onTap: () => _openAndRefresh(const Reading2026Page()),
                      ),
                      _skillTile(
                        title: '2. Listening',
                        band: _profile.listeningScore,
                        isPriority: weakest == 'listening',
                        tasks: 'US·UK·AU · 1 écoute stricte',
                        icon: LucideIcons.headphones,
                        color: HexColor('#FB8A00'),
                        onTap: () =>
                            _openAndRefresh(const Listening2026Page()),
                      ),
                      _skillTile(
                        title: '3. Writing',
                        band: _profile.writingScore,
                        isPriority: weakest == 'writing',
                        tasks: 'Email · Academic Discussion',
                        icon: LucideIcons.penTool,
                        color: HexColor('#FD7366'),
                        onTap: () => _openAndRefresh(const Writing2026Page()),
                      ),
                      _skillTile(
                        title: '4. Speaking',
                        band: _profile.speakingScore,
                        isPriority: weakest == 'speaking',
                        tasks: 'Interview · Audio .m4a',
                        icon: LucideIcons.mic,
                        color: HexColor('#24CE85'),
                        onTap: () => _openAndRefresh(const Speaking2026Page()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _moduleRow(
                    icon: LucideIcons.clipboardCheck,
                    color: HexColor(mariner800),
                    title: 'Simulation Complète 2026',
                    subtitle: _readiness != null
                        ? '6 blocs officiels · Maturité ${_readiness!.readinessPercent}%'
                        : '6 blocs officiels + estimation /6',
                    badgeText: _simCount > 0 ? '$_simCount faites' : '6 blocs',
                    onTap: () =>
                        _openAndRefresh(const FullSimulation2026Page()),
                  ),
                  _moduleRow(
                    icon: LucideIcons.gauge,
                    color: const Color(0xFF5E35B1),
                    title: 'Test de Niveau Complet (Pré-A1 → C1)',
                    subtitle: 'Recalibre tes 4 notes /6 et tes 30 compétences',
                    onTap: () => _openAndRefresh(const PlacementTestPage()),
                  ),
                  const SizedBox(height: 18),
                ],

                // 5. SECTION 2 — APPRENDRE & CORRIGER SES LACUNES
                if (showLearn) ...[
                  _sectionHeader(
                    'Apprendre & Consolider',
                    'Parcours progressif Pré-A1 → C1',
                  ),
                  const SizedBox(height: 10),
                  _moduleRow(
                    icon: LucideIcons.graduationCap,
                    color: HexColor('#2E7D32'),
                    title: 'Cours progressifs Pré-A1 → C1',
                    subtitle: _generatedCourses > 0
                        ? '23 leçons + $_generatedCourses cours IA · examens de passage'
                        : '$totalCourses leçons structurées + pratique guidée',
                    badgeText: '$_completedCourses/$totalCourses',
                    onTap: () => _openAndRefresh(const CoursesPage()),
                  ),
                  _moduleRow(
                    icon: LucideIcons.brain,
                    color: HexColor('#6A5AE0'),
                    title: 'Exercices Adaptatifs (Erreurs)',
                    subtitle: 'Répétition espacée SM-2 sur tes erreurs réelles',
                    badgeText: _mistakesDue > 0 ? '$_mistakesDue dues' : null,
                    badgeColor: const Color(0xFFD84315),
                    onTap: () => _openAndRefresh(const AdaptivePracticePage()),
                  ),
                  _moduleRow(
                    icon: LucideIcons.layers,
                    color: const Color(0xFF0277BD),
                    title: 'Vocabulaire Gradué (SRS)',
                    subtitle: 'Cartes flash Pré-A1 → C1 avec audio & exemples',
                    badgeText: _vocabDue > 0 ? '$_vocabDue à revoir' : null,
                    onTap: () => _openAndRefresh(const GradedVocabPage()),
                  ),
                  _moduleRow(
                    icon: LucideIcons.ear,
                    color: const Color(0xFF00897B),
                    title: 'Atelier Sons & Phonétique',
                    subtitle: 'Sons pièges FR→EN (TH, H, voyelles) + paires',
                    onTap: () => _openAndRefresh(const PhoneticsLabPage()),
                  ),
                  _moduleRow(
                    icon: LucideIcons.libraryBig,
                    color: primary,
                    title: 'Ressources Enrichies & RAG',
                    subtitle: 'Fiches validées Pré-A1→C1 & scripts audio',
                    badgeText: '$_resourceDocs fiches',
                    onTap: () => _openAndRefresh(const EnrichedResourcesPage()),
                  ),
                  if (_activeFilter == 'learn')
                    _moduleRow(
                      icon: LucideIcons.wandSparkles,
                      color: const Color(0xFF4527A0),
                      title: 'Studio Sujet → TOEFL 2026',
                      subtitle: 'Transforme n\'importe quel sujet en 4 étapes',
                      onTap: () => _openAndRefresh(const TopicToToeflPage()),
                    ),
                  const SizedBox(height: 18),
                ],

                // 6. SECTION 3 — RÉFLEXES 2026 & ATELIERS RAPIDES (Grille 2 colonnes compacte)
                if (showWorkshops) ...[
                  _sectionHeader(
                    'Réflexes 2026 & Ateliers Rapides',
                    'Sessions courtes 2–5 min · 100 % hors-ligne',
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 9,
                    crossAxisSpacing: 9,
                    childAspectRatio: 1.55,
                    children: [
                      _compactWorkshopCard(
                        icon: LucideIcons.zap,
                        color: primary,
                        title: 'Build a Sentence',
                        subtitle: 'Ordre SVOPT · Writing',
                        onTap: () => _openAndRefresh(
                            const Reflexes2026Page(initialTab: 0)),
                      ),
                      _compactWorkshopCard(
                        icon: LucideIcons.type,
                        color: const Color(0xFF5E35B1),
                        title: 'Complete Words',
                        subtitle: 'C-Test · Reading',
                        onTap: () => _openAndRefresh(
                            const Reflexes2026Page(initialTab: 1)),
                      ),
                      _compactWorkshopCard(
                        icon: LucideIcons.audioLines,
                        color: HexColor('#24CE85'),
                        title: 'Listen & Repeat',
                        subtitle: 'Audio + micro · Speaking',
                        onTap: () => _openAndRefresh(
                            const Reflexes2026Page(initialTab: 2)),
                      ),
                      _compactWorkshopCard(
                        icon: LucideIcons.bookMarked,
                        color: const Color(0xFF00897B),
                        title: 'Word of the Day',
                        subtitle: 'Dictionnaire + SRS',
                        onTap: () =>
                            _openAndRefresh(const WordOfTheDayPage()),
                      ),
                      _compactWorkshopCard(
                        icon: LucideIcons.arrowLeftRight,
                        color: const Color(0xFF7B1FA2),
                        title: 'Synonymes',
                        subtitle: 'Paires audio rapides',
                        onTap: () => _openAndRefresh(const PairingGame()),
                      ),
                      _compactWorkshopCard(
                        icon: LucideIcons.spellCheck,
                        color: const Color(0xFF1565C0),
                        title: 'Scrambled Word',
                        subtitle: 'Orthographe + indices',
                        onTap: () =>
                            _openAndRefresh(const WordScramblePage()),
                      ),
                      _compactWorkshopCard(
                        icon: LucideIcons.listOrdered,
                        color: const Color(0xFF0277BD),
                        title: 'Phrases Audio',
                        subtitle: 'Remettre dans l\'ordre',
                        onTap: () =>
                            _openAndRefresh(const SentenceScramblePage()),
                      ),
                      _compactWorkshopCard(
                        icon: LucideIcons.speech,
                        color: const Color(0xFF00838F),
                        title: 'Prononciation',
                        subtitle: 'Lecture guidée ≥ 75%',
                        onTap: () => _openAndRefresh(const SpeakingGame()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],

                // 7. Discreet Auto-Harvest & New Tests Card at the bottom
                const _AutoHarvestBanner(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11.5, color: HexColor(neutral60)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _heroQuickCard({
    required IconData icon,
    required String badge,
    required String title,
    required String subtitle,
    required List<Color> gradient,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: gradient.first.withValues(alpha: 0.2),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: Colors.white, size: 18),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _skillTile({
    required String title,
    required double band,
    required bool isPriority,
    required String tasks,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    final pct = (band / 6.0).clamp(0.0, 1.0);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isPriority ? color : const Color(0xFFE5ECF5),
            width: isPriority ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 18),
                ),
                const Spacer(),
                if (isPriority)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'PRIORITÉ',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  )
                else
                  Text(
                    '${ToeflScoreScale.formatBand(band)}/6',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: HexColor(neutral90),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tasks,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: HexColor(neutral60),
                  ),
                ),
              ],
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 5,
                backgroundColor: color.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moduleRow({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    String? badgeText,
    Color? badgeColor,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE5ECF5)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: color, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w700,
                        color: HexColor(neutral90),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: HexColor(neutral60),
                      ),
                    ),
                  ],
                ),
              ),
              if (badgeText != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (badgeColor ?? color).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: badgeColor ?? color,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(LucideIcons.chevronRight,
                  size: 17, color: HexColor(neutral50)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _compactWorkshopCard({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE5ECF5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, color: color, size: 16),
                ),
                const Spacer(),
                Icon(LucideIcons.arrowUpRight,
                    size: 15, color: HexColor(neutral50)),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: HexColor(neutral90),
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: HexColor(neutral60),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoHarvestBanner extends StatefulWidget {
  const _AutoHarvestBanner();

  @override
  State<_AutoHarvestBanner> createState() => _AutoHarvestBannerState();
}

class _AutoHarvestBannerState extends State<_AutoHarvestBanner> {
  final _harvester = AutoTestHarvesterService.instance;
  bool _enabled = true;
  bool _running = false;
  int _harvestedCount = 0;
  int _pendingReview = 0;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    try {
      final enabled = await _harvester.isAutoHarvestEnabled();
      final count = await ResourceRepository.instance.getHarvestedExamCount();
      final pending =
          await IntelligenceRepository.instance.getPendingReviewCount();
      if (!mounted) return;
      setState(() {
        _enabled = enabled;
        _harvestedCount = count;
        _pendingReview = pending;
      });
    } catch (e) {
      debugPrint('[AutoHarvestBanner] load error: $e');
    }
  }

  Future<void> _toggleAuto(bool v) async {
    await _harvester.setAutoHarvestEnabled(v);
    if (!mounted) return;
    setState(() => _enabled = v);
  }

  Future<void> _harvestNow() async {
    if (_running) return;
    setState(() => _running = true);
    final report = await _harvester.harvestFreshTestsNow();
    await _loadStatus();
    if (!mounted) return;
    setState(() => _running = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(report.message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5ECF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(LucideIcons.globe, color: primary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Collecteur Web & Tests IA',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: HexColor(neutral90),
                      ),
                    ),
                    Text(
                      '$_harvestedCount tests validés · $_pendingReview en attente',
                      style:
                          TextStyle(fontSize: 11.5, color: HexColor(neutral60)),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _enabled,
                activeThumbColor: primary,
                onChanged: _toggleAuto,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _running ? null : _harvestNow,
                  icon: _running
                      ? MyToeflInlineLoader(size: 15, color: primary)
                      : Icon(LucideIcons.sparkles, size: 16, color: primary),
                  label: Text(
                    _running ? 'Collecte...' : 'Chercher nouveaux tests',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (_pendingReview > 0) ...[
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ReviewQueuePage()),
                    );
                    if (mounted) _loadStatus();
                  },
                  child: Text('Valider ($_pendingReview)',
                      style: const TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
