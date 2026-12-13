package com.aicompanion.app.ai_companion.voice

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.aicompanion.app.ai_companion.AdaptiveModelLifecycleManager
import com.aicompanion.app.ai_companion.DeviceResourceMonitor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.File

/**
 * Platform channel bridging Flutter to native Android [NativeAudioRecorder], [NativeAudioPlayer],
 * [NativeAndroidTts], and [IndicTinyTamilTtsEngine].
 * Handles runtime RECORD_AUDIO permissions, live duration/amplitude streaming, and playback control.
 */
class AudioPlatformChannel(
    private val context: Context,
    private val resourceMonitor: DeviceResourceMonitor? = null,
    private val lifecycleManager: AdaptiveModelLifecycleManager? = null,
    private var activityProvider: (() -> Activity?)? = null
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val CHANNEL_NAME = "com.aicompanion.app/audio_foundation"
        const val EVENT_CHANNEL_NAME = "com.aicompanion.app/audio_events"
        const val REQUEST_CODE_RECORD_AUDIO = 5101
        private const val TAG = "AudioPlatformChannel"
    }

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private val recorder = NativeAudioRecorder(context)
    private val player = NativeAudioPlayer(context)
    private val androidTts = NativeAndroidTts(context)
    private val indicTinyTts = IndicTinyTamilTtsEngine(context, resourceMonitor, lifecycleManager)
    private val whisperStt = WhisperCppEngine(context, resourceMonitor, lifecycleManager)
    private val ttsScope = CoroutineScope(Dispatchers.Main + SupervisorJob())
    private var activeIndicJob: Job? = null
    private var activeWhisperJob: Job? = null

    private var pendingPermissionResult: MethodChannel.Result? = null

    init {
        setupCallbacks()
    }

    private fun setupCallbacks() {
        recorder.onProgress = { durationMs, amplitude ->
            sendEvent(
                mapOf(
                    "type" to "recordingProgress",
                    "durationMs" to durationMs,
                    "amplitude" to amplitude
                )
            )
        }

        recorder.onAutoMaxDurationReached = { filePath, durationMs, fileSizeBytes ->
            sendEvent(
                mapOf(
                    "type" to "recordingCompleted",
                    "filePath" to filePath,
                    "durationMs" to durationMs,
                    "fileSizeBytes" to fileSizeBytes,
                    "autoStopped" to true
                )
            )
        }

        recorder.onError = { error ->
            sendEvent(
                mapOf(
                    "type" to "audioError",
                    "source" to "recorder",
                    "message" to error
                )
            )
        }

        player.onStateChanged = { state ->
            sendEvent(
                mapOf(
                    "type" to "playbackStateChanged",
                    "state" to state.name.lowercase()
                )
            )
        }

        player.onError = { error ->
            sendEvent(
                mapOf(
                    "type" to "audioError",
                    "source" to "player",
                    "message" to error
                )
            )
        }

        androidTts.onStart = { utteranceId ->
            sendEvent(
                mapOf(
                    "type" to "ttsStart",
                    "utteranceId" to utteranceId
                )
            )
        }

        androidTts.onDone = { utteranceId ->
            sendEvent(
                mapOf(
                    "type" to "ttsDone",
                    "utteranceId" to utteranceId
                )
            )
        }

        androidTts.onError = { utteranceId, error ->
            sendEvent(
                mapOf(
                    "type" to "ttsError",
                    "utteranceId" to utteranceId,
                    "message" to error
                )
            )
        }
    }

    fun register(messenger: BinaryMessenger) {
        methodChannel = MethodChannel(messenger, CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME).also {
            it.setStreamHandler(this)
        }
    }

    fun setActivityProvider(provider: () -> Activity?) {
        activityProvider = provider
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        this.eventSink = null
    }

    private fun sendEvent(eventData: Map<String, Any?>) {
        mainHandler.post {
            eventSink?.success(eventData)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkPermission" -> {
                val status = getPermissionStatus()
                result.success(
                    mapOf(
                        "status" to status,
                        "granted" to (status == "granted")
                    )
                )
            }

            "requestPermission" -> {
                val currentStatus = getPermissionStatus()
                if (currentStatus == "granted") {
                    result.success(
                        mapOf(
                            "status" to "granted",
                            "granted" to true
                        )
                    )
                    return
                }

                val activity = activityProvider?.invoke()
                if (activity == null) {
                    result.error("NO_ACTIVITY", "Host activity is not available to request permissions", null)
                    return
                }

                pendingPermissionResult = result
                ActivityCompat.requestPermissions(
                    activity,
                    arrayOf(Manifest.permission.RECORD_AUDIO),
                    REQUEST_CODE_RECORD_AUDIO
                )
            }

            "startRecording" -> {
                val maxDurationSeconds = call.argument<Int>("maxDurationSeconds") ?: NativeAudioRecorder.DEFAULT_MAX_DURATION_SECONDS
                try {
                    val filePath = recorder.startRecording(maxDurationSeconds)
                    result.success(
                        mapOf(
                            "started" to true,
                            "filePath" to filePath
                        )
                    )
                } catch (e: Exception) {
                    result.error("RECORD_START_FAILED", e.message, null)
                }
            }

            "stopRecording" -> {
                try {
                    val (filePath, durationMs, sizeBytes) = recorder.stopRecording()
                    result.success(
                        mapOf(
                            "filePath" to filePath,
                            "durationMs" to durationMs,
                            "fileSizeBytes" to sizeBytes
                        )
                    )
                } catch (e: Exception) {
                    result.error("RECORD_STOP_FAILED", e.message, null)
                }
            }

            "cancelRecording" -> {
                try {
                    val deleted = recorder.cancelRecording()
                    result.success(
                        mapOf(
                            "cancelled" to true,
                            "deleted" to deleted
                        )
                    )
                } catch (e: Exception) {
                    result.error("RECORD_CANCEL_FAILED", e.message, null)
                }
            }

            "isRecording" -> {
                result.success(recorder.isRecording)
            }

            "cleanTemporaryRecordings" -> {
                val deletedCount = recorder.cleanTemporaryFiles()
                result.success(mapOf("deletedCount" to deletedCount))
            }

            "playFile" -> {
                val filePath = call.argument<String>("filePath")
                if (filePath.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "filePath must not be null or blank", null)
                    return
                }
                player.playFile(filePath)
                result.success(mapOf("started" to true, "filePath" to filePath))
            }

            "playTestTone" -> {
                val durationMs = call.argument<Int>("durationMs") ?: 1000
                val freqHz = call.argument<Int>("frequencyHz") ?: 440
                try {
                    val testPath = player.generateTestToneWav(durationMs, freqHz)
                    player.playFile(testPath)
                    result.success(
                        mapOf(
                            "started" to true,
                            "filePath" to testPath
                        )
                    )
                } catch (e: Exception) {
                    result.error("TEST_TONE_FAILED", e.message, null)
                }
            }

            "preparePlaybackStream" -> {
                val sampleRate = call.argument<Int>("sampleRate") ?: NativeAudioPlayer.DEFAULT_SAMPLE_RATE
                val success = player.prepareStream(sampleRate)
                result.success(mapOf("prepared" to success))
            }

            "finishPlaybackStream" -> {
                player.finishStream()
                result.success(mapOf("finished" to true))
            }

            "writePlaybackChunk" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.error("INVALID_ARGUMENT", "bytes must not be null", null)
                    return
                }
                val written = player.writeChunk(bytes)
                result.success(mapOf("bytesWritten" to written))
            }

            "pausePlayback" -> {
                player.pause()
                result.success(mapOf("paused" to true))
            }

            "resumePlayback" -> {
                player.resume()
                result.success(mapOf("resumed" to true))
            }

            "stopPlayback" -> {
                player.stop()
                result.success(mapOf("stopped" to true))
            }

            "getPlaybackStatus" -> {
                result.success(player.currentState.name.lowercase())
            }

            "initNativeTts" -> {
                androidTts.initialize { success ->
                    mainHandler.post {
                        result.success(mapOf("initialized" to success))
                    }
                }
            }

            "speakNativeTts" -> {
                val text = call.argument<String>("text") ?: ""
                val utteranceId = call.argument<String>("utteranceId") ?: "utt_${System.currentTimeMillis()}"
                val speed = (call.argument<Double>("speed") ?: 1.0).toFloat()
                val pitch = (call.argument<Double>("pitch") ?: 1.0).toFloat()
                val language = call.argument<String>("language") ?: "en"
                val ok = androidTts.speak(text, utteranceId, speed, pitch, language)
                result.success(mapOf("started" to ok, "utteranceId" to utteranceId))
            }

            "synthesizeNativeTtsToFile" -> {
                val text = call.argument<String>("text") ?: ""
                val outputPath = call.argument<String>("outputPath") ?: ""
                val utteranceId = call.argument<String>("utteranceId") ?: "utt_${System.currentTimeMillis()}"
                val speed = (call.argument<Double>("speed") ?: 1.0).toFloat()
                val pitch = (call.argument<Double>("pitch") ?: 1.0).toFloat()
                val language = call.argument<String>("language") ?: "en"
                val ok = androidTts.synthesizeToFile(text, outputPath, utteranceId, speed, pitch, language)
                result.success(mapOf("success" to ok, "outputPath" to outputPath, "utteranceId" to utteranceId))
            }

            "stopNativeTts" -> {
                androidTts.stop()
                result.success(mapOf("stopped" to true))
            }

            "isLanguageAvailableNativeTts" -> {
                val language = call.argument<String>("language") ?: "en"
                val available = androidTts.isLanguageAvailable(language)
                result.success(mapOf("available" to available, "language" to language))
            }

            "getAvailableNativeTtsVoices" -> {
                val voices = androidTts.getAvailableVoices()
                result.success(mapOf("voices" to voices))
            }

            "initIndicTinyTts" -> {
                val modelDirPath = call.argument<String>("modelDirPath") ?: ""
                val threads = (call.argument<Int>("threads") ?: 2).coerceIn(1, 4)
                val language = call.argument<String>("language")
                ttsScope.launch {
                    val res = indicTinyTts.initialize(modelDirPath, threads, language)
                    result.success(res)
                }
            }

            "synthesizeIndicTinyTts" -> {
                val text = call.argument<String>("text") ?: ""
                val voice = call.argument<String>("voice") ?: "female"
                val speed = (call.argument<Double>("speed") ?: 1.0).toFloat()
                val outputPath = call.argument<String>("outputPath")
                    ?: File(context.cacheDir, "indic_tiny_tts_${System.currentTimeMillis()}.wav").absolutePath
                val seed = call.argument<Number>("seed")?.toLong()
                activeIndicJob?.cancel()
                activeIndicJob = ttsScope.launch {
                    val res = try {
                        indicTinyTts.synthesize(
                            text = text,
                            voice = voice,
                            speed = speed,
                            outputWavPath = outputPath,
                            seed = seed,
                        )
                    } catch (_: kotlinx.coroutines.CancellationException) {
                        IndicTinyMultilingualTtsEngine.SynthesisResult(
                            success = false,
                            errorMessage = "Synthesis cancelled.",
                        )
                    }
                    result.success(
                        mapOf(
                            "success" to res.success,
                            "wavPath" to res.wavPath,
                            "sampleRate" to res.sampleRate,
                            "sampleCount" to res.sampleCount,
                            "durationMs" to res.durationMs,
                            "latencyMs" to res.latencyMs,
                            "peakAmplitude" to res.peakAmplitude.toDouble(),
                            "rmsAmplitude" to res.rmsAmplitude.toDouble(),
                            "hasNaN" to res.hasNaN,
                            "clippedSamples" to res.clippedSamples,
                            "rawClippedSamples" to res.rawClippedSamples,
                            "silenceRatio" to res.silenceRatio.toDouble(),
                            "droppedCharactersCount" to res.droppedCharactersCount,
                            "language" to res.language,
                            "errorMessage" to res.errorMessage,
                        )
                    )
                }
            }

            "speakIndicTinyTts" -> {
                val text = call.argument<String>("text") ?: ""
                val voice = call.argument<String>("voice") ?: "female"
                val speed = (call.argument<Double>("speed") ?: 1.0).toFloat()
                val outputPath = call.argument<String>("outputPath")
                    ?: File(context.cacheDir, "indic_tiny_speak_${System.currentTimeMillis()}.wav").absolutePath
                activeIndicJob?.cancel()
                activeIndicJob = ttsScope.launch {
                    val res = try {
                        indicTinyTts.synthesize(
                            text = text,
                            voice = voice,
                            speed = speed,
                            outputWavPath = outputPath,
                        )
                    } catch (_: kotlinx.coroutines.CancellationException) {
                        IndicTinyMultilingualTtsEngine.SynthesisResult(
                            success = false,
                            errorMessage = "Synthesis cancelled.",
                        )
                    }
                    if (res.success && !res.wavPath.isNullOrBlank()) {
                        player.playFile(res.wavPath)
                    }
                    result.success(
                        mapOf(
                            "success" to res.success,
                            "wavPath" to res.wavPath,
                            "sampleRate" to res.sampleRate,
                            "sampleCount" to res.sampleCount,
                            "durationMs" to res.durationMs,
                            "latencyMs" to res.latencyMs,
                            "peakAmplitude" to res.peakAmplitude.toDouble(),
                            "rmsAmplitude" to res.rmsAmplitude.toDouble(),
                            "hasNaN" to res.hasNaN,
                            "clippedSamples" to res.clippedSamples,
                            "rawClippedSamples" to res.rawClippedSamples,
                            "silenceRatio" to res.silenceRatio.toDouble(),
                            "droppedCharactersCount" to res.droppedCharactersCount,
                            "language" to res.language,
                            "errorMessage" to res.errorMessage,
                        )
                    )
                }
            }

            "stopIndicTinyTts" -> {
                activeIndicJob?.cancel()
                activeIndicJob = null
                indicTinyTts.cancel()
                player.stop()
                result.success(mapOf("stopped" to true))
            }

            "unloadIndicTinyTts" -> {
                activeIndicJob?.cancel()
                activeIndicJob = null
                indicTinyTts.cancel()
                indicTinyTts.unload()
                result.success(mapOf("unloaded" to true))
            }

            "getIndicTinyTtsStatus" -> {
                result.success(indicTinyTts.getStatus())
            }

            "initWhisperStt" -> {
                val modelPath = call.argument<String>("modelPath") ?: ""
                ttsScope.launch {
                    val res = whisperStt.initialize(modelPath)
                    result.success(res)
                }
            }

            "transcribeWhisperStt" -> {
                val wavPath = call.argument<String>("wavPath") ?: ""
                val language = call.argument<String>("language") ?: "auto"
                val initialPrompt = call.argument<String>("initialPrompt")
                val threads = (call.argument<Int>("threads") ?: whisperStt.recommendedThreadCount()).coerceIn(1, 6)
                val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 60_000L)
                whisperStt.cancel()
                activeWhisperJob?.cancel()
                activeWhisperJob = ttsScope.launch {
                    val res = try {
                        whisperStt.transcribeWavFile(
                            wavPath = wavPath,
                            language = language,
                            initialPrompt = initialPrompt,
                            threads = threads,
                            timeoutMs = timeoutMs,
                        )
                    } catch (_: kotlinx.coroutines.CancellationException) {
                        WhisperCppEngine.TranscriptionResult(
                            success = false,
                            errorMessage = "Transcription cancelled.",
                        )
                    }
                    result.success(
                        mapOf(
                            "success" to res.success,
                            "text" to res.text,
                            "detectedLanguage" to res.detectedLanguage,
                            "audioDurationMs" to res.audioDurationMs,
                            "transcriptionDurationMs" to res.transcriptionDurationMs,
                            "wavDecodeMs" to res.wavDecodeMs,
                            "nativeTimings" to res.nativeTimings,
                            "isSilent" to res.isSilent,
                            "errorMessage" to res.errorMessage,
                        )
                    )
                }
            }

            "cancelWhisperStt" -> {
                whisperStt.cancel()
                activeWhisperJob?.cancel()
                activeWhisperJob = null
                result.success(mapOf("cancelled" to true))
            }

            "unloadWhisperStt" -> {
                whisperStt.cancel()
                activeWhisperJob?.cancel()
                activeWhisperJob = null
                ttsScope.launch {
                    whisperStt.unloadAsync()
                    result.success(mapOf("unloaded" to true))
                }
            }

            "getWhisperSttStatus" -> {
                result.success(whisperStt.getStatus())
            }

            else -> result.notImplemented()
        }
    }

    /**
     * Resolves the permission status: 'granted', 'denied', or 'permanentlyDenied'.
     */
    fun getPermissionStatus(): String {
        val granted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED

        if (granted) return "granted"

        val activity = activityProvider?.invoke()
        if (activity != null) {
            val shouldShow = ActivityCompat.shouldShowRequestPermissionRationale(
                activity,
                Manifest.permission.RECORD_AUDIO
            )
            // If denied and rationale is false, it could be permanently denied (or first prompt)
            return if (!shouldShow) "permanentlyDenied" else "denied"
        }
        return "denied"
    }

    /**
     * Handles activity permission result callbacks.
     */
    fun handleRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != REQUEST_CODE_RECORD_AUDIO) return false

        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        val status = if (granted) {
            "granted"
        } else {
            val activity = activityProvider?.invoke()
            val shouldShow = activity?.let {
                ActivityCompat.shouldShowRequestPermissionRationale(it, Manifest.permission.RECORD_AUDIO)
            } ?: false
            if (!shouldShow) "permanentlyDenied" else "denied"
        }

        pendingPermissionResult?.success(
            mapOf(
                "status" to status,
                "granted" to granted
            )
        )
        pendingPermissionResult = null
        return true
    }

    fun cleanUp() {
        activeIndicJob?.cancel()
        activeWhisperJob?.cancel()
        ttsScope.cancel()
        indicTinyTts.unload()
        whisperStt.unload()
        recorder.release()
        player.release()
        androidTts.release()
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        eventSink = null
    }
}
