import 'package:flutter/material.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/pages/placement/placement_test_page.dart';
import 'package:toefl/remote/local/shared_pref/auth_shared_preferences.dart';
import 'package:toefl/remote/local/shared_pref/onboarding_shared_preferences.dart';
import 'package:toefl/routes/route_key.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';
import 'package:toefl/utils/local_notification.dart';

/// Guided 5-Step TOEFL Academy Startup Funnel (inspired by ETS TestReady, Magoosh & BestMyTest):
/// Step 1: Welcome & TOEFL iBT 2026 promise (4 skills, 1-6 scale, adaptive)
/// Step 2: Personal Goal, Target Score (/6) & Exam Date Deadline (J-XX countdown)
/// Step 3: Daily Study Commitment (30-90 min) & Daily Reminder time
/// Step 4: Level Evaluation Choice (Recommended Full Diagnostic Test ~7 min OR Manual CEFR)
/// Step 5: Personalized Study Plan Ready summary -> Launch!
class OnBoarding extends StatefulWidget {
  const OnBoarding({super.key});

  @override
  State<OnBoarding> createState() => _OnBoardingState();
}

class _OnBoardingState extends State<OnBoarding> {
  final PageController _pageController = PageController();
  final TextEditingController _nameController = TextEditingController();

  int _step = 0; // 0..4
  String _goalReason = 'Master / Université';
  double _selectedTarget = 5.0; // Recommandé Master (C1)
  DateTime _examDate = DateTime.now().add(const Duration(days: 60));
  int _selectedDailyMinutes = 45;
  int _reminderHour = 19;
  int _reminderMinute = 0;
  String _selectedLevel = 'B1';
  bool _chooseManualLevel = false;
  bool _isSaving = false;

  static const _reasons = [
    ('Master / Université', Icons.school_rounded),
    ('Échange / Mobilité', Icons.flight_takeoff_rounded),
    ('Carrière / Visa', Icons.work_outline_rounded),
    ('Maîtriser l\'anglais C1', Icons.trending_up_rounded),
  ];

  static const _targets = [
    (4.0, '4/6 · B2', 'Admission standard'),
    (4.5, '4,5/6 · B2+', 'Bon niveau académique'),
    (5.0, '5/6 · C1', 'Recommandé Master'),
    (5.5, '5,5/6 · C1+', 'Universités sélectives'),
    (6.0, '6/6 · C2', 'Excellence'),
  ];

  static const _durations = [
    (30, '30 min / jour', 'Essentiel · 3 blocs ciblés'),
    (45, '45 min / jour', 'Équilibré · Recommandé (4 blocs)'),
    (60, '60 min / jour', 'Soutenu · Progression rapide'),
    (90, '90 min / jour', 'Intensif · Prépa accélérée + Simulation'),
  ];

  static const _levels = [
    ('Pré-A1', 'Débutant absolu (0 → 1/6)', 'Partir de zéro : alphabet, sons, phrases très simples'),
    ('A1', 'Débutant (1,5/6)', 'Présent simple, questions do/does et survie quotidienne'),
    ('A2', 'Élémentaire (2–2,5/6)', 'Passé, futur, comparatifs et paragraphes courts'),
    ('B1', 'Intermédiaire (3–3,5/6)', 'Structurer les phrases et démarrer le TOEFL 2026'),
    ('B2', 'Intermédiaire + (4–4,5/6)', 'Aisance académique et précision'),
    ('C1', 'Avancé (5+/6)', 'Perfectionnement C1–C2 pour Master'),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _goToStep(int next) {
    setState(() => _step = next);
    _pageController.animateToPage(
      next,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _examDate,
      firstDate: now.add(const Duration(days: 7)),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (picked != null && mounted) {
      setState(() => _examDate = picked);
    }
  }

  Future<void> _launchDiagnosticTest() async {
    await StudyRepository.instance.saveExamGoalMeta(
      examDate: _examDate,
      goalReason: _goalReason,
    );
    await NotificationHelper.scheduleDailyStudyReminder(
      hour: _reminderHour,
      minute: _reminderMinute,
    );
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlacementTestPage(
          fromOnboarding: true,
          initialName: _nameController.text,
          targetScore: _selectedTarget,
          dailyMinutes: _selectedDailyMinutes,
          reminderHour: _reminderHour,
          reminderMinute: _reminderMinute,
        ),
      ),
    );
  }

  Future<void> _finishManualSetup() async {
    setState(() => _isSaving = true);
    final repo = StudyRepository.instance;
    final profile = repo.profileWithInitialScores(
      name: _nameController.text,
      level: _selectedLevel,
      targetScore: _selectedTarget,
      dailyMinutes: _selectedDailyMinutes,
      reminderHour: _reminderHour,
      reminderMinute: _reminderMinute,
    );
    await repo.saveProfile(profile);
    await repo.saveExamGoalMeta(
      examDate: _examDate,
      goalReason: _goalReason,
    );
    await repo.getOrGenerateTodayPlan(forceRegenerate: true);
    await NotificationHelper.scheduleDailyStudyReminder(
      hour: _reminderHour,
      minute: _reminderMinute,
    );

    await OnBoardingSharedPreference().setOnboardingFalse();
    await AuthSharedPreference().saveBearerToken('Bearer local-solo-mode');
    await AuthSharedPreference().saveVerifiedAccount(true);

    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil(
      RouteKey.main,
      (route) => false,
    );
  }

  int get _daysUntilExam =>
      _examDate.difference(DateTime.now()).inDays.clamp(1, 730);

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // Top step progress header
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 6),
              child: Row(
                children: [
                  if (_step > 0)
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => _goToStep(_step - 1),
                    )
                  else
                    const SizedBox(width: 12),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: (_step + 1) / 5,
                        minHeight: 6,
                        backgroundColor: HexColor(mariner100),
                        valueColor: AlwaysStoppedAnimation(primary),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${_step + 1}/5',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: primary,
                    ),
                  ),
                ],
              ),
            ),

            // 5-Step PageView
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _buildStep1Welcome(primary),
                  _buildStep2GoalAndDeadline(primary),
                  _buildStep3PaceAndReminder(primary),
                  _buildStep4LevelEvaluation(primary),
                  _buildStep5PlanReady(primary),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- STEP 1: WELCOME & TOEFL 2026 PROMISE ----------------
  Widget _buildStep1Welcome(Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: HexColor(mariner100),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'Format officiel TOEFL iBT 2026 • Échelle 1–6',
              style: TextStyle(
                color: HexColor(mariner900),
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Atteins ton score TOEFL avec un plan sur mesure',
            style: TextStyle(
              fontSize: 27,
              height: 1.2,
              fontWeight: FontWeight.w900,
              color: HexColor(mariner900),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'MYTOEFL combine un diagnostic précis, un parcours quotidien adaptatif, un Coach IA personnel et des épreuves 100 % alignées sur le TOEFL iBT 2026.',
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: HexColor(neutral60),
            ),
          ),
          const SizedBox(height: 24),
          _featureRow(
            Icons.insights_rounded,
            primary,
            'Diagnostic sur 6 domaines & 24 compétences',
            'Identifie immédiatement tes lacunes réelles avant de travailler.',
          ),
          _featureRow(
            Icons.calendar_today_rounded,
            HexColor('#6A5AE0'),
            'Plan quotidien piloté par tes priorités',
            'De 30 à 90 min/jour, avec compte à rebours jusqu\'au jour J.',
          ),
          _featureRow(
            Icons.auto_awesome_rounded,
            const Color(0xFF2E7D32),
            'Coach IA + Voix Neurales & Mode Hors-ligne',
            'Cours, exercices interactifs et simulations disponibles sans Internet.',
          ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _goToStep(1),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text(
                'Construire mon plan TOEFL 2026',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------- STEP 2: GOAL, TARGET /6 & EXAM DEADLINE ----------------
  Widget _buildStep2GoalAndDeadline(Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Quel est ton objectif ?',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Comme sur les plateformes TOEFL spécialisées, ton plan s\'adapte à ton score cible et à ta date d\'examen.',
            style: TextStyle(fontSize: 13, color: HexColor(neutral60)),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            decoration: InputDecoration(
              labelText: 'Ton prénom (optionnel)',
              hintText: 'Ex : Alex',
              filled: true,
              fillColor: HexColor(neutral20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Pourquoi passes-tu le TOEFL ?',
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _reasons.map((r) {
              final (label, icon) = r;
              final sel = _goalReason == label;
              return ChoiceChip(
                avatar: Icon(icon,
                    size: 16, color: sel ? Colors.white : primary),
                label: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : HexColor(neutral90),
                  ),
                ),
                selected: sel,
                selectedColor: primary,
                onSelected: (_) => setState(() => _goalReason = label),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),
          Text(
            'Score cible officiel (/6)',
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _targets.map((t) {
              final (band, label, _) = t;
              final sel = _selectedTarget == band;
              return ChoiceChip(
                label: Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: sel ? Colors.white : HexColor(neutral90),
                  ),
                ),
                selected: sel,
                selectedColor: primary,
                onSelected: (_) => setState(() => _selectedTarget = band),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),
          Text(
            'Quand souhaites-tu passer l\'examen ?',
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              (30, 'Dans 1 mois'),
              (60, 'Dans 2 mois'),
              (90, 'Dans 3 mois'),
              (150, 'Dans 5 mois'),
            ].map((opt) {
              final (days, lbl) = opt;
              final diff = (_daysUntilExam - days).abs();
              final sel = diff <= 3;
              return ChoiceChip(
                label: Text(
                  lbl,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : HexColor(neutral90),
                  ),
                ),
                selected: sel,
                selectedColor: primary,
                onSelected: (_) => setState(() =>
                    _examDate = DateTime.now().add(Duration(days: days))),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _pickCustomDate,
            icon: Icon(Icons.calendar_month_rounded, size: 18, color: primary),
            label: Text(
              'Date cible : ${_examDate.day.toString().padLeft(2, '0')}/${_examDate.month.toString().padLeft(2, '0')}/${_examDate.year} (J-$_daysUntilExam) — Modifier',
              style: TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w700, color: primary),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _goToStep(2),
              child: const Text('Continuer',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------- STEP 3: DAILY PACE & STUDY REMINDER ----------------
  Widget _buildStep3PaceAndReminder(Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ton rythme quotidien',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'La régularité bat toujours les longues sessions ponctuelles. Choisis un rythme tenable chaque jour.',
            style: TextStyle(fontSize: 13, color: HexColor(neutral60)),
          ),
          const SizedBox(height: 16),
          ..._durations.map((d) {
            final (mins, title, subtitle) = d;
            final sel = _selectedDailyMinutes == mins;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _selectedDailyMinutes = mins),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: sel ? HexColor(mariner50) : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: sel ? primary : HexColor(neutral40),
                      width: sel ? 1.8 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.schedule_rounded,
                          color: sel ? primary : HexColor(neutral60)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    color: HexColor(neutral90))),
                            Text(subtitle,
                                style: TextStyle(
                                    fontSize: 12, color: HexColor(neutral60))),
                          ],
                        ),
                      ),
                      if (sel) Icon(Icons.check_circle, color: primary),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 14),
          Text(
            'Heure de rappel quotidien (notification)',
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              (8, 0, '08h00 · Matin'),
              (12, 30, '12h30 · Pause'),
              (19, 0, '19h00 · Soir'),
              (21, 0, '21h00 · Calme'),
            ].map((t) {
              final (h, m, lbl) = t;
              final sel = _reminderHour == h && _reminderMinute == m;
              return ChoiceChip(
                label: Text(
                  lbl,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : HexColor(neutral90),
                  ),
                ),
                selected: sel,
                selectedColor: primary,
                onSelected: (_) => setState(() {
                  _reminderHour = h;
                  _reminderMinute = m;
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _goToStep(3),
              child: const Text('Continuer',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------- STEP 4: EVALUATION CHOICE (DIAGNOSTIC VS MANUAL) ----------------
  Widget _buildStep4LevelEvaluation(Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Évaluons ton niveau de départ',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Pour un programme vraiment personnalisé, le test diagnostic mesure tes 5 compétences réelles en 7 minutes.',
            style: TextStyle(fontSize: 13.5, color: HexColor(neutral60)),
          ),
          const SizedBox(height: 18),

          // Recommended: Full Diagnostic Placement Test
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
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
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'RECOMMANDÉ • MÉTHODE ACADÉMIE TOEFL',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Test de Niveau Complet (~7 min)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Grammaire · Reading · Listening audio · Writing · Speaking → calcule tes scores /6 et calibre tes 24 sous-compétences.',
                  style: TextStyle(
                      color: Colors.white70, fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: HexColor(mariner900),
                    ),
                    onPressed: _launchDiagnosticTest,
                    icon: const Icon(Icons.assignment_turned_in_rounded),
                    label: const Text(
                      'Passer le diagnostic maintenant',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Option 1b: Zero-English Beginner direct start (Pré-A1)
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              setState(() => _selectedLevel = 'Pré-A1');
              _goToStep(4);
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFE0F2F1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF00897B), width: 1.4),
              ),
              child: const Row(
                children: [
                  Icon(Icons.spa_rounded, color: Color(0xFF00695C)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Je débute totalement de zéro (Pré-A1)',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            color: Color(0xFF004D40),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Parcours progressif en français : sons, bases BE/HAVE & vocabulaire essentiel avant le TOEFL.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF00695C),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.arrow_forward_ios_rounded,
                      size: 16, color: Color(0xFF00695C)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Alternative: Manual CEFR selection
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () =>
                setState(() => _chooseManualLevel = !_chooseManualLevel),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: HexColor(neutral20),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: HexColor(neutral40)),
              ),
              child: Row(
                children: [
                  Icon(Icons.bolt_rounded, color: primary),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Je connais déjà mon niveau (démarrer sans test)',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                  ),
                  Icon(
                    _chooseManualLevel
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: HexColor(neutral60),
                  ),
                ],
              ),
            ),
          ),

          if (_chooseManualLevel) ...[
            const SizedBox(height: 12),
            ..._levels.map((item) {
              final (code, title, desc) = item;
              final sel = _selectedLevel == code;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _selectedLevel = code),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: sel ? HexColor(mariner50) : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: sel ? primary : HexColor(neutral40),
                        width: sel ? 1.8 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: sel ? primary : HexColor(neutral20),
                          child: Text(
                            code,
                            style: TextStyle(
                              color: sel ? Colors.white : HexColor(neutral90),
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5)),
                              Text(desc,
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      color: HexColor(neutral60))),
                            ],
                          ),
                        ),
                        if (sel) Icon(Icons.check_circle, color: primary),
                      ],
                    ),
                  ),
                ),
              );
            }),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _goToStep(4),
                child: const Text('Voir mon plan personnalisé',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------- STEP 5: PERSONALIZED STUDY PLAN READY ----------------
  Widget _buildStep5PlanReady(Color primary) {
    final name = _nameController.text.trim().isEmpty
        ? 'Candidat TOEFL'
        : _nameController.text.trim();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: CircleAvatar(
              radius: 34,
              backgroundColor: const Color(0xFFE8F5E9),
              child: const Icon(Icons.check_circle_rounded,
                  color: Color(0xFF2E7D32), size: 42),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'Ton plan TOEFL 2026 est prêt, $name !',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: HexColor(neutral90),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Column(
              children: [
                _summaryRow('Objectif', '$_goalReason · ${ToeflScoreScale.formatBand(_selectedTarget)}/6 (${ToeflScoreScale.cefrForBand(_selectedTarget)})'),
                _summaryRow('Compte à rebours', 'J-$_daysUntilExam avant ta date cible'),
                _summaryRow('Niveau de départ', '$_selectedLevel (modifiable via le test de niveau)'),
                _summaryRow('Rythme quotidien', '$_selectedDailyMinutes min/jour • Rappel ${_reminderHour.toString().padLeft(2, '0')}h${_reminderMinute.toString().padLeft(2, '0')}'),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _isSaving
              ? const MyToeflLoader(compact: true, size: 34)
              : SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _finishManualSetup,
                    icon: const Icon(Icons.rocket_launch_rounded),
                    label: const Text(
                      'Lancer ma 1re session',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _featureRow(IconData icon, Color color, String title, String desc) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14.5)),
                const SizedBox(height: 2),
                Text(desc,
                    style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: HexColor(neutral60))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: HexColor(neutral60),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
