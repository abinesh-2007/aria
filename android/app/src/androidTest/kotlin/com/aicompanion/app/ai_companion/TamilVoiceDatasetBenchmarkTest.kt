package com.aicompanion.app.ai_companion

import android.app.ActivityManager
import android.content.Context
import android.os.Debug
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.aicompanion.app.ai_companion.voice.IndicTinyTamilTtsEngine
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
class TamilVoiceDatasetBenchmarkTest {

    data class DatasetSample(
        val id: String,
        val category: String,
        val displayText: String,
        val ttsInputText: String,
        val voice: String = "female",
        val speed: Float = 1.0f,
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
    fun generateP84TamilTanglishAudioDatasetAndQualityBenchmarks() {
        runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val modelDir = File(context.filesDir, "tts_models/indic_tiny_ta")
        assertTrue("Indic Tiny model missing at ${modelDir.absolutePath}", modelDir.exists())

        val outDir = File(context.filesDir, "p8_4_dataset").apply {
            if (exists()) deleteRecursively()
            mkdirs()
        }

        val engine = IndicTinyTamilTtsEngine(context = context)
        val initRes = engine.initialize(modelDir.absolutePath, threads = 2)
        assertEquals(true, initRes["initialized"])

        Log.i("P84_DATASET", "MEM_POST_INIT ${captureMemory(context)}")

        val samples = listOf(
            // Greetings
            DatasetSample("01_greeting_ta", "Greetings", "வணக்கம்! இன்று எப்படி இருக்கிறாய்?", "வணக்கம்! இன்று எப்படி இருக்கிறாய்?"),
            DatasetSample("02_greeting_tanglish", "Greetings", "Good morning ARIA! Epdi irukka?", "குட் மார்னிங் ஆரியா! எப்படி இருக்க?"),
            DatasetSample("03_good_night", "Greetings", "Good night, nalla thoongu!", "குட் நைட், நல்லா தூங்கு!"),
            // Friendly conversation
            DatasetSample("04_friendly_check", "Friendly conversation", "Seri, naan nalla irukken. Nee epdi irukka?", "சரி, நான் நல்லா இருக்கேன். நீ எப்படி இருக்க?"),
            DatasetSample("05_friendly_tired", "Friendly conversation", "Aiyo, romba tired-a irukku, konjam rest edu.", "ஐயோ, ரொம்ப டயர்ட் ஆ இருக்கு, கொஞ்சம் ரெஸ்ட் எடு."),
            DatasetSample("06_friendly_weekend", "Friendly conversation", "Innaiku enna special plan irukku?", "இன்னைக்கு என்ன ஸ்பெஷல் பிளான் இருக்கு?"),
            // Questions
            DatasetSample("07_question_help", "Questions", "Enna help venum, sollu?", "என்ன ஹெல்ப் வேணும், சொல்லு?"),
            DatasetSample("08_question_where", "Questions", "Neenga ippo enga irukkinga?", "நீங்க இப்போ எங்க இருக்கீங்க?"),
            DatasetSample("09_question_why", "Questions", "Yen late aachu?", "ஏன் லேட் ஆச்சு?"),
            // Tamil-English mixed speech
            DatasetSample("10_mixed_meeting", "Tamil-English mixed", "Naalaikku morning 6:30-ku meeting irukku.", "நாளைக்கு மார்னிங் ஆறு முப்பதுக்கு மீட்டிங் இருக்கு."),
            DatasetSample("11_mixed_office", "Tamil-English mixed", "Office-ku bus-la poren, WhatsApp-la message pannuren.", "ஆபீஸ்க்கு பஸ்ல போறேன், வாட்ஸ்அப்ல மெசேஜ் பண்ணுறேன்."),
            DatasetSample("12_mixed_reminder", "Tamil-English mixed", "Google Calendar-la reminder check pannunga.", "கூகுள் காலண்டர்ல ரிமைண்டர் செக் பண்ணுங்க."),
            // Time and dates
            DatasetSample("13_time_am", "Time and dates", "6:30 AM-ku alarm venum.", "காலை ஆறு முப்பதுக்கு அலாரம் வேணும்."),
            DatasetSample("14_time_pm", "Time and dates", "7 PM-ku call pannuren.", "இரவு ஏழு மணிக்கு கால் பண்ணுறேன்."),
            DatasetSample("15_date_ind", "Time and dates", "15/08/2026 அன்று விடுமுறை.", "ஆகஸ்ட் பதினைந்து இரண்டு ஆயிரத்து இருபத்து ஆறு அன்று விடுமுறை."),
            // Names
            DatasetSample("16_name_aria", "Names", "Naan ARIA, ungal AI friend.", "நான் ஆரியா, உங்கள் ஏ ஐ ஃப்ரெண்ட்.", concern = "Acronym AI spaced for Tamil phoneme clarity"),
            DatasetSample("17_name_chennai", "Names", "Chennai-la mazhai peyyudha?", "சென்னைல மழை பெய்யுதா?"),
            DatasetSample("18_name_person", "Names", "கார்த்திக் உங்களுக்கு மெசேஜ் அனுப்பியுள்ளார்.", "கார்த்திக் உங்களுக்கு மெசேஜ் அனுப்பியுள்ளார்."),
            // Numbers
            DatasetSample("19_num_battery", "Numbers", "Battery 20% irukku, charging podu.", "பேட்டரி இருபது சதவீதம் இருக்கு, சார்ஜிங் போடு."),
            DatasetSample("20_num_rupees", "Numbers", "Ticket விலை ₹500.", "டிக்கெட் விலை ஐந்நூறு ரூபாய்."),
            DatasetSample("21_num_distance", "Numbers", "Location 5 km தூரத்தில் இருக்கு.", "லொகேஷன் ஐந்து கிலோமீட்டர் தூரத்தில் இருக்கு."),
            // Bluetooth and technology words
            DatasetSample("22_tech_bt_wifi", "Tech words", "Bluetooth மற்றும் Wi-Fi ஆன் ஆகி இருக்கு.", "ப்ளூடூத் மற்றும் வைஃபை ஆன் ஆகி இருக்கு."),
            DatasetSample("23_tech_youtube", "Tech words", "YouTube video internet இல்லாம ஓடாது.", "யூடியூப் வீடியோ இன்டர்நெட் இல்லாம ஓடாது."),
            DatasetSample("24_tech_speaker", "Tech words", "Phone speaker sound romba clear-a irukku.", "ஃபோன் ஸ்பீக்கர் சவுண்ட் ரொம்ப க்ளியர் ஆ இருக்கு."),
            // Common household speech
            DatasetSample("25_house_food", "Household speech", "Amma, saapadu ready aachaa?", "அம்மா, சாப்பாடு ரெடி ஆச்சா?"),
            DatasetSample("26_house_water", "Household speech", "Konjam thanni kudunga please.", "கொஞ்சம் தண்ணி குடுங்க ப்ளீஸ்."),
            DatasetSample("27_house_home", "Household speech", "Veetla ellarum nalla irukkaanga.", "வீட்ல எல்லாரும் நல்லா இருக்காங்க."),
            // Informal Tamil
            DatasetSample("28_informal_da", "Informal Tamil", "Machi, naan un kooda pesitu irukken da!", "மச்சி, நான் உன் கூட பேசிட்டு இருக்கேன் டா!"),
            DatasetSample("29_informal_paravala", "Informal Tamil", "Paravailla, konjam wait pannu.", "பரவாயில்ல, கொஞ்சம் வெயிட் பண்ணு."),
            // Longer responses
            DatasetSample("30_long_response", "Longer responses", "இன்று காலை வானிலை இதமாக இருக்கு. நீங்க கொஞ்சம் தண்ணி குடிச்சிட்டு வேலையைத் தொடங்கலாம்.", "இன்று காலை வானிலை இதமாக இருக்கு. நீங்க கொஞ்சம் தண்ணி குடிச்சிட்டு வேலையைத் தொடங்கலாம்."),
            // Ambiguous words / fallback
            DatasetSample("31_ambiguous_ver", "Ambiguous words", "LiteRT 0.19 அப்டேட் நல்லா வேலை செய்யுது.", "லைட் ஆர் டி பூஜ்ஜியம் புள்ளி பத்தொன்பது அப்டேட் நல்லா வேலை செய்யுது.", concern = "Version numbers require careful reading"),
            // Unsupported device actions
            DatasetSample("32_unsupported_alarm", "Unsupported actions", "Sorry, ennaala alarm set panna mudiyadhu.", "சாரி, என்னால அலாரம் செட் பண்ண முடியாது."),
            // Male voice & speed comparisons (bonus samples 33-35)
            DatasetSample("33_male_greeting", "Voice comparison (Male)", "வணக்கம்! நான் ஆரியா.", "வணக்கம்! நான் ஆரியா.", voice = "male", speed = 1.0f),
            DatasetSample("34_female_slow", "Speed comparison (0.9x)", "நாளைக்கு காலை ஆறு முப்பதுக்கு மீட்டிங் இருக்கு.", "நாளைக்கு காலை ஆறு முப்பதுக்கு மீட்டிங் இருக்கு.", voice = "female", speed = 0.9f),
            DatasetSample("35_female_fast", "Speed comparison (1.15x)", "நாளைக்கு காலை ஆறு முப்பதுக்கு மீட்டிங் இருக்கு.", "நாளைக்கு காலை ஆறு முப்பதுக்கு மீட்டிங் இருக்கு.", voice = "female", speed = 1.15f),
        )

        val manifestArr = JSONArray()
        var totalLatencyMs = 0L
        var totalAudioMs = 0L
        var anyClipped = 0

        for (s in samples) {
            val wavFile = File(outDir, "${s.id}.wav")
            val res = engine.synthesize(
                text = s.ttsInputText,
                voice = s.voice,
                speed = s.speed,
                outputWavPath = wavFile.absolutePath,
                seed = 42L,
            )
            assertTrue("Synthesis failed for ${s.id}: ${res.errorMessage}", res.success)
            assertTrue("WAV missing for ${s.id}", wavFile.exists() && wavFile.length() > 44)
            assertFalse("NaN detected for ${s.id}", res.hasNaN)

            totalLatencyMs += res.latencyMs
            totalAudioMs += res.durationMs
            anyClipped += res.clippedSamples

            val obj = JSONObject().apply {
                put("id", s.id)
                put("category", s.category)
                put("displayText", s.displayText)
                put("ttsInputText", s.ttsInputText)
                put("wavFile", wavFile.name)
                put("voice", s.voice)
                put("speed", s.speed.toDouble())
                put("synthesisLatencyMs", res.latencyMs)
                put("audioDurationMs", res.durationMs)
                put("peakAmplitude", res.peakAmplitude.toDouble())
                put("rmsAmplitude", res.rmsAmplitude.toDouble())
                put("clippedSamples", res.clippedSamples)
                put("silenceRatio", res.silenceRatio.toDouble())
                put("concern", s.concern)
            }
            manifestArr.put(obj)
            Log.i(
                "P84_SAMPLE",
                "id=${s.id} voice=${s.voice} speed=${s.speed} synthMs=${res.latencyMs} durMs=${res.durationMs} peak=${res.peakAmplitude} rms=${res.rmsAmplitude} clipped=${res.clippedSamples} sil=${res.silenceRatio}",
            )
        }

        val manifestFile = File(outDir, "dataset_manifest.json")
        manifestFile.writeText(manifestArr.toString(2))
        Log.i(
            "P84_DATASET",
            "SUMMARY count=${samples.size} totalSynthMs=$totalLatencyMs avgSynthMs=${totalLatencyMs / samples.size} totalAudioMs=$totalAudioMs totalClipped=$anyClipped mem=[${captureMemory(context)}]",
        )

        engine.unload()
        Log.i("P84_DATASET", "MEM_POST_UNLOAD ${captureMemory(context)}")
        }
    }
}
