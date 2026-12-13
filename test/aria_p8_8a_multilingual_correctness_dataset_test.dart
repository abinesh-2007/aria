import 'package:ai_companion/core/search/domain/search_intent_router.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/voice/spoken_text_preparer.dart';
import 'package:ai_companion/core/voice/stt_transcript_normalizer.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _EvalCase {
  final String lang;
  final String category;
  final String transcript;
  final bool expectSearch;
  final bool expectClarify;
  final String expectedTtsLang;

  const _EvalCase({
    required this.lang,
    required this.category,
    required this.transcript,
    this.expectSearch = false,
    this.expectClarify = false,
    required this.expectedTtsLang,
  });
}

void main() {
  const router = SearchIntentRouter();
  const sttNorm = SttTranscriptNormalizer();
  const preparer = SpokenTextPreparer();
  const settings = SearchSettings(isEnabled: true);

  final categories = [
    'Greetings',
    'Friendly',
    'Names',
    'Numbers',
    'Dates & Times',
    'Reminders',
    'Alarms',
    'Bluetooth',
    'Weather',
    'News',
    'Ambiguous',
    'Search Failure',
    'Follow-up',
    'Lang Switch',
    'Long',
  ];

  final dataset = <_EvalCase>[
    // 30 English (2 per category x 15 categories)
    for (var i = 0; i < 2; i++) ...[
      _EvalCase(lang: 'en', category: categories[0], transcript: i == 0 ? 'Hello Aria, how are you?' : 'Good morning Aria!', expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[1], transcript: i == 0 ? 'I had a busy day today.' : 'Tell me something cheerful.', expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[2], transcript: i == 0 ? 'Karthik called me earlier.' : 'Priya sent me a message.', expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[3], transcript: i == 0 ? 'Battery is at 20%.' : 'The ticket costs ₹500.', expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[4], transcript: i == 0 ? 'Meeting is at 6:30 AM.' : 'Holiday on 15/08/2026.', expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[5], transcript: i == 0 ? 'Set a reminder' : 'Remind me tomorrow at 7 PM', expectClarify: i == 0, expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[6], transcript: i == 0 ? 'Set an alarm' : 'Set an alarm for 6:30 AM', expectClarify: i == 0, expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[7], transcript: i == 0 ? 'Check Bluetooth connection.' : 'Turn on Wi-Fi and Bluetooth.', expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[8], transcript: i == 0 ? 'Hello Aria, what is the weather in Chennai today?' : 'What is the weather in Delhi right now?', expectSearch: true, expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[9], transcript: i == 0 ? 'What is the latest news today?' : 'Tell me today breaking news headlines.', expectSearch: true, expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[10], transcript: i == 0 ? 'Alarm please please at 6 p.m.' : 'Reminder', expectClarify: true, expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[11], transcript: i == 0 ? 'What is the current gold rate today?' : 'Who won today cricket match?', expectSearch: true, expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[12], transcript: i == 0 ? 'Tell me more about that.' : 'Why did that happen?', expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[13], transcript: i == 0 ? 'Can you speak in Tamil?' : 'Reply in English please.', expectedTtsLang: 'en'),
      _EvalCase(lang: 'en', category: categories[14], transcript: 'I am planning a trip next week and want to pack light while keeping my phone charged and offline maps ready.', expectedTtsLang: 'en'),
    ],
    // 30 Tamil
    for (var i = 0; i < 2; i++) ...[
      _EvalCase(lang: 'ta', category: categories[0], transcript: i == 0 ? 'வழக்கம் ஆரியா நீ எப்படி இருக்கா?' : 'வணக்கம்! காலை வணக்கம்.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[1], transcript: i == 0 ? 'இன்று ரொம்ப மகிழ்ச்சியா இருக்கு.' : 'எனக்கு கொஞ்சம் சோர்வாக இருக்கு.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[2], transcript: i == 0 ? 'கார்த்திக் மெசேஜ் அனுப்பினார்.' : 'ப்ரியாவுக்கு கால் பண்ணணும்.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[3], transcript: i == 0 ? 'பேட்டரி இருபது சதவீதம் இருக்கு.' : 'டிக்கெட் விலை ஐந்நூறு ரூபாய்.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[4], transcript: i == 0 ? 'நாளை காலை 6:30 மணிக்கு மீட்டிங்.' : 'ஆகஸ்ட் பதினைந்து விடுமுறை.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[5], transcript: i == 0 ? 'ரிமைண்டர்' : 'நாளை காலை 7 மணிக்கு ரிமைண்டர்', expectClarify: i == 0, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[6], transcript: i == 0 ? 'அலாரம்பை' : 'நாளைக்கு காலை 6 மணிக்கு அலாரம்பை', expectClarify: i == 0, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[7], transcript: i == 0 ? 'ப்ளூடூத் ஆன் ஆகி இருக்கு.' : 'வைஃபை மற்றும் ப்ளூடூத் செக் பண்ணு.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[8], transcript: i == 0 ? 'வணக்கம் ஆரியா, சென்னையில் வானிலை எப்படி?' : 'சண்ணையில் இப்போது வானலை எப்படி?', expectSearch: true, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[9], transcript: i == 0 ? 'இன்றைய முக்கிய செய்திகள் என்ன?' : 'புதிய செய்திகள் சொல்லு.', expectSearch: true, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[10], transcript: i == 0 ? 'அலாரம்' : 'ரெண்டு ரெண்டு 6 மணி', expectClarify: i == 0, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[11], transcript: i == 0 ? 'இன்று தங்கம் விலை என்ன?' : 'சென்னை வானிலை இப்போது சொல்லு.', expectSearch: true, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[12], transcript: i == 0 ? 'இன்னும் கொஞ்சம் சொல்லு.' : 'அது ஏன் அப்படி ஆச்சு?', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[13], transcript: i == 0 ? 'தமிழ்ல பேசு.' : 'நன்றி ஆரியா.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'ta', category: categories[14], transcript: 'இன்று காலை வானிலை இதமாக இருக்கு, நீங்க கொஞ்சம் தண்ணி குடிச்சிட்டு வேலையைத் தொடங்கலாம்.', expectedTtsLang: 'ta'),
    ],
    // 30 Tanglish
    for (var i = 0; i < 2; i++) ...[
      _EvalCase(lang: 'tanglish', category: categories[0], transcript: i == 0 ? 'Seri, naan nalla irukken. Nee epdi irukka?' : 'Good morning ARIA! Epdi irukka?', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[1], transcript: i == 0 ? 'Aiyo, romba tired-a irukku da.' : 'Innaiku enna special plan irukku?', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[2], transcript: i == 0 ? 'Karthik WhatsApp-la message panninaan.' : 'Priya-ku call pannuren.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[3], transcript: i == 0 ? 'Battery 20% irukku.' : 'Ticket ₹500 aachu.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[4], transcript: i == 0 ? 'Naalaikku morning 6:30-ku meeting irukku.' : '7 PM-ku call pannuren.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[5], transcript: i == 0 ? 'Reminder venum' : 'Naalaikku 7 AM-ku reminder venum', expectClarify: i == 0, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[6], transcript: i == 0 ? 'Alarm venum' : '6:30 AM-ku alarm set pannu', expectClarify: i == 0, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[7], transcript: i == 0 ? 'Bluetooth check pannu.' : 'Wi-Fi internet speed epdi irukku?', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[8], transcript: i == 0 ? 'Chennai-la weather epdi irukku?' : 'Madurai weather epdi irukku?', expectSearch: true, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[9], transcript: i == 0 ? 'Innaiku latest news enna?' : 'Today breaking news sollu.', expectSearch: true, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[10], transcript: i == 0 ? 'Alarm set' : 'Reminder podu', expectClarify: true, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[11], transcript: i == 0 ? 'Chennai weather epdi irukku?' : 'Today gold price enna?', expectSearch: true, expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[12], transcript: i == 0 ? 'Innum sollu.' : 'Adhu sari, apparam enna?', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[13], transcript: i == 0 ? 'Tamil-la pesu please.' : 'Nandri machi.', expectedTtsLang: 'ta'),
      _EvalCase(lang: 'tanglish', category: categories[14], transcript: 'Office-ku bus-la poren, WhatsApp-la message pannuren, 7 PM-ku veetla iruppen.', expectedTtsLang: 'ta'),
    ],
    // 30 Hindi
    for (var i = 0; i < 2; i++) ...[
      _EvalCase(lang: 'hi', category: categories[0], transcript: i == 0 ? 'नमस्ते! मैं आरिया हूँ।' : 'आप कैसे हैं?', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[1], transcript: i == 0 ? 'आज का दिन बहुत बढ़िया है।' : 'मुझे आपसे बात करके अच्छा लग रहा है।', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[2], transcript: i == 0 ? 'राहुल का कॉल आया था।' : 'प्रिया को मैसेज भेजना है।', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[3], transcript: i == 0 ? 'बैटरी बीस प्रतिशत बची है।' : 'टिकट की कीमत पाँच सौ रुपये है।', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[4], transcript: i == 0 ? 'कल सुबह सात बजे।' : 'अगस्त पंद्रह को छुट्टी है।', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[5], transcript: i == 0 ? 'कृपया रिमाइंडर सेट करो' : 'कल सुबह 7 बजे रिमाइंडर सेट करो', expectClarify: i == 0, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[6], transcript: i == 0 ? 'अलार्म लगाओ' : 'सुबह 6 बजे का अलार्म लगाओ', expectClarify: i == 0, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[7], transcript: i == 0 ? 'ब्लूटूथ कनेक्शन की जाँच कर रही हूँ।' : 'वाईफाई और ब्लूटूथ ऑन है।', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[8], transcript: i == 0 ? 'नमस्ते आर्या, आज दिल्ली का मौसम कैसा है?' : 'आज मुंबई में मौसम कैसा है?', expectSearch: true, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[9], transcript: i == 0 ? 'आज के ताजा समाचार क्या हैं?' : 'आज की मुख्य खबर बताओ।', expectSearch: true, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[10], transcript: i == 0 ? 'आज कल अफिस में काम जादा है, प्लीस रहाँ रहाँ at 6 p.m.' : 'रिमाइंडर', expectClarify: true, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[11], transcript: i == 0 ? 'आज सोने का भाव क्या है?' : 'दिल्ली का मौसम बताओ।', expectSearch: true, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[12], transcript: i == 0 ? 'और बताओ।' : 'ऐसा क्यों हुआ?', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[13], transcript: i == 0 ? 'हिंदी में बात करो।' : 'धन्यवाद।', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hi', category: categories[14], transcript: 'थोड़ा आराम कर लीजिए, फिर काम शुरू करें और शाम को समय पर कॉल करना।', expectedTtsLang: 'hi'),
    ],
    // 30 Hinglish
    for (var i = 0; i < 2; i++) ...[
      _EvalCase(lang: 'hinglish', category: categories[0], transcript: i == 0 ? 'Good morning ARIA, kaise ho?' : 'Namaste dost, kya haal hai?', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[1], transcript: i == 0 ? 'Aaj bahut kaam hai yaar.' : 'Theek hai bhai, main ready hoon.', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[2], transcript: i == 0 ? 'Rahul ka call aaya tha.' : 'Neha ko WhatsApp message karo.', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[3], transcript: i == 0 ? 'Battery 20% hai.' : '₹500 ka payment done hai.', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[4], transcript: i == 0 ? 'Kal morning 7 baje meeting hai.' : 'Kal evening 6:30 PM ko reminder hai.', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[5], transcript: i == 0 ? 'Reminder set karo' : 'Kal 7 PM reminder set karo', expectClarify: i == 0, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[6], transcript: i == 0 ? 'Alarm set karo' : '6 AM alarm set karo', expectClarify: i == 0, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[7], transcript: i == 0 ? 'Bluetooth aur Wi-Fi check karo.' : 'Phone speaker bahut clear hai.', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[8], transcript: i == 0 ? 'Aaj Delhi ka mausam kaisa hai?' : 'Mumbai weather kaisa hai today?', expectSearch: true, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[9], transcript: i == 0 ? 'Aaj ki latest news kya hai?' : 'Today news headlines batao.', expectSearch: true, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[10], transcript: i == 0 ? 'Reminder' : 'Alarm', expectClarify: true, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[11], transcript: i == 0 ? 'Delhi weather kaisa hai?' : 'Aaj gold price kya hai?', expectSearch: true, expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[12], transcript: i == 0 ? 'Aur batao yaar.' : 'Accha, phir kya hua?', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[13], transcript: i == 0 ? 'Hindi mein bolo.' : 'Shukriya dost.', expectedTtsLang: 'hi'),
      _EvalCase(lang: 'hinglish', category: categories[14], transcript: 'Office ke liye train time par hai, kal morning 7 baje meeting hai aur 5 km door cafe hai.', expectedTtsLang: 'hi'),
    ],
  ];

  test('150-sample multilingual correctness dataset preserves intent, safety, and TTS routing', () {
    expect(dataset.length, 150);

    for (final c in dataset) {
      final norm = sttNorm.normalize(c.transcript);
      expect(
        norm.needsClarification,
        c.expectClarify,
        reason: 'Clarification mismatch [${c.lang}/${c.category}]: ${c.transcript}',
      );

      final intent = router.classify(
        query: norm.normalizedTranscript,
        settings: settings,
      );
      if (c.expectSearch) {
        expect(
          intent.shouldSearch,
          isTrue,
          reason: 'Expected search [${c.lang}/${c.category}]: ${norm.normalizedTranscript}',
        );
      }

      final ttsLang = TtsService.resolveEffectiveLanguage(
        norm.normalizedTranscript,
        detectedLanguage: c.lang,
      );
      expect(
        ttsLang,
        c.expectedTtsLang,
        reason: 'TTS lang mismatch [${c.lang}/${c.category}]',
      );

      final prep = preparer.prepare(
        rawText: norm.normalizedTranscript,
        isCompanionMode: true,
        effectiveLanguage: ttsLang,
      );
      expect(prep.displayText, norm.normalizedTranscript);
      expect(prep.spokenText.trim(), isNotEmpty);
    }
  });
}
