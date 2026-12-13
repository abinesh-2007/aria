/// Maintainable offline pronunciation dictionary for Hindi, Hinglish, and
/// frequent ARIA English loanwords.
///
/// Uses Indic Tiny Hindi's verified Devanagari symbol set so no characters are
/// silently dropped during ONNX tokenization.
library;

class HindiPronunciationDictionary {
  final Map<String, String> _phrases;
  final Map<String, String> _words;

  const HindiPronunciationDictionary({
    Map<String, String>? customPhrases,
    Map<String, String>? customWords,
  }) : _phrases = customPhrases ?? defaultPhrases,
       _words = customWords ?? defaultWords;

  HindiPronunciationDictionary extend({
    Map<String, String>? phrases,
    Map<String, String>? words,
  }) {
    return HindiPronunciationDictionary(
      customPhrases: {..._phrases, if (phrases != null) ...phrases},
      customWords: {..._words, if (words != null) ...words},
    );
  }

  static const Map<String, String> defaultPhrases = {
    'good morning': 'गुड मॉर्निंग',
    'good afternoon': 'गुड आफ्टरनून',
    'good evening': 'गुड ईवनिंग',
    'good night': 'गुड नाइट',
    'thank you': 'थैंक यू',
    'no problem': 'नो प्रॉब्लम',
    'take care': 'टेक केयर',
    'how are you': 'हाउ आर यू',
    'one minute': 'एक मिनट',
    'a p i': 'ए पी आई',
    's d k': 'एस डी के',
    'u i': 'यू आई',
    'p c m': 'पी सी एम',
  };

  static const Map<String, String> defaultWords = {
    // --- ARIA & Tech Terms (P8.5.3) ---
    'aria': 'आरिया',
    'morning': 'मॉर्निंग',
    'evening': 'ईवनिंग',
    'afternoon': 'आफ्टरनून',
    'night': 'नाइट',
    'meeting': 'मीटिंग',
    'alarm': 'अलार्म',
    'timer': 'टाइमर',
    'reminder': 'रिमाइंडर',
    'bluetooth': 'ब्लूटूथ',
    'wifi': 'वाईफाई',
    'wi-fi': 'वाईफाई',
    'message': 'मैसेज',
    'messages': 'मैसेजेस',
    'battery': 'बैटरी',
    'charging': 'चार्जिंग',
    'charge': 'चार्ज',
    'whatsapp': 'व्हाट्सएप',
    'location': 'लोकेशन',
    'google': 'गूगल',
    'youtube': 'यूट्यूब',
    'internet': 'इंटरनेट',
    'phone': 'फोन',
    'mobile': 'मोबाइल',
    'call': 'कॉल',
    'screen': 'स्क्रीन',
    'app': 'एप',
    'update': 'अपडेट',
    'download': 'डाउनलोड',
    'network': 'नेटवर्क',
    'signal': 'सिग्नल',
    'camera': 'कैमरा',
    'speaker': 'स्पीकर',
    'mic': 'माइक',
    'audio': 'ऑडियो',
    'video': 'वीडियो',
    'photo': 'फोटो',
    'file': 'फाइल',
    'password': 'पासवर्ड',
    'settings': 'सेटिंग्स',
    'setting': 'सेटिंग',
    'notification': 'नोटिफिकेशन',
    'email': 'ईमेल',
    'gmail': 'जीमेल',
    'office': 'ऑफिस',
    'home': 'होम',
    'bus': 'बस',
    'train': 'ट्रेन',
    'ticket': 'टिकट',
    'music': 'म्यूजिक',
    'weather': 'वेदर',
    'news': 'न्यूज',
    'sorry': 'सॉरी',
    'thanks': 'थैंक्स',
    'please': 'प्लीज',
    'ok': 'ओके',
    'okay': 'ओके',
    'hello': 'हेलो',
    'hi': 'हाय',
    'bye': 'बाय',
    'bro': 'ब्रो',
    'friend': 'फ्रेंड',
    'check': 'चेक',
    'open': 'ओपन',
    'close': 'क्लोज',
    'start': 'स्टार्ट',
    'stop': 'स्टॉप',
    'set': 'सेट',
    'cancel': 'कैंसल',
    'wait': 'वेट',
    'ready': 'रेडी',
    'done': 'डन',
    'problem': 'प्रॉब्लम',
    'help': 'हेल्प',
    'time': 'टाइम',

    // --- Acronyms & Proper Names ---
    'ai': 'ए आई',
    'api': 'ए पी आई',
    'otp': 'ओ टी पी',
    'usb': 'यू एस बी',
    'pin': 'पिन',
    'pdf': 'पी डी एफ',
    'url': 'यू आर एल',
    'cpu': 'सी पी यू',
    'gpu': 'जी पी यू',
    'ram': 'रैम',
    'ui': 'यू आई',
    'tts': 'टी टी एस',
    'stt': 'एस टी टी',
    'gps': 'जी पी एस',
    'sms': 'एस एम एस',
    'sim': 'सिम',
    'id': 'आई डी',
    'rahul': 'राहुल',
    'priya': 'प्रिया',
    'amit': 'अमित',
    'neha': 'नेहा',
    'rohit': 'रोहित',
    'delhi': 'दिल्ली',
    'mumbai': 'मुंबई',
    'bengaluru': 'बेंगलुरु',
    'chennai': 'चेन्नई',

    // --- Common Romanized Hindi (Hinglish) ---
    'namaste': 'नमस्ते',
    'kal': 'कल',
    'aaj': 'आज',
    'parso': 'परसों',
    'baje': 'बजे',
    'subah': 'सुबह',
    'shaam': 'शाम',
    'raat': 'रात',
    'dopahar': 'दोपहर',
    'hai': 'है',
    'hain': 'हैं',
    'ho': 'हो',
    'hoon': 'हूँ',
    'hun': 'हूँ',
    'main': 'मैं',
    'mein': 'में',
    'hum': 'हम',
    'aap': 'आप',
    'tum': 'तुम',
    'tu': 'तू',
    'kaise': 'कैसे',
    'kaisi': 'कैसी',
    'kya': 'क्या',
    'kyun': 'क्यों',
    'kyon': 'क्यों',
    'kab': 'कब',
    'kahan': 'कहाँ',
    'kaun': 'कौन',
    'theek': 'ठीक',
    'thik': 'ठीक',
    'accha': 'अच्छा',
    'achha': 'अच्छा',
    'badiya': 'बढ़िया',
    'badhiya': 'बढ़िया',
    'haan': 'हाँ',
    'han': 'हाँ',
    'nahi': 'नहीं',
    'nahin': 'नहीं',
    'na': 'ना',
    'abhi': 'अभी',
    'bahut': 'बहुत',
    'thoda': 'थोड़ा',
    'batao': 'बताओ',
    'bataiye': 'बताइए',
    'bolo': 'बोलो',
    'karo': 'करो',
    'karna': 'करना',
    'karta': 'करता',
    'karti': 'करती',
    'kar': 'कर',
    'raha': 'रहा',
    'rahi': 'रही',
    'rahe': 'रहे',
    'chahiye': 'चाहिए',
    'shukriya': 'शुक्रिया',
    'dhanyavaad': 'धन्यवाद',
    'yaar': 'यार',
    'bhai': 'भाई',
    'dost': 'दोस्त',
    'samajh': 'समझ',
    'madad': 'मदद',
    'ghar': 'घर',
    'kaam': 'काम',
    'suno': 'सुनो',
    'dekho': 'देखो',
    'chalo': 'चलो',
    'ruko': 'रुको',
    'baat': 'बात',
    'lag': 'लग',
    'mujhe': 'मुझे',
    'aapse': 'आपसे',
    'tumhe': 'तुम्हें',
    'mera': 'मेरा',
    'meri': 'मेरी',
    'tera': 'तेरा',
    'aapka': 'आपका',
    'aapki': 'आपकी',
    'kuch': 'कुछ',
    'sab': 'सब',
    'aur': 'और',
    'par': 'पर',
    'lekin': 'लेकिन',
    'agar': 'अगर',
    'toh': 'तो',
    'bhi': 'भी',
    'ko': 'को',
    'ka': 'का',
    'ki': 'की',
    'ke': 'के',
    'se': 'से',
    'ne': 'ने',
  };

  bool containsWord(String word) => _words.containsKey(word.toLowerCase());

  String? lookupWord(String word) => _words[word.toLowerCase()];

  String applyPhrases(String text) {
    var out = text;
    final sortedKeys = _phrases.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final phrase in sortedKeys) {
      out = out.replaceAll(
        RegExp('\\b${RegExp.escape(phrase)}\\b', caseSensitive: false),
        _phrases[phrase]!,
      );
    }
    return out;
  }

  static bool hasStrongHinglishLexicon(String text) {
    for (final m in RegExp(r'[a-zA-Z]+').allMatches(text)) {
      if (_strongHinglishTokens.contains(m.group(0)!.toLowerCase())) {
        return true;
      }
    }
    return false;
  }

  static const Set<String> _strongHinglishTokens = {
    'namaste', 'kal', 'aaj', 'parso', 'baje', 'subah', 'shaam', 'raat',
    'hai', 'hain', 'hoon', 'hun', 'kaise', 'kaisi', 'kya', 'kyun', 'kyon',
    'kab', 'kahan', 'theek', 'thik', 'accha', 'achha', 'haan', 'nahi',
    'nahin', 'abhi', 'bahut', 'thoda', 'batao', 'bolo', 'karo', 'raha',
    'rahi', 'rahe', 'chahiye', 'shukriya', 'yaar', 'bhai', 'dost', 'madad',
    'mujhe', 'aapse', 'aapka', 'aapki', 'kuch',
  };
}
