import '../../shared/models/chat_message.dart';
import 'ai_mode.dart';

/// Supported conversational language and dialect styles for Aria.
enum ConversationLanguageStyle {
  /// Tamil written using English letters / Latin script, mixed with English words.
  /// HIGHEST PRIORITY in Aria.
  tanglish('Tanglish', 'Tamil written in English letters / mixed with English'),

  /// Native Tamil script (தமிழ்).
  tamilScript('Tamil', 'Native Tamil script (தமிழ்)'),

  /// Hindi written using English letters / Latin script, mixed with English words.
  hinglish('Hinglish', 'Hindi written in English letters / mixed with English'),

  /// Native Hindi Devanagari script (हिन्दी).
  hindiScript('Hindi', 'Native Devanagari script (हिन्दी)'),

  /// Standard English.
  english('English', 'Standard conversational English');

  final String displayName;
  final String description;

  const ConversationLanguageStyle(this.displayName, this.description);

  bool get isTamilFamily =>
      this == ConversationLanguageStyle.tanglish ||
      this == ConversationLanguageStyle.tamilScript;

  bool get isHindiFamily =>
      this == ConversationLanguageStyle.hinglish ||
      this == ConversationLanguageStyle.hindiScript;
}

/// Container for dynamic language adaptation directives injected per-turn into inference prompts.
class LanguageAdaptationGuidance {
  final ConversationLanguageStyle style;
  final String promptGuidance;
  final String shortDirective;

  const LanguageAdaptationGuidance({
    required this.style,
    required this.promptGuidance,
    required this.shortDirective,
  });
}

/// High-performance, offline, pure-Dart conversational language and dialect detector.
///
/// Implements a strict 4-level language priority architecture:
/// 1. Explicit language instruction in the current user message (e.g. "in tamil", "tamil la sollu", "speak in english").
/// 2. Script or lexical markers detected in the current user message (Tamil Unicode, Devanagari Unicode, Tanglish/Hinglish).
/// 3. Established language preference from recent conversation context (for short continuations like "tell", "continue", "yes").
/// 4. Default language behavior.
class LanguageStyleDetector {
  const LanguageStyleDetector();

  // Regex patterns for Indic Unicode script blocks
  static final RegExp _tamilScriptRegex = RegExp(r'[\u0B80-\u0BFF]');
  static final RegExp _devanagariScriptRegex = RegExp(r'[\u0900-\u097F]');

  // Clean alphanumeric tokenization
  static final RegExp _wordTokenRegex = RegExp(r"[a-zA-Z0-9']+");

  // Continuation keywords representing requests to fulfill or extend pending context
  static const Set<String> _continuationKeywords = {
    'tell',
    'sollu',
    'solla',
    'sollunga',
    'batao',
    'bolo',
    'continue',
    'yes',
    'yeah',
    'yep',
    'more',
    'go on',
    'next',
    'proceed',
    'innum sollu',
    'aur batao',
    'aama',
    'haan',
    'ha',
    'please tell',
    'just tell',
    'tell me',
  };

  // Normalized short-word acknowledgments that should inherit preceding conversation style
  static const Set<String> _neutralContinuations = {
    'ok',
    'okay',
    'okies',
    'k',
    'kk',
    'yes',
    'yeah',
    'yep',
    'super',
    'cool',
    'nice',
    'great',
    'fine',
    'good',
    'awesome',
    'sure',
    'haha',
    'hahaha',
    'lol',
    'thanks',
    'thx',
    'thank',
    'you',
    'hmmm',
    'hmm',
    'done',
    'correct',
    'true',
    'tell',
    'sollu',
    'solla',
    'sollunga',
    'batao',
    'bolo',
    'continue',
    'more',
    'next',
    'proceed',
    'aama',
    'haan',
    'ha',
  };

  // Words that exist in both English and Romanized Hindi/Tamil; require corroboration
  // from English stopwords check or another Indic token before classifying as Indic.
  static const Set<String> _englishHomographs = {'main'};

  // Standard English stopwords for disambiguation
  static const Set<String> _englishStopwords = {
    'a',
    'about',
    'above',
    'after',
    'again',
    'against',
    'all',
    'am',
    'an',
    'and',
    'any',
    'are',
    'as',
    'at',
    'be',
    'because',
    'been',
    'before',
    'being',
    'below',
    'between',
    'both',
    'but',
    'by',
    'can',
    'could',
    'did',
    'do',
    'does',
    'doing',
    'down',
    'during',
    'each',
    'else',
    'few',
    'for',
    'from',
    'further',
    'had',
    'has',
    'have',
    'he',
    'her',
    'here',
    'him',
    'his',
    'how',
    'i',
    'if',
    'in',
    'into',
    'is',
    'it',
    'its',
    'just',
    'me',
    'more',
    'most',
    'my',
    'no',
    'nor',
    'not',
    'now',
    'of',
    'off',
    'on',
    'once',
    'only',
    'or',
    'other',
    'our',
    'out',
    'over',
    'own',
    'same',
    'she',
    'should',
    'so',
    'some',
    'such',
    'than',
    'that',
    'the',
    'their',
    'them',
    'then',
    'there',
    'these',
    'they',
    'this',
    'those',
    'through',
    'to',
    'too',
    'under',
    'until',
    'up',
    'us',
    'very',
    'was',
    'we',
    'were',
    'what',
    'when',
    'where',
    'which',
    'while',
    'who',
    'whom',
    'why',
    'will',
    'with',
    'would',
    'you',
    'your',
    'yours',
  };

  // Comprehensive lexical markers for Tanglish (spoken Tamil in Latin script)
  static const Set<String> _tanglishLexicon = {
    // Interrogatives & Question words
    'enna',
    'yenna',
    'ennaa',
    'yennaa',
    'ethuku',
    'edhukku',
    'ethukku',
    'edhuku',
    'yethuku',
    'eppadi',
    'epdi',
    'yeppadi',
    'yean',
    'yen',
    'enge',
    'enga',
    'eppo',
    'evalo',
    'evlo',
    'edhu',
    'yaar',
    'yaaru',

    // Pronouns & Addresses
    'naan',
    'naanu',
    'naanum',
    'enakku',
    'ennoda',
    'ennai',
    'nee',
    'neeyum',
    'unakku',
    'unnoda',
    'unnai',
    'namma',
    'namakku',
    'nammala',
    'avanga',
    'avaru',
    'avan',
    'ava',
    'adhu',
    'idhu',
    'adhula',
    'idhula',
    'da',
    'daa',
    'di',
    'dii',
    'machan',
    'machi',
    'mapla',
    'thala',
    'thalaiva',
    'pa',
    'paa',

    // Verbs, Auxiliaries & Conjugations
    'panra',
    'panren',
    'panriya',
    'pandriya',
    'panreenga',
    'pandreenga',
    'panrom',
    'pandran',
    'pannu',
    'pannalam',
    'pannunga',
    'pannita',
    'pannitiya',
    'pannirukken',
    'pesitu',
    'pesu',
    'pesuren',
    'pesalama',
    'irukken',
    'irukku',
    'irukka',
    'irukiya',
    'irukkiya',
    'irukan',
    'irukom',
    'irundhuchu',
    'irundhen',
    'irukkum',
    'poitiya',
    'poita',
    'poidu',
    'poran',
    'poren',
    'poriya',
    'vandhuten',
    'vandhacha',
    'vaada',
    'vanga',
    'vaa',
    'vaariya',
    'varriya',
    'vara',
    'varan',
    'paathiya',
    'paaru',
    'paatha',
    'pakka',
    'sapdiya',
    'sapda',
    'sapten',
    'sollu',
    'solla',
    'solren',
    'solriya',
    'soldriya',
    'solringa',
    'solreenga',
    'theriyum',
    'theriyala',
    'puriyudha',
    'puriyala',
    'puriya',
    'venum',
    'vendaam',
    'mudiyum',
    'mudila',
    'mudiyala',
    'kooda',
    'poda',
    'podu',
    'podungalen',
    'edu',
    'edunga',
    'padichitiya',
    'padikira',
    'kelu',
    'kekudha',
    'solra',
    'kekkura',
    'kodunga',
    'kudu',
    'kudriya',
    'kudukiya',
    'vaangiko',

    // Adverbs, Adjectives & Discourse Particles
    'innaiku',
    'inniku',
    'naalaiku',
    'nethu',
    'ippo',
    'appo',
    'aprom',
    'appuram',
    'romba',
    'konjam',
    'nalla',
    'seri',
    'serida',
    'aama',
    'aamada',
    'illai',
    'illa',
    'illada',
    'aiyo',
    'ayyo',
    'semma',
    'adikuthu',
    'adikidha',
    'kavala',
    'padadha',
    'padadhe',
    'kavalapadadha',
    'marana',
    'vera',
    'kadupethadhey',
    'paravala',
    'paravalla',
    'thappa',
    'seekiram',
    'marubadi',
    'thirumba',
    'solranga',
    'aachu',
    'aagum',
    'aagudhu',
    'therinjikalam',
    'theriyumah',
    'theriyuma',
    'purinjikonga',
    'pesuvom',
    'sandhosham',
    'kadhai',
    'paatu',
    'paattu',
    'padam',
    'eludhu',
    'la',
    'le',
    'thirukural',
    'thirukkural',
    'kural',
    'thamizh',
    'tamizh',
    'vanakkam',
    'nandri',
    'summa',
    'podhum',
    'pothum',
    'therila',
    'purila',
    'venam',
    'iruken',
    'sollunga',
    'kelunga',
    'paarunga',
    'ponga',
    'vaanga',
    'machaan',
    'nanba',
    'nanbi',
    'macha',
    'saaptiya',
    'saptiya',
    'thoonguniya',
    'apdiya',
    'apram',
    'kandippa',
    'nichayam',
    'sema',
    'panniten',
    'paniten',
    'mudichiten',
    'pannura',
    'varen',
    'varren',
    'inga',
    'anga',
    'unna',
    'ennaku',
    'enaku',
    'unaku',
  };

  // Common Tanglish multi-word phrases/ngrams
  static const List<String> _tanglishPhrases = [
    'enna panra',
    'yenna panra',
    'enna panlam',
    'epdi irukka',
    'epdi irukinga',
    'bore adikuthu',
    'bore adikidha',
    'feeling tired',
    'rest edu',
    'idea sollu',
    'explain pannu',
    'solli kudu',
    'kavalapadadha da',
    'tension aagadhe',
    'innaiku college',
    'innaiku office',
    'sapdiya da',
    'enna aachu',
    'nalla irukken',
    'vera level',
    'semma mass',
    'marana mass',
    'list pandriya',
    'thirukural list',
    'thirukkural list',
  ];

  // Comprehensive lexical markers for Hinglish (spoken Hindi in Latin script)
  static const Set<String> _hinglishLexicon = {
    // Interrogatives & Question words
    'kya',
    'kaise',
    'kaisey',
    'kyun',
    'kyon',
    'kab',
    'kaha',
    'kahan',
    'kaun',
    'kitna',
    'kitne',
    'kaisa',
    'kaisi',

    // Pronouns & Addresses
    'main',
    'mujhe',
    'mera',
    'meri',
    'mere',
    'tum',
    'tumhe',
    'tumhara',
    'tumhari',
    'aap',
    'aapka',
    'aapko',
    'humara',
    'humari',
    'woh',
    'yeh',
    'iss',
    'uss',
    'bhai',
    'yaar',
    'dost',
    'apna',
    'apni',

    // Verbs, Auxiliaries & Conjugations
    'hai',
    'hain',
    'ho',
    'hoon',
    'tha',
    'thi',
    'karo',
    'karna',
    'karein',
    'kar',
    'raha',
    'rahi',
    'rahe',
    'batao',
    'bolo',
    'suno',
    'dekho',
    'dekh',
    'samajh',
    'samjha',
    'aaya',
    'gaya',
    'chal',
    'chalo',
    'chalein',
    'dedo',
    'kardo',
    'karke',
    'jana',
    'aana',
    'padh',
    'padho',
    'likho',

    // Adverbs, Adjectives & Discourse Particles
    'accha',
    'achha',
    'nahi',
    'nahin',
    'bohot',
    'bahut',
    'thoda',
    'kuch',
    'kuchh',
    'aaj',
    'kal',
    'sahi',
    'shukriya',
    'dhanyavad',
    'arre',
    'arey',
    'theek',
    'thik',
    'lekin',
    'magar',
    'sirf',
    'bhi',
    'paani',
    'khana',
    'aaram',
    'badhiya',
    'mein',
    'kyu',
    'hun',
    'matlab',
    'samjhao',
    'bataiye',
    'namaste',
    'dhanyawad',
    'mast',
    'badiya',
    'pakka',
    'bilkul',
    'ekdum',
    'kyunki',
    'isliye',
    'waise',
    'subah',
    'shaam',
    'raat',
    'karle',
    'baat',
    'zyada',
    'sab',
    'haan',
  };

  // Common Hinglish multi-word phrases/ngrams
  static const List<String> _hinglishPhrases = [
    'kya chal raha hai',
    'kya kar rahe ho',
    'kya hal hai',
    'kaise ho',
    'kaise ho aap',
    'tension mat le',
    'thoda aaram',
    'samajh nahi aaya',
    'mujhe batao',
    'kuch idea do',
    'aaj ka din',
  ];

  /// Detects whether [text] expresses an explicit user request for a specific output language.
  /// Priority 1 in language resolution: explicitly requested output language overrides all context.
  ConversationLanguageStyle? detectExplicitInstruction(String text) {
    final lower = text.trim().toLowerCase();
    if (lower.isEmpty) return null;

    // 1. Explicit Tanglish requests (check first to avoid partial "tamil" substring collision)
    if (lower.contains('tanglish') ||
        lower.contains('tamil english') ||
        lower.contains('tamil in english') ||
        lower.contains('roman tamil') ||
        lower.contains('romanized tamil') ||
        lower.contains('டாங்லிஷ்') ||
        lower.contains('தங்கிலீஷ்')) {
      return ConversationLanguageStyle.tanglish;
    }

    // 2. Explicit Hinglish requests (check first to avoid partial "hindi" substring collision)
    if (lower.contains('hinglish') ||
        lower.contains('hindi english') ||
        lower.contains('hindi in english') ||
        lower.contains('roman hindi') ||
        lower.contains('romanized hindi') ||
        lower.contains('हिंग्लिश')) {
      return ConversationLanguageStyle.hinglish;
    }

    // 3. Explicit Tamil script requests (user wants output in Tamil script)
    // E.g., "in tamil", "speak tamil", "switch to tamil", "tamil la sollu", "தமிழில்"
    final hasTamilExplicit =
        lower == 'tamil' ||
        lower == 'tamizh' ||
        lower == 'thamizh' ||
        lower.contains('in tamil') ||
        lower.contains('tamil language') ||
        lower.contains('tamil script') ||
        lower.contains('speak in tamil') ||
        lower.contains('speak tamil') ||
        lower.contains('talk in tamil') ||
        lower.contains('talk tamil') ||
        lower.contains('reply in tamil') ||
        lower.contains('reply tamil') ||
        lower.contains('answer in tamil') ||
        lower.contains('explain in tamil') ||
        lower.contains('write in tamil') ||
        lower.contains('write tamil') ||
        lower.contains('switch to tamil') ||
        lower.contains('tamil only') ||
        lower.contains('tell in tamil') ||
        lower.contains('give in tamil') ||
        lower.contains('thirukural in tamil') ||
        lower.contains('thirukkural in tamil') ||
        lower.contains('tamil la') ||
        lower.contains('thamizh la') ||
        lower.contains('tamizh la') ||
        lower.contains('tamil le') ||
        lower.contains('தமிழில்') ||
        lower.contains('தமிழ்ல') ||
        lower.contains('tamil mein') ||
        lower.contains('tamil me');

    if (hasTamilExplicit) {
      return ConversationLanguageStyle.tamilScript;
    }

    // 4. Explicit Hindi script requests (user wants output in Hindi script)
    final hasHindiExplicit =
        lower.contains('in hindi') ||
        lower.contains('hindi language') ||
        lower.contains('hindi script') ||
        lower.contains('speak in hindi') ||
        lower.contains('speak hindi') ||
        lower.contains('talk in hindi') ||
        lower.contains('talk hindi') ||
        lower.contains('reply in hindi') ||
        lower.contains('reply hindi') ||
        lower.contains('answer in hindi') ||
        lower.contains('explain in hindi') ||
        lower.contains('write in hindi') ||
        lower.contains('write hindi') ||
        lower.contains('switch to hindi') ||
        lower.contains('hindi only') ||
        lower.contains('devanagari') ||
        lower.contains('hindi mein') ||
        lower.contains('hindi me') ||
        lower.contains('हिंदी में') ||
        lower.contains('हिन्दी में') ||
        lower.contains('hindi la');

    if (hasHindiExplicit) {
      return ConversationLanguageStyle.hindiScript;
    }

    // 5. Explicit English requests (user wants output in English)
    final hasEnglishExplicit =
        lower.contains('in english') ||
        lower.contains('speak in english') ||
        lower.contains('speak english') ||
        lower.contains('talk in english') ||
        lower.contains('talk english') ||
        lower.contains('reply in english') ||
        lower.contains('reply english') ||
        lower.contains('answer in english') ||
        lower.contains('explain in english') ||
        lower.contains('write in english') ||
        lower.contains('write english') ||
        lower.contains('switch to english') ||
        lower.contains('english only') ||
        lower.contains('english language') ||
        lower.contains('english la') ||
        lower.contains('angrezi mein') ||
        lower.contains('english mein') ||
        lower.contains('english me') ||
        lower.contains('ஆங்கிலத்தில்') ||
        lower.contains('இங்கிலீஷ்ல');

    if (hasEnglishExplicit) {
      return ConversationLanguageStyle.english;
    }

    return null;
  }

  /// Returns true if [text] is a continuation request (e.g. "tell", "continue", "more", "yes", "sollu").
  bool isContinuationIntent(String text) {
    final lower = text.trim().toLowerCase();
    if (lower.isEmpty) return false;
    return _continuationKeywords.contains(lower) ||
        lower == 'tell me' ||
        lower == 'tell more' ||
        lower == 'please tell' ||
        lower == 'just tell' ||
        lower == 'go ahead' ||
        lower == 'carry on' ||
        lower == 'innum sollu' ||
        lower == 'aur batao';
  }

  /// Detects conversational language style adhering strictly to the 4-tier priority system.
  ConversationLanguageStyle detectStyle(
    String text, {
    List<ChatMessage>? recentTurns,
    ConversationLanguageStyle? fallback,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return fallback ??
          _inferRecentTurnStyle(recentTurns) ??
          ConversationLanguageStyle.english;
    }

    // -------------------------------------------------------------------------
    // Priority 1: Explicit language instruction (current turn or active
    // session preference from an earlier turn until explicitly overridden).
    // -------------------------------------------------------------------------
    final explicit = detectExplicitInstruction(trimmed);
    if (explicit != null) {
      return explicit;
    }

    final activeExplicit = _inferActiveExplicitPreference(recentTurns);
    if (activeExplicit != null) {
      return activeExplicit;
    }

    // -------------------------------------------------------------------------
    // Priority 2: Script or lexical markers in the current user message.
    // -------------------------------------------------------------------------

    // Native Tamil script check
    final tamilCharCount = _tamilScriptRegex.allMatches(trimmed).length;
    final devanagariCharCount = _devanagariScriptRegex
        .allMatches(trimmed)
        .length;

    if (tamilCharCount > 0 && tamilCharCount >= devanagariCharCount) {
      return ConversationLanguageStyle.tamilScript;
    }
    if (devanagariCharCount > 0 && devanagariCharCount > tamilCharCount) {
      return ConversationLanguageStyle.hindiScript;
    }

    final lower = trimmed.toLowerCase();

    // Multi-word Tanglish and Hinglish phrase check
    for (final phrase in _tanglishPhrases) {
      if (lower.contains(phrase)) {
        return ConversationLanguageStyle.tanglish;
      }
    }
    for (final phrase in _hinglishPhrases) {
      if (lower.contains(phrase)) {
        return ConversationLanguageStyle.hinglish;
      }
    }

    // Tokenize Latin words
    final words = _wordTokenRegex
        .allMatches(lower)
        .map((m) => m.group(0)!)
        .where((w) => w.isNotEmpty)
        .toList();

    if (words.isEmpty) {
      return fallback ??
          _inferRecentTurnStyle(recentTurns) ??
          ConversationLanguageStyle.english;
    }

    // -------------------------------------------------------------------------
    // Priority 3: Continuation or neutral acknowledgment style inheritance.
    // -------------------------------------------------------------------------
    final isContinuationOrNeutral =
        words.every((w) => _neutralContinuations.contains(w)) ||
        isContinuationIntent(trimmed);

    if (isContinuationOrNeutral && words.length <= 4) {
      final inherited = _inferRecentTurnStyle(recentTurns);
      if (inherited != null) {
        return inherited;
      }
    }

    // -------------------------------------------------------------------------
    // Priority 2 (cont): Lexicon scoring, morphological suffix analysis, stopword weighting.
    // -------------------------------------------------------------------------
    var tanglishScore = 0;
    var hinglishScore = 0;
    var englishStopwordScore = 0;

    for (final rawWord in words) {
      final word = _normalizeWord(rawWord);

      if (_tanglishLexicon.contains(word)) {
        tanglishScore += 3;
      } else if (_matchesTanglishSuffix(word)) {
        tanglishScore += 2;
      }

      if (_hinglishLexicon.contains(word)) {
        hinglishScore += _englishHomographs.contains(word) ? 1 : 3;
      }

      if (_englishStopwords.contains(word)) {
        englishStopwordScore += 2;
      }
    }

    // Disambiguate against pure English
    if (tanglishScore == 0 && hinglishScore == 0) {
      return fallback ?? ConversationLanguageStyle.english;
    }

    // If strong English stopwords are present and Indic score is low/incidental, verify Indic dominance
    if (englishStopwordScore > 0 &&
        tanglishScore < 3 &&
        hinglishScore < 3 &&
        words.length >= 4) {
      return fallback ?? ConversationLanguageStyle.english;
    }

    // Highest priority: Tanglish
    if (tanglishScore > 0 && tanglishScore >= hinglishScore) {
      return ConversationLanguageStyle.tanglish;
    }

    if (hinglishScore > 0 && hinglishScore > tanglishScore) {
      return ConversationLanguageStyle.hinglish;
    }

    // -------------------------------------------------------------------------
    // Priority 4: Default language behavior.
    // -------------------------------------------------------------------------
    return fallback ?? ConversationLanguageStyle.english;
  }

  /// Collapses excessive repeated characters (e.g. "ennaaa" -> "ennaa", "pleeease" -> "please").
  String _normalizeWord(String word) {
    return word.replaceAllMapped(RegExp(r'(.)\1{2,}'), (m) => '${m[1]}${m[1]}');
  }

  /// Checks common spoken Tamil suffixes transliterated into English.
  bool _matchesTanglishSuffix(String word) {
    if (word.length < 4) return false;

    // ...kku dative particle (college-kku, enakku, unakku)
    if (word.endsWith('kku')) {
      return true;
    }

    // ...oda genitive particle (ennoda, unnoda)
    if (word.endsWith('oda') && word.length >= 5 && word != 'soda') {
      return true;
    }

    // ...itu / ...ittu continuous particle (pesitu, panitu)
    if (word.endsWith('itu') || word.endsWith('ittu')) {
      return true;
    }

    // ...dhu / ...chu past/neuter particle (aachu, mudinjadhu, irundhuchu)
    if (word.endsWith('chu') || (word.endsWith('dhu') && word.length >= 5)) {
      return true;
    }

    // ...lam hortative particle (pannalam, pesalam, paakalam)
    if (word.endsWith('lam') &&
        word.length >= 6 &&
        word != 'asylum' &&
        word != 'bedlam') {
      return true;
    }

    // ...riya / ...riye / ...reenga question verb endings (pandriya, soldriya, varriya)
    if (word.endsWith('riya') ||
        word.endsWith('riye') ||
        word.endsWith('reenga') ||
        word.endsWith('reengala')) {
      return true;
    }

    return false;
  }

  /// Returns the most recent explicit language preference set by the user in this
  /// conversation. Remains active across subsequent turns (regardless of length
  /// or topic) until a newer explicit language instruction overrides it.
  ConversationLanguageStyle? _inferActiveExplicitPreference(
    List<ChatMessage>? turns,
  ) {
    if (turns == null || turns.isEmpty) return null;

    for (var i = turns.length - 1; i >= 0; i--) {
      final msg = turns[i];
      if (msg.sender != ChatSender.user) continue;
      final trimmed = msg.text.trim();
      if (trimmed.isEmpty) continue;

      final explicit = detectExplicitInstruction(trimmed);
      if (explicit != null) {
        return explicit;
      }
    }

    return null;
  }

  /// Infers language style from recent conversation turns (checking the latest user turn first).
  ConversationLanguageStyle? _inferRecentTurnStyle(List<ChatMessage>? turns) {
    if (turns == null || turns.isEmpty) return null;

    for (var i = turns.length - 1; i >= 0; i--) {
      final msg = turns[i];
      if (msg.text.trim().isEmpty) continue;

      final lower = msg.text.trim().toLowerCase();
      final words = _wordTokenRegex
          .allMatches(lower)
          .map((m) => m.group(0)!)
          .toList();

      // Don't infer style from pure continuations / neutral acknowledgments
      if (words.isNotEmpty &&
          (words.every((w) => _neutralContinuations.contains(w)) ||
              isContinuationIntent(msg.text))) {
        continue;
      }

      // 1. Check explicit instruction on past turn
      final explicit = detectExplicitInstruction(msg.text);
      if (explicit != null) {
        return explicit;
      }

      // 2. Check script on past turn
      if (_tamilScriptRegex.hasMatch(msg.text)) {
        return ConversationLanguageStyle.tamilScript;
      }
      if (_devanagariScriptRegex.hasMatch(msg.text)) {
        return ConversationLanguageStyle.hindiScript;
      }

      // 3. Check Tanglish / Hinglish markers on past turn
      for (final phrase in _tanglishPhrases) {
        if (lower.contains(phrase)) return ConversationLanguageStyle.tanglish;
      }
      for (final phrase in _hinglishPhrases) {
        if (lower.contains(phrase)) return ConversationLanguageStyle.hinglish;
      }

      var tCount = 0;
      var hCount = 0;
      for (final w in words) {
        final norm = _normalizeWord(w);
        if (_tanglishLexicon.contains(norm) || _matchesTanglishSuffix(norm)) {
          tCount++;
        }
        if (_hinglishLexicon.contains(norm)) {
          hCount++;
        }
      }

      if (tCount > 0 && tCount >= hCount) {
        return ConversationLanguageStyle.tanglish;
      }
      if (hCount > 0 && hCount > tCount) {
        return ConversationLanguageStyle.hinglish;
      }
    }

    return null;
  }

  /// Resolves detailed language adaptation guidance for the active inference turn.
  LanguageAdaptationGuidance getGuidance({
    required ConversationLanguageStyle style,
    required AiMode mode,
    String? companionName,
    String? userName,
  }) {
    final name = companionName?.trim().isNotEmpty == true
        ? companionName!.trim()
        : 'Aria';

    switch (style) {
      case ConversationLanguageStyle.tanglish:
        if (mode == AiMode.companion) {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.tanglish,
            shortDirective:
                'Reply in natural Tanglish (Tamil in English letters).',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: TANGLISH (Tamil in English letters).\n'
                '- Reply strictly in conversational Tanglish (spoken Tamil in English letters + everyday English). No English-only replies or Tamil script.\n'
                '- Use natural friend particles ("da", "di", "machan", "seri", "aiyo") and answer directly without filler or apologies.',
          );
        } else {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.tanglish,
            shortDirective:
                'Explain in clear Tanglish with English technical terms.',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: TANGLISH (Tamil in English letters).\n'
                '- Explain clearly in Tanglish, keeping standard English tech terms and code intact. Answer directly without slang.',
          );
        }

      case ConversationLanguageStyle.tamilScript:
        if (mode == AiMode.companion) {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.tamilScript,
            shortDirective:
                'Reply in natural Tamil script (தமிழ்).',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: TAMIL SCRIPT (தமிழ்).\n'
                '- Reply strictly in Tamil script (தமிழில்), never English or Tanglish.\n'
                '- Provide requested verses (e.g., Thirukkural + meaning), poems, or answers directly without asking back or apologizing.',
          );
        } else {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.tamilScript,
            shortDirective:
                'Explain clearly and accurately in Tamil script (தமிழ்).',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: TAMIL SCRIPT (தமிழ்).\n'
                '- தெளிவான, துல்லியமான விளக்கத்தை தமிழில் வழங்கவும். Keep English tech terms in parentheses/code where helpful.',
          );
        }

      case ConversationLanguageStyle.hinglish:
        if (mode == AiMode.companion) {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.hinglish,
            shortDirective:
                'Reply warmly in conversational Hinglish.',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: HINGLISH (Hindi in English letters).\n'
                '- Reply naturally in conversational Hinglish (e.g., "Main badhiya hoon!", "Arre tension mat lo"). No pure English or Devanagari script.',
          );
        } else {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.hinglish,
            shortDirective:
                'Provide a clear, structured answer in Hinglish.',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: HINGLISH (Hindi in English letters).\n'
                '- Provide a clear, structured answer in Hinglish without companion slang.',
          );
        }

      case ConversationLanguageStyle.hindiScript:
        if (mode == AiMode.companion) {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.hindiScript,
            shortDirective:
                'Reply in natural Hindi Devanagari script (हिन्दी).',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: HINDI SCRIPT (हिन्दी देवनागरी).\n'
                '- स्वाभाविक, सरल हिंदी (देवनागरी) में ही उत्तर दें—अंग्रेज़ी या Hinglish नहीं। सीधे उत्तर दें।',
          );
        } else {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.hindiScript,
            shortDirective:
                'Provide a structured answer in Hindi script (हिन्दी).',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: HINDI SCRIPT (हिन्दी देवनागरी).\n'
                '- स्पष्ट, सटीक और व्यवस्थित उत्तर हिंदी (देवनागरी) में दें।',
          );
        }

      case ConversationLanguageStyle.english:
        if (mode == AiMode.companion) {
          return LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.english,
            shortDirective:
                'Reply warmly in natural English.',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: ENGLISH.\n'
                '- Speak as $name in natural, conversational English. Answer directly without robotic filler or repetitive questions.',
          );
        } else {
          return const LanguageAdaptationGuidance(
            style: ConversationLanguageStyle.english,
            shortDirective:
                'Provide a professional, structured answer in English.',
            promptGuidance:
                'MANDATORY OUTPUT LANGUAGE: ENGLISH.\n'
                '- Provide a clear, accurate, structured response in English without filler.',
          );
        }
    }
  }
}
