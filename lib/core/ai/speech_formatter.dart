import 'language_style_detector.dart';

/// Fine-grained language classification for speech formatting decisions.
enum SpeechFormattedLanguage {
  pureTamil,
  pureEnglish,
  romanizedTamil,
  tanglish,
  hindi,
  hinglish,
  mixedScript,
  unknown,
}

/// Status of Romanized Tamil to Tamil-script speech conversion.
enum SpeechConversionStatus {
  unchanged,
  converted,
  partiallyConverted,
  fallback,
}

/// Dual-representation container for an AI response:
/// - [displayText]: exact original response shown in the chat UI.
/// - [speechText]: speech-optimized representation sent to the TTS engine.
class FormattedAiResponse {
  final String originalText;
  final String displayText;
  final String speechText;
  final SpeechFormattedLanguage detectedLanguage;
  final SpeechConversionStatus conversionStatus;

  const FormattedAiResponse({
    required this.originalText,
    required this.displayText,
    required this.speechText,
    required this.detectedLanguage,
    required this.conversionStatus,
  });
}

/// Lightweight, offline, deterministic formatter that prepares Gemma responses
/// for natural TTS pronunciation without altering the displayed text,
/// personality, or conversation history.
class MultilingualSpeechFormatter {
  final LanguageStyleDetector _languageDetector;

  const MultilingualSpeechFormatter({
    LanguageStyleDetector languageDetector = const LanguageStyleDetector(),
  }) : _languageDetector = languageDetector;

  static final RegExp _tamilScriptRegex = RegExp(r'[\u0B80-\u0BFF]');
  static final RegExp _devanagariRegex = RegExp(r'[\u0900-\u097F]');
  static final RegExp _latinLetterRegex = RegExp(r'[A-Za-z]');
  static final RegExp _digitsRegex = RegExp(r'\d');

  // Matches fenced code blocks, inline code, URLs, or word tokens (alphanumeric + apostrophe)
  // while leaving surrounding punctuation, whitespace, emojis, and Indic scripts intact.
  static final RegExp _segmentRegex = RegExp(
    r"```[\s\S]*?```|`[^`]+`|https?://\S+|[A-Za-z0-9_]+(?:'[A-Za-z0-9_]+)*",
  );

  /// Curated Romanized Tamil -> Tamil script dictionary covering common
  /// conversational words, colloquialisms, pronouns, verbs, and spelling variants.
  static const Map<String, String> _romanTamilDictionary = {
    // Pronouns & addressing
    'naan': 'நான்',
    'naa': 'நான்',
    'nan': 'நான்',
    'ennaku': 'எனக்கு',
    'enakku': 'எனக்கு',
    'enaku': 'எனக்கு',
    'enna': 'என்ன',
    'yenna': 'என்ன',
    'ennoda': 'என்னோட',
    'enoda': 'என்னோட',
    'ennai': 'என்னை',
    'ennaala': 'என்னால',
    'nee': 'நீ',
    'ni': 'நீ',
    'unna': 'உன்ன',
    'una': 'உன்ன',
    'unakku': 'உனக்கு',
    'unaku': 'உனக்கு',
    'unnoda': 'உன்னோட',
    'unoda': 'உன்னோட',
    'neenga': 'நீங்க',
    'ninga': 'நீங்க',
    'ungalukku': 'உங்களுக்கு',
    'ungaluku': 'உங்களுக்கு',
    'namma': 'நம்ம',
    'naama': 'நாம',
    'namakku': 'நமக்கு',
    'nammaku': 'நமக்கு',
    'avan': 'அவன்',
    'aval': 'அவள்',
    'avanga': 'அவங்க',
    'ivanga': 'இவங்க',
    'avanukku': 'அவனுக்கு',
    'avalukku': 'அவளுக்கு',
    'da': 'டா',
    'daa': 'டா',
    'di': 'டி',
    'dii': 'டி',
    'machi': 'மச்சி',
    'machan': 'மச்சான்',
    'machaan': 'மச்சான்',
    'macha': 'மச்சா',
    'mapla': 'மாப்ள',
    'mappillai': 'மாப்பிள்ளை',
    'nanba': 'நண்பா',
    'nanban': 'நண்பன்',
    'nanbi': 'நண்பி',
    'thambi': 'தம்பி',
    'anna': 'அண்ணா',
    'akka': 'அக்கா',
    'thangachi': 'தங்கச்சி',
    'amma': 'அம்மா',
    'appa': 'அப்பா',
    'pa': 'பா',
    'ma': 'மா',
    'loosu': 'லூசு',

    // Core verbs & auxiliaries (with common colloquial spelling variations)
    'iruken': 'இருக்கேன்',
    'irukken': 'இருக்கேன்',
    'irukaen': 'இருக்கேன்',
    'irukkaen': 'இருக்கேன்',
    'irukku': 'இருக்கு',
    'iruku': 'இருக்கு',
    'iruka': 'இருக்கா',
    'irukka': 'இருக்கா',
    'irukinga': 'இருக்கீங்க',
    'irukkinga': 'இருக்கீங்க',
    'irukeenga': 'இருக்கீங்க',
    'irundhen': 'இருந்தேன்',
    'irundhaen': 'இருந்தேன்',
    'irundhuchu': 'இருந்துச்சு',
    'irundhadhu': 'இருந்தது',
    'irundha': 'இருந்தா',
    'irukalam': 'இருக்கலாம்',
    'irundhalum': 'இருந்தாலும்',
    'panra': 'பண்ற',
    'pandra': 'பண்ற',
    'panriya': 'பண்றியா',
    'pandriya': 'பண்றியா',
    'pannura': 'பண்ணுற',
    'pannu': 'பண்ணு',
    'panu': 'பண்ணு',
    'pannunga': 'பண்ணுங்க',
    'panniten': 'பண்ணிட்டேன்',
    'paniten': 'பண்ணிட்டேன்',
    'pannittaen': 'பண்ணிட்டேன்',
    'pannitiya': 'பண்ணிட்டியா',
    'pannittiya': 'பண்ணிட்டியா',
    'panitiya': 'பண்ணிட்டியா',
    'pannalam': 'பண்ணலாம்',
    'panlam': 'பண்ணலாம்',
    'pannava': 'பண்ணவா',
    'panren': 'பண்றேன்',
    'pannuren': 'பண்ணுறேன்',
    'poitiya': 'போயிட்டியா',
    'poyitiya': 'போயிட்டியா',
    'poittiya': 'போயிட்டியா',
    'poiten': 'போயிட்டேன்',
    'poitu': 'போயிட்டு',
    'poyachu': 'போயாச்சு',
    'pogalam': 'போகலாம்',
    'poriya': 'போறியா',
    'poren': 'போறேன்',
    'poga': 'போக',
    'poda': 'போடா',
    'podi': 'போடி',
    'ponga': 'போங்க',
    'saaptiya': 'சாப்பிட்டியா',
    'saptiya': 'சாப்பிட்டியா',
    'saaptingala': 'சாப்பிட்டீங்களா',
    'saapten': 'சாப்பிட்டேன்',
    'sapten': 'சாப்பிட்டேன்',
    'saapdu': 'சாப்பிடு',
    'saapadu': 'சாப்பாடு',
    'varen': 'வரேன்',
    'varaen': 'வரேன்',
    'varren': 'வர்றேன்',
    'varriya': 'வர்றியா',
    'vandhen': 'வந்தேன்',
    'vandha': 'வந்தா',
    'vandhachu': 'வந்தாச்சு',
    'vaanga': 'வாங்க',
    'vanga': 'வாங்க',
    'vaa': 'வா',
    'sollu': 'சொல்லு',
    'sollunga': 'சொல்லுங்க',
    'solluren': 'சொல்லுறேன்',
    'solren': 'சொல்றேன்',
    'solra': 'சொல்ற',
    'solli': 'சொல்லி',
    'solluriya': 'சொல்லுறியா',
    'sonnen': 'சொன்னேன்',
    'sonna': 'சொன்னா',
    'sonnanga': 'சொன்னாங்க',
    'pesu': 'பேசு',
    'pesa': 'பேச',
    'pesalam': 'பேசலாம்',
    'pesalama': 'பேசலாமா',
    'pesitu': 'பேசிட்டு',
    'pesuren': 'பேசுறேன்',
    'paaru': 'பாரு',
    'paru': 'பாரு',
    'paathu': 'பாத்து',
    'paarthen': 'பார்த்தேன்',
    'paakala': 'பாக்கல',
    'kelu': 'கேளு',
    'kaelu': 'கேளு',
    'ketten': 'கேட்டேன்',
    'kekkala': 'கேக்கல',
    'theriyum': 'தெரியும்',
    'theriyala': 'தெரியல',
    'therila': 'தெரியல',
    'theriyadhu': 'தெரியாது',
    'puriyudhu': 'புரியுது',
    'puriyala': 'புரியல',
    'purila': 'புரியல',
    'mudiyum': 'முடியும்',
    'mudiyala': 'முடியல',
    'mudiyadhu': 'முடியாது',
    'mudichiten': 'முடிச்சிட்டேன்',
    'mudinjiduchu': 'முடிஞ்சிடுச்சு',
    'aachu': 'ஆச்சு',
    'aayiduchu': 'ஆயிடுச்சு',
    'aagum': 'ஆகும்',
    'aagadhu': 'ஆகாது',
    'venum': 'வேணும்',
    'venuma': 'வேணுமா',
    'vendaam': 'வேண்டாம்',
    'vendam': 'வேண்டாம்',
    'venam': 'வேணாம்',
    'podhum': 'போதும்',
    'pothum': 'போதும்',
    'summa': 'சும்மா',
    'apdiya': 'அப்படியா',
    'apram': 'அப்புறம்',
    'edu': 'எடு',
    'eduthuko': 'எடுத்துக்கோ',
    'kudu': 'குடு',
    'kudunga': 'குடுங்க',
    'vachiko': 'வச்சுக்கோ',
    'vachiruken': 'வச்சிருக்கேன்',
    'pudichirukku': 'புடிச்சிருக்கு',
    'pidichirukku': 'பிடிச்சிருக்கு',
    'padikiren': 'படிக்கிறேன்',
    'padichu': 'படிச்சு',
    'padichitiya': 'படிச்சிட்டியா',
    'ezhudhu': 'எழுது',
    'thoongu': 'தூங்கு',
    'thoongitiya': 'தூங்கிட்டியா',
    'thoonguren': 'தூங்குறேன்',

    // Time, place, question words & connectors
    'innaiku': 'இன்னைக்கு',
    'iniku': 'இன்னைக்கு',
    'innaikki': 'இன்னைக்கி',
    'inniku': 'இன்னிக்கு',
    'naalaiku': 'நாளைக்கு',
    'nalaiku': 'நாளைக்கு',
    'nethu': 'நேத்து',
    'ippo': 'இப்போ',
    'ippothu': 'இப்போது',
    'appo': 'அப்போ',
    'eppo': 'எப்போ',
    'eppothu': 'எப்போது',
    'inga': 'இங்க',
    'inge': 'இங்கே',
    'anga': 'அங்க',
    'ange': 'அங்கே',
    'enga': 'எங்க',
    'enge': 'எங்கே',
    'epdi': 'எப்படி',
    'eppadi': 'எப்படி',
    'yaaru': 'யாரு',
    'yaru': 'யாரு',
    'yaar': 'யார்',
    'ethuku': 'எதுக்கு',
    'edhukku': 'எதுக்கு',
    'edhuku': 'எதுக்கு',
    'evlo': 'எவ்ளோ',
    'adhu': 'அது',
    'idhu': 'இது',
    'adhula': 'அதுல',
    'idhula': 'இதுல',
    'adhunala': 'அதுனால',
    'idhellam': 'இதெல்லாம்',
    'adhellam': 'அதெல்லாம்',
    'indha': 'இந்த',
    'andha': 'அந்த',
    'endha': 'எந்த',
    'edhavadhu': 'எதாவது',
    'ellam': 'எல்லாம்',
    'ellaam': 'எல்லாம்',
    'kooda': 'கூட',
    'kitta': 'கிட்ட',
    'kavalapadadha': 'கவலைப்படாத',
    'kavala': 'கவலை',

    // Adjectives, adverbs, responses & particles
    'romba': 'ரொம்ப',
    'rumba': 'ரொம்ப',
    'konjam': 'கொஞ்சம்',
    'nalla': 'நல்லா',
    'nallaa': 'நல்லா',
    'nalladhu': 'நல்லது',
    'semma': 'செம்ம',
    'sema': 'செம',
    'aama': 'ஆமா',
    'ama': 'ஆமா',
    'aamaa': 'ஆமா',
    'illa': 'இல்ல',
    'illai': 'இல்லை',
    'seri': 'சரி',
    'sari': 'சரி',
    'aiyo': 'அய்யோ',
    'aiyoo': 'அய்யோ',
    'kandippa': 'கண்டிப்பா',
    'nichayam': 'நிச்சயம்',
    'paravala': 'பரவால்ல',
    'paravailla': 'பரவாயில்ல',
    'sandhosham': 'சந்தோஷம்',
    'kashtam': 'கஷ்டம்',
    'kovam': 'கோவம்',
    'azhagu': 'அழகு',
    'periya': 'பெரிய',
    'chinna': 'சின்ன',
    'puthu': 'புது',
    'pazhaya': 'பழைய',
    'innum': 'இன்னும்',
    'oru': 'ஒரு',
    'rendu': 'ரெண்டு',
    'moonu': 'மூணு',
    'naalu': 'நாலு',
    'anju': 'அஞ்சு',
    'aaru': 'ஆறு',
    'thaan': 'தான்',
    'dhaan': 'தான்',
    'than': 'தான்',
    'dhan': 'தான்',
    'mattum': 'மட்டும்',
    'aana': 'ஆனா',
    'la': 'ல',
    'ah': 'ஆ',
    'nu': 'னு',
    'lam': 'லாம்',
    'laam': 'லாம்',
    'vanakkam': 'வணக்கம்',
    'nandri': 'நன்றி',
    'thirukkural': 'திருக்குறள்',
    'thirukural': 'திருக்குறள்',
    'kural': 'குறள்',
    'thamizh': 'தமிழ்',
    'tamil': 'தமிழ்',
    'veedu': 'வீடு',
    'veetla': 'வீட்ல',
    'velai': 'வேலை',
    'velaila': 'வேலைல',
    'thanni': 'தண்ணி',
    'padam': 'படம்',
    'paatu': 'பாட்டு',
    'paattu': 'பாட்டு',
    'kadhai': 'கதை',
    'kavidhai': 'கவிதை',
    'kavithai': 'கவிதை',
    'uyir': 'உயிர்',
    'anbu': 'அன்பு',
    'natpu': 'நட்பு',
    'pasanga': 'பசங்க',
    'ponnunga': 'பொண்ணுங்க',
    'payyan': 'பையன்',
    'ponnu': 'பொண்ணு',
    'vaazhththukkal': 'வாழ்த்துக்கள்',
  };

  /// Common English words, technical terms, and brand names that must NEVER be
  /// transliterated even when appearing inside Tanglish sentences.
  static const Set<String> _preservedEnglishAndTechTerms = {
    'flutter',
    'android',
    'python',
    'github',
    'esp32',
    'gemma',
    'ai',
    'api',
    'sdk',
    'ui',
    'ux',
    'ram',
    'cpu',
    'gpu',
    'npu',
    'tts',
    'stt',
    'litert',
    'riverpod',
    'dart',
    'kotlin',
    'java',
    'json',
    'http',
    'https',
    'url',
    'app',
    'code',
    'project',
    'college',
    'assignment',
    'complete',
    'hey',
    'hi',
    'hello',
    'bye',
    'ok',
    'okay',
    'yes',
    'no',
    'yeah',
    'yep',
    'nope',
    'super',
    'cool',
    'nice',
    'fine',
    'good',
    'great',
    'best',
    'sorry',
    'thanks',
    'thank',
    'you',
    'please',
    'welcome',
    'bro',
    'dude',
    'friend',
    'friends',
    'love',
    'like',
    'want',
    'need',
    'know',
    'think',
    'feel',
    'feeling',
    'tired',
    'bore',
    'bored',
    'rest',
    'try',
    'one',
    'charm',
    'pickup',
    'line',
    'work',
    'working',
    'works',
    'test',
    'testing',
    'bug',
    'fix',
    'server',
    'database',
    'model',
    'token',
    'tokens',
    'prompt',
    'memory',
    'wifi',
    'bluetooth',
    'ble',
    'robot',
    'hardware',
    'software',
    'firmware',
    'sensor',
    'embedded',
    'system',
    'linux',
    'windows',
    'git',
    'commit',
    'build',
    'apk',
    'debug',
    'release',
    'error',
    'warning',
    'update',
    'status',
    'active',
    'offline',
    'online',
    'local',
    'device',
    'phone',
    'screen',
    'button',
    'chat',
    'companion',
    'assistant',
    'aria',
    'movie',
    'song',
    'poem',
    'story',
    'joke',
    'fun',
    'time',
    'day',
    'today',
    'tomorrow',
    'yesterday',
    'morning',
    'night',
    'evening',
    'home',
    'life',
    'name',
    'help',
    'start',
    'stop',
    'done',
    'ready',
    'wait',
    'check',
    'note',
    'list',
    'state',
    'provider',
    'widget',
    'widgets',
    'class',
    'function',
    'method',
    'in',
    'on',
    'at',
    'to',
    'for',
    'of',
    'and',
    'or',
    'the',
    'a',
    'an',
    'is',
    'are',
    'was',
    'were',
    'be',
    'am',
    'do',
    'did',
    'does',
    'have',
    'has',
    'had',
    'will',
    'would',
    'can',
    'could',
    'should',
    'may',
    'might',
    'must',
    'this',
    'that',
    'these',
    'those',
    'it',
    'its',
    'he',
    'she',
    'we',
    'they',
    'them',
    'my',
    'your',
    'his',
    'her',
    'our',
    'their',
    'me',
    'us',
    'him',
    'what',
    'when',
    'where',
    'who',
    'why',
    'how',
    'which',
    'with',
    'from',
    'about',
    'into',
    'just',
    'only',
    'very',
    'more',
    'most',
    'some',
    'any',
    'all',
    'not',
    'but',
    'so',
    'if',
    'then',
    'than',
    'here',
    'there',
    'now',
    'up',
    'down',
    'out',
    'over',
    'also',
    'too',
    'really',
    'happy',
    'sad',
    'level',
    'office',
    'bus',
    'train',
    'coffee',
    'tea',
    'mass',
  };

  /// Format a completed Gemma response into both [displayText] and [speechText].
  ///
  /// Never throws; gracefully falls back to the original text if any error occurs.
  FormattedAiResponse formatResponse(
    String rawText, {
    ConversationLanguageStyle? hintStyle,
  }) {
    if (rawText.trim().isEmpty) {
      return FormattedAiResponse(
        originalText: rawText,
        displayText: rawText,
        speechText: rawText,
        detectedLanguage: SpeechFormattedLanguage.unknown,
        conversionStatus: SpeechConversionStatus.unchanged,
      );
    }

    try {
      final hasTamil = _tamilScriptRegex.hasMatch(rawText);
      final hasDevanagari = _devanagariRegex.hasMatch(rawText);
      final hasLatin = _latinLetterRegex.hasMatch(rawText);

      // Pure Tamil Unicode (no Latin words)
      if (hasTamil && !hasLatin && !hasDevanagari) {
        return FormattedAiResponse(
          originalText: rawText,
          displayText: rawText,
          speechText: cleanMarkdownForSpeech(rawText),
          detectedLanguage: SpeechFormattedLanguage.pureTamil,
          conversionStatus: SpeechConversionStatus.unchanged,
        );
      }

      // Pure Hindi Devanagari (no Latin words)
      if (hasDevanagari && !hasLatin && !hasTamil) {
        return FormattedAiResponse(
          originalText: rawText,
          displayText: rawText,
          speechText: cleanMarkdownForSpeech(rawText),
          detectedLanguage: SpeechFormattedLanguage.hindi,
          conversionStatus: SpeechConversionStatus.unchanged,
        );
      }

      // Mixed-script Devanagari + Latin -> preserve Hindi/Hinglish as-is
      if (hasDevanagari && hasLatin && !hasTamil) {
        return FormattedAiResponse(
          originalText: rawText,
          displayText: rawText,
          speechText: cleanMarkdownForSpeech(rawText),
          detectedLanguage: SpeechFormattedLanguage.hinglish,
          conversionStatus: SpeechConversionStatus.unchanged,
        );
      }

      // Detect conversational style via existing detector
      final detectedStyle = _languageDetector.detectStyle(rawText);

      // If detected as Hinglish (and not hinted as Tamil family) -> preserve Hinglish
      if (detectedStyle == ConversationLanguageStyle.hinglish &&
          !(hintStyle?.isTamilFamily ?? false)) {
        return FormattedAiResponse(
          originalText: rawText,
          displayText: rawText,
          speechText: cleanMarkdownForSpeech(rawText),
          detectedLanguage: SpeechFormattedLanguage.hinglish,
          conversionStatus: SpeechConversionStatus.unchanged,
        );
      }

      // Decide whether to attempt Romanized Tamil -> Tamil script conversion
      final shouldProcessTamil =
          hasTamil ||
          detectedStyle.isTamilFamily ||
          (hintStyle?.isTamilFamily ?? false) ||
          _hasConfidentRomanTamilTokens(rawText);

      if (!shouldProcessTamil) {
        final lang = hasLatin
            ? SpeechFormattedLanguage.pureEnglish
            : SpeechFormattedLanguage.unknown;
        return FormattedAiResponse(
          originalText: rawText,
          displayText: rawText,
          speechText: cleanMarkdownForSpeech(rawText),
          detectedLanguage: lang,
          conversionStatus: SpeechConversionStatus.unchanged,
        );
      }

      // Perform token-level Romanized Tamil conversion while preserving English,
      // technical terms, proper nouns, punctuation, numbers, emojis, and code.
      final conversion = _convertRomanizedTamilTokens(rawText);

      if (conversion.convertedCount == 0) {
        final lang = hasTamil
            ? SpeechFormattedLanguage.mixedScript
            : (hasLatin
                  ? SpeechFormattedLanguage.pureEnglish
                  : SpeechFormattedLanguage.unknown);
        return FormattedAiResponse(
          originalText: rawText,
          displayText: rawText,
          speechText: cleanMarkdownForSpeech(rawText),
          detectedLanguage: lang,
          conversionStatus: SpeechConversionStatus.unchanged,
        );
      }

      final SpeechFormattedLanguage finalLang;
      if (hasTamil) {
        finalLang = SpeechFormattedLanguage.mixedScript;
      } else if (conversion.preservedCount == 0) {
        finalLang = SpeechFormattedLanguage.romanizedTamil;
      } else {
        finalLang = SpeechFormattedLanguage.tanglish;
      }

      final status = conversion.preservedCount == 0
          ? SpeechConversionStatus.converted
          : SpeechConversionStatus.partiallyConverted;

      return FormattedAiResponse(
        originalText: rawText,
        displayText: rawText,
        speechText: cleanMarkdownForSpeech(conversion.resultText),
        detectedLanguage: finalLang,
        conversionStatus: status,
      );
    } catch (_) {
      return FormattedAiResponse(
        originalText: rawText,
        displayText: rawText,
        speechText: cleanMarkdownForSpeech(rawText),
        detectedLanguage: SpeechFormattedLanguage.unknown,
        conversionStatus: SpeechConversionStatus.fallback,
      );
    }
  }

  bool _hasConfidentRomanTamilTokens(String text) {
    var hits = 0;
    for (final match in _segmentRegex.allMatches(text)) {
      final token = match.group(0)!;
      if (_isSkippableSegment(token)) continue;
      final lower = token.toLowerCase();
      if (_preservedEnglishAndTechTerms.contains(lower)) continue;
      if (_romanTamilDictionary.containsKey(lower)) {
        hits++;
        if (hits >= 1 && lower.length >= 3) {
          return true;
        }
        if (hits >= 2) {
          return true;
        }
      }
    }
    return false;
  }

  bool _isSkippableSegment(String token) {
    if (token.startsWith('```') ||
        token.startsWith('`') ||
        token.startsWith('http://') ||
        token.startsWith('https://')) {
      return true;
    }
    if (token.contains("'") || token.contains('_')) {
      return true;
    }
    if (_digitsRegex.hasMatch(token)) {
      return true;
    }
    return false;
  }

  _ConversionResult _convertRomanizedTamilTokens(String text) {
    final buffer = StringBuffer();
    var lastEnd = 0;
    var convertedCount = 0;
    var preservedCount = 0;

    for (final match in _segmentRegex.allMatches(text)) {
      if (match.start > lastEnd) {
        buffer.write(text.substring(lastEnd, match.start));
      }

      final token = match.group(0)!;
      if (_isSkippableSegment(token)) {
        buffer.write(token);
        lastEnd = match.end;
        continue;
      }

      final replacement = _lookupConfidentTamil(token);
      if (replacement != null) {
        buffer.write(replacement);
        convertedCount++;
      } else {
        buffer.write(token);
        if (_latinLetterRegex.hasMatch(token)) {
          preservedCount++;
        }
      }

      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      buffer.write(text.substring(lastEnd));
    }

    return _ConversionResult(
      resultText: buffer.toString(),
      convertedCount: convertedCount,
      preservedCount: preservedCount,
    );
  }

  String? _lookupConfidentTamil(String token) {
    final lower = token.toLowerCase();

    // Never convert known English or technical terms
    if (_preservedEnglishAndTechTerms.contains(lower)) {
      return null;
    }

    // Preserve all-caps acronyms (e.g. AI, API, SDK, RAM) unless it's a known
    // uppercase Tamil shout of length >= 3 like NAAN, ENNA, Machi
    if (token.length >= 2 &&
        token == token.toUpperCase() &&
        !_romanTamilDictionary.containsKey(lower)) {
      return null;
    }

    // Preserve CamelCase / PascalCase identifiers (e.g. GitHub, LiteRT, ChatGPT)
    if (token.length >= 3 && _isMixedCamelOrPascalBrand(token)) {
      // Allow simple sentence-initial Capitalization (e.g. "Naan", "Innaiku")
      // while rejecting internal camelCase like "GitHub" or "YouTube"
      final rest = token.substring(1);
      if (rest != rest.toLowerCase() && rest != rest.toUpperCase()) {
        return null;
      }
    }

    return _romanTamilDictionary[lower];
  }

  bool _isMixedCamelOrPascalBrand(String token) {
    for (var i = 1; i < token.length; i++) {
      final code = token.codeUnitAt(i);
      if (code >= 65 && code <= 90) {
        return true;
      }
    }
    return false;
  }

  /// Prepares text for TTS by converting Markdown formatting, citations, raw URLs,
  /// and internal control markers into clean spoken prose while preserving meaning.
  static String cleanMarkdownForSpeech(String input) {
    if (input.trim().isEmpty) return input;

    // Fast path: if no markdown, citation, URL, or bracketed markers are present, return immediately
    if (!input.contains('|') &&
        !input.contains('#') &&
        !input.contains('*') &&
        !input.contains('```') &&
        !input.contains('~~') &&
        !input.contains('>') &&
        !input.contains('[') &&
        !input.contains('http://') &&
        !input.contains('https://')) {
      return input;
    }

    final lines = input.split('\n');
    final processedLines = <String>[];

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();

      // Table detection: line has '|' and next line is a delimiter row
      if (line.contains('|') && i + 1 < lines.length) {
        final nextLine = lines[i + 1].trim();
        if (_isTableDelimiter(nextLine)) {
          final headers = _extractTableCells(line);
          i += 2; // skip header and delimiter

          while (i < lines.length) {
            final rowLine = lines[i];
            final trimmedRow = rowLine.trim();
            if (trimmedRow.isEmpty ||
                !trimmedRow.contains('|') ||
                trimmedRow.startsWith('```')) {
              i--;
              break;
            }
            final cells = _extractTableCells(rowLine);
            if (cells.isNotEmpty) {
              if (headers.isNotEmpty && headers.length == cells.length) {
                final firstCell = _cleanInlineMarkdown(cells.first);
                final restCells = cells
                    .skip(1)
                    .map(_cleanInlineMarkdown)
                    .toList();
                if (restCells.isNotEmpty) {
                  processedLines.add('$firstCell: ${restCells.join(", ")}.');
                } else {
                  processedLines.add('$firstCell.');
                }
              } else {
                processedLines.add(
                  '${cells.map(_cleanInlineMarkdown).join(", ")}.',
                );
              }
            }
            i++;
          }
          continue;
        }
      }

      // Skip isolated delimiter lines
      if (_isTableDelimiter(trimmed)) {
        continue;
      }

      // Code block fences: ```dart or ``` -> skip fence
      if (trimmed.startsWith('```')) {
        continue;
      }

      var cleaned = line;

      // Headings: #, ##, ### at line start
      cleaned = cleaned.replaceFirst(RegExp(r'^\s*#{1,6}\s+'), '');

      // Blockquotes: > at line start
      cleaned = cleaned.replaceFirst(RegExp(r'^\s*>\s*'), '');

      // Bullet points: * , - , + , • at line start
      cleaned = cleaned.replaceFirst(RegExp(r'^\s*[\*\-\+•]\s+'), '');

      // Clean inline formatting (bold, italic, strikethrough)
      cleaned = _cleanInlineMarkdown(cleaned);

      processedLines.add(cleaned);
    }

    return processedLines.join('\n');
  }

  static String _cleanInlineMarkdown(String text) {
    var s = text;

    // Markdown images: ![alt](url) -> removed
    s = s.replaceAll(RegExp(r'!\[[^\]]*\]\([^\)]+\)'), '');

    // Markdown links: [Title](https://...) -> Title
    s = s.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^\)]+\)'),
      (m) => m.group(1)!,
    );

    // Strip raw URLs so TTS never reads web addresses aloud
    s = s.replaceAll(RegExp(r'https?://\S+'), '');

    // Strip internal control / search metadata / status labels
    s = s.replaceAll(
      RegExp(
        r'\[(?:Inference interrupted:[^\]]*|SEARCH EVIDENCE[^\]]*|END OF SEARCH EVIDENCE|Evidence truncated[^\]]*|Page\s+\d+)\]',
        caseSensitive: false,
      ),
      '',
    );

    // Strip inline citation identifiers like [1], [2], [1, 2]
    s = s.replaceAll(RegExp(r'\s*\[\d+(?:\s*,\s*\d+)*\]'), '');

    // Bold: **text** and __text__
    s = s.replaceAllMapped(
      RegExp(r'\*\*([^\s*](?:[^*\n]*[^\s*])?)\*\*'),
      (m) => m.group(1)!,
    );
    s = s.replaceAllMapped(
      RegExp(r'__([^\s_](?:[^_\n]*[^\s_])?)__'),
      (m) => m.group(1)!,
    );

    // Italic: *text* and _text_ (only when bordering non-space)
    s = s.replaceAllMapped(
      RegExp(r'(?<!\*)\*([^\s*](?:[^*\n]*[^\s*])?)\*(?!\*)'),
      (m) => m.group(1)!,
    );
    s = s.replaceAllMapped(
      RegExp(r'(?<!_)_([^\s_](?:[^_\n]*[^\s_])?)_(?!_)'),
      (m) => m.group(1)!,
    );

    // Strikethrough: ~~text~~
    s = s.replaceAllMapped(
      RegExp(r'~~([^\s~](?:[^~\n]*[^\s~])?)~~'),
      (m) => m.group(1)!,
    );

    // Normalize extra horizontal whitespace and stray space before punctuation
    s = s.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
    s = s.replaceAll(RegExp(r' +([.,!?;:])'), r'$1');

    return s.trimRight();
  }

  static List<String> _extractTableCells(String row) {
    var trimmed = row.trim();
    if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
    if (trimmed.endsWith('|')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed
        .split('|')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
  }

  static bool _isTableDelimiter(String line) {
    var trimmed = line.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
    if (trimmed.endsWith('|')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    final cells = trimmed.split('|').map((c) => c.trim()).toList();
    if (cells.isEmpty) return false;
    return cells.every((c) => c.isNotEmpty && RegExp(r'^:?-+:?$').hasMatch(c));
  }
}

class _ConversionResult {
  final String resultText;
  final int convertedCount;
  final int preservedCount;

  const _ConversionResult({
    required this.resultText,
    required this.convertedCount,
    required this.preservedCount,
  });
}
