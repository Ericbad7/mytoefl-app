package com.pens.toefl

import android.media.MediaRecorder
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "mytoefl/audio_recorder"
    private var recorder: MediaRecorder? = null
    private var currentFilePath: String? = null
    private var startedAtMs: Long = 0L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRecording" -> {
                        val fileName = call.argument<String>("fileName")
                            ?: "speaking_${System.currentTimeMillis()}.m4a"
                        try {
                            stopInternal()
                            val dir = File(cacheDir, "speaking_recordings")
                            if (!dir.exists()) dir.mkdirs()
                            val outFile = File(dir, fileName)
                            currentFilePath = outFile.absolutePath

                            val mr = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                MediaRecorder(this)
                            } else {
                                @Suppress("DEPRECATION")
                                MediaRecorder()
                            }
                            mr.setAudioSource(MediaRecorder.AudioSource.MIC)
                            mr.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                            mr.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                            mr.setAudioChannels(1)
                            mr.setAudioSamplingRate(16000)
                            mr.setAudioEncodingBitRate(24000)
                            mr.setOutputFile(outFile.absolutePath)
                            mr.prepare()
                            mr.start()

                            recorder = mr
                            startedAtMs = System.currentTimeMillis()
                            result.success(outFile.absolutePath)
                        } catch (e: Exception) {
                            stopInternal()
                            result.error("RECORDER_START_ERROR", e.message, null)
                        }
                    }

                    "stopRecording" -> {
                        val path = currentFilePath
                        val elapsed = if (startedAtMs > 0L) {
                            System.currentTimeMillis() - startedAtMs
                        } else {
                            0L
                        }
                        stopInternal()
                        val file = if (path != null) File(path) else null
                        val exists = file != null && file.exists() && file.length() > 0L
                        result.success(
                            mapOf(
                                "path" to (if (exists) path else ""),
                                "durationMs" to elapsed,
                                "sizeBytes" to (if (exists) file!!.length() else 0L)
                            )
                        )
                    }

                    "getAmplitude" -> {
                        val amp = try {
                            recorder?.maxAmplitude ?: 0
                        } catch (_: Exception) {
                            0
                        }
                        result.success(amp)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun stopInternal() {
        try {
            recorder?.stop()
        } catch (_: Exception) {
        }
        try {
            recorder?.release()
        } catch (_: Exception) {
        }
        recorder = null
        startedAtMs = 0L
    }

    override fun onDestroy() {
        stopInternal()
        super.onDestroy()
    }
}
