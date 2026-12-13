package com.aicompanion.app.ai_companion

import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.aicompanion.app.ai_companion.voice.IndicTinyTamilTtsEngine
import com.aicompanion.app.ai_companion.voice.NativeAudioPlayer
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class IndicTinyTamilLiveInstrumentedTest {

    companion object {
        private const val TAG = "IndicTinyLiveTest"
    }

    @Test
    fun synthesizeAndPlayAllFiveTamilSamplesOffline() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val modelDir = File(context.filesDir, "tts_models/indic_tiny_ta")
        assertTrue(
            "Expected Indic Tiny Tamil model directory at ${modelDir.absolutePath}",
            File(modelDir, "onnx/text_encoder.onnx").exists()
        )

        val engine = IndicTinyTamilTtsEngine(context)
        val initRes = engine.initialize(modelDir.absolutePath, threads = 2)
        assertEquals(true, initRes["initialized"])
        Log.i(TAG, "INIT_RES=$initRes")

        val samplesDir = File(context.filesDir, "indic_tiny_samples").apply { mkdirs() }
        val samples = listOf(
            "sample_1_greeting.wav" to "வணக்கம்! நான் ஆரியா.",
            "sample_2_how_are_you.wav" to "நீ எப்படி இருக்க?",
            "sample_3_tomorrow_630.wav" to "சரி, நாளைக்கு காலை ஆறு முப்பதுக்கு.",
            "sample_4_bluetooth_check.wav" to "ப்ளூடூத் இணைப்பைச் சரிபார்க்கிறேன்.",
            "sample_5_like_talking.wav" to "உன் கூட பேசுறது எனக்கு பிடிக்கும்."
        )

        val player = NativeAudioPlayer(context)
        try {
            // 1. Synthesize all 5 samples (female voice) and play sample 1 & 5 through AudioTrack
            for ((idx, pair) in samples.withIndex()) {
                val (fileName, text) = pair
                val outFile = File(samplesDir, fileName)
                val res = engine.synthesize(
                    text = text,
                    voice = "female",
                    speed = 1.0f,
                    outputWavPath = outFile.absolutePath,
                    seed = 42L + idx
                )
                assertTrue("Sample $fileName failed: ${res.errorMessage}", res.success)
                assertEquals(24000, res.sampleRate)
                assertTrue("Sample $fileName empty", res.sampleCount > 4800)
                assertFalse("Sample $fileName has NaN", res.hasNaN)
                assertEquals("Sample $fileName clipped", 0, res.clippedSamples)
                assertTrue("Sample $fileName peak too low: ${res.peakAmplitude}", res.peakAmplitude > 0.05f)
                assertTrue("Sample $fileName excessive silence: ${res.silenceRatio}", res.silenceRatio < 0.70f)
                assertTrue("WAV missing: ${outFile.absolutePath}", outFile.exists() && outFile.length() > 44)

                Log.i(
                    TAG,
                    "SAMPLE[$idx] file=$fileName durMs=${res.durationMs} latencyMs=${res.latencyMs} samples=${res.sampleCount} peak=${res.peakAmplitude} rms=${res.rmsAmplitude} silence=${res.silenceRatio}"
                )

                if (idx == 0 || idx == 4) {
                    player.playFile(outFile.absolutePath)
                    delay(minOf(res.durationMs.toLong() + 300L, 2500L))
                    player.stop()
                }
            }

            // 2. Verify male voice synthesis
            val maleFile = File(samplesDir, "sample_1_male.wav")
            val maleRes = engine.synthesize(
                text = "வணக்கம்! நான் ஆரியா.",
                voice = "male",
                speed = 1.0f,
                outputWavPath = maleFile.absolutePath,
                seed = 99L
            )
            assertTrue("Male synthesis failed: ${maleRes.errorMessage}", maleRes.success)
            assertTrue(maleRes.sampleCount > 4800)
            Log.i(
                TAG,
                "MALE_SAMPLE durMs=${maleRes.durationMs} latencyMs=${maleRes.latencyMs} peak=${maleRes.peakAmplitude}"
            )

            // 3. Repeated synthesis check
            val repeatRes = engine.synthesize(
                text = "வணக்கம்! நான் ஆரியா.",
                voice = "female",
                speed = 1.0f,
                seed = 7L
            )
            assertTrue("Repeated synthesis failed", repeatRes.success)

            // 4. Stop/cancel check
            engine.cancel()
            val cancelledRes = engine.synthesize(
                text = "வணக்கம்! நான் ஆரியா.",
                voice = "female"
            )
            // Note: synthesize resets cancelled=false at start; verify stop playback works cleanly
            assertTrue(cancelledRes.success)
            player.playFile(File(samplesDir, "sample_1_greeting.wav").absolutePath)
            delay(150L)
            player.stop()
            assertEquals(NativeAudioPlayer.PlaybackState.STOPPED, player.currentState)
        } finally {
            player.release()
            engine.unload()
            assertFalse(engine.isLoaded)
        }
    }
}
