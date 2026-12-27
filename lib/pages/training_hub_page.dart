import 'package:flutter/material.dart';
import 'package:toefl/core/intelligence/intelligence_repository.dart';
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
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class TrainingHubPage extends StatelessWidget {
  const TrainingHubPage({super.key, this.onSwitchTab});

  final ValueChanged<int>? onSwitchTab;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Entraînement TOEFL iBT 2026',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Ordre officiel (~2h) : Reading · Listening · Writing · Speaking',
                style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
              ),
              const SizedBox(height: 14),
              const _AutoHarvestBanner(),
              const SizedBox(height: 18),

              // Cours Progressifs & Exercices Adaptatifs (Phase 3)
              Text(
                'Cours & Exercices Personnalisés',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 10),
              _moduleRow(
                icon: Icons.school_rounded,
                color: HexColor('#2E7D32'),
                title: 'Cours progressifs Pré-A1 → C1 (0 à 6/6)',
                subtitle: '23 leçons structurées + pratique guidée + examens de passage',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CoursesPage()),
                ),
              ),
              _moduleRow(
                icon: Icons.hearing_rounded,
                color: const Color(0xFF00897B),
                title: 'Atelier Sons & Phonétique (Débutant → A2)',
                subtitle: 'Sons pièges FR→EN (TH, H, voyelles) + quiz paires minimales',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PhoneticsLabPage()),
                ),
              ),
              _moduleRow(
                icon: Icons.style_rounded,
                color: const Color(0xFF0277BD),
                title: 'Vocabulaire Gradué Pré-A1 → C1 (SRS)',
                subtitle: 'Cartes flash contextualisées, audio, traduction FR & révision espacée',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const GradedVocabPage()),
                ),
              ),
              _moduleRow(
                icon: Icons.psychology_rounded,
                color: HexColor('#6A5AE0'),
                title: 'Exercices Adaptatifs (Tes difficultés)',
                subtitle: 'Répétition espacée ciblant tes erreurs enregistrées',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const AdaptivePracticePage()),
                ),
              ),
              _moduleRow(
                icon: Icons.library_books_rounded,
                color: HexColor(mariner700),
                title: 'Ressources Enrichies (A2–C1)',
                subtitle: 'Textes, règles validées, scripts TTS & base RAG hors-ligne',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const EnrichedResourcesPage()),
                ),
              ),
              const SizedBox(height: 18),

              // 4 Épreuves TOEFL iBT 2026 dans l'ordre ETS
              Text(
                'Les 4 Épreuves TOEFL iBT 2026',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.98,
                children: [
                  _skillTile(
                    title: '1. Reading',
                    badge: 'Adaptatif 2 étapes · Chrono',
                    tasks: 'Complete the Words\nDaily Life · Academic',
                    icon: Icons.menu_book_rounded,
                    color: HexColor('#6A5AE0'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const Reading2026Page()),
                    ),
                  ),
                  _skillTile(
                    title: '2. Listening',
                    badge: 'Multi-accents · Mode Examen',
                    tasks: 'US · UK · AU · 1 écoute\nResponse · Talk',
                    icon: Icons.headphones_rounded,
                    color: HexColor('#FB8A00'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const Listening2026Page()),
                    ),
                  ),
                  _skillTile(
                    title: '3. Writing',
                    badge: 'Grille 4 critères · /6',
                    tasks: 'Write an Email\nAcademic Discussion',
                    icon: Icons.edit_note_rounded,
                    color: HexColor('#FD7366'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const Writing2026Page()),
                    ),
                  ),
                  _skillTile(
                    title: '4. Speaking',
                    badge: 'Audio .m4a · Gemini IA',
                    tasks: 'Take an Interview\nRéécoute & Prosodie',
                    icon: Icons.mic_rounded,
                    color: HexColor('#24CE85'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const Speaking2026Page()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // Réflexes Linguistiques 2026 (100% hors-ligne)
              Text(
                'Réflexes TOEFL 2026 (100 % Hors-Ligne)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 10),
              _moduleRow(
                icon: Icons.bolt_rounded,
                color: HexColor(mariner700),
                title: 'Build a Sentence (Writing 2026)',
                subtitle: 'Construire des phrases naturelles B1 → C1',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const Reflexes2026Page(initialTab: 0)),
                ),
              ),
              _moduleRow(
                icon: Icons.text_fields_rounded,
                color: HexColor('#5E35B1'),
                title: 'Complete the Words (Reading 2026)',
                subtitle: 'Compléter les mots tronqués en contexte (C-Test)',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const Reflexes2026Page(initialTab: 1)),
                ),
              ),
              _moduleRow(
                icon: Icons.record_voice_over_rounded,
                color: HexColor('#24CE85'),
                title: 'Listen and Repeat (Speaking 2026)',
                subtitle: 'Audio TTS + micro + score de fidélité',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const Reflexes2026Page(initialTab: 2)),
                ),
              ),
              const SizedBox(height: 18),

              // Ateliers Vocabulaire, Syntaxe & Oral (100% SQLite, sans mock)
              Text(
                'Ateliers Vocabulaire, Syntaxe & Oral',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 10),
              _moduleRow(
                icon: Icons.menu_book_rounded,
                color: HexColor('#00897B'),
                title: 'Word of the Day (Dictionnaire)',
                subtitle: 'Exploration du vocabulaire anglais avec audio neural',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const WordOfTheDayPage()),
                ),
              ),
              _moduleRow(
                icon: Icons.compare_arrows_rounded,
                color: HexColor('#7B1FA2'),
                title: 'Synonymes · Pairing',
                subtitle: 'Associer les synonymes clés avec prononciation audio',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PairingGame()),
                ),
              ),
              _moduleRow(
                icon: Icons.spellcheck_rounded,
                color: HexColor('#1565C0'),
                title: 'Orthographe · Scrambled Word',
                subtitle: 'Reconstituer les mots en contexte avec audio & indices',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const WordScramblePage()),
                ),
              ),
              _moduleRow(
                icon: Icons.extension_rounded,
                color: HexColor('#0277BD'),
                title: 'Phrases & Temps (Audio)',
                subtitle: 'Écouter une phrase anglaise et remettre les mots dans l\'ordre',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const SentenceScramblePage()),
                ),
              ),
              _moduleRow(
                icon: Icons.mic_external_on_rounded,
                color: HexColor('#00838F'),
                title: 'Prononciation Guidée',
                subtitle: 'Écouter le modèle lent/normal puis lire à voix haute (≥ 75 %)',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SpeakingGame()),
                ),
              ),
              const SizedBox(height: 18),

              // Simulations, Diagnostics & Suivi
              Text(
                'Simulations, Diagnostics & Suivi',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              const SizedBox(height: 10),
              _moduleRow(
                icon: Icons.assignment_turned_in_rounded,
                color: HexColor(mariner800),
                title: 'Simulation Complète TOEFL iBT 2026',
                subtitle:
                    '6 blocs officiels + estimation pédagogique /6 & historique Readiness',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const FullSimulation2026Page()),
                ),
              ),
              _moduleRow(
                icon: Icons.fact_check_rounded,
                color: HexColor('#5E35B1'),
                title: 'Test de Niveau Complet (Pré-A1 → C1)',
                subtitle:
                    'Diagnostic adaptatif 5 piliers pour calibrer ton niveau et ton plan',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PlacementTestPage()),
                ),
              ),
              _moduleRow(
                icon: Icons.insights_rounded,
                color: HexColor('#1565C0'),
                title: 'Profil 30 Compétences & Courbe',
                subtitle: 'Maturité examen, courbe de progression & Ranker ML embarqué',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const MasteryProfilePage()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skillTile({
    required String title,
    required String badge,
    required String tasks,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.35)),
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
                    color: color,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, color: Colors.white, size: 19),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: HexColor(neutral90),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Text(
              badge,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Flexible(
              child: Text(
                tasks,
                style: TextStyle(
                  fontSize: 11.5,
                  color: HexColor(neutral70),
                  height: 1.3,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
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
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: HexColor(neutral40)),
          ),
          child: Row(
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
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: HexColor(neutral90),
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: HexColor(neutral60)),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: HexColor(neutral60)),
            ],
          ),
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
  int _count = 0;
  int _pendingReview = 0;
  bool _autoEnabled = true;
  bool _running = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await ResourceRepository.instance.getHarvestedExamCount();
    final pending =
        await IntelligenceRepository.instance.getPendingReviewCount();
    final auto = await _harvester.isAutoHarvestEnabled();
    if (!mounted) return;
    setState(() {
      _count = c;
      _pendingReview = pending;
      _autoEnabled = auto;
      _running = _harvester.isRunning;
    });
  }

  Future<void> _harvestNow() async {
    setState(() {
      _running = true;
      _feedback = 'Recherche sur Internet & génération TOEFL 2026...';
    });
    final report = await _harvester.harvestFreshTestsNow();
    final c = await ResourceRepository.instance.getHarvestedExamCount();
    final pending =
        await IntelligenceRepository.instance.getPendingReviewCount();
    if (!mounted) return;
    setState(() {
      _running = false;
      _count = c;
      _pendingReview = pending;
      _feedback = report.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
              Icon(Icons.travel_explore_rounded, color: primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Collecte auto de tests Internet',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: HexColor(neutral90),
                      ),
                    ),
                    Text(
                      '$_count validés hors-ligne · $_pendingReview en attente de validation',
                      style:
                          TextStyle(fontSize: 11.5, color: HexColor(neutral60)),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _autoEnabled,
                activeThumbColor: primary,
                onChanged: (val) async {
                  await _harvester.setAutoHarvestEnabled(val);
                  if (mounted) setState(() => _autoEnabled = val);
                },
              ),
            ],
          ),
          if (_feedback != null) ...[
            const SizedBox(height: 6),
            Text(
              _feedback!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: HexColor(mariner900),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _running ? null : _harvestNow,
                  icon: _running
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: Text(
                    _running ? 'Collecte...' : 'Chercher nouveaux tests',
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (_pendingReview > 0) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ReviewQueuePage()),
                    );
                    if (mounted) _load();
                  },
                  child: Text(
                    'Valider ($_pendingReview)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
