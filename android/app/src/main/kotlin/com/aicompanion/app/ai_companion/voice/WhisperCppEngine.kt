package com.aicompanion.app.ai_companion.voice

import android.content.Context
import android.util.Log
import com.aicompanion.app.ai_companion.AdaptiveModelLifecycleManager
import com.aicompanion.app.ai_companion.AdaptiveOperatingState
import com.aicompanion.app.ai_companion.DeviceResourceMonitor
import com.aicompanion.app.ai_companion.EngineSnapshot
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Native offline multilingual Whisper STT engine backed by `whisper.cpp` (v1.9.6, MIT)
 * via JNI (`libaria_whisper.so`).
 *
 * - Runs initialization and transcription on [Dispatchers.IO].
 * - Enforces single-flight [Mutex] to prevent duplicate recognizers or concurrent heavy STT.
 * - Integrates with ARIA's P3 [DeviceResourceMonitor] & [AdaptiveModelLifecycleManager].
 * - Always uses Whisper `translate = false` to preserve original spoken language.
 */
class WhisperCppEngine(
    @Suppress("UNUSED_PARAMETER") private val context: Context? = null,
    private val resourceMonitor: DeviceResourceMonitor? = null,
    private val lifecycleManager: AdaptiveModelLifecycleManager? = null,
) {
    companion object {
        private const val TAG = "WhisperCppEngine"
        const val TARGET_SAMPLE_RATE = 16000
        const val MAX_AUDIO_SECONDS = 120
        const val MIN_AUDIO_SAMPLES = 3200 // 0.2s at 16 kHz
        const val SILENCE_RMS_THRESHOLD = 1e-4f
        const val MIN_MODEL_BYTES = 10_000_000L

        @Volatile
        private var nativeLibLoaded = false

        private fun ensureNativeLibLoaded(): Boolean {
            if (nativeLibLoaded) return true
            return try {
                System.loadLibrary("aria_whisper")
                nativeLibLoaded = true
                true
            } catch (t: Throwable) {
                try { Log.e(TAG, "Failed to load libaria_whisper: ${t.message}", t) } catch (_: Throwable) {}
                false
            }
        }
    }

    data class TranscriptionResult(
        val success: Boolean,
        val text: String = "",
        val detectedLanguage: String = "",
        val audioDurationMs: Int = 0,
        val transcriptionDurationMs: Long = 0L,
        val wavDecodeMs: Long = 0L,
        val nativeTimings: String = "",
        val systemInfo: String = "",
        val isSilent: Boolean = false,
        val errorMessage: String? = null,
    )

    private val engineMutex = Mutex()
    private val cancelled = AtomicBoolean(false)

    @Volatile
    private var contextPtr: Long = 0L

    @Volatile
    private var loadedModelPath: String? = null

    val isLoaded: Boolean
        get() = contextPtr != 0L

    fun recommendedThreadCount(): Int {
        val cores = Runtime.getRuntime().availableProcessors()
        return cores.coerceIn(2, 6)
    }

    private external fun nativeInitContext(modelPath: String): Long
    private external fun nativeFreeContext(contextPtr: Long)
    private external fun nativeRequestAbort(contextPtr: Long)
    private external fun nativeTranscribe(
        contextPtr: Long,
        audioData: FloatArray,
        numThreads: Int,
        language: String,
        initialPrompt: String?,
        noTimestamps: Boolean,
        singleSegment: Boolean,
        bestOf: Int,
        temperatureInc: Float,
        audioCtx: Int,
        maxTokens: Int,
    ): Array<String>?

    private fun logInfo(msg: String) {
        try { Log.i(TAG, msg) } catch (_: Throwable) {}
    }

    private fun logWarn(msg: String) {
        try { Log.w(TAG, msg) } catch (_: Throwable) {}
    }

    private fun checkResourcePolicyAllows(): String? {
        val monitor = resourceMonitor ?: return null
        val snapshot = EngineSnapshot(
            isLoaded = isLoaded,
            isGenerating = false,
            modelState = if (isLoaded) "LOADED" else "UNLOADED",
            loadCount = 0,
            unloadCount = 0,
        )
        val profile = monitor.getResourceProfile(snapshot)
        val eval = lifecycleManager?.evaluatePolicy(profile)
        if (profile.isLowMemory) {
            return "Device memory is critically low."
        }
        if (profile.thermalStatusCode >= 3) {
            return "Device thermal state is too high (${profile.thermalStatus})."
        }
        if (eval?.state == AdaptiveOperatingState.RESOURCE_CONSTRAINED &&
            profile.availableRamMb in 0 until 768L
        ) {
            return "Insufficient available RAM (${profile.availableRamMb} MB) for Whisper STT."
        }
        return null
    }

    suspend fun initialize(modelPath: String): Map<String, Any?> =
        withContext(Dispatchers.IO) {
            engineMutex.withLock {
                if (contextPtr != 0L && loadedModelPath == modelPath) {
                    return@withContext mapOf(
                        "initialized" to true,
                        "modelPath" to modelPath,
                        "loadLatencyMs" to 0L,
                    )
                }

                val policyErr = checkResourcePolicyAllows()
                if (policyErr != null) {
                    logWarn("Refusing Whisper STT init due to P3 policy: $policyErr")
                    return@withContext mapOf("initialized" to false, "error" to policyErr)
                }

                val modelFile = File(modelPath)
                if (!modelFile.exists() || !modelFile.canRead() || modelFile.length() < MIN_MODEL_BYTES) {
                    val msg = "Invalid or missing Whisper GGML model file: $modelPath"
                    logWarn(msg)
                    return@withContext mapOf("initialized" to false, "error" to msg)
                }

                if (!ensureNativeLibLoaded()) {
                    return@withContext mapOf(
                        "initialized" to false,
                        "error" to "Native library libaria_whisper.so failed to load.",
                    )
                }

                if (contextPtr != 0L) {
                    nativeFreeContext(contextPtr)
                    contextPtr = 0L
                    loadedModelPath = null
                }

                val t0 = System.currentTimeMillis()
                val ptr = nativeInitContext(modelPath)
                val elapsed = System.currentTimeMillis() - t0
                if (ptr == 0L) {
                    return@withContext mapOf(
                        "initialized" to false,
                        "error" to "whisper_init_from_file_with_params failed for $modelPath",
                    )
                }

                contextPtr = ptr
                loadedModelPath = modelPath
                logInfo("Loaded Whisper GGML model in ${elapsed}ms: $modelPath")
                mapOf(
                    "initialized" to true,
                    "modelPath" to modelPath,
                    "loadLatencyMs" to elapsed,
                )
            }
        }

    suspend fun transcribeWavFile(
        wavPath: String,
        language: String = "auto",
        initialPrompt: String? = null,
        threads: Int = recommendedThreadCount(),
        timeoutMs: Long = 60_000L,
        noTimestamps: Boolean = true,
        singleSegment: Boolean = false,
        bestOf: Int = 1,
        temperatureInc: Float = 0.0f,
        audioCtx: Int = 0,
        maxTokens: Int = 0,
    ): TranscriptionResult = withContext(Dispatchers.IO) {
        cancelled.set(false)
        engineMutex.withLock {
            val ptr = contextPtr
            if (ptr == 0L) {
                return@withContext TranscriptionResult(
                    success = false,
                    errorMessage = "Whisper STT model is not loaded.",
                )
            }

            val wavFile = File(wavPath)
            if (!wavFile.exists() || wavFile.length() <= 44L) {
                return@withContext TranscriptionResult(
                    success = false,
                    errorMessage = "Audio file is empty or does not exist: $wavPath",
                )
            }

            val tDecode0 = System.currentTimeMillis()
            val samples = try {
                readPcm16WavAsFloat(wavFile)
            } catch (t: Throwable) {
                return@withContext TranscriptionResult(
                    success = false,
                    errorMessage = "Failed to decode WAV file: ${t.message}",
                )
            }
            val wavDecodeMs = System.currentTimeMillis() - tDecode0

            val audioDurationMs = ((samples.size.toDouble() / TARGET_SAMPLE_RATE) * 1000.0).toInt()
            if (samples.size < MIN_AUDIO_SAMPLES) {
                return@withContext TranscriptionResult(
                    success = true,
                    text = "",
                    audioDurationMs = audioDurationMs,
                    wavDecodeMs = wavDecodeMs,
                    isSilent = true,
                    errorMessage = "Audio recording was too short to transcribe.",
                )
            }

            var sumSq = 0.0
            var peak = 0.0f
            for (s in samples) {
                sumSq += (s * s).toDouble()
                val a = abs(s)
                if (a > peak) peak = a
            }
            val rms = sqrt(sumSq / samples.size).toFloat()
            if (rms < SILENCE_RMS_THRESHOLD) {
                return@withContext TranscriptionResult(
                    success = true,
                    text = "",
                    audioDurationMs = audioDurationMs,
                    wavDecodeMs = wavDecodeMs,
                    isSilent = true,
                    errorMessage = "Audio recording contained only silence.",
                )
            }

            // Gentle peak normalization for quiet microphone recordings without clipping.
            if (peak in 1e-4f..0.25f) {
                val gain = 0.5f / peak
                for (i in samples.indices) {
                    samples[i] = (samples[i] * gain).coerceIn(-1.0f, 1.0f)
                }
            }

            if (cancelled.get()) {
                return@withContext TranscriptionResult(
                    success = false,
                    audioDurationMs = audioDurationMs,
                    wavDecodeMs = wavDecodeMs,
                    errorMessage = "Transcription cancelled.",
                )
            }

            val t0 = System.currentTimeMillis()
            val langArg = language.trim().ifEmpty { "auto" }
            val effectiveAudioCtx = if (audioCtx > 0) {
                audioCtx
            } else if (audioDurationMs in 1..12_000) {
                val rawFrames = ((audioDurationMs / 1000.0 + 2.5) * 50.0).toInt()
                (((rawFrames + 63) / 64) * 64).coerceIn(320, 768)
            } else {
                0
            }
            val effectiveMaxTokens = if (maxTokens > 0) {
                maxTokens
            } else if (audioDurationMs in 1..15_000) {
                128
            } else {
                0
            }
            val resultPair = try {
                withTimeout(timeoutMs.coerceIn(5_000L, 180_000L)) {
                    nativeTranscribe(
                        contextPtr = ptr,
                        audioData = samples,
                        numThreads = threads.coerceIn(1, 6),
                        language = langArg,
                        initialPrompt = initialPrompt,
                        noTimestamps = noTimestamps,
                        singleSegment = singleSegment,
                        bestOf = bestOf.coerceIn(1, 5),
                        temperatureInc = temperatureInc,
                        audioCtx = effectiveAudioCtx,
                        maxTokens = effectiveMaxTokens,
                    )
                }
            } catch (_: kotlinx.coroutines.TimeoutCancellationException) {
                nativeRequestAbort(ptr)
                return@withContext TranscriptionResult(
                    success = false,
                    audioDurationMs = audioDurationMs,
                    transcriptionDurationMs = System.currentTimeMillis() - t0,
                    wavDecodeMs = wavDecodeMs,
                    errorMessage = "Whisper transcription timed out.",
                )
            }

            val elapsed = System.currentTimeMillis() - t0
            if (cancelled.get() || resultPair == null || resultPair.size < 2) {
                return@withContext TranscriptionResult(
                    success = false,
                    audioDurationMs = audioDurationMs,
                    transcriptionDurationMs = elapsed,
                    wavDecodeMs = wavDecodeMs,
                    errorMessage = if (cancelled.get()) "Transcription cancelled." else "Native Whisper inference failed.",
                )
            }

            val detectedLang = resultPair[0].trim()
            val text = resultPair[1].trim()
            val nativeTimings = if (resultPair.size > 2) resultPair[2] else ""
            val sysInfo = if (resultPair.size > 3) resultPair[3] else ""
            logInfo(
                "Whisper transcribed ${audioDurationMs}ms in ${elapsed}ms " +
                    "(wavDecode=${wavDecodeMs}ms) [lang=$detectedLang] [$nativeTimings]",
            )

            TranscriptionResult(
                success = true,
                text = text,
                detectedLanguage = detectedLang,
                audioDurationMs = audioDurationMs,
                transcriptionDurationMs = elapsed,
                wavDecodeMs = wavDecodeMs,
                nativeTimings = nativeTimings,
                systemInfo = sysInfo,
            )
        }
    }

    fun cancel() {
        cancelled.set(true)
        val ptr = contextPtr
        if (ptr != 0L && nativeLibLoaded) {
            try { nativeRequestAbort(ptr) } catch (_: Throwable) {}
        }
    }

    private fun freeContextLocked() {
        val ptr = contextPtr
        contextPtr = 0L
        loadedModelPath = null
        if (ptr != 0L && nativeLibLoaded) {
            try { nativeFreeContext(ptr) } catch (_: Throwable) {}
        }
        logInfo("Whisper STT unloaded and native context freed.")
    }

    suspend fun unloadAsync() {
        cancel()
        engineMutex.withLock {
            freeContextLocked()
        }
    }

    fun unload() {
        cancel()
        if (engineMutex.tryLock()) {
            try {
                freeContextLocked()
            } finally {
                engineMutex.unlock()
            }
        } else {
            CoroutineScope(Dispatchers.IO).launch {
                engineMutex.withLock {
                    freeContextLocked()
                }
            }
        }
    }

    fun getStatus(): Map<String, Any?> = mapOf(
        "isLoaded" to isLoaded,
        "modelPath" to loadedModelPath,
        "sampleRate" to TARGET_SAMPLE_RATE,
    )

    internal fun readPcm16WavAsFloat(file: File): FloatArray {
        RandomAccessFile(file, "r").use { raf ->
            val header = ByteArray(12)
            raf.readFully(header)
            val riff = String(header, 0, 4, Charsets.US_ASCII)
            val wave = String(header, 8, 4, Charsets.US_ASCII)
            require(riff == "RIFF" && wave == "WAVE") { "Not a valid RIFF/WAVE file" }

            var channels = 1
            var sampleRate = TARGET_SAMPLE_RATE
            var bitsPerSample = 16
            var dataOffset = -1L
            var dataSize = 0L

            val chunkHdr = ByteArray(8)
            while (raf.filePointer + 8 <= raf.length()) {
                raf.readFully(chunkHdr)
                val id = String(chunkHdr, 0, 4, Charsets.US_ASCII)
                val size = ByteBuffer.wrap(chunkHdr, 4, 4).order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xFFFFFFFFL
                if (id == "fmt ") {
                    val fmt = ByteArray(minOf(size.toInt(), 32))
                    raf.readFully(fmt)
                    val bb = ByteBuffer.wrap(fmt).order(ByteOrder.LITTLE_ENDIAN)
                    bb.short // audioFormat
                    channels = bb.short.toInt() and 0xFFFF
                    sampleRate = bb.int
                    bb.int // byteRate
                    bb.short // blockAlign
                    bitsPerSample = bb.short.toInt() and 0xFFFF
                    if (size > fmt.size) raf.seek(raf.filePointer + (size - fmt.size))
                } else if (id == "data") {
                    dataOffset = raf.filePointer
                    dataSize = minOf(size, raf.length() - dataOffset)
                    break
                } else {
                    raf.seek(raf.filePointer + size)
                }
            }

            require(dataOffset >= 0 && dataSize > 0) { "WAV file has no audio data chunk" }
            require(bitsPerSample == 16) { "Only 16-bit PCM WAV is supported (got $bitsPerSample-bit)" }
            require(channels in 1..2) { "Unsupported channel count: $channels" }

            val bytesPerFrame = 2 * channels
            val maxFrames = sampleRate * MAX_AUDIO_SECONDS
            val totalFrames = minOf((dataSize / bytesPerFrame).toInt(), maxFrames)
            val pcmBytes = ByteArray(totalFrames * bytesPerFrame)
            raf.seek(dataOffset)
            raf.readFully(pcmBytes)

            val bb = ByteBuffer.wrap(pcmBytes).order(ByteOrder.LITTLE_ENDIAN)
            val mono = FloatArray(totalFrames)
            if (channels == 1) {
                for (i in 0 until totalFrames) {
                    mono[i] = bb.short / 32768.0f
                }
            } else {
                for (i in 0 until totalFrames) {
                    val l = bb.short / 32768.0f
                    val r = bb.short / 32768.0f
                    mono[i] = 0.5f * (l + r)
                }
            }

            if (sampleRate == TARGET_SAMPLE_RATE) {
                return mono
            }
            // Linear resample to 16 kHz if needed
            val targetLen = ((mono.size.toDouble() * TARGET_SAMPLE_RATE) / sampleRate).toInt().coerceAtLeast(1)
            val resampled = FloatArray(targetLen)
            val ratio = (mono.size - 1).toDouble() / maxOf(1, targetLen - 1)
            for (i in 0 until targetLen) {
                val pos = i * ratio
                val idx = pos.toInt().coerceIn(0, mono.size - 1)
                val next = (idx + 1).coerceAtMost(mono.size - 1)
                val frac = (pos - idx).toFloat()
                resampled[i] = mono[idx] + frac * (mono[next] - mono[idx])
            }
            return resampled
        }
    }
}
