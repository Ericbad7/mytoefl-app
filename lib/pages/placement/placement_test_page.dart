import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:toefl/core/ai/ai_coach_service.dart';
import 'package:toefl/core/ai/ai_engine_client.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/intelligence/exam_variety_service.dart';
import 'package:toefl/core/intelligence/learner_analyst_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/remote/local/shared_pref/auth_shared_preferences.dart';
import 'package:toefl/remote/local/shared_pref/onboarding_shared_preferences.dart';
import 'package:toefl/routes/route_key.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Complete 5-Part TOEFL iBT 2026 Placement Test (~7 min, 100% offline-capable):
/// 1. Grammar & Vocabulary (4 calibrated A2 -> C1 items)
/// 2. Reading (3 progressive items: Daily Life, Complete the Words, Academic C1)
/// 3. Listening TTS (3 audio items: Response, Announcement, Academic Talk)
/// 4. Writing (short 60-90 word prompt graded via Gemini or local engine)
/// 5. Speaking (1 oral/text Interview question evaluated on fluency & structure)
///
/// Computes real initial /6 bands per skill, calibrates all 24 subskills,
/// logs baseline mistakes into `mistake_log`, and regenerates today's plan.
class PlacementTestPage extends StatefulWidget {
  const PlacementTestPage({
    super.key,
    this.fromOnboarding = false,
    this.initialName = '',
    this.targetScore = 5.0,
    this.dailyMinutes = 45,
    this.reminderHour,
    this.reminderMinute,
  });

  final bool fromOnboarding;
  final String initialName;
  final double targetScore;
  final int dailyMinutes;
  final int? reminderHour;
  final int? reminderMinute;

  @override
  State<PlacementTestPage> createState() => _PlacementTestPageState();
}

class _PlacementTestPageState extends State<PlacementTestPage> {
  final NaturalTtsService _tts = NaturalTtsService.instance;
  final SpeechToText _stt = SpeechToText();
  final TextEditingController _writingController = TextEditingController();
  final TextEditingController _speakingController = TextEditingController();

  // Steps: 0 = Intro, 1..10 = MCQ (4 Grammar/Vocab + 3 Reading + 3 Listening),
  // 11 = Writing, 12 = Speaking, 13 = Evaluating, 14 = Results Report
  int _step = 0;
  String? _selectedChoice;
  bool _isSpeakingTts = false;
  bool _showAudioScript = false;
  bool _sttReady = false;
  bool _recording = false;

  // Dynamically assembled non-repeating test items for THIS run
  List<Map<String, dynamic>> _sessionMcqItems = [];
  String _writingPrompt = '';
  String _speakingQuestion = '';
  bool _preparingTest = true;

  // Recorded MCQ results per domain
  int _grammarCorrect = 0;
  int _readingCorrect = 0;
  int _listeningCorrect = 0;
  int _screeningCorrect = 0;
  bool _routedToBeginnerTrack = false;
  final List<Map<String, String>> _recordedMistakes = [];

  // Final calculated bands (/6)
  double _readingBand = 3.0;
  double _listeningBand = 3.0;
  double _writingBand = 3.0;
  double _speakingBand = 3.0;
  double _overallBand = 3.0;
  String _detectedCefr = 'B1';
  String _writingNote = '';
  String _speakingNote = '';

  // Phase 2: Adaptive foundation screening (steps 1..3) so true Pré-A1/A1
  // beginners are never thrown straight into B2/C1 TOEFL questions.
  static const List<Map<String, dynamic>> _screeningPool = [
    {
      'id': 'pl-scr-1',
      'section': 'grammar',
      'badge': '1/5 · Évaluation initiale (A1)',
      'topic': 'Verbe BE (am / is / are)',
      'context': '',
      'question': 'Hello! My name _____ Sam and I am a student.',
      'choices': ['am', 'is', 'are', 'be'],
      'answer': 'is',
      'explanation': '« My name » = 3e personne du singulier → « is ».',
    },
    {
      'id': 'pl-scr-2',
      'section': 'grammar',
      'badge': '1/5 · Évaluation initiale (A1)',
      'topic': 'Questions Do / Does (A1)',
      'context': '',
      'question': '_____ she speak English at work?',
      'choices': ['Do', 'Does', 'Is', 'Are'],
      'answer': 'Does',
      'explanation': 'Pour poser une question au présent avec « she » et un verbe ordinaire (« speak »), on utilise « Does ».',
    },
    {
      'id': 'pl-scr-3',
      'section': 'reading',
      'badge': '2/5 · Lecture simple (A2)',
      'topic': 'Lire un horaire simple (A2)',
      'context':
          'Café Notice: Open Monday to Friday from 8:00 a.m. to 5:00 p.m. Closed on weekends.',
      'question': 'When is the café closed?',
      'choices': [
        'On Monday mornings',
        'On Friday afternoons',
        'On Saturday and Sunday',
        'Every day at 12:00',
      ],
      'answer': 'On Saturday and Sunday',
      'explanation': '« Closed on weekends » signifie fermé le samedi et le dimanche.',
    },
  ];

  // Beginner-safe branch (steps 4..10) activated automatically if screening <= 1/3
  static const List<Map<String, dynamic>> _beginnerBranchItems = [
    {
      'id': 'pl-beg-g1',
      'section': 'grammar',
      'badge': '1/5 · Bases Pré-A1',
      'topic': 'Articles a / an',
      'context': '',
      'question': 'She eats _____ apple every morning.',
      'choices': ['a', 'an', 'two', 'are'],
      'answer': 'an',
      'explanation': 'Devant un son voyelle (« apple »), on utilise « an ».',
    },
    {
      'id': 'pl-beg-g2',
      'section': 'grammar',
      'badge': '1/5 · Bases A1',
      'topic': 'Dire son âge avec BE',
      'context': '',
      'question': 'Choose the correct English sentence:',
      'choices': [
        'I have 20 years.',
        'I am 20 years old.',
        'I is 20 years old.',
        'I are 20 years.',
      ],
      'answer': 'I am 20 years old.',
      'explanation': 'En anglais, l\'âge s\'exprime toujours avec le verbe BE (« I am 20 years old »).',
    },
    {
      'id': 'pl-beg-r1',
      'section': 'reading',
      'badge': '2/5 · Lecture A1',
      'topic': 'Message quotidien A1',
      'context':
          'Hi Tom, please meet me at the bus station at 9:00 a.m. tomorrow. Bring your notebook!',
      'question': 'Where should Tom go tomorrow morning?',
      'choices': [
        'To the library',
        'To the bus station',
        'To the restaurant',
        'To the airport',
      ],
      'answer': 'To the bus station',
      'explanation': 'Le message précise « meet me at the bus station ».',
    },
    {
      'id': 'pl-beg-r2',
      'section': 'reading',
      'badge': '2/5 · Lecture A1',
      'topic': 'Vocabulaire quotidien A1',
      'context':
          'Maria works in a hospital. She helps sick people every day and loves her job.',
      'question': 'Where does Maria work?',
      'choices': [
        'In a school',
        'In a hospital',
        'In a train station',
        'In a supermarket',
      ],
      'answer': 'In a hospital',
      'explanation': 'Le texte indique « Maria works in a hospital ».',
    },
    {
      'id': 'pl-beg-l1',
      'section': 'listening',
      'badge': '3/5 · Écoute lente (Pré-A1)',
      'topic': 'Salutations & présentations',
      'audio_script': 'Hello! My name is Emma. I live in Paris and I like reading books.',
      'context': '',
      'question': 'Where does Emma live?',
      'choices': ['In London', 'In Paris', 'In Madrid', 'In Rome'],
      'answer': 'In Paris',
      'explanation': 'Emma dit clairement : « I live in Paris ».',
    },
    {
      'id': 'pl-beg-l2',
      'section': 'listening',
      'badge': '3/5 · Écoute lente (A1)',
      'topic': 'Horaires simples A1',
      'audio_script': 'The English class starts at ten o\'clock on Tuesday morning.',
      'context': '',
      'question': 'What day is the English class?',
      'choices': ['Monday', 'Tuesday', 'Friday', 'Sunday'],
      'answer': 'Tuesday',
      'explanation': 'La phrase indique « on Tuesday morning ».',
    },
    {
      'id': 'pl-beg-l3',
      'section': 'listening',
      'badge': '3/5 · Écoute lente (A1)',
      'topic': 'Commande polie A1',
      'audio_script': 'Excuse me, I would like a glass of water and a cup of tea, please.',
      'context': '',
      'question': 'What does the speaker want to drink?',
      'choices': [
        'Coffee and juice',
        'Water and tea',
        'Milk and soda',
        'Only coffee',
      ],
      'answer': 'Water and tea',
      'explanation': 'La personne demande « a glass of water and a cup of tea ».',
    },
  ];

  static const List<Map<String, dynamic>> _grammarPool = [
    {
      'id': 'pl-g-1',
      'section': 'grammar',
      'badge': '1/5 · Grammaire (B1)',
      'topic': 'Since vs For (Present Perfect)',
      'context': '',
      'question': 'I have been preparing for my Master\'s degree _____ six months.',
      'choices': ['since', 'for', 'during', 'ago'],
      'answer': 'for',
      'explanation': 'Devant une durée (« six months »), on emploie toujours « for » avec le Present Perfect.',
    },
    {
      'id': 'pl-g-2',
      'section': 'grammar',
      'badge': '1/5 · Grammaire (B1)',
      'topic': 'Present Perfect vs Past Simple',
      'context': '',
      'question': 'The research team _____ its final survey results last Thursday.',
      'choices': ['has published', 'published', 'was publish', 'is publishing'],
      'answer': 'published',
      'explanation': '« Last Thursday » indique un moment passé terminé → Past Simple (« published »).',
    },
    {
      'id': 'pl-g-3',
      'section': 'grammar',
      'badge': '1/5 · Connecteurs (B2)',
      'topic': 'Despite vs Although',
      'context': '',
      'question': '_____ the tight submission deadline, the research team delivered a thorough report.',
      'choices': ['Although', 'Despite', 'Whereas', 'However'],
      'answer': 'Despite',
      'explanation': 'Devant un groupe nominal (« the tight submission deadline »), on utilise la préposition « Despite ».',
    },
    {
      'id': 'pl-g-4',
      'section': 'grammar',
      'badge': '1/5 · Connecteurs (B2)',
      'topic': 'Although vs Despite',
      'context': '',
      'question': '_____ the lecture lasted nearly two hours, every student remained focused.',
      'choices': ['Despite', 'Although', 'In spite of', 'Because of'],
      'answer': 'Although',
      'explanation': 'Devant une proposition complète (Sujet + Verbe : « the lecture lasted »), on utilise « Although ».',
    },
    {
      'id': 'pl-g-5',
      'section': 'grammar',
      'badge': '1/5 · Vocabulaire (B2)',
      'topic': 'Indénombrables & Quantifieurs',
      'context': '',
      'question': 'The professor offered much helpful _____ before we revised our thesis.',
      'choices': ['suggestions', 'comments', 'advice', 'examples'],
      'answer': 'advice',
      'explanation': 'Après « much », il faut un nom indénombrable singulier : « advice » (jamais de -s).',
    },
    {
      'id': 'pl-g-6',
      'section': 'grammar',
      'badge': '1/5 · Prépositions (B2)',
      'topic': 'Prépositions académiques',
      'context': '',
      'question': 'Success in graduate seminars often depends _____ active participation and clear synthesis.',
      'choices': ['of', 'on', 'to', 'at'],
      'answer': 'on',
      'explanation': 'En anglais, on dit toujours « depend on » (jamais « depend of »).',
    },
    {
      'id': 'pl-g-7',
      'section': 'grammar',
      'badge': '1/5 · Syntaxe C1',
      'topic': 'Inversion C1 (Not only)',
      'context': '',
      'question': 'Not only _____ clear evidence, but the study also proposed a lower-cost method.',
      'choices': ['it provided', 'did it provide', 'it did provide', 'provided it'],
      'answer': 'did it provide',
      'explanation': 'Après « Not only » en tête de phrase, l\'anglais impose l\'inversion Auxiliaire + Sujet + Verbe.',
    },
    {
      'id': 'pl-g-8',
      'section': 'grammar',
      'badge': '1/5 · Syntaxe C1',
      'topic': 'Conditionnel inversé C1',
      'context': '',
      'question': '_____ earlier, the laboratory would have avoided the calibration delay.',
      'choices': ['Had the equipment arrived', 'If had the equipment arrived', 'Did the equipment arrive', 'Arrived the equipment'],
      'answer': 'Had the equipment arrived',
      'explanation': 'Inversion conditionnelle C1 : « Had + sujet + V3 » remplace « If + sujet + had + V3 ».',
    },
    {
      'id': 'pl-g-9',
      'section': 'grammar',
      'badge': '1/5 · Vocabulaire C1',
      'topic': 'Faux amis francophones',
      'context': '',
      'question': 'After several prototypes failed, the engineers _____ found a reliable battery design.',
      'choices': ['eventually', 'actually', 'currently', 'sensibly'],
      'answer': 'eventually',
      'explanation': '« eventually » signifie « finalement / au bout du compte » (et non « éventuellement »).',
    },
  ];

  // Dedicated Placement-only Reading pool (strictly isolated from exam_bank_2026.json)
  static const List<Map<String, dynamic>> _baseReadingPool = [
    {
      'id': 'pl-r-1',
      'section': 'reading',
      'badge': '2/5 · Reading Daily Life (B1)',
      'topic': 'Read in Daily Life (Scanning)',
      'context':
          'Notice: The Main Library Study Rooms will close at 6:00 p.m. this Friday for network upgrades. Graduate students working on thesis drafts may still access Room 402 until 10:00 p.m. using their department keycard.',
      'question': 'Who can use Room 402 after 6:00 p.m. on Friday?',
      'choices': [
        'All undergraduate and graduate students on campus',
        'Library technicians performing the network upgrades',
        'Graduate students holding a department keycard',
        'Evening seminar instructors teaching writing courses',
      ],
      'answer': 'Graduate students holding a department keycard',
      'explanation': 'L\'avis précise que les étudiants de Master/Doctorat ayant un badge de département ont accès à la salle 402 jusqu\'à 22h.',
    },
    {
      'id': 'pl-r-2',
      'section': 'reading',
      'badge': '2/5 · Reading Daily Life (B1)',
      'topic': 'Campus Notice (Conditions)',
      'context':
          'Email from Bike Share Desk: Starting Monday, riders who return bicycles to the North Dorm rack before 8:30 a.m. earn a \$2 credit toward their monthly pass. Bikes left outside marked docks incur a \$10 relocation fee.',
      'question': 'How can a student earn a \$2 credit under the new policy?',
      'choices': [
        'By returning a bicycle to North Dorm before 8:30 a.m.',
        'By renewing a monthly pass before Monday morning',
        'By reporting bikes left outside the marked docks',
        'By commuting from the North Dorm every afternoon',
      ],
      'answer': 'By returning a bicycle to North Dorm before 8:30 a.m.',
      'explanation': 'Le crédit de 2 \$ est accordé aux usagers qui déposent un vélo à la borne North Dorm avant 8h30.',
    },
    {
      'id': 'pl-r-3',
      'section': 'reading',
      'badge': '2/5 · Academic Passage (B2)',
      'topic': 'Cognitive Psychology (Detail)',
      'context':
          'In a six-week classroom trial, researchers compared two review schedules for introductory biology. Students who spaced short quizzes across four days recalled 32 percent more terminology after a month than peers who reviewed the identical material in one long evening session.',
      'question': 'What did the six-week biology trial demonstrate?',
      'choices': [
        'Evening study sessions worked better for visual diagrams',
        'Spaced short quizzes produced stronger one-month recall',
        'Students preferred longer review sessions before finals',
        'Quiz frequency had little measurable effect on retention',
      ],
      'answer': 'Spaced short quizzes produced stronger one-month recall',
      'explanation': 'Les étudiants ayant espacé leurs courts quiz ont retenu 32 % de termes en plus après un mois.',
    },
    {
      'id': 'pl-r-4',
      'section': 'reading',
      'badge': '2/5 · Academic Passage (B2)',
      'topic': 'Urban Ecology (Cause & Effect)',
      'context':
          'When coastal marshes are drained for road construction, nearby neighborhoods lose a natural buffer that slows storm tides. Municipal surveys in three estuaries found that restoring just two kilometers of salt marsh cut road-repair bills by nearly a third over five winters.',
      'question': 'What financial effect followed the restoration of two kilometers of salt marsh?',
      'choices': [
        'Local road-repair spending fell by roughly one third',
        'Highway toll revenues dropped during winter storms',
        'Estuary maintenance budgets doubled over five years',
        'Coastal construction permits were suspended permanently',
      ],
      'answer': 'Local road-repair spending fell by roughly one third',
      'explanation': 'La restauration des marais salants a réduit les factures de réparation routière de près d\'un tiers.',
    },
    {
      'id': 'pl-r-5',
      'section': 'reading',
      'badge': '2/5 · Academic Passage (C1)',
      'topic': 'Inférences & Fonction rhétorique',
      'context':
          'Although green roofs lower summer cooling costs and absorb stormwater, structural engineers point out that many historic buildings lack the load-bearing capacity to support wet soil. Consequently, reflective high-albedo coatings often represent a more pragmatic first step in older city centers.',
      'question': 'Why does the author mention reflective high-albedo coatings?',
      'choices': [
        'To argue that green roofs rarely reduce summer cooling bills',
        'To present a feasible alternative where structural weight limits soil',
        'To recommend replacing historic roofs with lightweight metal panels',
        'To explain how rainwater is filtered in newer municipal districts',
      ],
      'answer': 'To present a feasible alternative where structural weight limits soil',
      'explanation': 'L\'auteur propose une alternative réaliste lorsque la charge structurelle empêche d\'installer des toits végétalisés.',
    },
    {
      'id': 'pl-r-6',
      'section': 'reading',
      'badge': '2/5 · Academic Passage (C1)',
      'topic': 'Scientific Method (Inference)',
      'context':
          'Archive hydrologists initially suspected that nineteenth-century river gauges underestimated flood peaks because wooden staffs warped over time. Yet cross-checking stone bridge engravings from the same decades revealed close agreement, suggesting the historical drop in peak levels reflected upstream dam construction rather than faulty instruments.',
      'question': 'What did the stone bridge engravings help hydrologists rule out?',
      'choices': [
        'The presence of upstream dams during the nineteenth century',
        'The hypothesis that wooden river gauges were badly inaccurate',
        'The possibility that river levels fluctuated across decades',
        'The need to digitize remaining municipal flood ledgers',
      ],
      'answer': 'The hypothesis that wooden river gauges were badly inaccurate',
      'explanation': 'La concordance avec les repères gravés sur pierre écarte l\'hypothèse de mesures faussées par les jauges en bois.',
    },
  ];

  // Dedicated Placement-only Listening pool (strictly isolated from exam_bank_2026.json)
  static const List<Map<String, dynamic>> _baseListeningPool = [
    {
      'id': 'pl-l-1',
      'section': 'listening',
      'badge': '3/5 · Listening Response (B1)',
      'topic': 'Listen & Choose a Response',
      'audio_script':
          'Excuse me, would you mind if I borrowed your lab manual for ten minutes to check a formula?',
      'context': '',
      'question': 'Choose the most natural polite response:',
      'choices': [
        'Not at all, feel free to use it.',
        'Yes, go ahead and check it now.',
        'I bought that manual last Monday.',
        'The lab is down on the third floor.',
      ],
      'answer': 'Not at all, feel free to use it.',
      'explanation': 'À « Would you mind if...? », on répond « Not at all » (= pas du tout) pour accepter poliment.',
    },
    {
      'id': 'pl-l-2',
      'section': 'listening',
      'badge': '3/5 · Listening Response (B1)',
      'topic': 'Campus Conversation (Clarification)',
      'audio_script':
          'Wait—did Dr. Chen move tomorrow\'s statistics quiz to next Tuesday, or is only the review session rescheduled?',
      'context': '',
      'question': 'Which reply directly answers the student\'s question?',
      'choices': [
        'Only the review session moved; the quiz is still tomorrow.',
        'Dr. Chen has taught statistics here for eight years.',
        'Please bring a blue pen to the registration counter.',
        'I returned the textbook to the reserve desk earlier.',
      ],
      'answer': 'Only the review session moved; the quiz is still tomorrow.',
      'explanation': 'La réponse clarifie directement l\'alternative posée (seule la séance de révision est déplacée).',
    },
    {
      'id': 'pl-l-3',
      'section': 'listening',
      'badge': '3/5 · Campus Announcement (B2)',
      'topic': 'Annonces campus & détails',
      'audio_script':
          'Attention students: tomorrow\'s International Career Workshop has been moved from Hall B to Auditorium 105 because over two hundred students registered. Doors open at 1:30 p.m., and please bring two printed copies of your resume.',
      'context': '',
      'question': 'Why was the workshop relocated to Auditorium 105?',
      'choices': [
        'Hall B has no working projector this afternoon',
        'Over two hundred students signed up to attend',
        'The guest speaker asked for a smaller seminar room',
        'Printed resumes must be scanned at Auditorium 105',
      ],
      'answer': 'Over two hundred students signed up to attend',
      'explanation': 'L\'annonce indique explicitement « because over two hundred students registered ».',
    },
    {
      'id': 'pl-l-4',
      'section': 'listening',
      'badge': '3/5 · Campus Announcement (B2)',
      'topic': 'Library Service Update',
      'audio_script':
          'Good afternoon. Starting Wednesday, the audio-recording booths on Floor 3 will require an online reservation twenty-four hours in advance. Walk-in access will remain available only in the two smaller pods near the south stairs.',
      'context': '',
      'question': 'Where can students still record without booking twenty-four hours ahead?',
      'choices': [
        'In any studio booth on the third floor',
        'In the two smaller pods by the south stairs',
        'At the main media desk on Tuesday evenings',
        'Inside the graduate lounge after five o\'clock',
      ],
      'answer': 'In the two smaller pods by the south stairs',
      'explanation': 'L\'accès sans réservation reste possible uniquement dans les deux petites cabines près de l\'escalier sud.',
    },
    {
      'id': 'pl-l-5',
      'section': 'listening',
      'badge': '3/5 · Academic Talk (C1)',
      'topic': 'Academic Talk & Prise de notes',
      'audio_script':
          'In behavioral economics, the sunk-cost fallacy explains why people keep investing time or money in a failing project simply because they have already spent resources on it. Rational decision-makers, however, evaluate only future costs and benefits, treating past expenses as unrecoverable.',
      'context': '',
      'question': 'According to the lecturer, how should a rational decision-maker view past expenses?',
      'choices': [
        'As the decisive reason to keep funding a struggling plan',
        'As unrecoverable costs that should not guide future choices',
        'As evidence that a delayed project will soon turn profitable',
        'As equal in importance to expected long-term revenues',
      ],
      'answer': 'As unrecoverable costs that should not guide future choices',
      'explanation': 'Le conférencier précise : « evaluate only future costs and benefits, treating past expenses as unrecoverable ».',
    },
    {
      'id': 'pl-l-6',
      'section': 'listening',
      'badge': '3/5 · Academic Talk (C1)',
      'topic': 'Acoustic Ecology (Inference)',
      'audio_script':
          'Urban songbirds often sing at higher frequencies than rural birds of the same species. At first, biologists assumed this shift was genetic. However, when city birds were raised in quiet soundproof chambers, they sang at lower rural pitches—showing the higher pitch is a flexible response to low-frequency traffic noise.',
      'context': '',
      'question': 'What did the soundproof-chamber experiment demonstrate about urban songbirds?',
      'choices': [
        'Their higher pitch reflects behavioral adaptation rather than genetics',
        'Rural birds cannot learn songs heard inside quiet chambers',
        'Traffic noise causes permanent hearing damage in young birds',
        'City songbirds sing louder at night than during morning rush hour',
      ],
      'answer': 'Their higher pitch reflects behavioral adaptation rather than genetics',
      'explanation': 'Élevés au calme, les oiseaux urbains chantent plus grave : le changement est donc une adaptation comportementale, non génétique.',
    },
  ];

  static const List<String> _writingPrompts = [
    'Do you prefer taking university classes online or in person? Write a short paragraph (60–90 words) explaining your preference with one concrete example.',
    'Should universities require students to work in group projects every semester, or allow them to work independently? Give your opinion in 60–90 words with an example.',
    'Is it better for graduates to join a large international company or a small startup first? Explain your view in 60–90 words.',
    'Should cities invest more heavily in public rail transit or in green parks and bike lanes? Support your opinion in 60–90 words.',
  ];

  static const List<String> _speakingQuestions = [
    'Tell me about a skill or subject you recently improved. Why was it important to you?',
    'Do you prefer studying alone in a quiet room or collaborating with classmates? Explain with an example.',
    'Describe a challenging deadline you had to manage. How did you stay organized?',
    'What is one improvement you would like to see in public services or education in your city?',
  ];

  @override
  void initState() {
    super.initState();
    _initAudioAndAssembleTest();
  }

  Future<void> _initAudioAndAssembleTest() async {
    await _tts.ensureInitialized();
    try {
      _sttReady = await _stt.initialize();
    } catch (_) {
      _sttReady = false;
    }
    _writingController.addListener(() {
      if (mounted) setState(() {});
    });

    // Assemble a fresh Placement Test strictly from dedicated Placement pools
    // (0% leakage with official exam_bank_2026.json or harvested exam items).
    final variety = ExamVarietyService.instance;
    final rng = Random();

    List<Map<String, dynamic>> shuffleItemChoices(
      List<Map<String, dynamic>> items,
    ) {
      return items.map((raw) {
        final copy = Map<String, dynamic>.from(raw);
        if (copy['choices'] is List) {
          copy['choices'] = List<String>.from(
            (copy['choices'] as List).map((e) => e.toString()),
          )..shuffle(rng);
        }
        return copy;
      }).toList();
    }

    final screeningShuffled = shuffleItemChoices(_screeningPool);
    final pickedGrammar = await variety.pickVariedItems(
      bucket: 'placement_grammar',
      pool: _grammarPool,
      count: 2,
      shuffleChoices: true,
    );
    final pickedReading = await variety.pickVariedItems(
      bucket: 'placement_reading',
      pool: _baseReadingPool,
      count: 2,
      shuffleChoices: true,
    );
    final pickedListening = await variety.pickVariedItems(
      bucket: 'placement_listening',
      pool: _baseListeningPool,
      count: 3,
      shuffleChoices: true,
    );

    if (!mounted) return;
    setState(() {
      // First 3 steps = A1/A2 foundation screening; steps 4..10 adapt dynamically
      // to either Beginner (Pré-A1/A1) or Standard/Advanced (B1→C1).
      _sessionMcqItems = [
        ...screeningShuffled,
        ...pickedGrammar,
        ...pickedReading,
        ...pickedListening,
      ];
      _writingPrompt = _writingPrompts[rng.nextInt(_writingPrompts.length)];
      _speakingQuestion =
          _speakingQuestions[rng.nextInt(_speakingQuestions.length)];
      _preparingTest = false;
    });
  }

  @override
  void dispose() {
    _tts.stop();
    _stt.stop();
    _writingController.dispose();
    _speakingController.dispose();
    super.dispose();
  }

  Future<void> _playAudio(String script) async {
    if (_isSpeakingTts) {
      await _tts.stop();
      setState(() => _isSpeakingTts = false);
      return;
    }
    setState(() => _isSpeakingTts = true);
    await _tts.speak(
      script,
      forceLanguage: 'en-US',
      onComplete: () {
        if (mounted) setState(() => _isSpeakingTts = false);
      },
    );
  }

  Future<void> _toggleSpeakingMic() async {
    if (!_sttReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Micro indisponible — tu peux saisir ta réponse orale ci-dessous.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_recording) {
      await _stt.stop();
      setState(() => _recording = false);
      return;
    }
    setState(() => _recording = true);
    await _stt.listen(
      localeId: 'en_US',
      onResult: (res) {
        if (!mounted) return;
        setState(() => _speakingController.text = res.recognizedWords);
      },
    );
  }

  void _submitMcqAndAdvance() {
    if (_selectedChoice == null) return;
    final item = _sessionMcqItems[_step - 1];
    final section = item['section'] as String;
    final answer = item['answer'] as String;
    final correct = _selectedChoice == answer;
    ExamVarietyService.instance.markSeen(
      'placement_$section',
      [(item['id'] as String?) ?? ''],
    );

    if (correct) {
      if (_step <= 3) _screeningCorrect++;
      if (section == 'grammar') _grammarCorrect++;
      if (section == 'reading') _readingCorrect++;
      if (section == 'listening') _listeningCorrect++;
    } else {
      _recordedMistakes.add({
        'skill': section == 'grammar' ? 'writing' : section,
        'topic': item['topic'] as String,
        'question': item['question'] as String,
        'user_answer': _selectedChoice!,
        'correct_answer': answer,
        'explanation': item['explanation'] as String,
      });
    }

    // Adaptive branching after Q3: if learner struggles with A1/A2 foundations
    // (<= 1/3), switch steps 4..10 to beginner-friendly Pré-A1/A1 calibration!
    if (_step == 3 && _screeningCorrect <= 1) {
      final branchRng = Random();
      _routedToBeginnerTrack = true;
      _sessionMcqItems = [
        ..._sessionMcqItems.take(3),
        ..._beginnerBranchItems.map((raw) {
          final copy = Map<String, dynamic>.from(raw);
          copy['choices'] = List<String>.from(
            (copy['choices'] as List).map((e) => e.toString()),
          )..shuffle(branchRng);
          return copy;
        }),
      ];
      _writingPrompt =
          'Introduce yourself in 3–5 simple English sentences (your name, city, job or studies, and one hobby).';
      _speakingQuestion =
          'Hello! Can you tell me your name, where you live, and what you like doing on weekends?';
    }

    _tts.stop();
    setState(() {
      _isSpeakingTts = false;
      _showAudioScript = false;
      _selectedChoice = null;
      _step++;
    });
  }

  Future<void> _finishPlacementAndCalibrate() async {
    _tts.stop();
    _stt.stop();
    setState(() => _step = 13); // Evaluating

    // 1. Reading & Listening bands from MCQ + Grammar weight
    final gramRatio = _grammarCorrect / 4.0;
    final readRatio = _readingCorrect / 3.0;
    final listRatio = _listeningCorrect / 3.0;

    if (_routedToBeginnerTrack) {
      // Calibrate honestly in the Pré-A1 (1.0) → A2 (2.5) range
      _readingBand = ToeflScoreScale.roundToHalf(
        (1.0 + readRatio * 1.0 + gramRatio * 0.5).clamp(1.0, 2.5),
      );
      _listeningBand = ToeflScoreScale.roundToHalf(
        (1.0 + listRatio * 1.0 + gramRatio * 0.5).clamp(1.0, 2.5),
      );
    } else {
      _readingBand = ToeflScoreScale.roundToHalf(
        (2.0 + readRatio * 3.0 + gramRatio * 0.8).clamp(1.5, 6.0),
      );
      _listeningBand = ToeflScoreScale.roundToHalf(
        (2.0 + listRatio * 3.2 + gramRatio * 0.5).clamp(1.5, 6.0),
      );
    }

    // 2. Writing band (local rubric + optional Gemini quick assessment)
    final writingText = _writingController.text.trim();
    final wWords = writingText
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    _writingBand = _estimateWritingBand(writingText, wWords, gramRatio);
    _writingNote = wWords.length < 25
        ? 'Réponse courte (${wWords.length} mots) — travaille le développement d\'idées et les connecteurs.'
        : 'Production de ${wWords.length} mots analysée (syntaxe, variété lexicale & connecteurs).';

    // 3. Speaking band
    final speakingText = _speakingController.text.trim();
    final sWords = speakingText
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    _speakingBand = _estimateSpeakingBand(speakingText, sWords, gramRatio);
    _speakingNote = sWords.length < 15
        ? 'Réponse orale très brève (${sWords.length} mots) — entraîne la structure P-R-E-C sur 45 secondes.'
        : 'Fluidité évaluée sur ${sWords.length} mots avec structure et connecteurs.';

    // Optional online AI refinement via MYTOEFL AI ENGINE or local Gemini key
    final repo = StudyRepository.instance;
    final currentProfile = await repo.getProfile();
    final engineCfg = await AiEngineClient.instance.loadConfig();
    if ((engineCfg.isConfigured ||
            currentProfile.geminiApiKey.trim().isNotEmpty) &&
        (wWords.length >= 25 || sWords.length >= 15)) {
      final aiEst = await _tryQuickAiCalibration(writingText, speakingText);
      if (aiEst != null) {
        _writingBand = aiEst.wBand ?? _writingBand;
        _speakingBand = aiEst.sBand ?? _speakingBand;
      }
    }

    _overallBand = ToeflScoreScale.roundToHalf(
      (_readingBand + _listeningBand + _writingBand + _speakingBand) / 4.0,
    );
    _detectedCefr = _cefrBucket(_overallBand);

    // 4. Persist calibrated profile, mistakes, baseline session & regenerate gap-driven daily plan!
    final updatedProfile = currentProfile.copyWith(
      name: widget.initialName.trim().isNotEmpty
          ? widget.initialName.trim()
          : currentProfile.name,
      level: _detectedCefr,
      targetScore: widget.fromOnboarding
          ? ToeflScoreScale.roundToHalf(widget.targetScore)
          : currentProfile.targetScore,
      dailyMinutes: widget.fromOnboarding
          ? widget.dailyMinutes
          : currentProfile.dailyMinutes,
      reminderHour: widget.reminderHour ?? currentProfile.reminderHour,
      reminderMinute: widget.reminderMinute ?? currentProfile.reminderMinute,
      readingScore: _readingBand,
      listeningScore: _listeningBand,
      writingScore: _writingBand,
      speakingScore: _speakingBand,
      onboardingDone: true,
    );
    await repo.saveProfile(updatedProfile);

    for (final m in _recordedMistakes) {
      await repo.recordMistake(
        skill: m['skill']!,
        topic: m['topic']!,
        question: m['question']!,
        userAnswer: m['user_answer']!,
        correctAnswer: m['correct_answer']!,
        explanation: m['explanation']!,
      );
    }

    final overallPct = ((_overallBand / 6.0) * 100).round();
    await repo.logStudySession(
      skill: 'reading',
      topic: 'Test de placement complet TOEFL 2026',
      durationMinutes: 8,
      scorePercent: overallPct,
    );

    await LearnerAnalystService.instance.analyzeLearner(persist: true);
    await repo.getOrGenerateTodayPlan(forceRegenerate: true);

    if (widget.fromOnboarding) {
      await OnBoardingSharedPreference().setOnboardingFalse();
      await AuthSharedPreference().saveBearerToken('Bearer local-solo-mode');
      await AuthSharedPreference().saveVerifiedAccount(true);
    }

    if (!mounted) return;
    setState(() => _step = 14);
  }

  double _estimateWritingBand(String text, List<String> words, double gramRatio) {
    if (_routedToBeginnerTrack) {
      if (words.isEmpty) return 1.0;
      double b = 1.0 + (words.length >= 15 ? 0.5 : 0.0) + gramRatio * 0.8;
      return ToeflScoreScale.roundToHalf(b.clamp(1.0, 2.5));
    }
    if (words.isEmpty) return ToeflScoreScale.roundToHalf(1.5 + gramRatio * 1.5);
    final lower = text.toLowerCase();
    double band = 2.5 + gramRatio * 1.0;
    if (words.length >= 40) band += 0.5;
    if (words.length >= 75) band += 0.5;
    const connectors = [
      'however', 'although', 'despite', 'furthermore', 'moreover',
      'therefore', 'consequently', 'for instance', 'for example', 'first', 'in addition'
    ];
    final hits = connectors.where((c) => lower.contains(c)).length;
    if (hits >= 1) band += 0.5;
    if (hits >= 2) band += 0.5;
    if (RegExp(r'\b(informations|advices|i am agree|depend of|despite of)\b').hasMatch(lower)) {
      band -= 0.5;
    }
    return ToeflScoreScale.roundToHalf(band.clamp(1.5, 5.5));
  }

  double _estimateSpeakingBand(String text, List<String> words, double gramRatio) {
    if (_routedToBeginnerTrack) {
      if (words.isEmpty) return 1.0;
      double b = 1.0 + (words.length >= 12 ? 0.5 : 0.0) + gramRatio * 0.8;
      return ToeflScoreScale.roundToHalf(b.clamp(1.0, 2.5));
    }
    if (words.isEmpty) return ToeflScoreScale.roundToHalf(1.5 + gramRatio * 1.5);
    final lower = text.toLowerCase();
    double band = 2.5 + gramRatio * 0.8;
    if (words.length >= 25) band += 0.5;
    if (words.length >= 50) band += 0.5;
    if (lower.contains('for example') ||
        lower.contains('for instance') ||
        lower.contains('because')) {
      band += 0.5;
    }
    return ToeflScoreScale.roundToHalf(band.clamp(1.5, 5.5));
  }

  Future<({double? wBand, double? sBand})?> _tryQuickAiCalibration(
    String writingText,
    String speakingText,
  ) async {
    final prompt =
        'Evaluate these two brief TOEFL 2026 diagnostic responses on the 1.0..6.0 scale (0.5 steps).\n'
        'Writing response: "$writingText"\n'
        'Speaking response: "$speakingText"\n'
        'Return ONLY JSON: {"writing": 4.0, "speaking": 3.5}';
    final raw = await AiCoachService.instance
        .generateStructuredText(prompt, maxOutputTokens: 120, temperature: 0.1);
    if (raw == null) return null;
    final wMatch = RegExp(r'"writing"\s*:\s*([1-6](?:\.5)?)').firstMatch(raw);
    final sMatch = RegExp(r'"speaking"\s*:\s*([1-6](?:\.5)?)').firstMatch(raw);
    return (
      wBand: wMatch != null ? double.tryParse(wMatch.group(1)!) : null,
      sBand: sMatch != null ? double.tryParse(sMatch.group(1)!) : null,
    );
  }

  String _cefrBucket(double band) {
    if (band >= 5.0) return 'C1';
    if (band >= 4.0) return 'B2';
    if (band >= 3.0) return 'B1';
    if (band >= 2.0) return 'A2';
    if (band >= 1.5) return 'A1';
    return 'Pré-A1';
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final totalSteps = 12;
    final progress = _step == 0
        ? 0.0
        : (_step >= 13 ? 1.0 : (_step / totalSteps).clamp(0.0, 1.0));

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Test de Niveau TOEFL 2026'),
        actions: [
          if (_step >= 1 && _step <= 12)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text(
                  '$_step / $totalSteps',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: primary,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_step >= 1 && _step <= 12)
              LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: HexColor(mariner100),
                valueColor: AlwaysStoppedAnimation(primary),
              ),
            Expanded(
              child: _step == 0
                  ? _buildIntro(primary)
                  : _step <= 10
                      ? _buildMcqStep(primary)
                      : _step == 11
                          ? _buildWritingStep(primary)
                          : _step == 12
                              ? _buildSpeakingStep(primary)
                              : _step == 13
                                  ? const Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          MyToeflLoader(size: 42),
                                          SizedBox(height: 14),
                                          Text(
                                            'Calcul de ton profil de compétences (/6)…',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w700),
                                          ),
                                        ],
                                      ),
                                    )
                                  : _buildResultsReport(primary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIntro(Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: HexColor(mariner100),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              'Évaluation complète · ~7 min · 100 % Hors-ligne',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: HexColor(mariner900),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Évalue ton vrai niveau avant de commencer',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Ce test rapide mesure tes 5 piliers pour calibrer ton score /6, tes 30 sous-compétences et ton programme quotidien sur mesure :',
            style: TextStyle(
                fontSize: 13.5, height: 1.45, color: HexColor(neutral60)),
          ),
          const SizedBox(height: 18),
          _introStepRow(Icons.spellcheck_rounded, primary, '1. Grammaire & Vocabulaire', '4 questions progressives A2 → C1'),
          _introStepRow(Icons.menu_book_rounded, HexColor('#6A5AE0'), '2. Reading 2026', 'Daily Life, inférences & Academic C1'),
          _introStepRow(Icons.headphones_rounded, HexColor('#FB8A00'), '3. Listening Audio (TTS)', '3 écoutes courtes : Response, Annonce & Conférence'),
          _introStepRow(Icons.edit_note_rounded, HexColor('#FD7366'), '4. Writing', 'Mini-réponse d\'opinion (60–90 mots)'),
          _introStepRow(Icons.mic_rounded, HexColor('#24CE85'), '5. Speaking Interview', '1 question orale (micro ou texte)'),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              onPressed: _preparingTest ? null : () => setState(() => _step = 1),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(
                _preparingTest
                    ? 'Préparation d\'un test inédit…'
                    : 'Commencer le test de niveau',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _introStepRow(IconData icon, Color color, String title, String sub) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14)),
                Text(sub,
                    style:
                        TextStyle(fontSize: 12, color: HexColor(neutral60))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMcqStep(Color primary) {
    final item = _sessionMcqItems[_step - 1];
    final badge = item['badge'] as String;
    final contextText = (item['context'] as String?) ?? '';
    final audioScript = (item['audio_script'] as String?) ?? '';
    final question = item['question'] as String;
    final choices = List<String>.from(item['choices'] as List);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: HexColor(mariner100),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              badge,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: HexColor(mariner900),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (audioScript.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFFE082)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isSpeakingTts
                              ? Colors.red
                              : HexColor('#FB8A00'),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _playAudio(audioScript),
                        icon: Icon(_isSpeakingTts
                            ? Icons.stop_rounded
                            : Icons.play_arrow_rounded),
                        label: Text(
                            _isSpeakingTts ? 'Arrêter' : 'Écouter l\'audio'),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setState(
                            () => _showAudioScript = !_showAudioScript),
                        child: Text(_showAudioScript ? 'Masquer' : 'Script'),
                      ),
                    ],
                  ),
                  if (_showAudioScript) ...[
                    const Divider(),
                    Text(
                      audioScript,
                      style: TextStyle(
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                        color: HexColor(neutral70),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (contextText.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: HexColor(neutral20),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: HexColor(neutral40)),
              ),
              child: Text(
                contextText,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: HexColor(neutral90),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Text(
            question,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              height: 1.35,
              color: HexColor(neutral90),
            ),
          ),
          const SizedBox(height: 14),
          ...choices.map((c) {
            final sel = _selectedChoice == c;
            return Container(
              margin: const EdgeInsets.only(bottom: 9),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _selectedChoice = c),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    color: sel ? HexColor(mariner50) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: sel ? primary : HexColor(neutral40),
                      width: sel ? 1.8 : 1,
                    ),
                  ),
                  child: Text(
                    c,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                      color: HexColor(neutral90),
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              onPressed: _selectedChoice == null ? null : _submitMcqAndAdvance,
              child: const Text(
                'Question suivante',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWritingStep(Color primary) {
    final wordCount = _writingController.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFFFEBEE),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              '4/5 · Writing Diagnostic (60–90 mots)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Color(0xFFC62828),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Text(
              _writingPrompt,
              style: const TextStyle(
                  fontSize: 14.2, height: 1.45, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _writingController,
            minLines: 6,
            maxLines: 10,
            decoration: InputDecoration(
              hintText: 'Write your answer in English here…',
              filled: true,
              fillColor: HexColor(neutral20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$wordCount mots (vise 60–90 mots — ou passe si tu veux tester rapidement)',
            style: TextStyle(fontSize: 12, color: HexColor(neutral60)),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => setState(() => _step = 12),
              child: const Text(
                'Passer au Speaking (5/5)',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpeakingStep(Color primary) {
    final q = _speakingQuestion;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              '5/5 · Speaking Interview (30–45 s)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1B5E20),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  q,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800, height: 1.4),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => _playAudio(q),
                  icon: Icon(_isSpeakingTts
                      ? Icons.stop_rounded
                      : Icons.volume_up_rounded),
                  label: Text(_isSpeakingTts
                      ? 'Arrêter'
                      : 'Écouter la question'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    _recording ? Colors.red : const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              ),
              onPressed: _toggleSpeakingMic,
              icon: Icon(_recording ? Icons.stop_rounded : Icons.mic_rounded),
              label: Text(_recording
                  ? 'Arrêter l\'enregistrement'
                  : 'Répondre au micro (EN)'),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _speakingController,
            minLines: 4,
            maxLines: 6,
            decoration: InputDecoration(
              hintText: 'Transcription micro (ou saisis ta réponse en anglais)…',
              filled: true,
              fillColor: HexColor(neutral20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              onPressed: _finishPlacementAndCalibrate,
              icon: const Icon(Icons.check_circle_rounded),
              label: const Text(
                'Calculer mon niveau & calibrer MYTOEFL',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsReport(Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [HexColor(mariner800), HexColor(mariner600)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                const Text(
                  'BILAN DU TEST DE PLACEMENT',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${ToeflScoreScale.formatBand(_overallBand)} / 6  •  $_detectedCefr',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Équivalent indicatif : ≈ ${ToeflScoreScale.comparable120(_overallBand)} / 120',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _scoreTile('Reading', _readingBand, '$_readingCorrect/3 QCM réussis', HexColor('#6A5AE0')),
          _scoreTile('Listening', _listeningBand, '$_listeningCorrect/3 audios réussis', HexColor('#FB8A00')),
          _scoreTile('Writing', _writingBand, _writingNote, HexColor('#FD7366')),
          _scoreTile('Speaking', _speakingBand, _speakingNote, HexColor('#24CE85')),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: HexColor(mariner50),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: HexColor(mariner200)),
            ),
            child: Text(
              '✅ Tes 30 sous-compétences, ${_recordedMistakes.length} erreur(s) à revoir et ton programme du jour ont été calibrés automatiquement.',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: HexColor(mariner900),
              ),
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
              onPressed: () {
                if (widget.fromOnboarding) {
                  Navigator.of(context).pushNamedAndRemoveUntil(
                    RouteKey.main,
                    (route) => false,
                  );
                } else {
                  Navigator.pop(context, true);
                }
              },
              child: Text(
                widget.fromOnboarding
                    ? 'Accéder à mon programme sur mesure'
                    : 'Voir mon profil calibré',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scoreTile(String label, double band, String detail, Color color) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: HexColor(neutral40)),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '${ToeflScoreScale.formatBand(band)}/6',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                color: color,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14)),
                Text(detail,
                    style:
                        TextStyle(fontSize: 12, color: HexColor(neutral60))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
