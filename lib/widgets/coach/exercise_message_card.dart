import 'package:flutter/material.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Interactive MCQ & Audio Listening Exercise card rendered inside the Coach stream.
class ExerciseMessageCard extends StatefulWidget {
  const ExerciseMessageCard({
    super.key,
    required this.data,
    required this.onSpeakAudio,
    required this.onStopAudio,
    required this.onNextExercise,
    this.isOffline = false,
  });

  final Map<String, dynamic> data;
  final Future<void> Function(String script) onSpeakAudio;
  final Future<void> Function() onStopAudio;
  final VoidCallback onNextExercise;
  final bool isOffline;

  @override
  State<ExerciseMessageCard> createState() => _ExerciseMessageCardState();
}

class _ExerciseMessageCardState extends State<ExerciseMessageCard> {
  String? _selected;
  bool _submitted = false;
  bool _isPlaying = false;
  bool _showTranscript = false;

  Future<void> _toggleAudio(String script) async {
    if (_isPlaying) {
      await widget.onStopAudio();
      if (mounted) setState(() => _isPlaying = false);
      return;
    }
    setState(() => _isPlaying = true);
    await widget.onSpeakAudio(script);
    if (mounted) setState(() => _isPlaying = false);
  }

  String _resolvedAnswer() {
    final direct = (widget.data['answer'] as String?)?.trim() ?? '';
    if (direct.isNotEmpty) return direct;
    final choices = (widget.data['choices'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final idx = (widget.data['answer_index'] as num?)?.toInt();
    if (idx != null && idx >= 0 && idx < choices.length) {
      return choices[idx].trim();
    }
    return '';
  }

  Future<void> _validate() async {
    if (_selected == null || _submitted) return;
    final answer = _resolvedAnswer();
    final isCorrect = answer.isNotEmpty &&
        _selected!.trim().toLowerCase() == answer.toLowerCase();

    setState(() => _submitted = true);

    final skill = (widget.data['skill'] as String?) ?? 'writing';
    final topic = (widget.data['topic'] as String?) ?? 'Coach Exercise';
    try {
      await StudyRepository.instance.logStudySession(
        skill: skill,
        topic: 'Coach Exercice : $topic',
        durationMinutes: 2,
        scorePercent: isCorrect ? 100 : 0,
      );

      if (!isCorrect && answer.isNotEmpty) {
        await StudyRepository.instance.recordMistake(
          skill: skill,
          topic: topic,
          question: (widget.data['question'] as String?) ?? '',
          userAnswer: _selected!,
          correctAnswer: answer,
          explanation: (widget.data['explanation_fr'] as String?) ?? '',
        );
      }
    } catch (_) {
      // Ignore storage failures (e.g. headless widget tests without sqflite)
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final badge = (widget.data['badge'] as String?) ?? 'TOEFL PRACTICE';
    final level = (widget.data['level'] as String?) ?? 'B1';
    final instruction = (widget.data['instruction'] as String?) ?? '';
    final audioScript = (widget.data['audio_script'] as String?)?.trim() ?? '';
    final question = (widget.data['question'] as String?) ?? '';
    final choices = (widget.data['choices'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final answer = _resolvedAnswer();
    final explanationFr = (widget.data['explanation_fr'] as String?) ?? '';
    final offline = widget.isOffline || widget.data['is_offline'] == true;
    final isCorrect = _submitted &&
        _selected != null &&
        answer.isNotEmpty &&
        _selected!.trim().toLowerCase() == answer.toLowerCase();

    const letters = ['A', 'B', 'C', 'D'];

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: HexColor(mariner200), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: audioScript.isNotEmpty
                        ? HexColor('#FB8A00')
                        : HexColor('#6A5AE0'),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  level,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: HexColor(neutral60),
                  ),
                ),
                if (offline) ...[
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3E0),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '📡 Hors-ligne',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFE65100),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (instruction.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                instruction,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: HexColor(neutral60),
                ),
              ),
            ],
            if (audioScript.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: HexColor(mariner50),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: HexColor(mariner200)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: primary,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              _isPlaying
                                  ? Icons.stop_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            onPressed: () => _toggleAudio(audioScript),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Audio exercise (TTS hors-ligne)',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: HexColor(mariner900),
                                ),
                              ),
                              Text(
                                _isPlaying
                                    ? 'Lecture en cours…'
                                    : 'Appuie sur Lecture pour écouter',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: HexColor(neutral60),
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(
                              () => _showTranscript = !_showTranscript),
                          child: Text(
                            _showTranscript ? 'Masquer' : 'Script',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    if (_showTranscript) ...[
                      const Divider(height: 14),
                      Text(
                        audioScript,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          fontStyle: FontStyle.italic,
                          color: HexColor(neutral70),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              question,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                height: 1.35,
                color: HexColor(neutral90),
              ),
            ),
            const SizedBox(height: 10),
            ...List.generate(choices.length, (i) {
              final choice = choices[i];
              final isSelected = _selected == choice;
              final isRightChoice =
                  choice.trim().toLowerCase() == answer.toLowerCase();

              Color borderColor = HexColor(neutral40);
              Color bg = Colors.white;
              if (_submitted) {
                if (isRightChoice) {
                  borderColor = const Color(0xFF2E7D32);
                  bg = const Color(0xFFE8F5E9);
                } else if (isSelected) {
                  borderColor = Colors.red.shade600;
                  bg = const Color(0xFFFFEBEE);
                }
              } else if (isSelected) {
                borderColor = primary;
                bg = HexColor(mariner50);
              }

              return Container(
                margin: const EdgeInsets.only(bottom: 7),
                child: InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: _submitted
                      ? null
                      : () => setState(() => _selected = choice),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: borderColor,
                        width: isSelected || (_submitted && isRightChoice)
                            ? 1.5
                            : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? primary
                                : HexColor(neutral20),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            i < letters.length ? letters[i] : '${i + 1}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: isSelected
                                  ? Colors.white
                                  : HexColor(neutral90),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            choice,
                            style: TextStyle(
                              fontSize: 13.2,
                              fontWeight: isSelected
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
              );
            }),
            const SizedBox(height: 6),
            if (!_submitted)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _selected == null ? null : _validate,
                  child: const Text(
                    'Valider ma réponse',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              )
            else ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: isCorrect
                      ? const Color(0xFFE8F5E9)
                      : const Color(0xFFFFF3E0),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isCorrect
                          ? '✅ Exact ! Bonne maîtrise.'
                          : '❌ Erreur enregistrée dans tes révisions adaptatives.',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: isCorrect
                            ? const Color(0xFF1B5E20)
                            : const Color(0xFFE65100),
                      ),
                    ),
                    if (explanationFr.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        explanationFr,
                        style: const TextStyle(fontSize: 12.8, height: 1.4),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: widget.onNextExercise,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                  label: const Text(
                    'Exercice suivant',
                    style: TextStyle(fontWeight: FontWeight.w800),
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
