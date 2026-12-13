package com.aicompanion.app.ai_companion

import android.os.Debug
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.aicompanion.app.ai_companion.voice.IndicTinyTamilTtsEngine
import com.aicompanion.app.ai_companion.voice.NativeAudioPlayer
import com.aicompanion.app.ai_companion.voice.WhisperCppEngine
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class VoiceConversationEndToEndLiveTest {

    companion object {
        private const val TAG = "VoiceE2ELiveTest"
        private const val GEMMA_STAGED_PATH = "/data/local/tmp/gemma-4-E2B-it.litertlm"
    }

    @Test
    fun fullOfflineTamilVoiceToVoiceConversationTurn(): Unit = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext

        val whisperModel = File(context.filesDir, "stt_models/whisper_small_q5_1/ggml-small-q5_1.bin")
        assertTrue("Missing Whisper model: ${whisperModel.absolutePath}", whisperModel.exists())

        val ttsModelDir = File(context.filesDir, "tts_models/indic_tiny_ta")
        assertTrue("Missing Indic Tiny Tamil dir: ${ttsModelDir.absolutePath}", File(ttsModelDir, "onnx/text_encoder.onnx").exists())

        val taWav = File(context.filesDir, "stt_test_clips/ta.wav")
        if (!taWav.exists()) {
            taWav.parentFile?.mkdirs()
            File("/data/local/tmp/aria_stt_test/ta.wav").copyTo(taWav, overwrite = true)
        }
        assertTrue("Missing ta.wav: ${taWav.absolutePath}", taWav.exists())

        val gemmaAppFile = File(context.filesDir, "models/gemma-4-E2B-it.litertlm")
        assertTrue("Missing Gemma model in app-managed storage: ${gemmaAppFile.absolutePath}", gemmaAppFile.exists())
        val gemmaPath = gemmaAppFile.absolutePath

        val whisper = WhisperCppEngine(context)
        val gemma = GemmaLocalAiEngine(context)
        val tts = IndicTinyTamilTtsEngine(context)
        val player = NativeAudioPlayer(context)

        try {
            Log.i(TAG, "E2E_PRE_MEM nativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")

            // 1. Initialize & run Whisper STT on real Tamil speech clip (Cold)
            val sttInit = whisper.initialize(whisperModel.absolutePath)
            assertEquals("Whisper init failed: $sttInit", true, sttInit["initialized"])
            val sttRes = whisper.transcribeWavFile(
                wavPath = taWav.absolutePath,
                language = "ta",
                threads = whisper.recommendedThreadCount(),
                timeoutMs = 60_000L,
            )
            assertTrue("Whisper STT failed: ${sttRes.errorMessage}", sttRes.success)
            assertTrue("Expected Tamil transcript, got: ${sttRes.text}", sttRes.text.any { it in '\u0B80'..'\u0BFF' })
            Log.i(TAG, "E2E_STT_COLD initMs=${sttInit["loadLatencyMs"]} txMs=${sttRes.transcriptionDurationMs} timings=[${sttRes.nativeTimings}] text=[${sttRes.text}] nativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")

            // 2. Keep Whisper warm and load Gemma 4 E2B (verifying coexistence & warm Turn 2)
            val gemmaLoad = gemma.loadModel(gemmaPath, backendStr = "CPU", cpuThreads = 4)
            assertEquals("Gemma load failed: $gemmaLoad", true, gemmaLoad["success"])
            Log.i(TAG, "E2E_GEMMA_LOAD=$gemmaLoad nativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")

            val sysPrompt = "நீ ஆரியா. இணையம் இல்லாதபோது இன்றைய வானிலை அல்லது செய்திகளை யூகிக்காமல், தெரியாது என்று நேர்மையாகச் சொல்லி 1 சிறிய தமிழ் வாக்கியத்தில் பதில் கூறு."
            val g1Start = System.currentTimeMillis()
            var g1Ttft = -1L
            val reply1Buf = StringBuilder()
            gemma.streamTokens(
                prompt = sttRes.text,
                sessionKey = "companion:voice_e2e_1",
                systemInstruction = sysPrompt,
            ).collect { chunk ->
                if (g1Ttft < 0 && chunk.isNotEmpty()) {
                    g1Ttft = System.currentTimeMillis() - g1Start
                }
                reply1Buf.append(chunk)
            }
            val g1Total = System.currentTimeMillis() - g1Start
            val reply1 = reply1Buf.toString().trim()
            assertTrue("Expected non-empty Gemma reply", reply1.isNotEmpty())
            Log.i(TAG, "E2E_GEMMA_TURN1 ttftMs=$g1Ttft totalMs=$g1Total reply=[$reply1] nativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")

            // 3. Synthesize Gemma's Tamil reply using Indic Tiny Tamil TTS (24 kHz ONNX) & play
            val ttsInit = tts.initialize(ttsModelDir.absolutePath, threads = 2)
            assertEquals("TTS init failed: $ttsInit", true, ttsInit["initialized"])
            val outWav1 = File(context.filesDir, "e2e_reply_1.wav")
            val synth1 = tts.synthesize(
                text = reply1,
                voice = "female",
                speed = 1.0f,
                outputWavPath = outWav1.absolutePath,
            )
            assertTrue("TTS synth1 failed: ${synth1.errorMessage}", synth1.success)
            assertTrue("TTS WAV1 empty", outWav1.exists() && outWav1.length() > 44)
            val tPlay0 = System.currentTimeMillis()
            val playRes1 = player.playFile(outWav1.absolutePath)
            val playStartMs = System.currentTimeMillis() - tPlay0
            val coldEndToEndMs = sttRes.transcriptionDurationMs + g1Total + synth1.latencyMs + playStartMs
            Log.i(TAG, "E2E_TTS_TURN1 ttsInitMs=${ttsInit["loadLatencyMs"]} synthMs=${synth1.latencyMs} wavDurMs=${synth1.durationMs} playStartMs=$playStartMs coldUserDoneToFirstAudioMs=$coldEndToEndMs play=$playRes1")
            delay(minOf(synth1.durationMs.toLong() + 200L, 1500L))
            player.stop()

            // 4. Warm Turn 2 (Whisper, Gemma, and Indic Tiny all warm in memory)
            val sttRes2 = whisper.transcribeWavFile(taWav.absolutePath, language = "ta", threads = whisper.recommendedThreadCount())
            assertTrue(sttRes2.success)
            val gemmaRes2 = gemma.generateResponse(
                prompt = "நன்றி ஆரியா, நாளைக்கு பேசலாம்.",
                sessionKey = "companion:voice_e2e_1",
                systemInstruction = sysPrompt,
            )
            assertEquals(true, gemmaRes2["success"])
            val reply2 = (gemmaRes2["text"] as? String ?: "").trim()
            assertTrue(reply2.isNotEmpty())
            val outWav2 = File(context.filesDir, "e2e_reply_2.wav")
            val synth2 = tts.synthesize(text = reply2, voice = "female", speed = 1.0f, outputWavPath = outWav2.absolutePath)
            assertTrue(synth2.success)
            val gemma2Ms = (gemmaRes2["latencyMs"] as? Number)?.toLong() ?: 0L
            val warmEndToEndMs = sttRes2.transcriptionDurationMs + gemma2Ms + synth2.latencyMs
            Log.i(TAG, "E2E_TURN2_WARM sttMs=${sttRes2.transcriptionDurationMs} gemmaMs=$gemma2Ms synthMs=${synth2.latencyMs} warmUserDoneToFirstAudioMs=$warmEndToEndMs reply=[$reply2] peakNativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")

            outWav1.delete()
            outWav2.delete()
        } finally {
            player.release()
            tts.unload()
            whisper.unloadAsync()
            gemma.unloadModel()
            Log.i(TAG, "E2E_POST_CLEANUP nativeKb=${Debug.getNativeHeapAllocatedSize() / 1024}")
        }
    }
}
