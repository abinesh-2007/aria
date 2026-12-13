/// Maintainable offline pronunciation dictionary for Tamil, Tanglish, and
/// frequent ARIA English loanwords.
///
/// Kept independent from Flutter UI widgets and Gemma system prompts so it can
/// be unit-tested, extended, and verified directly against Indic Tiny Tamil TTS.
library;

class TamilPronunciationDictionary {
  final Map<String, String> _phrases;
  final Map<String, String> _words;
  final Map<String, String> _suffixes;

  const TamilPronunciationDictionary({
    Map<String, String>? customPhrases,
    Map<String, String>? customWords,
  }) : _phrases = customPhrases ?? defaultPhrases,
       _words = customWords ?? defaultWords,
       _suffixes = defaultTamilSuffixes;

  /// Creates an extended copy by merging additional phrase/word overrides.
  TamilPronunciationDictionary extend({
    Map<String, String>? phrases,
    Map<String, String>? words,
  }) {
    return TamilPronunciationDictionary(
      customPhrases: {..._phrases, if (phrases != null) ...phrases},
      customWords: {..._words, if (words != null) ...words},
    );
  }

  /// Multi-word English / Tanglish phrases mapped before single-word lookup.
  static const Map<String, String> defaultPhrases = {
    'good morning': 'குட் மார்னிங்',
    'good afternoon': 'குட் ஆஃப்டர்நூன்',
    'good evening': 'குட் ஈவினிங்',
    'good night': 'குட் நைட்',
    'thank you': 'தேங்க் யூ',
    'no problem': 'நோ ப்ராப்ளம்',
    'take care': 'டேக் கேர்',
    'how are you': 'ஹவ் ஆர் யூ',
    'see you': 'சீ யூ',
    'one minute': 'ஒரு நிமிஷம்',
    'just a second': 'ஒரு செகண்ட்',
    'a p i': 'ஏ பி ஐ',
    's d k': 'எஸ் டி கே',
    'u i': 'யு ஐ',
    'p c m': 'பி சி எம்',
  };

  /// Frequent ARIA English loanwords, Romanized Tamil words, and variants.
  static const Map<String, String> defaultWords = {
    // --- ARIA & Tech Terms (Task 3) ---
    'aria': 'ஆரியா',
    'bluetooth': 'ப்ளூடூத்',
    'wifi': 'வைஃபை',
    'wi-fi': 'வைஃபை',
    'whatsapp': 'வாட்ஸ்அப்',
    'google': 'கூகுள்',
    'youtube': 'யூடியூப்',
    'alarm': 'அலாரம்',
    'timer': 'டைமர்',
    'message': 'மெசேஜ்',
    'messages': 'மெசேஜஸ்',
    'call': 'கால்',
    'battery': 'பேட்டரி',
    'charging': 'சார்ஜிங்',
    'charge': 'சார்ஜ்',
    'meeting': 'மீட்டிங்',
    'meetings': 'மீட்டிங்ஸ்',
    'reminder': 'ரிமைண்டர்',
    'reminders': 'ரிமைண்டர்ஸ்',
    'location': 'லொகேஷன்',
    'internet': 'இன்டர்நெட்',

    // --- Common English Loanwords in Tanglish ---
    'morning': 'மார்னிங்',
    'afternoon': 'ஆஃப்டர்நூன்',
    'evening': 'ஈவினிங்',
    'night': 'நைட்',
    'today': 'டுடே',
    'tomorrow': 'நாளைக்கு',
    'phone': 'ஃபோன்',
    'mobile': 'மொபைல்',
    'screen': 'ஸ்கிரீன்',
    'app': 'ஆப்',
    'update': 'அப்டேட்',
    'download': 'டவுன்லோட்',
    'network': 'நெட்வொர்க்',
    'signal': 'சிக்னல்',
    'camera': 'கேமரா',
    'speaker': 'ஸ்பீக்கர்',
    'mic': 'மைக்',
    'audio': 'ஆடியோ',
    'video': 'வீடியோ',
    'photo': 'ஃபோட்டோ',
    'file': 'ஃபைல்',
    'password': 'பாஸ்வேர்ட்',
    'settings': 'செட்டிங்ஸ்',
    'setting': 'செட்டிங்',
    'notification': 'நோட்டிஃபிகேஷன்',
    'email': 'இமெயில்',
    'gmail': 'ஜிமெயில்',
    'map': 'மேப்',
    'maps': 'மேப்ஸ்',
    'office': 'ஆபீஸ்',
    'home': 'ஹோம்',
    'bus': 'பஸ்',
    'train': 'ட்ரெயின்',
    'ticket': 'டிக்கெட்',
    'music': 'மியூசிக்',
    'song': 'சாங்',
    'weather': 'வெதர்',
    'news': 'நியூஸ்',
    'sorry': 'சாரி',
    'thanks': 'தேங்க்ஸ்',
    'please': 'ப்ளீஸ்',
    'ok': 'ஓகே',
    'okay': 'ஓகே',
    'hello': 'ஹலோ',
    'hi': 'ஹாய்',
    'bye': 'பை',
    'bro': 'ப்ரோ',
    'friend': 'ஃப்ரெண்ட்',
    'sir': 'சார்',
    'madam': 'மேடம்',
    'check': 'செக்',
    'open': 'ஓபன்',
    'close': 'க்ளோஸ்',
    'start': 'ஸ்டார்ட்',
    'stop': 'ஸ்டாப்',
    'set': 'செட்',
    'cancel': 'கேன்சல்',
    'wait': 'வெயிட்',
    'ready': 'ரெடி',
    'done': 'டன்',
    'problem': 'ப்ராப்ளம்',
    'help': 'ஹெல்ப்',
    'time': 'டைம்',
    'super': 'சூப்பர்',
    'cool': 'கூல்',
    'nice': 'நைஸ்',
    'rest': 'ரெஸ்ட்',

    // --- Acronyms, Tech & Proper Names (P8.5.0) ---
    'ai': 'ஏ ஐ',
    'api': 'ஏ பி ஐ',
    'otp': 'ஓ டி பி',
    'usb': 'யு எஸ் பி',
    'pin': 'பின்',
    'pdf': 'பி டி எஃப்',
    'url': 'யு ஆர் எல்',
    'cpu': 'சி பி யு',
    'gpu': 'ஜி பி யு',
    'ram': 'ரேம்',
    'ui': 'யு ஐ',
    'tts': 'டி டி எஸ்',
    'stt': 'எஸ் டி டி',
    'apk': 'ஏ பி கே',
    'gps': 'ஜி பி எஸ்',
    'sms': 'எஸ் எம் எஸ்',
    'sim': 'சிம்',
    'id': 'ஐ டி',
    'flutter': 'ஃப்ளட்டர்',
    'android': 'ஆண்ட்ராய்டு',
    'gemma': 'ஜெம்மா',
    'whisper': 'விஸ்பர்',
    'litert': 'லைட் ஆர் டி',
    'gemini': 'ஜெமினி',
    'search': 'சர்ச்',
    'calendar': 'காலண்டர்',
    'karthik': 'கார்த்திக்',
    'arjun': 'அர்ஜுன்',
    'priya': 'ப்ரியா',
    'ramesh': 'ரமேஷ்',
    'suresh': 'சுரேஷ்',
    'anita': 'அனிதா',

    // --- Common Romanized Tamil + Variants (Task 3) ---
    'vanakkam': 'வணக்கம்',
    'vankkam': 'வணக்கம்',
    'seri': 'சரி',
    'sari': 'சரி',
    'naan': 'நான்',
    'nan': 'நான்',
    'nee': 'நீ',
    'neenga': 'நீங்க',
    'neengal': 'நீங்கள்',
    'enna': 'என்ன',
    'ena': 'என்ன',
    'epdi': 'எப்படி',
    'eppadi': 'எப்படி',
    'epadi': 'எப்படி',
    'irukka': 'இருக்க',
    'irukkaa': 'இருக்கா',
    'irukken': 'இருக்கேன்',
    'iruken': 'இருக்கேன்',
    'irukku': 'இருக்கு',
    'iruku': 'இருக்கு',
    'irukinga': 'இருக்கீங்க',
    'irukkinga': 'இருக்கீங்க',
    'irukeenga': 'இருக்கீங்க',
    'irukom': 'இருக்கோம்',
    'irukkom': 'இருக்கோம்',
    'naalaikku': 'நாளைக்கு',
    'naalaiku': 'நாளைக்கு',
    'nalaikku': 'நாளைக்கு',
    'nalaiku': 'நாளைக்கு',
    'innaiku': 'இன்னைக்கு',
    'innaikku': 'இன்னைக்கு',
    'inniku': 'இன்னைக்கு',
    'iniku': 'இன்னைக்கு',
    'romba': 'ரொம்ப',
    'konjam': 'கொஞ்சம்',
    'koncham': 'கொஞ்சம்',
    'sollu': 'சொல்லு',
    'sollunga': 'சொல்லுங்க',
    'pannuren': 'பண்ணுறேன்',
    'panren': 'பண்றேன்',
    'pannren': 'பண்றேன்',
    'panra': 'பண்ற',
    'pannra': 'பண்ற',
    'pannunga': 'பண்ணுங்க',
    'panunga': 'பண்ணுங்க',
    'venum': 'வேணும்',
    'venuma': 'வேணுமா',
    'vendaam': 'வேண்டாம்',
    'vendam': 'வேண்டாம்',
    'venam': 'வேணாம்',
    'nalla': 'நல்லா',
    'nallaa': 'நல்லா',
    'ama': 'ஆமா',
    'aama': 'ஆமா',
    'aamaa': 'ஆமா',
    'illa': 'இல்ல',
    'illai': 'இல்லை',
    'illae': 'இல்ல',
    'ille': 'இல்ல',
    'kooda': 'கூட',
    'paaru': 'பாரு',
    'paarunga': 'பாருங்க',
    'kelu': 'கேளு',
    'kelunga': 'கேளுங்க',
    'inga': 'இங்க',
    'inge': 'இங்க',
    'anga': 'அங்க',
    'ange': 'அங்க',
    'enga': 'எங்க',
    'enge': 'எங்க',
    'eppo': 'எப்போ',
    'eppothu': 'எப்போது',
    'yen': 'ஏன்',
    'yaen': 'ஏன்',
    'yaar': 'யார்',
    'yaaru': 'யாரு',
    'nandri': 'நன்றி',
    'vaanga': 'வாங்க',
    'vanga': 'வாங்க',
    'ponga': 'போங்க',
    'podu': 'போடு',
    'edu': 'எடு',
    'edunga': 'எடுங்க',
    'da': 'டா',
    'di': 'டி',
    'machan': 'மச்சான்',
    'machi': 'மச்சி',
    'thambi': 'தம்பி',
    'anna': 'அண்ணா',
    'akka': 'அக்கா',
    'amma': 'அம்மா',
    'appa': 'அப்பா',
    'enakku': 'எனக்கு',
    'enaku': 'எனக்கு',
    'unakku': 'உனக்கு',
    'unaku': 'உனக்கு',
    'avan': 'அவன்',
    'aval': 'அவள்',
    'avanga': 'அவங்க',
    'idhu': 'இது',
    'ithu': 'இது',
    'adhu': 'அது',
    'athu': 'அது',
    'kandippa': 'கண்டிப்பா',
    'paravailla': 'பரவாயில்ல',
    'paravala': 'பரவாயில்ல',
    'theriyum': 'தெரியும்',
    'theriyala': 'தெரியல',
    'puriyuthu': 'புரியுது',
    'puriyala': 'புரியல',
    'mudiyum': 'முடியும்',
    'mudiyala': 'முடியல',
    'mudiyadhu': 'முடியாது',
    'mudiyathu': 'முடியாது',
    'poren': 'போறேன்',
    'pogiren': 'போகிறேன்',
    'vandhen': 'வந்தேன்',
    'vanthen': 'வந்தேன்',
    'vandhachu': 'வந்தாச்சு',
    'saaptingala': 'சாப்பிட்டீங்களா',
    'saaptiya': 'சாப்பிட்டியா',
    'thoongu': 'தூங்கு',
    'kalaila': 'காலையில',
    'madhiyam': 'மதியம்',
    'raathiri': 'ராத்திரி',
    'veedu': 'வீடு',
    'veetla': 'வீட்ல',
    'velai': 'வேலை',
    'ooru': 'ஊரு',
    'pesitu': 'பேசிட்டு',
    'chennai': 'சென்னை',
    'madurai': 'மதுரை',
    'coimbatore': 'கோயம்புத்தூர்',
    'trichy': 'திருச்சி',
    'tamil': 'தமிழ்',
    'tanglish': 'தங்கிலீஷ்',
    'english': 'இங்கிலீஷ்',
  };

  /// Common Tamil case suffixes attached to Romanized stems or English loanwords
  /// (e.g., `meeting-la`, `office-ku`, `battery-oda`).
  static const Map<String, String> defaultTamilSuffixes = {
    'kku': 'க்கு',
    'ku': 'க்கு',
    'la': 'ல',
    'le': 'ல',
    'oda': 'ஓட',
    'udaiya': 'உடைய',
    'um': 'உம்',
    'nu': 'னு',
    'aa': 'ஆ',
  };

  bool containsWord(String word) => _words.containsKey(word.toLowerCase());

  String? lookupPhrase(String phrase) => _phrases[phrase.toLowerCase()];

  String? lookupWord(String word) => _words[word.toLowerCase()];

  /// Looks up [word], or `<stem>-<suffix>` (e.g., `meeting-ku` -> `மீட்டிங்குக்கு`).
  String? lookupWordOrInflected(String token) {
    final lower = token.toLowerCase();
    final direct = _words[lower];
    if (direct != null) return direct;

    // Handle hyphenated case suffix: e.g. `meeting-la`, `office-ku`
    final hyphenIdx = lower.indexOf('-');
    if (hyphenIdx > 0 && hyphenIdx < lower.length - 1) {
      final stem = lower.substring(0, hyphenIdx);
      final suffix = lower.substring(hyphenIdx + 1);
      final tamilStem = _words[stem];
      final tamilSuffix = _suffixes[suffix];
      if (tamilStem != null && tamilSuffix != null) {
        return '$tamilStem$tamilSuffix';
      }
    }
    return null;
  }

  /// Replaces multi-word phrases first (longest-first).
  String applyPhrases(String text) {
    var out = text;
    final sortedKeys = _phrases.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final phrase in sortedKeys) {
      final replacement = _phrases[phrase]!;
      out = out.replaceAll(
        RegExp('\\b${RegExp.escape(phrase)}\\b', caseSensitive: false),
        replacement,
      );
    }
    return out;
  }

  /// Counts how many tokens in [text] match Tamil-specific Tanglish words
  /// (excluding general English loanwords so pure English isn't misclassified).
  static bool hasStrongTanglishLexicon(String text) {
    final tokens = RegExp(r"[a-zA-Z]+").allMatches(text);
    for (final m in tokens) {
      final w = m.group(0)!.toLowerCase();
      if (_strongTanglishTokens.contains(w)) return true;
    }
    return false;
  }

  static const Set<String> _strongTanglishTokens = {
    'vanakkam', 'vankkam', 'seri', 'sari', 'naan', 'nee', 'neenga', 'enna',
    'epdi', 'eppadi', 'epadi', 'irukka', 'irukkaa', 'irukken', 'iruken',
    'irukku', 'iruku', 'irukinga', 'irukkinga', 'irukeenga', 'irukom',
    'naalaikku', 'naalaiku', 'nalaikku', 'nalaiku', 'innaiku', 'innaikku',
    'inniku', 'romba', 'konjam', 'koncham', 'sollu', 'sollunga', 'pannuren',
    'panren', 'pannren', 'panra', 'pannra', 'pannunga', 'venum', 'venuma',
    'vendaam', 'vendam', 'venam', 'nalla', 'nallaa', 'aama', 'aamaa', 'illa',
    'illai', 'illae', 'kooda', 'paaru', 'kelu', 'inga', 'anga', 'enga',
    'eppo', 'yaaru', 'nandri', 'vaanga', 'ponga', 'enakku', 'enaku',
    'unakku', 'unaku', 'idhu', 'ithu', 'adhu', 'athu', 'theriyum', 'theriyala',
    'puriyuthu', 'puriyala', 'mudiyum', 'mudiyala', 'mudiyadhu', 'poren',
    'vandhen', 'saaptingala', 'saaptiya', 'kalaila', 'veetla', 'pesitu',
  };
}
