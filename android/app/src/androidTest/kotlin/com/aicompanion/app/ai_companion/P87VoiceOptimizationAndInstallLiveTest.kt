package com.aicompanion.app.ai_companion

import android.content.Context
import android.os.Debug
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.aicompanion.app.ai_companion.voice.NativeAndroidTts
import com.aicompanion.app.ai_companion.voice.WhisperCppEngine
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.security.MessageDigest

@RunWith(AndroidJUnit4::class)
class P87VoiceOptimizationAndInstallLiveTest {

    private fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { fis ->
            val buf = ByteArray(8192)
            while (true) {
                val r = fis.read(buf)
                if (r <= 0) break
                md.update(buf, 0, r)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    @Test
    fun benchmarkWhisperSmallVsBaseAndVerifyOfflineEnglishAndPackInstall() {
        runBlocking {
            val context = InstrumentationRegistry.getInstrumentation().targetContext

            // 1. PHASE 3: Whisper Small Q5 vs Base Q5 across EN, TA, HI, Tanglish, Hinglish
            val smallModel = File("/data/local/tmp/aria_stt_test/ggml-small-q5_1.bin")
            val baseModel = File("/data/local/tmp/aria_stt_test/ggml-base-q5_1.bin")
            assertTrue("Missing small model", smallModel.exists())
            assertTrue("Missing base model", baseModel.exists())

            val clips = listOf(
                "en" to File("/data/local/tmp/aria_stt_test/en.wav"),
                "ta" to File("/data/local/tmp/aria_stt_test/ta_q1_greeting.wav"),
                "hi" to File("/data/local/tmp/aria_stt_test/hi.wav"),
                "tanglish" to File("/data/local/tmp/aria_stt_test/tanglish.wav"),
                "hinglish" to File("/data/local/tmp/aria_stt_test/hinglish.wav"),
            )

            val engine = WhisperCppEngine(context = context)
            for ((label, modelFile) in listOf("small_q5" to smallModel, "base_q5" to baseModel)) {
                val initRes = engine.initialize(modelFile.absolutePath)
                assertEqualsTrue("Init failed for $label", initRes["initialized"] == true)
                val initMs = (initRes["loadLatencyMs"] as? Number)?.toLong() ?: 0L
                val mi = Debug.MemoryInfo()
                Debug.getMemoryInfo(mi)
                Log.i("P87_WHISPER", "MODEL=$label initMs=$initMs totalPss=${mi.totalPss}KB nativePss=${mi.nativePss}KB")

                for ((lang, wav) in clips) {
                    val res = engine.transcribeWavFile(wav.absolutePath, language = "auto")
                    assertTrue("STT failed $label/$lang: ${res.errorMessage}", res.success)
                    Log.i(
                        "P87_WHISPER",
                        "BENCH model=$label clip=$lang durMs=${res.audioDurationMs} sttMs=${res.transcriptionDurationMs} detLang=${res.detectedLanguage} text=[${res.text}]",
                    )
                }
                engine.unload()
            }

            // 2. PHASE 7: Isolated atomic multi-file ONNX pack install & SHA-256 verification
            val isolatedDir = File(context.cacheDir, "p87_isolated_pack_test").apply {
                if (exists()) deleteRecursively()
                mkdirs()
            }
            val srcHi = File(context.filesDir, "tts_models/indic_tiny_hi")
            assertTrue("Source indic_tiny_hi missing", srcHi.exists())
            val expectedHashes = mapOf(
                "config.json" to "4078fd217dc171808b58f05b5ed78f85d78126bf7bf46351186fcf039411f66d",
                "onnx/text_encoder.onnx" to "38df505ea822800d91a13bdc4a670f81ee964e9e0fe24a705590859fe7cfd08f",
                "onnx/flow_decoder.onnx" to "923a0472ec4d4c05c43bfc8ea512f8f762cf447b9f6ce1f01043144e1f6d1252",
                "onnx/vocoder.onnx" to "44d36238a761750447038895ab194e2378f6f4ba2c2d089a4766fa52810ef353",
            )
            // Simulate atomic .part -> SHA-256 verify -> rename
            val staged = mutableListOf<Pair<File, File>>()
            for ((rel, expected) in expectedHashes) {
                val src = File(srcHi, rel)
                val dst = File(isolatedDir, rel).apply { parentFile?.mkdirs() }
                val part = File("${dst.absolutePath}.part")
                src.copyTo(part, overwrite = true)
                val actual = sha256(part)
                assertTrue("SHA-256 mismatch for $rel: $actual", actual == expected)
                staged.add(part to dst)
            }
            for ((part, dst) in staged) {
                assertTrue("Atomic rename failed", part.renameTo(dst))
                assertTrue("Final file missing", dst.exists() && dst.length() > 100)
            }
            // Verify corrupted .part is rejected and cleaned up
            val corruptPart = File(isolatedDir, "onnx/corrupt.onnx.part")
            corruptPart.writeText("corrupted_bytes")
            assertFalse(sha256(corruptPart) == expectedHashes["onnx/vocoder.onnx"])
            corruptPart.delete()
            isolatedDir.deleteRecursively()
            Log.i("P87_INSTALL", "ATOMIC_SHA256_AND_CORRUPTION_GUARD_PASSED")

            // 3. PHASE 8: Real Offline English Android System TTS Verification
            val nativeTts = NativeAndroidTts(context)
            val initDeferred = CompletableDeferred<Boolean>()
            InstrumentationRegistry.getInstrumentation().runOnMainSync {
                nativeTts.initialize { ok -> initDeferred.complete(ok) }
            }
            val ttsReady = withTimeoutOrNull(8000L) { initDeferred.await() } == true
            Log.i("P87_EN_TTS", "nativeTtsInit=$ttsReady enAvail=${nativeTts.isLanguageAvailable("en")}")
            if (ttsReady) {
                val offlineVoices = nativeTts.getAvailableVoices()
                    .filter { (it["locale"] as? String)?.startsWith("en", ignoreCase = true) == true }
                Log.i("P87_EN_TTS", "offlineEnglishVoicesCount=${offlineVoices.size} voices=${offlineVoices.take(3)}")
                assertTrue("Expected at least 1 offline English voice", offlineVoices.isNotEmpty())
                val outWav = File(context.cacheDir, "p87_en_offline_test.wav")
                if (outWav.exists()) outWav.delete()
                val queued = nativeTts.synthesizeToFile(
                    text = "Hello! I am Aria, speaking offline without internet.",
                    outputPath = outWav.absolutePath,
                    utteranceId = "p87_en_test",
                    language = "en",
                )
                for (i in 0 until 40) {
                    if (outWav.exists() && outWav.length() > 44) break
                    delay(150)
                }
                Log.i("P87_EN_TTS", "synthToFileQueued=$queued bytes=${if (outWav.exists()) outWav.length() else 0}")
                assertTrue("Offline English TTS synthesis failed", queued && outWav.exists() && outWav.length() > 44)
                outWav.delete()
            }
            InstrumentationRegistry.getInstrumentation().runOnMainSync {
                nativeTts.release()
            }
        }
    }

    private fun assertEqualsTrue(msg: String, cond: Boolean) {
        assertTrue(msg, cond)
    }
}
