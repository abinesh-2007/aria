package com.aicompanion.app.ai_companion

import android.Manifest
import android.content.pm.PackageManager
import android.os.Debug
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.aicompanion.app.ai_companion.voice.NativeAudioRecorder
import com.aicompanion.app.ai_companion.voice.WhisperCppEngine
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class WhisperCppLiveInstrumentedTest {

    companion object {
        private const val TAG = "WhisperCppLiveTest"
        private const val STAGED_DIR = "/data/local/tmp/aria_stt_test"
    }

    private fun resolveClip(name: String, appSttDir: File): File {
        val inApp = File(appSttDir, name)
        if (inApp.exists()) return inApp
        val staged = File(STAGED_DIR, name)
        assertTrue("Missing staged clip: ${staged.absolutePath}", staged.exists())
        staged.copyTo(inApp, overwrite = true)
        return inApp
    }

    @Test
    fun transcribeAllFiveMultilingualSpeechClipsOffline(): Unit = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val modelDir = File(context.filesDir, "stt_models/whisper_small_q5_1").apply { mkdirs() }
        val modelFile = File(modelDir, "ggml-small-q5_1.bin")
        if (!modelFile.exists()) {
            val stagedModel = File(STAGED_DIR, "ggml-small-q5_1.bin")
            assertTrue("Missing staged Whisper model at ${stagedModel.absolutePath}", stagedModel.exists())
            stagedModel.copyTo(modelFile, overwrite = true)
        }

        val clipsDir = File(context.filesDir, "stt_test_clips").apply { mkdirs() }
        val engine = WhisperCppEngine(context)
        try {
            val initRes = engine.initialize(modelFile.absolutePath)
            assertEquals("Whisper init failed: $initRes", true, initRes["initialized"])
            Log.i(TAG, "WHISPER_INIT=$initRes")

            data class ClipSpec(
                val file: String,
                val lang: String,
                val prompt: String?,
                val reference: String,
            )

            val specs = listOf(
                ClipSpec(
                    "en.wav",
                    "en",
                    null,
                    "Hello ARIA, what is the weather in Chennai today?",
                ),
                ClipSpec(
                    "ta.wav",
                    "ta",
                    null,
                    "வணக்கம் ஆரியா, இன்று சென்னை வானிலை எப்படி உள்ளது?",
                ),
                ClipSpec(
                    "hi.wav",
                    "hi",
                    null,
                    "नमस्ते आर्या, आज दिल्ली का मौसम कैसा है?",
                ),
                ClipSpec(
                    "tanglish.wav",
                    "en",
                    "Tanglish conversation: Innaiku, romba, nalla, iruku, aagum, Chennai.",
                    "Innaiku Chennai weather romba nalla iruku, meeting five o'clock start aagum.",
                ),
                ClipSpec(
                    "hinglish.wav",
                    "hi",
                    "Hinglish conversation: aaj, kal, office, mein, kaam, zyada, hai.",
                    "Aaj kal office mein kaam zyada hai, please remind me at six PM.",
                ),
            )

            for (spec in specs) {
                val wav = resolveClip(spec.file, clipsDir)
                val res = engine.transcribeWavFile(
                    wavPath = wav.absolutePath,
                    language = spec.lang,
                    initialPrompt = spec.prompt,
                    threads = 4,
                    timeoutMs = 90_000L,
                )
                Log.i(
                    TAG,
                    "CLIP=${spec.file} lang=${spec.lang} detected=${res.detectedLanguage} " +
                        "audioMs=${res.audioDurationMs} txMs=${res.transcriptionDurationMs} " +
                        "text=[${res.text}] ref=[${spec.reference}]",
                )
                assertTrue("Transcription failed for ${spec.file}: ${res.errorMessage}", res.success)
                assertTrue("Empty transcription for ${spec.file}", res.text.isNotBlank())
            }

            // Tamil script check: verify Tamil clip was NOT translated to English
            val taWav = resolveClip("ta.wav", clipsDir)
            val taRes = engine.transcribeWavFile(taWav.absolutePath, language = "ta", threads = 4)
            assertTrue(
                "Expected Tamil Unicode characters in Tamil transcription, got: ${taRes.text}",
                taRes.text.any { it in '\u0B80'..'\u0BFF' },
            )

            // Hindi Devanagari script check: verify Hindi clip was NOT translated to English
            val hiWav = resolveClip("hi.wav", clipsDir)
            val hiRes = engine.transcribeWavFile(hiWav.absolutePath, language = "hi", threads = 4)
            assertTrue(
                "Expected Devanagari Unicode characters in Hindi transcription, got: ${hiRes.text}",
                hiRes.text.any { it in '\u0900'..'\u097F' },
            )
        } finally {
            engine.unload()
            assertFalse(engine.isLoaded)
        }
    }

    @Test
    fun microphoneCaptureProducesValid16kHzWav(): Unit = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val hasMicPerm = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        assertTrue("RECORD_AUDIO permission must be granted for mic capture test", hasMicPerm)

        val recorder = NativeAudioRecorder(context)
        val wavPath = recorder.startRecording(maxDurationSeconds = 5)
        assertTrue("startRecording returned empty path", wavPath.isNotEmpty())
        delay(1200)
        val stopRes = recorder.stopRecording()
        assertNotNullCompat(stopRes)
        val file = File(wavPath)
        try {
            assertTrue("Recorded WAV does not exist: $wavPath", file.exists())
            assertTrue("Recorded WAV too small (${file.length()} bytes)", file.length() > 16000)
            Log.i(TAG, "MIC_CAPTURE_WAV=$wavPath size=${file.length()} stopRes=$stopRes")
        } finally {
            file.delete()
        }
    }

    private fun assertNotNullCompat(value: Any?) {
        assertTrue("Expected non-null value", value != null)
    }

    @Test
    fun benchmarkSmallVsBaseAndCancellationOffline(): Unit = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val clipsDir = File(context.filesDir, "stt_test_clips").apply { mkdirs() }
        val smallFile = File(context.filesDir, "stt_models/whisper_small_q5_1/ggml-small-q5_1.bin")
        if (!smallFile.exists()) {
            smallFile.parentFile?.mkdirs()
            File(STAGED_DIR, "ggml-small-q5_1.bin").copyTo(smallFile, overwrite = true)
        }
        val baseFile = File(context.filesDir, "stt_models/whisper_base_q5_1/ggml-base-q5_1.bin")
        if (!baseFile.exists()) {
            baseFile.parentFile?.mkdirs()
            File(STAGED_DIR, "ggml-base-q5_1.bin").copyTo(baseFile, overwrite = true)
        }

        val clips = listOf(
            Triple("en.wav", "en", null),
            Triple("ta.wav", "ta", null),
            Triple("hi.wav", "hi", null),
            Triple("tanglish.wav", "en", "Tanglish: Innaiku, romba, nalla, iruku, aagum, Chennai."),
            Triple("hinglish.wav", "hi", "Hinglish: aaj, kal, office, mein, kaam, zyada, hai."),
        )

        val engine = WhisperCppEngine(context)
        val recThreads = engine.recommendedThreadCount()
        Log.i(TAG, "BENCH_START cores=${Runtime.getRuntime().availableProcessors()} recThreads=$recThreads preNativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")

        // 1. Benchmark Small Q5_1 with optimized defaults (bestOf=1, tempInc=0, noTimestamps=true, threads=recThreads)
        val smallInit = engine.initialize(smallFile.absolutePath)
        assertEquals(true, smallInit["initialized"])
        Log.i(TAG, "BENCH_SMALL_INIT=$smallInit postInitNativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")
        for ((file, lang, prompt) in clips) {
            val wav = resolveClip(file, clipsDir)
            val res = engine.transcribeWavFile(
                wavPath = wav.absolutePath,
                language = lang,
                initialPrompt = prompt,
                threads = recThreads,
                timeoutMs = 120_000L,
            )
            assertTrue("Small Q5 failed on $file: ${res.errorMessage}", res.success)
            val rtf = if (res.audioDurationMs > 0) res.transcriptionDurationMs.toDouble() / res.audioDurationMs else 0.0
            Log.i(
                TAG,
                "BENCH_SMALL clip=$file lang=$lang det=${res.detectedLanguage} " +
                    "audioMs=${res.audioDurationMs} wavDecMs=${res.wavDecodeMs} txMs=${res.transcriptionDurationMs} " +
                    "rtf=${"%.2f".format(rtf)} timings=[${res.nativeTimings}] sys=[${res.systemInfo}] text=[${res.text}]",
            )
        }

        // Also test audio_ctx=512 on ta.wav with Small Q5 to measure speed vs accuracy
        val taWav = resolveClip("ta.wav", clipsDir)
        val taCtxRes = engine.transcribeWavFile(
            wavPath = taWav.absolutePath,
            language = "ta",
            threads = recThreads,
            audioCtx = 512,
            timeoutMs = 120_000L,
        )
        Log.i(
            TAG,
            "BENCH_SMALL_CTX512 clip=ta.wav txMs=${taCtxRes.transcriptionDurationMs} " +
                "timings=[${taCtxRes.nativeTimings}] text=[${taCtxRes.text}]",
        )

        // 2. Test Safe Native Cancellation + unloadAsync while nativeTranscribe is in flight
        val enWav = resolveClip("en.wav", clipsDir)
        val cancelT0 = System.currentTimeMillis()
        val job = async(Dispatchers.IO) {
            engine.transcribeWavFile(enWav.absolutePath, language = "en", threads = recThreads, timeoutMs = 120_000L)
        }
        delay(250)
        engine.cancel()
        engine.unloadAsync()
        val cancelledRes = job.await()
        val cancelElapsed = System.currentTimeMillis() - cancelT0
        Log.i(TAG, "BENCH_CANCEL elapsedMs=$cancelElapsed success=${cancelledRes.success} err=${cancelledRes.errorMessage} isLoaded=${engine.isLoaded}")
        assertFalse("Expected cancelled job to not succeed", cancelledRes.success)
        assertFalse("Expected engine unloaded after unloadAsync", engine.isLoaded)

        // 3. Benchmark Base Q5_1 across all 5 clips + repeated runs
        val baseInit = engine.initialize(baseFile.absolutePath)
        assertEquals(true, baseInit["initialized"])
        Log.i(TAG, "BENCH_BASE_INIT=$baseInit postInitNativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")
        for ((file, lang, prompt) in clips) {
            val wav = resolveClip(file, clipsDir)
            val res = engine.transcribeWavFile(
                wavPath = wav.absolutePath,
                language = lang,
                initialPrompt = prompt,
                threads = recThreads,
                timeoutMs = 120_000L,
            )
            assertTrue("Base Q5 failed on $file: ${res.errorMessage}", res.success)
            val rtf = if (res.audioDurationMs > 0) res.transcriptionDurationMs.toDouble() / res.audioDurationMs else 0.0
            Log.i(
                TAG,
                "BENCH_BASE clip=$file lang=$lang det=${res.detectedLanguage} " +
                    "audioMs=${res.audioDurationMs} wavDecMs=${res.wavDecodeMs} txMs=${res.transcriptionDurationMs} " +
                    "rtf=${"%.2f".format(rtf)} timings=[${res.nativeTimings}] text=[${res.text}]",
            )
        }

        // Repeated run stability check on Base Q5
        val rep1 = engine.transcribeWavFile(enWav.absolutePath, language = "en", threads = recThreads)
        val rep2 = engine.transcribeWavFile(enWav.absolutePath, language = "en", threads = recThreads)
        assertTrue(rep1.success && rep2.success)
        Log.i(TAG, "BENCH_REPEAT rep1Ms=${rep1.transcriptionDurationMs} rep2Ms=${rep2.transcriptionDurationMs} preUnloadNativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")

        engine.unloadAsync()
        assertFalse(engine.isLoaded)
        Log.i(TAG, "BENCH_DONE postUnloadNativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")
    }
}
