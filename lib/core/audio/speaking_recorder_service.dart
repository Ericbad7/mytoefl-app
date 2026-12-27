import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:permission_handler/permission_handler.dart';

class SpeakingRecordingClip {
  final String filePath;
  final int durationMs;
  final int sizeBytes;
  final double activeSpeechRatio; // 0.0..1.0 vocal energy vs silence
  final int longPauseCount; // silences >= 1.2s during speech

  const SpeakingRecordingClip({
    required this.filePath,
    required this.durationMs,
    required this.sizeBytes,
    required this.activeSpeechRatio,
    required this.longPauseCount,
  });

  double get durationSeconds => durationMs / 1000.0;
  bool get hasValidAudio => filePath.isNotEmpty && sizeBytes > 512;

  Future<String?> toBase64() async {
    if (!hasValidAudio) return null;
    try {
      final f = File(filePath);
      if (!await f.exists()) return null;
      final bytes = await f.readAsBytes();
      if (bytes.isEmpty) return null;
      return base64Encode(bytes);
    } catch (e) {
      debugPrint('[SpeakingRecorder] base64 read failed: $e');
      return null;
    }
  }
}

/// Phase 3: Native AAC (.m4a) voice recorder + local playback + real acoustic
/// pause/energy analysis for TOEFL iBT 2026 Speaking.
class SpeakingRecorderService {
  SpeakingRecorderService._();
  static final SpeakingRecorderService instance = SpeakingRecorderService._();

  static const _channel = MethodChannel('mytoefl/audio_recorder');
  final AudioPlayer _player = AudioPlayer();

  bool _isRecording = false;
  bool _isPlaying = false;
  Timer? _ampTimer;
  final List<int> _amplitudeSamples = [];
  final ValueNotifier<double> liveLevel = ValueNotifier<double>(0.0);

  bool get isRecording => _isRecording;
  bool get isPlaying => _isPlaying;

  Future<bool> ensureMicPermission() async {
    final status = await Permission.microphone.status;
    if (status.isGranted) return true;
    final req = await Permission.microphone.request();
    return req.isGranted;
  }

  /// Starts recording genuine AAC audio to app cache directory.
  Future<bool> startRecording({String? prefix}) async {
    final granted = await ensureMicPermission();
    if (!granted) return false;
    await stopPlayback();

    final name =
        '${prefix ?? "speaking"}_${DateTime.now().millisecondsSinceEpoch}.m4a';
    try {
      await _channel.invokeMethod<String>('startRecording', {'fileName': name});
      _isRecording = true;
      _amplitudeSamples.clear();
      liveLevel.value = 0.0;

      _ampTimer?.cancel();
      _ampTimer = Timer.periodic(const Duration(milliseconds: 200), (_) async {
        if (!_isRecording) return;
        try {
          final amp = await _channel.invokeMethod<int>('getAmplitude') ?? 0;
          _amplitudeSamples.add(amp);
          // Normalize 0..16000 into 0.0..1.0 for UI level bar
          liveLevel.value = (amp / 14000.0).clamp(0.0, 1.0);
        } catch (_) {}
      });
      return true;
    } catch (e) {
      debugPrint('[SpeakingRecorder] startRecording error: $e');
      _isRecording = false;
      return false;
    }
  }

  /// Stops recording and computes real acoustic metrics (speech ratio, long pauses).
  Future<SpeakingRecordingClip?> stopRecording() async {
    _ampTimer?.cancel();
    _ampTimer = null;
    liveLevel.value = 0.0;
    if (!_isRecording) return null;
    _isRecording = false;

    try {
      final res =
          await _channel.invokeMapMethod<String, dynamic>('stopRecording');
      if (res == null) return null;
      final path = (res['path'] as String?) ?? '';
      final durationMs = (res['durationMs'] as num?)?.toInt() ?? 0;
      final sizeBytes = (res['sizeBytes'] as num?)?.toInt() ?? 0;
      final metrics = computeAcousticMetrics(_amplitudeSamples);

      return SpeakingRecordingClip(
        filePath: path,
        durationMs: durationMs,
        sizeBytes: sizeBytes,
        activeSpeechRatio: metrics.activeSpeechRatio,
        longPauseCount: metrics.longPauseCount,
      );
    } catch (e) {
      debugPrint('[SpeakingRecorder] stopRecording error: $e');
      return null;
    }
  }

  /// Pure helper (unit-testable): computes active speech ratio and >= 1.2s pause count
  /// from 200ms MediaRecorder amplitude samples.
  static ({double activeSpeechRatio, int longPauseCount})
      computeAcousticMetrics(
    List<int> samples, {
    int speechThreshold = 900,
  }) {
    if (samples.isEmpty) {
      return (activeSpeechRatio: 0.0, longPauseCount: 0);
    }
    int active = 0;
    int silentStreak = 0;
    int longPauses = 0;
    bool hasSpokenYet = false;

    for (final amp in samples) {
      if (amp >= speechThreshold) {
        if (hasSpokenYet && silentStreak >= 6) {
          // 6 samples × 200ms = 1.2 seconds hesitation pause mid-speech
          longPauses++;
        }
        hasSpokenYet = true;
        silentStreak = 0;
        active++;
      } else if (hasSpokenYet) {
        silentStreak++;
      }
    }
    final ratio = (active / samples.length).clamp(0.0, 1.0);
    return (
      activeSpeechRatio: double.parse(ratio.toStringAsFixed(2)),
      longPauseCount: longPauses,
    );
  }

  /// Plays back a recorded `.m4a` clip locally so the learner can hear their own voice.
  Future<void> playRecording(
    String filePath, {
    VoidCallback? onComplete,
  }) async {
    if (filePath.isEmpty || !await File(filePath).exists()) {
      onComplete?.call();
      return;
    }
    try {
      await _player.stop();
      _isPlaying = true;
      await _player.setFilePath(filePath);
      _player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed) {
          _isPlaying = false;
          onComplete?.call();
        }
      });
      await _player.play();
    } catch (e) {
      debugPrint('[SpeakingRecorder] playback error: $e');
      _isPlaying = false;
      onComplete?.call();
    }
  }

  Future<void> stopPlayback() async {
    try {
      await _player.stop();
    } catch (_) {}
    _isPlaying = false;
  }
}
