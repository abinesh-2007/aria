package com.aicompanion.app.ai_companion.voice

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.util.Log
import com.aicompanion.app.ai_companion.AdaptiveModelLifecycleManager
import com.aicompanion.app.ai_companion.AdaptiveOperatingState
import com.aicompanion.app.ai_companion.DeviceResourceMonitor
import com.aicompanion.app.ai_companion.EngineSnapshot
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.text.Normalizer
import java.util.Random
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Reusable multilingual offline TTS engine powered by `sulabhkatiyar/indic-tiny-tts-*`
 * (Matcha-TTS + Vocos 24 kHz ONNX Runtime Mobile pipeline).
 *
 * Dynamically loads language ID, speaker IDs, per-speaker length scales,
 * mel normalization stats, and symbol vocabulary from each pack's `config.json`.
 * Maintains at most one loaded language pack in memory at a time (P8.5.7).
 */
open class IndicTinyMultilingualTtsEngine(
    @Suppress("UNUSED_PARAMETER") private val context: Context? = null,
    private val resourceMonitor: DeviceResourceMonitor? = null,
    private val lifecycleManager: AdaptiveModelLifecycleManager? = null,
) {
    companion object {
        private const val TAG = "IndicTinyMultilingual"
        const val SAMPLE_RATE = 24000
        const val N_FFT = 1024
        const val HOP_LENGTH = 256
        const val N_MELS = 100
        const val MAX_CHUNK_CHARS = 250
        const val MIN_FRAMES = 2

        private val DEFAULT_TAMIL_SYMBOLS = listOf(
            "<blank>", "<unk>", "c: ", "c:!", "c:\"", "c:'", "c:(", "c:)",
            "c:,", "c:-", "c:.", "c::", "c:;", "c:?", "c:ஃ", "c:அ",
            "c:ஆ", "c:இ", "c:ஈ", "c:உ", "c:ஊ", "c:எ", "c:ஏ", "c:ஐ",
            "c:ஒ", "c:ஓ", "c:ஔ", "c:க", "c:ங", "c:ச", "c:ஜ", "c:ஞ",
            "c:ட", "c:ண", "c:த", "c:ந", "c:ன", "c:ப", "c:ம", "c:ய",
            "c:ர", "c:ற", "c:ல", "c:ள", "c:ழ", "c:வ", "c:ஶ", "c:ஷ",
            "c:ஸ", "c:ஹ", "c:ா", "c:ி", "c:ீ", "c:ு", "c:ூ", "c:ெ",
            "c:ே", "c:ை", "c:ொ", "c:ோ", "c:ௌ", "c:்", "c:–", "c:‘",
            "c:’", "c:“", "c:”", "c:…"
        )
    }

    data class ModelConfig(
        val languageCode: String = "ta",
        val sampleRate: Int = SAMPLE_RATE,
        val melMean: Float = -2.4862446149917647f,
        val melStd: Float = 2.3162229296031733f,
        val nTimesteps: Int = 4,
        val temperature: Float = 0.667f,
        val sentencePauseSeconds: Float = 0.15f,
        val languageId: Long = 7L,
        val styleId: Long = 0L,
        val femaleSpeakerId: Long = 14L,
        val maleSpeakerId: Long = 15L,
        val femaleLengthScale: Float = 0.9596f,
        val maleLengthScale: Float = 0.9784f,
        val symbolToId: Map<String, Int>,
    )

    data class SynthesisResult(
        val success: Boolean,
        val wavPath: String? = null,
        val pcmBytes: ByteArray = ByteArray(0),
        val sampleRate: Int = SAMPLE_RATE,
        val sampleCount: Int = 0,
        val durationMs: Int = 0,
        val latencyMs: Long = 0L,
        val peakAmplitude: Float = 0f,
        val rmsAmplitude: Float = 0f,
        val hasNaN: Boolean = false,
        val clippedSamples: Int = 0,
        val rawClippedSamples: Int = 0,
        val silenceRatio: Float = 0f,
        val droppedCharactersCount: Int = 0,
        val language: String = "ta",
        val errorMessage: String? = null,
    )

    private val lock = Any()
    private val cancelled = AtomicBoolean(false)

    private var env: OrtEnvironment? = null
    private var textEncoder: OrtSession? = null
    private var flowDecoder: OrtSession? = null
    private var vocoder: OrtSession? = null
    private var loadedDirPath: String? = null
    private var activeConfig: ModelConfig = ModelConfig(
        symbolToId = buildSymbolMap(DEFAULT_TAMIL_SYMBOLS),
    )

    @Volatile
    var isLoaded: Boolean = false
        private set

    val activeLanguage: String
        get() = activeConfig.languageCode

    private val hannWindow: DoubleArray by lazy {
        DoubleArray(N_FFT) { n -> 0.5 - 0.5 * cos(2.0 * PI * n / N_FFT) }
    }

    private fun buildSymbolMap(symbols: List<String>): Map<String, Int> {
        val map = HashMap<String, Int>(symbols.size * 2)
        symbols.forEachIndexed { idx, sym -> map[sym] = idx }
        return map
    }

    private fun parseConfig(configFile: File, requestedLang: String?): ModelConfig {
        if (!configFile.exists()) {
            return ModelConfig(
                languageCode = requestedLang ?: "ta",
                symbolToId = buildSymbolMap(DEFAULT_TAMIL_SYMBOLS),
            )
        }
        val cfg = JSONObject(configFile.readText())
        val langCode = (requestedLang?.takeIf { it.isNotBlank() }
            ?: cfg.optString("language", "ta")).lowercase()
        val sr = cfg.optInt("sample_rate", SAMPLE_RATE)

        val melArr = cfg.optJSONArray("mel_stats")
        val melMean = if (melArr != null && melArr.length() >= 2) melArr.getDouble(0).toFloat() else -2.4862446f
        val melStd = if (melArr != null && melArr.length() >= 2) melArr.getDouble(1).toFloat() else 2.316223f

        val synth = cfg.optJSONObject("synthesis")
        val nTimesteps = synth?.optInt("n_timesteps", 4) ?: 4
        val temperature = synth?.optDouble("temperature", 0.667)?.toFloat() ?: 0.667f
        val pauseS = synth?.optDouble("sentence_pause_s", 0.15)?.toFloat() ?: 0.15f
        val lengthMap = synth?.optJSONObject("length_scale")

        val voices = cfg.optJSONObject("voices")
        val femaleKey = voices?.optString("female", "") ?: ""
        val maleKey = voices?.optString("male", "") ?: ""

        val ids = cfg.optJSONObject("ids")
        val languageId = ids?.optLong("language", 7L) ?: 7L
        val speakers = ids?.optJSONObject("speakers")
        val styles = ids?.optJSONObject("styles")
        val styleId = styles?.optLong("read", 0L) ?: 0L

        val femaleSpeakerId = if (femaleKey.isNotEmpty() && speakers?.has(femaleKey) == true) {
            speakers.getLong(femaleKey)
        } else {
            14L
        }
        val maleSpeakerId = if (maleKey.isNotEmpty() && speakers?.has(maleKey) == true) {
            speakers.getLong(maleKey)
        } else {
            15L
        }

        val femaleScale = if (femaleKey.isNotEmpty() && lengthMap?.has(femaleKey) == true) {
            lengthMap.getDouble(femaleKey).toFloat()
        } else {
            1.0f
        }
        val maleScale = if (maleKey.isNotEmpty() && lengthMap?.has(maleKey) == true) {
            lengthMap.getDouble(maleKey).toFloat()
        } else {
            1.0f
        }

        val vocab = cfg.optJSONObject("vocab")
        val arr = vocab?.optJSONArray("symbols")
        val symMap = if (arr != null && arr.length() > 2) {
            val list = ArrayList<String>(arr.length())
            for (i in 0 until arr.length()) {
                list.add(arr.getString(i))
            }
            buildSymbolMap(list)
        } else {
            buildSymbolMap(DEFAULT_TAMIL_SYMBOLS)
        }

        return ModelConfig(
            languageCode = langCode,
            sampleRate = sr,
            melMean = melMean,
            melStd = melStd,
            nTimesteps = nTimesteps.coerceIn(1, 16),
            temperature = temperature,
            sentencePauseSeconds = pauseS,
            languageId = languageId,
            styleId = styleId,
            femaleSpeakerId = femaleSpeakerId,
            maleSpeakerId = maleSpeakerId,
            femaleLengthScale = femaleScale,
            maleLengthScale = maleScale,
            symbolToId = symMap,
        )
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
        if (eval?.state == AdaptiveOperatingState.RESOURCE_CONSTRAINED && profile.availableRamMb in 0 until 768L) {
            return "Insufficient available RAM (${profile.availableRamMb} MB) for Indic Tiny TTS."
        }
        return null
    }

    suspend fun initialize(
        modelDirPath: String,
        threads: Int = 2,
        languageCode: String? = null,
    ): Map<String, Any?> = withContext(Dispatchers.IO) {
        synchronized(lock) {
            if (isLoaded && loadedDirPath == modelDirPath) {
                return@withContext mapOf(
                    "initialized" to true,
                    "sampleRate" to activeConfig.sampleRate,
                    "language" to activeConfig.languageCode,
                    "modelDirPath" to modelDirPath,
                )
            }
        }

        val policyErr = checkResourcePolicyAllows()
        if (policyErr != null) {
            logWarn("Refusing Indic Tiny TTS init due to P3 policy: $policyErr")
            return@withContext mapOf("initialized" to false, "error" to policyErr)
        }

        val dir = File(modelDirPath)
        val configFile = File(dir, "config.json")
        val encFile = resolveOnnxFile(dir, "text_encoder.onnx")
        val decFile = resolveOnnxFile(dir, "flow_decoder.onnx")
        val vocFile = resolveOnnxFile(dir, "vocoder.onnx")

        if (!encFile.exists() || !decFile.exists() || !vocFile.exists()) {
            val msg = "Missing Indic Tiny ONNX model files in $modelDirPath"
            logError(msg)
            return@withContext mapOf("initialized" to false, "error" to msg)
        }

        try {
            // P8.5.7: Maintain at most one active Indic Tiny language model at a time.
            cancel()
            unload()

            val parsedConfig = parseConfig(configFile, languageCode)
            val ortEnv = OrtEnvironment.getEnvironment()
            val opts = OrtSession.SessionOptions().apply {
                setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                setIntraOpNumThreads(threads.coerceIn(1, 4))
                setInterOpNumThreads(1)
            }

            val t0 = System.currentTimeMillis()
            val encSess = ortEnv.createSession(encFile.absolutePath, opts)
            val decSess = ortEnv.createSession(decFile.absolutePath, opts)
            val vocSess = ortEnv.createSession(vocFile.absolutePath, opts)
            opts.close()

            synchronized(lock) {
                env = ortEnv
                textEncoder = encSess
                flowDecoder = decSess
                vocoder = vocSess
                activeConfig = parsedConfig
                loadedDirPath = modelDirPath
                isLoaded = true
            }

            val elapsed = System.currentTimeMillis() - t0
            logInfo(
                "Indic Tiny (${parsedConfig.languageCode}) loaded in ${elapsed}ms from $modelDirPath " +
                    "[langId=${parsedConfig.languageId}, spkF=${parsedConfig.femaleSpeakerId}, spkM=${parsedConfig.maleSpeakerId}]",
            )
            mapOf(
                "initialized" to true,
                "sampleRate" to parsedConfig.sampleRate,
                "language" to parsedConfig.languageCode,
                "loadLatencyMs" to elapsed,
                "modelDirPath" to modelDirPath,
            )
        } catch (t: Throwable) {
            logError("Failed to initialize Indic Tiny TTS: ${t.message}", t)
            unload()
            mapOf(
                "initialized" to false,
                "error" to (t.message ?: t.javaClass.simpleName),
            )
        }
    }

    private fun resolveOnnxFile(dir: File, name: String): File {
        val nested = File(dir, "onnx/$name")
        return if (nested.exists()) nested else File(dir, name)
    }

    fun cancel() {
        cancelled.set(true)
    }

    private fun logInfo(msg: String) {
        try { Log.i(TAG, msg) } catch (_: Throwable) {}
    }

    private fun logWarn(msg: String) {
        try { Log.w(TAG, msg) } catch (_: Throwable) {}
    }

    private fun logError(msg: String, t: Throwable? = null) {
        try {
            if (t != null) Log.e(TAG, msg, t) else Log.e(TAG, msg)
        } catch (_: Throwable) {}
    }

    fun unload() {
        synchronized(lock) {
            isLoaded = false
            loadedDirPath = null
            try { textEncoder?.close() } catch (_: Throwable) {}
            try { flowDecoder?.close() } catch (_: Throwable) {}
            try { vocoder?.close() } catch (_: Throwable) {}
            textEncoder = null
            flowDecoder = null
            vocoder = null
        }
        logInfo("Indic Tiny TTS unloaded and ONNX sessions closed.")
    }

    fun getStatus(): Map<String, Any?> = mapOf(
        "isLoaded" to isLoaded,
        "language" to activeConfig.languageCode,
        "modelDirPath" to loadedDirPath,
        "sampleRate" to activeConfig.sampleRate,
        "voices" to listOf("female", "male"),
    )

    suspend fun synthesize(
        text: String,
        voice: String = "female",
        speed: Float = 1.0f,
        outputWavPath: String? = null,
        seed: Long? = null,
    ): SynthesisResult = withContext(Dispatchers.IO) {
        cancelled.set(false)
        val ortEnv: OrtEnvironment
        val encSess: OrtSession
        val decSess: OrtSession
        val vocSess: OrtSession
        val cfg: ModelConfig
        synchronized(lock) {
            if (!isLoaded || env == null || textEncoder == null || flowDecoder == null || vocoder == null) {
                return@withContext SynthesisResult(
                    success = false,
                    errorMessage = "Indic Tiny TTS model is not loaded.",
                )
            }
            ortEnv = env!!
            encSess = textEncoder!!
            decSess = flowDecoder!!
            vocSess = vocoder!!
            cfg = activeConfig
        }

        val (cleanText, droppedChars) = normalizeTextForConfig(text, cfg)
        if (cleanText.isEmpty()) {
            return@withContext SynthesisResult(
                success = false,
                droppedCharactersCount = droppedChars,
                language = cfg.languageCode,
                errorMessage = "Input text produced no speakable characters for ${cfg.languageCode}.",
            )
        }

        val t0 = System.currentTimeMillis()
        val isMale = voice.equals("male", ignoreCase = true) ||
            voice.equals("ta_M", ignoreCase = true) ||
            voice.equals("hi_M", ignoreCase = true) ||
            voice.equals("en_lim_M", ignoreCase = true)
        val speakerId = if (isMale) cfg.maleSpeakerId else cfg.femaleSpeakerId
        val baseLengthScale = if (isMale) cfg.maleLengthScale else cfg.femaleLengthScale
        val lengthScale = baseLengthScale / speed.coerceIn(0.75f, 1.35f)
        val rng = if (seed != null) Random(seed) else Random()

        val chunks = splitIntoChunks(cleanText, MAX_CHUNK_CHARS)
        val pauseSamples = (cfg.sentencePauseSeconds * cfg.sampleRate).toInt()
        val pieces = ArrayList<FloatArray>()
        var totalClipped = 0
        var totalRawClipped = 0
        var anyNaN = false

        try {
            for (chunk in chunks) {
                if (cancelled.get()) {
                    return@withContext SynthesisResult(
                        success = false,
                        language = cfg.languageCode,
                        errorMessage = "Synthesis cancelled.",
                    )
                }

                val tokenIds = tokenize(chunk, cfg.symbolToId)
                if (tokenIds.size < 3) continue

                val wav = synthesizeChunk(
                    ortEnv = ortEnv,
                    encSess = encSess,
                    decSess = decSess,
                    vocSess = vocSess,
                    cfg = cfg,
                    tokenIds = tokenIds,
                    speakerId = speakerId,
                    lengthScale = lengthScale,
                    rng = rng,
                ) ?: continue

                if (cancelled.get()) {
                    return@withContext SynthesisResult(
                        success = false,
                        language = cfg.languageCode,
                        errorMessage = "Synthesis cancelled.",
                    )
                }

                // P8.6: Measure raw pre-limiter peak and apply clean peak normalization
                // when transients exceed 0.98f so PCM16 output has zero hard clipping.
                var rawPeak = 0f
                for (v in wav) {
                    if (!v.isNaN() && !v.isInfinite()) {
                        val absV = kotlin.math.abs(v)
                        if (absV > rawPeak) rawPeak = absV
                    }
                }
                val normScale = if (rawPeak > 0.98f) 0.98f / rawPeak else 1.0f

                for (i in wav.indices) {
                    val v = wav[i]
                    if (v.isNaN() || v.isInfinite()) {
                        anyNaN = true
                        wav[i] = 0f
                    } else {
                        if (v > 1.0f || v < -1.0f) totalRawClipped++
                        val scaled = v * normScale
                        if (scaled > 1.0f || scaled < -1.0f) totalClipped++
                        wav[i] = scaled.coerceIn(-1.0f, 1.0f)
                    }
                }
                pieces.add(wav)
            }

            if (pieces.isEmpty()) {
                return@withContext SynthesisResult(
                    success = false,
                    droppedCharactersCount = droppedChars,
                    language = cfg.languageCode,
                    errorMessage = "No audio frames generated for input text.",
                )
            }

            val totalSamples = pieces.sumOf { it.size } + pauseSamples * max(0, pieces.size - 1)
            val fullWaveform = FloatArray(totalSamples)
            var cursor = 0
            for (i in pieces.indices) {
                if (i > 0) cursor += pauseSamples
                val p = pieces[i]
                System.arraycopy(p, 0, fullWaveform, cursor, p.size)
                cursor += p.size
            }

            var peak = 0f
            var sumSq = 0.0
            var silentCount = 0
            for (s in fullWaveform) {
                val absS = kotlin.math.abs(s)
                if (absS > peak) peak = absS
                sumSq += (s * s).toDouble()
                if (absS < 1e-4f) silentCount++
            }
            val rms = sqrt(sumSq / max(1, fullWaveform.size)).toFloat()
            val silenceRatio = silentCount.toFloat() / max(1, fullWaveform.size).toFloat()

            val pcmBytes = floatToPcm16Le(fullWaveform)
            var savedPath: String? = null
            if (!outputWavPath.isNullOrBlank()) {
                val outFile = File(outputWavPath)
                outFile.parentFile?.mkdirs()
                writeWavFile(outFile, pcmBytes, cfg.sampleRate)
                savedPath = outFile.absolutePath
            }

            val elapsed = System.currentTimeMillis() - t0
            val durationMs = ((fullWaveform.size.toDouble() / cfg.sampleRate) * 1000.0).toInt()
            logInfo(
                "Synthesized Indic Tiny (${cfg.languageCode}): samples=${fullWaveform.size}, dur=${durationMs}ms, " +
                    "latency=${elapsed}ms, peak=$peak, rms=$rms, dropped=$droppedChars",
            )

            SynthesisResult(
                success = true,
                wavPath = savedPath,
                pcmBytes = pcmBytes,
                sampleRate = cfg.sampleRate,
                sampleCount = fullWaveform.size,
                durationMs = durationMs,
                latencyMs = elapsed,
                peakAmplitude = peak,
                rmsAmplitude = rms,
                hasNaN = anyNaN,
                clippedSamples = totalClipped,
                rawClippedSamples = totalRawClipped,
                silenceRatio = silenceRatio,
                droppedCharactersCount = droppedChars,
                language = cfg.languageCode,
            )
        } catch (t: Throwable) {
            logError("Indic Tiny synthesis error: ${t.message}", t)
            SynthesisResult(
                success = false,
                language = cfg.languageCode,
                errorMessage = t.message ?: t.javaClass.simpleName,
            )
        }
    }

    private fun synthesizeChunk(
        ortEnv: OrtEnvironment,
        encSess: OrtSession,
        decSess: OrtSession,
        vocSess: OrtSession,
        cfg: ModelConfig,
        tokenIds: LongArray,
        speakerId: Long,
        lengthScale: Float,
        rng: Random,
    ): FloatArray? {
        val tx = tokenIds.size
        var muX: Array<Array<FloatArray>>? = null
        var logw: Array<Array<FloatArray>>? = null
        var cond: Array<FloatArray>? = null

        OnnxTensor.createTensor(ortEnv, LongBuffer.wrap(tokenIds), longArrayOf(1, tx.toLong())).use { tTokens ->
            OnnxTensor.createTensor(ortEnv, LongBuffer.wrap(longArrayOf(tx.toLong())), longArrayOf(1)).use { tLen ->
                OnnxTensor.createTensor(ortEnv, LongBuffer.wrap(longArrayOf(cfg.languageId)), longArrayOf(1)).use { tLang ->
                    OnnxTensor.createTensor(ortEnv, LongBuffer.wrap(longArrayOf(speakerId)), longArrayOf(1)).use { tSpk ->
                        OnnxTensor.createTensor(ortEnv, LongBuffer.wrap(longArrayOf(cfg.styleId)), longArrayOf(1)).use { tStyle ->
                            val inputs = mapOf(
                                "tokens" to tTokens,
                                "token_lengths" to tLen,
                                "language" to tLang,
                                "speaker" to tSpk,
                                "style" to tStyle,
                            )
                            encSess.run(inputs).use { out ->
                                @Suppress("UNCHECKED_CAST")
                                muX = out.get(0).value as Array<Array<FloatArray>>
                                @Suppress("UNCHECKED_CAST")
                                logw = out.get(1).value as Array<Array<FloatArray>>
                                @Suppress("UNCHECKED_CAST")
                                cond = out.get(2).value as Array<FloatArray>
                            }
                        }
                    }
                }
            }
        }

        val encMu = muX!![0]
        val encLogw = logw!![0][0]
        val encCond = cond!![0]

        val wCeil = FloatArray(tx)
        var sumW = 0.0
        for (i in 0 until tx) {
            val w = ceil(exp(encLogw[i].toDouble())).toFloat() * lengthScale
            wCeil[i] = w
            sumW += w.toDouble()
        }
        val yLen = max(sumW.toInt(), 1)
        if (yLen < MIN_FRAMES) return null
        val yPad = ((yLen + 1) / 2) * 2

        val cum = FloatArray(tx)
        var acc = 0.0
        for (i in 0 until tx) {
            acc += wCeil[i].toDouble()
            cum[i] = acc.toFloat()
        }

        val muYFlat = FloatArray(N_MELS * yPad)
        val maskFlat = FloatArray(yPad)
        var tokIdx = 0
        for (j in 0 until yPad) {
            val jf = j.toFloat()
            while (tokIdx < tx && cum[tokIdx] <= jf) {
                tokIdx++
            }
            val valid = tokIdx < tx && j < yLen
            maskFlat[j] = if (valid) 1.0f else 0.0f
            if (valid) {
                for (c in 0 until N_MELS) {
                    muYFlat[c * yPad + j] = encMu[c][tokIdx]
                }
            }
        }

        val xFlat = FloatArray(N_MELS * yPad) {
            (rng.nextGaussian() * cfg.temperature).toFloat()
        }

        val dt = 1.0f / cfg.nTimesteps
        OnnxTensor.createTensor(ortEnv, FloatBuffer.wrap(maskFlat), longArrayOf(1, 1, yPad.toLong())).use { tMask ->
            OnnxTensor.createTensor(ortEnv, FloatBuffer.wrap(muYFlat), longArrayOf(1, N_MELS.toLong(), yPad.toLong())).use { tMu ->
                OnnxTensor.createTensor(ortEnv, FloatBuffer.wrap(encCond), longArrayOf(1, encCond.size.toLong())).use { tCond ->
                    for (step in 0 until cfg.nTimesteps) {
                        if (cancelled.get()) return null
                        val tVal = step * dt
                        OnnxTensor.createTensor(ortEnv, FloatBuffer.wrap(xFlat), longArrayOf(1, N_MELS.toLong(), yPad.toLong())).use { tX ->
                            OnnxTensor.createTensor(ortEnv, FloatBuffer.wrap(floatArrayOf(tVal)), longArrayOf(1)).use { tTime ->
                                val decInputs = mapOf(
                                    "x" to tX,
                                    "mask" to tMask,
                                    "mu" to tMu,
                                    "t" to tTime,
                                    "cond" to tCond,
                                )
                                decSess.run(decInputs).use { decOut ->
                                    @Suppress("UNCHECKED_CAST")
                                    val vArr = (decOut.get(0).value as Array<Array<FloatArray>>)[0]
                                    for (c in 0 until N_MELS) {
                                        val rowOffset = c * yPad
                                        val vRow = vArr[c]
                                        for (j in 0 until yPad) {
                                            xFlat[rowOffset + j] += dt * vRow[j]
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        if (cancelled.get()) return null

        val melFlat = FloatArray(N_MELS * yLen)
        for (c in 0 until N_MELS) {
            val srcOff = c * yPad
            val dstOff = c * yLen
            for (j in 0 until yLen) {
                melFlat[dstOff + j] = xFlat[srcOff + j] * cfg.melStd + cfg.melMean
            }
        }

        var realSpec: Array<Array<FloatArray>>? = null
        var imagSpec: Array<Array<FloatArray>>? = null
        OnnxTensor.createTensor(ortEnv, FloatBuffer.wrap(melFlat), longArrayOf(1, N_MELS.toLong(), yLen.toLong())).use { tMel ->
            vocSess.run(mapOf("mel" to tMel)).use { vocOut ->
                @Suppress("UNCHECKED_CAST")
                realSpec = vocOut.get(0).value as Array<Array<FloatArray>>
                @Suppress("UNCHECKED_CAST")
                imagSpec = vocOut.get(1).value as Array<Array<FloatArray>>
            }
        }

        return istftCenter(realSpec!![0], imagSpec!![0], yLen)
    }

    private fun istftCenter(
        real: Array<FloatArray>,
        imag: Array<FloatArray>,
        numFrames: Int,
    ): FloatArray {
        val total = N_FFT + HOP_LENGTH * (numFrames - 1)
        val y = DoubleArray(total)
        val env = DoubleArray(total)
        val re = DoubleArray(N_FFT)
        val im = DoubleArray(N_FFT)
        val win = hannWindow

        for (t in 0 until numFrames) {
            re[0] = real[0][t].toDouble()
            im[0] = imag[0][t].toDouble()
            val half = N_FFT / 2
            re[half] = real[half][t].toDouble()
            im[half] = imag[half][t].toDouble()
            for (k in 1 until half) {
                val rk = real[k][t].toDouble()
                val ik = imag[k][t].toDouble()
                re[k] = rk
                im[k] = ik
                re[N_FFT - k] = rk
                im[N_FFT - k] = -ik
            }

            ifftRadix2(re, im)

            val base = t * HOP_LENGTH
            for (n in 0 until N_FFT) {
                val w = win[n]
                y[base + n] += re[n] * w
                env[base + n] += w * w
            }
        }

        val pad = N_FFT / 2
        val outLen = total - 2 * pad
        val out = FloatArray(outLen)
        for (i in 0 until outLen) {
            val e = env[pad + i]
            out[i] = if (e > 1e-11) (y[pad + i] / e).toFloat() else 0f
        }
        return out
    }

    private fun ifftRadix2(re: DoubleArray, im: DoubleArray) {
        val n = re.size
        var j = 0
        for (i in 1 until n) {
            var bit = n shr 1
            while ((j and bit) != 0) {
                j = j xor bit
                bit = bit shr 1
            }
            j = j xor bit
            if (i < j) {
                val tr = re[i]; re[i] = re[j]; re[j] = tr
                val ti = im[i]; im[i] = im[j]; im[j] = ti
            }
        }

        var len = 2
        while (len <= n) {
            val ang = 2.0 * PI / len
            val wLenRe = cos(ang)
            val wLenIm = sin(ang)
            var i = 0
            while (i < n) {
                var wRe = 1.0
                var wIm = 0.0
                val half = len shr 1
                for (k in 0 until half) {
                    val uRe = re[i + k]
                    val uIm = im[i + k]
                    val idx = i + k + half
                    val vRe = re[idx] * wRe - im[idx] * wIm
                    val vIm = re[idx] * wIm + im[idx] * wRe
                    re[i + k] = uRe + vRe
                    im[i + k] = uIm + vIm
                    re[idx] = uRe - vRe
                    im[idx] = uIm - vIm
                    val nextWRe = wRe * wLenRe - wIm * wLenIm
                    wIm = wRe * wLenIm + wIm * wLenRe
                    wRe = nextWRe
                }
                i += len
            }
            len = len shl 1
        }

        val invN = 1.0 / n
        for (i in 0 until n) {
            re[i] *= invN
            im[i] *= invN
        }
    }

    internal fun normalizeTextForConfig(raw: String, cfg: ModelConfig = activeConfig): Pair<String, Int> {
        val stripped = raw
            .replace(Regex("[\\u200B-\\u200D\\uFEFF]"), "")
            .replace(Regex("!{2,}"), "!")
            .replace(Regex("\\?{2,}"), "?")
            .replace(Regex("\\.{2,}"), ".")
            .trim()
        val nfc = Normalizer.normalize(stripped, Normalizer.Form.NFC)
        val sb = StringBuilder(nfc.length)
        var dropped = 0
        for (ch in nfc) {
            val mapped = when (ch) {
                '—', '–' -> if (cfg.symbolToId.containsKey("c:$ch")) ch else '-'
                '‘', '’' -> if (cfg.symbolToId.containsKey("c:$ch")) ch else '\''
                '“', '”' -> if (cfg.symbolToId.containsKey("c:$ch")) ch else '"'
                '\n', '\r', '\t' -> ' '
                else -> ch
            }
            val key = "c:$mapped"
            if (cfg.symbolToId.containsKey(key)) {
                sb.append(mapped)
            } else if (mapped == ' ') {
                sb.append(' ')
            } else {
                dropped++
            }
        }
        return sb.toString().replace(Regex("\\s+"), " ").trim() to dropped
    }

    internal fun splitIntoChunks(text: String, maxChars: Int): List<String> {
        if (text.length <= maxChars) return listOf(text)
        val sentences = text.split(Regex("(?<=[।?!.])\\s+"))
        val out = ArrayList<String>()
        for (s in sentences) {
            val trimmed = s.trim()
            if (trimmed.isEmpty()) continue
            if (trimmed.length <= maxChars) {
                out.add(trimmed)
            } else {
                var start = 0
                while (start < trimmed.length) {
                    var end = min(start + maxChars, trimmed.length)
                    if (end < trimmed.length) {
                        val lastSpace = trimmed.lastIndexOf(' ', end)
                        if (lastSpace > start) end = lastSpace
                    }
                    val part = trimmed.substring(start, end).trim()
                    if (part.isNotEmpty()) out.add(part)
                    start = end + 1
                }
            }
        }
        return out
    }

    internal fun tokenize(text: String, symbolMap: Map<String, Int> = activeConfig.symbolToId): LongArray {
        val ids = ArrayList<Long>(text.length)
        for (ch in text) {
            val id = symbolMap["c:$ch"] ?: 1
            ids.add(id.toLong())
        }
        val out = LongArray(2 * ids.size + 1)
        for (i in ids.indices) {
            out[2 * i + 1] = ids[i]
        }
        return out
    }

    private fun floatToPcm16Le(samples: FloatArray): ByteArray {
        val buf = ByteBuffer.allocate(samples.size * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (s in samples) {
            val clamped = s.coerceIn(-1.0f, 1.0f)
            val pcm = (clamped * 32767.0f).toInt().coerceIn(-32768, 32767).toShort()
            buf.putShort(pcm)
        }
        return buf.array()
    }

    private fun writeWavFile(file: File, pcmBytes: ByteArray, sampleRate: Int) {
        val byteRate = sampleRate * 2
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray(Charsets.US_ASCII))
            putInt(36 + pcmBytes.size)
            put("WAVE".toByteArray(Charsets.US_ASCII))
            put("fmt ".toByteArray(Charsets.US_ASCII))
            putInt(16)
            putShort(1)
            putShort(1)
            putInt(sampleRate)
            putInt(byteRate)
            putShort(2)
            putShort(16)
            put("data".toByteArray(Charsets.US_ASCII))
            putInt(pcmBytes.size)
        }.array()

        FileOutputStream(file).use { fos ->
            fos.write(header)
            fos.write(pcmBytes)
        }
    }
}
