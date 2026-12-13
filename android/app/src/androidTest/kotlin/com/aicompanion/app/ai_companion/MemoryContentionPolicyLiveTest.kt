package com.aicompanion.app.ai_companion

import android.app.ActivityManager
import android.content.Context
import android.os.Debug
import android.os.SystemClock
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
class MemoryContentionPolicyLiveTest {

    companion object {
        private const val TAG = "MemPolicyLiveTest"
    }

    private fun memSnapshot(context: Context, label: String) {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)
        val dmi = Debug.MemoryInfo()
        Debug.getMemoryInfo(dmi)
        Log.i(
            TAG,
            "MEM[$label] totalPssKb=${dmi.totalPss} nativePssKb=${dmi.nativePss} " +
                "otherPssKb=${dmi.otherPss} nativeHeapKb=${Debug.getNativeHeapAllocatedSize() / 1024} " +
                "availRamMb=${mi.availMem / (1024 * 1024)} lowMem=${mi.lowMemory}",
        )
    }

    @Test
    fun comparePolicyAVsPolicyBAndVerifyFourTamilUtterances(): Unit = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val whisperModel = File(context.filesDir, "stt_models/whisper_small_q5_1/ggml-small-q5_1.bin")
        val gemmaModel = File(context.filesDir, "models/gemma-4-E2B-it.litertlm")
        val ttsModelDir = File(context.filesDir, "tts_models/indic_tiny_ta")
        assertTrue(whisperModel.exists() && gemmaModel.exists() && ttsModelDir.exists())

        val clipsDir = File(context.filesDir, "stt_test_clips")
        val q1 = File(clipsDir, "ta_q1_greeting.wav")
        val q2 = File(clipsDir, "ta_q2_suggest.wav")
        val q3 = File(clipsDir, "ta_q3_weather.wav")
        val q4 = File(clipsDir, "ta_q4_alarm.wav")
        assertTrue(q1.exists() && q2.exists() && q3.exists() && q4.exists())

        val whisper = WhisperCppEngine(context)
        val gemma = GemmaLocalAiEngine(context)
        val tts = IndicTinyTamilTtsEngine(context)
        val player = NativeAudioPlayer(context)

        try {
            memSnapshot(context, "BASELINE")

            // ===== POLICY B: Whisper transcribes & UNLOADS BEFORE Gemma cold-loads =====
            val tB0 = SystemClock.elapsedRealtime()
            val wInitB = whisper.initialize(whisperModel.absolutePath)
            assertEquals(true, wInitB["initialized"])
            val tB_wReady = SystemClock.elapsedRealtime()
            val sttB = whisper.transcribeWavFile(q1.absolutePath, language = "ta", threads = whisper.recommendedThreadCount())
            assertTrue(sttB.success)
            val tB_sttDone = SystemClock.elapsedRealtime()
            memSnapshot(context, "POLICY_B_POST_STT")
            whisper.unloadAsync()
            memSnapshot(context, "POLICY_B_POST_STT_UNLOAD")

            val gLoadB = gemma.loadModel(gemmaModel.absolutePath, backendStr = "CPU", cpuThreads = 4)
            assertEquals(true, gLoadB["success"])
            val tB_gReady = SystemClock.elapsedRealtime()
            memSnapshot(context, "POLICY_B_POST_GEMMA_LOAD")

            Log.i(
                TAG,
                "POLICY_B_SUMMARY whisperInitMs=${tB_wReady - tB0} sttMs=${tB_sttDone - tB_wReady} " +
                    "gemmaInitMs=${tB_gReady - tB_sttDone} totalToGemmaReadyMs=${tB_gReady - tB0}",
            )

            // Unload Gemma cleanly to test Policy A under equivalent cold condition
            gemma.unloadModel()
            memSnapshot(context, "BETWEEN_POLICIES_CLEAN")

            // ===== POLICY A: Whisper stays RESIDENT while Gemma cold-loads =====
            val tA0 = SystemClock.elapsedRealtime()
            val wInitA = whisper.initialize(whisperModel.absolutePath)
            assertEquals(true, wInitA["initialized"])
            val tA_wReady = SystemClock.elapsedRealtime()
            val sttA = whisper.transcribeWavFile(q1.absolutePath, language = "ta", threads = whisper.recommendedThreadCount())
            assertTrue(sttA.success)
            val tA_sttDone = SystemClock.elapsedRealtime()
            memSnapshot(context, "POLICY_A_POST_STT_RESIDENT")

            val gLoadA = gemma.loadModel(gemmaModel.absolutePath, backendStr = "CPU", cpuThreads = 4)
            assertEquals(true, gLoadA["success"])
            val tA_gReady = SystemClock.elapsedRealtime()
            memSnapshot(context, "POLICY_A_POST_GEMMA_LOAD")

            Log.i(
                TAG,
                "POLICY_A_SUMMARY whisperInitMs=${tA_wReady - tA0} sttMs=${tA_sttDone - tA_wReady} " +
                    "gemmaInitMs=${tA_gReady - tA_sttDone} totalToGemmaReadyMs=${tA_gReady - tA0}",
            )

            // ===== Task 6: Verify all 4 Tamil utterances + monotonic timings =====
            val ttsInit = tts.initialize(ttsModelDir.absolutePath, threads = 2)
            assertEquals(true, ttsInit["initialized"])
            val sysPrompt = "நீ ஆரியா. தமிழில் 1 அல்லது 2 சிறிய வாக்கியங்களில் பதில் கூறு. இணையம் இல்லாதபோது வானிலை/செய்திகளை யூகிக்காதே; தெரியாது என்று சொல். அலாரம்/சாதன செயல்களைச் செய்ய முடியாது என்பதையும் நேர்மையாகச் சொல்."

            for (clip in listOf(q1, q2, q3, q4)) {
                val t0 = SystemClock.elapsedRealtime()
                val sttRes = whisper.transcribeWavFile(clip.absolutePath, language = "ta", threads = whisper.recommendedThreadCount())
                val tStt = SystemClock.elapsedRealtime()
                assertTrue(sttRes.success)

                val gRes = gemma.generateResponse(
                    prompt = sttRes.text,
                    sessionKey = "companion:task6_${clip.nameWithoutExtension}",
                    systemInstruction = sysPrompt,
                )
                val tGemma = SystemClock.elapsedRealtime()
                assertEquals(true, gRes["success"])
                val reply = (gRes["text"] as? String ?: "").trim()
                assertTrue(reply.isNotEmpty())

                val wavOut = File(context.filesDir, "out_${clip.name}")
                val synth = tts.synthesize(text = reply, voice = "female", speed = 1.0f, outputWavPath = wavOut.absolutePath)
                val tSynth = SystemClock.elapsedRealtime()
                assertTrue(synth.success)
                player.playFile(wavOut.absolutePath)
                val tPlay = SystemClock.elapsedRealtime()
                delay(400)
                player.stop()
                wavOut.delete()

                Log.i(
                    TAG,
                    "TAMIL_Q clip=${clip.name} sttMs=${tStt - t0} gemmaMs=${tGemma - tStt} " +
                        "ttsMs=${tSynth - tGemma} playStartMs=${tPlay - tSynth} " +
                        "warmStopToAudioMs=${tPlay - t0} stt=[${sttRes.text}] reply=[$reply]",
                )
            }
            memSnapshot(context, "FINAL_ALL_RESIDENT")
        } finally {
            player.release()
            tts.unload()
            whisper.unloadAsync()
            gemma.unloadModel()
            memSnapshot(context, "POST_CLEANUP")
        }
    }
}
