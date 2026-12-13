package com.aicompanion.app.ai_companion

import android.app.ActivityManager
import android.content.Context
import android.os.Debug
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.aicompanion.app.ai_companion.voice.IndicTinyMultilingualTtsEngine
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class MultilingualVoiceDatasetBenchmarkTest {

    data class SampleSpec(
        val id: String,
        val group: String,
        val displayText: String,
        val spokenText: String,
        val voice: String = "female",
        val concern: String = "none",
    )

    private fun captureMemory(context: Context): String {
        val mi = Debug.MemoryInfo()
        Debug.getMemoryInfo(mi)
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val sysMi = ActivityManager.MemoryInfo()
        am.getMemoryInfo(sysMi)
        return "totalPss=${mi.totalPss}KB nativePss=${mi.nativePss}KB nativeHeap=${Debug.getNativeHeapAllocatedSize() / 1024}KB availRam=${sysMi.availMem / (1024 * 1024)}MB"
    }

    @Test
    fun generateP85MultilingualDatasetAndMemoryBenchmarks() {
        runBlocking {
            val context = InstrumentationRegistry.getInstrumentation().targetContext
            val ttsRoot = File(context.filesDir, "tts_models")
            val hiDir = File(ttsRoot, "indic_tiny_hi")
            val enDir = File(ttsRoot, "indic_tiny_en_private")
            val taDir = File(ttsRoot, "indic_tiny_ta")
            assertTrue("Hindi pack missing at ${hiDir.absolutePath}", hiDir.exists())
            assertTrue("English private pack missing at ${enDir.absolutePath}", enDir.exists())
            assertTrue("Tamil pack missing at ${taDir.absolutePath}", taDir.exists())

            val outDir = File(context.filesDir, "p8_5_dataset").apply {
                if (exists()) deleteRecursively()
                mkdirs()
            }

            val engine = IndicTinyMultilingualTtsEngine(context = context)
            val manifest = JSONArray()
            Log.i("P85_BENCH", "MEM_BASELINE ${captureMemory(context)}")

            // 1. Hindi (20 samples, rev 34047bc79bcc38ed77260edbf0e1637e8493a4c7)
            val hiInit = engine.initialize(hiDir.absolutePath, threads = 2, languageCode = "hi")
            assertEquals(true, hiInit["initialized"])
            val hiInitMs = (hiInit["loadLatencyMs"] as? Number)?.toLong() ?: 0L
            Log.i("P85_BENCH", "INIT_HI ms=$hiInitMs mem=[${captureMemory(context)}]")

            val hiSamples = listOf(
                SampleSpec("hi_01", "hindi", "नमस्ते! मैं आरिया हूँ।", "नमस्ते! मैं आरिया हूँ।"),
                SampleSpec("hi_02", "hindi", "आप कैसे हैं?", "आप कैसे हैं?"),
                SampleSpec("hi_03", "hindi", "कल सुबह सात बजे।", "कल सुबह सात बजे।"),
                SampleSpec("hi_04", "hindi", "ब्लूटूथ कनेक्शन की जाँच कर रही हूँ।", "ब्लूटूथ कनेक्शन की जाँच कर रही हूँ।"),
                SampleSpec("hi_05", "hindi", "मुझे आपसे बात करके अच्छा लग रहा है।", "मुझे आपसे बात करके अच्छा लग रहा है।"),
                SampleSpec("hi_06", "hindi", "आज का दिन बहुत बढ़िया है।", "आज का दिन बहुत बढ़िया है।"),
                SampleSpec("hi_07", "hindi", "क्या मैं आपकी कोई मदद कर सकती हूँ?", "क्या मैं आपकी कोई मदद कर सकती हूँ?"),
                SampleSpec("hi_08", "hindi", "अभी शाम के पाँच बजे हैं।", "अभी शाम के पाँच बजे हैं।"),
                SampleSpec("hi_09", "hindi", "बैटरी बीस प्रतिशत बची है।", "बैटरी बीस प्रतिशत बची है।"),
                SampleSpec("hi_10", "hindi", "माफ कीजिए, मैं अलार्म सेट नहीं कर सकती।", "माफ कीजिए, मैं अलार्म सेट नहीं कर सकती।"),
                SampleSpec("hi_11", "hindi", "मौसम की ताजा जानकारी अभी उपलब्ध नहीं है।", "मौसम की ताजा जानकारी अभी उपलब्ध नहीं है।"),
                SampleSpec("hi_12", "hindi", "थोड़ा आराम कर लीजिए, फिर काम शुरू करें।", "थोड़ा आराम कर लीजिए, फिर काम शुरू करें।"),
                SampleSpec("hi_13", "hindi", "दिल्ली से मुंबई की दूरी बहुत है।", "दिल्ली से मुंबई की दूरी बहुत है।"),
                SampleSpec("hi_14", "hindi", "टिकट की कीमत पाँच सौ रुपये है।", "टिकट की कीमत पाँच सौ रुपये है।"),
                SampleSpec("hi_15", "hindi", "घर पर सब लोग ठीक हैं।", "घर पर सब लोग ठीक हैं।"),
                SampleSpec("hi_16", "hindi", "शाम को समय पर कॉल करना।", "शाम को समय पर कॉल करना।"),
                SampleSpec("hi_17", "hindi", "दोपहर को हल्का खाना खा लेना।", "दोपहर को हल्का खाना खा लेना।"),
                SampleSpec("hi_18", "hindi", "अगस्त पंद्रह को छुट्टी है।", "अगस्त पंद्रह को छुट्टी है।"),
                SampleSpec("hi_19_male", "hindi", "नमस्ते! मैं आपका साथी हूँ।", "नमस्ते! मैं आपका साथी हूँ।", voice = "male"),
                SampleSpec("hi_20_male", "hindi", "कल सुबह आठ बजे मिलते हैं।", "कल सुबह आठ बजे मिलते हैं।", voice = "male"),
            )

            // 2. Hinglish (20 samples synthesized with Hindi voice)
            val hinglishSamples = listOf(
                SampleSpec("hing_01", "hinglish", "Kal morning 7 baje meeting hai.", "कल मॉर्निंग सात बजे मीटिंग है।"),
                SampleSpec("hing_02", "hinglish", "Good morning ARIA, kaise ho?", "गुड मॉर्निंग आरिया, कैसे हो?"),
                SampleSpec("hing_03", "hinglish", "Bluetooth aur Wi-Fi check karo.", "ब्लूटूथ और वाईफाई चेक करो।"),
                SampleSpec("hing_04", "hinglish", "Battery 20% hai, charging lagao.", "बैटरी बीस प्रतिशत है, चार्जिंग लगाओ।"),
                SampleSpec("hing_05", "hinglish", "WhatsApp par message bhejo.", "व्हाट्सएप पर मैसेज भेजो।"),
                SampleSpec("hing_06", "hinglish", "YouTube video internet ke bina nahi chalega.", "यूट्यूब वीडियो इंटरनेट के बिना नहीं चलेगा।"),
                SampleSpec("hing_07", "hinglish", "Google Maps par location dekho.", "गूगल मैप्स पर लोकेशन देखो।"),
                SampleSpec("hing_08", "hinglish", "Kal evening 6:30 PM ko reminder hai.", "कल ईवनिंग शाम छह तीस को रिमाइंडर है।"),
                SampleSpec("hing_09", "hinglish", "Sorry yaar, alarm set nahi kar sakti.", "सॉरी यार, अलार्म सेट नहीं कर सकती।"),
                SampleSpec("hing_10", "hinglish", "Office ke liye train time par hai.", "ऑफिस के लिए ट्रेन टाइम पर है।"),
                SampleSpec("hing_11", "hinglish", "Phone speaker bahut clear hai.", "फोन स्पीकर बहुत क्लियर है।"),
                SampleSpec("hing_12", "hinglish", "Rahul ka call aaya tha.", "राहुल का कॉल आया था।"),
                SampleSpec("hing_13", "hinglish", "5 km door ek cafe hai.", "पाँच किलोमीटर दूर एक कैफे है।"),
                SampleSpec("hing_14", "hinglish", "Timer 10 min ke liye set karo.", "टाइमर दस मिनट के लिए सेट करो।"),
                SampleSpec("hing_15", "hinglish", "Aaj ka weather thoda warm hai.", "आज का वेदर थोड़ा वार्म है।"),
                SampleSpec("hing_16", "hinglish", "OTP kisi ke saath share mat karo.", "ओ टी पी किसी के साथ शेयर मत करो।"),
                SampleSpec("hing_17", "hinglish", "Update download ho raha hai.", "अपडेट डाउनलोड हो रहा है।"),
                SampleSpec("hing_18", "hinglish", "Good night dost, kal baat karte hain.", "गुड नाइट दोस्त, कल बात करते हैं।"),
                SampleSpec("hing_19_male", "hinglish", "Theek hai bhai, main ready hoon.", "ठीक है भाई, मैं रेडी हूँ।", voice = "male"),
                SampleSpec("hing_20_male", "hinglish", "₹500 ka payment done hai.", "पाँच सौ रुपये का पेमेंट डन है।", voice = "male"),
            )

            runGroup(engine, hiSamples + hinglishSamples, "34047bc79bcc38ed77260edbf0e1637e8493a4c7", hiInitMs, outDir, manifest)
            Log.i("P85_BENCH", "MEM_POST_HI_40 ${captureMemory(context)}")

            // 3. Switch to Indian English Private Prototype (20 samples, rev eea5d4a578c0f18173825a037487cf9c47ed4247)
            val enInit = engine.initialize(enDir.absolutePath, threads = 2, languageCode = "en")
            assertEquals(true, enInit["initialized"])
            val enInitMs = (enInit["loadLatencyMs"] as? Number)?.toLong() ?: 0L
            Log.i("P85_BENCH", "MEM_POST_SWITCH_EN initMs=$enInitMs [${captureMemory(context)}]")

            val enSamples = listOf(
                SampleSpec("en_01", "english_private", "Hello! I am ARIA, your offline companion.", "Hello! I am ARIA, your offline companion."),
                SampleSpec("en_02", "english_private", "Good morning! How is your day going?", "Good morning! How is your day going?"),
                SampleSpec("en_03", "english_private", "Your meeting starts at six thirty tomorrow morning.", "Your meeting starts at six thirty tomorrow morning."),
                SampleSpec("en_04", "english_private", "Battery is at twenty percent. Please plug in your charger.", "Battery is at twenty percent. Please plug in your charger."),
                SampleSpec("en_05", "english_private", "Bluetooth and Wi-Fi are turned on.", "Bluetooth and Wi-Fi are turned on."),
                SampleSpec("en_06", "english_private", "I cannot check live weather while we are offline.", "I cannot check live weather while we are offline."),
                SampleSpec("en_07", "english_private", "Sorry, I cannot set a system alarm directly.", "Sorry, I cannot set a system alarm directly."),
                SampleSpec("en_08", "english_private", "Let me know if you want a quick summary.", "Let me know if you want a quick summary."),
                SampleSpec("en_09", "english_private", "The train from Chennai arrives at seven PM.", "The train from Chennai arrives at seven PM."),
                SampleSpec("en_10", "english_private", "Karthik sent you a message on WhatsApp.", "Karthik sent you a message on WhatsApp."),
                SampleSpec("en_11", "english_private", "Please check your notification settings.", "Please check your notification settings."),
                SampleSpec("en_12", "english_private", "On August fifteenth, the office will remain closed.", "On August fifteenth, the office will remain closed."),
                SampleSpec("en_13", "english_private", "The distance to the station is five kilometers.", "The distance to the station is five kilometers."),
                SampleSpec("en_14", "english_private", "Take a short break and drink some water.", "Take a short break and drink some water."),
                SampleSpec("en_15", "english_private", "You can switch voices anytime in settings.", "You can switch voices anytime in settings."),
                SampleSpec("en_16", "english_private", "Your ticket costs five hundred rupees.", "Your ticket costs five hundred rupees."),
                SampleSpec("en_17", "english_private", "All models are running locally on your device.", "All models are running locally on your device."),
                SampleSpec("en_18", "english_private", "Good night! Talk to you tomorrow.", "Good night! Talk to you tomorrow."),
                SampleSpec("en_19_male", "english_private", "Hello! Ready whenever you are.", "Hello! Ready whenever you are.", voice = "male"),
                SampleSpec("en_20_male", "english_private", "Checking your offline reminder list now.", "Checking your offline reminder list now.", voice = "male"),
            )

            runGroup(engine, enSamples, "eea5d4a578c0f18173825a037487cf9c47ed4247", enInitMs, outDir, manifest)
            Log.i("P85_BENCH", "MEM_POST_EN_20 ${captureMemory(context)}")

            // 4. Switch back to Tamil regression (5 samples, rev a78efe12310c05fdf5639be7b6896fce89fd96c8)
            val taInit = engine.initialize(taDir.absolutePath, threads = 2, languageCode = "ta")
            assertEquals(true, taInit["initialized"])
            val taInitMs = (taInit["loadLatencyMs"] as? Number)?.toLong() ?: 0L
            Log.i("P85_BENCH", "MEM_POST_SWITCH_TA initMs=$taInitMs [${captureMemory(context)}]")

            val taRegression = listOf(
                SampleSpec("ta_reg_01", "tamil_regression", "வணக்கம்! நான் ஆரியா.", "வணக்கம்! நான் ஆரியா."),
                SampleSpec("ta_reg_02", "tamil_regression", "Seri, naan nalla irukken. Nee epdi irukka?", "சரி, நான் நல்லா இருக்கேன். நீ எப்படி இருக்க?"),
                SampleSpec("ta_reg_03", "tamil_regression", "Naalaikku morning 6:30-ku meeting irukku.", "நாளைக்கு மார்னிங் ஆறு முப்பதுக்கு மீட்டிங் இருக்கு."),
                SampleSpec("ta_reg_04", "tamil_regression", "Battery 20% irukku.", "பேட்டரி இருபது சதவீதம் இருக்கு."),
                SampleSpec("ta_reg_05_male", "tamil_regression", "நான் உங்களுக்கு உதவத் தயாராக இருக்கிறேன்.", "நான் உங்களுக்கு உதவத் தயாராக இருக்கிறேன்.", voice = "male"),
            )
            runGroup(engine, taRegression, "a78efe12310c05fdf5639be7b6896fce89fd96c8", taInitMs, outDir, manifest)

            File(outDir, "dataset_manifest_p8_5.json").writeText(manifest.toString(2))
            Log.i("P85_BENCH", "TOTAL_SAMPLES=${manifest.length()} MEM_PRE_UNLOAD=[${captureMemory(context)}]")

            engine.unload()
            Log.i("P85_BENCH", "MEM_POST_UNLOAD [${captureMemory(context)}]")
        }
    }

    private suspend fun runGroup(
        engine: IndicTinyMultilingualTtsEngine,
        samples: List<SampleSpec>,
        revision: String,
        initMs: Long,
        outDir: File,
        manifest: JSONArray,
    ) {
        for (s in samples) {
            val wavFile = File(outDir, "${s.id}.wav")
            val res = engine.synthesize(
                text = s.spokenText,
                voice = s.voice,
                speed = 1.0f,
                outputWavPath = wavFile.absolutePath,
                seed = 42L,
            )
            assertTrue("Synthesis failed for ${s.id}: ${res.errorMessage}", res.success)
            assertTrue("WAV missing for ${s.id}", wavFile.exists() && wavFile.length() > 44)
            assertFalse("NaN in ${s.id}", res.hasNaN)

            manifest.put(JSONObject().apply {
                put("id", s.id)
                put("group", s.group)
                put("displayText", s.displayText)
                put("spokenText", s.spokenText)
                put("voice", s.voice)
                put("revision", revision)
                put("modelInitMs", initMs)
                put("synthLatencyMs", res.latencyMs)
                put("audioDurationMs", res.durationMs)
                put("rms", res.rmsAmplitude.toDouble())
                put("peak", res.peakAmplitude.toDouble())
                put("clipped", res.clippedSamples)
                put("silenceRatio", res.silenceRatio.toDouble())
                put("droppedChars", res.droppedCharactersCount)
                put("concern", s.concern)
            })
            Log.i(
                "P85_SAMPLE",
                "id=${s.id} grp=${s.group} voice=${s.voice} synthMs=${res.latencyMs} durMs=${res.durationMs} rms=${res.rmsAmplitude} peak=${res.peakAmplitude} clipped=${res.clippedSamples} dropped=${res.droppedCharactersCount}",
            )
        }
    }
}
