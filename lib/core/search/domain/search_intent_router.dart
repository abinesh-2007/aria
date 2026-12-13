import '../../../../shared/models/chat_message.dart';
import 'conversation_context_resolver.dart';
import 'search_intent.dart';
import 'search_settings.dart';

/// Lightweight, deterministic, multilingual search intent classifier.
///
/// Distinguishes questions requiring current/live web information from
/// timeless knowledge, technical concepts, mathematical queries, and
/// conversational/emotional messages.
///
/// Supports:
/// - English
/// - Tamil native script (தமிழ்)
/// - Tanglish (Tamil in Latin script)
/// - Hindi (हिन्दी)
/// - Hinglish (Hindi in Latin script)
class SearchIntentRouter {
  const SearchIntentRouter();

  /// Classifies user query into a [SearchIntentResult] based on search settings and query patterns.
  SearchIntentResult classify({
    required String query,
    SearchSettings settings = const SearchSettings(),
    bool forceSearch = false,
    List<ChatMessage>? conversationHistory,
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchIntentResult.noSearch(trimmed, reason: 'Empty query');
    }

    // 1. Explicit manual search request always takes priority
    if (forceSearch) {
      return SearchIntentResult.manualSearch(trimmed);
    }

    // 2. If search is disabled in settings, do not route to search
    if (!settings.isEnabled) {
      return SearchIntentResult.noSearch(
        trimmed,
        reason: 'SearchMob is disabled in settings',
      );
    }

    // 3. Respect Manual Only mode: never automatically search
    if (settings.routingMode == SearchRoutingMode.manualOnly) {
      return SearchIntentResult.noSearch(
        trimmed,
        reason: 'Manual Only mode is active; automatic search disabled',
      );
    }

    final lower = trimmed.toLowerCase();

    // 4. Explicit user search instructions ("yeah search for that", "check online", "google this")
    final explicitResult = _checkExplicitSearchIntent(
      lower,
      trimmed,
      conversationHistory,
    );
    if (explicitResult != null) return explicitResult;

    // 5. Direct Navigation and Link Requests ("SearchMob GitHub link", "official website")
    final navigationResult = _checkNavigationAndLinkIntent(lower, trimmed);
    if (navigationResult != null) return navigationResult;

    // 6. Contextual Follow-up Understanding (ChatGPT-style multi-turn context)
    final contextualResult = _checkContextualFollowUpIntent(
      lower: lower,
      original: trimmed,
      history: conversationHistory,
    );
    if (contextualResult != null) return contextualResult;

    // Pure device-clock queries ("what is today's date", "what day is today", "what time is it")
    // are answered directly and accurately from the device's local clock without web search.
    if (RegExp(
      r"^(?:what(?:'s|\s+is)?\s+(?:the\s+)?(?:today(?:'s)?\s+date|date\s+today|day\s+(?:is\s+)?(?:it\s+)?today|current\s+date|current\s+time|time\s+(?:is\s+)?it))(?:\s+(?:right\s+)?now)?\s*\??$",
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return SearchIntentResult.noSearch(
        trimmed,
        intentType: SearchIntentType.localKnowledge,
        reason: 'Answered directly from device local clock',
      );
    }

    // 7. Negative Guards: Check for unambiguous device actions, timeless, conceptual, conversational, or historical context
    final deviceActionIntent = _checkDeviceActionIntent(lower, trimmed);
    if (deviceActionIntent != null) return deviceActionIntent;

    if (_isDefiniteTimelessOrConceptual(lower, trimmed)) {
      return SearchIntentResult.noSearch(
        trimmed,
        intentType: SearchIntentType.localKnowledge,
        reason:
            'Query is a timeless technical, mathematical, or conceptual topic',
      );
    }

    if (_isPurelyConversationalOrEmotional(lower, trimmed)) {
      return SearchIntentResult.noSearch(
        trimmed,
        intentType: SearchIntentType.normalConversation,
        reason: 'Query is ordinary conversational or emotional dialogue',
      );
    }

    if (_isHistoricalOrHypotheticalContext(lower, trimmed)) {
      return SearchIntentResult.noSearch(
        trimmed,
        intentType: SearchIntentType.localKnowledge,
        reason:
            'Query references historical context or non-live usage of temporal words',
      );
    }

    // 8. Positive Classifiers across Supported Languages

    // A. Weather Inquiries
    final weatherIntent = _checkWeatherIntent(
      lower,
      trimmed,
      settings: settings,
    );
    if (weatherIntent != null) return weatherIntent;

    // B. Live Scores & Sports Results
    final sportsIntent = _checkSportsIntent(lower, trimmed);
    if (sportsIntent != null) return sportsIntent;

    // C. Commodity, Currency & Stock Prices
    final priceIntent = _checkPriceMarketIntent(lower, trimmed);
    if (priceIntent != null) return priceIntent;

    // D. Breaking & Current News / Real-time events
    final newsIntent = _checkNewsIntent(lower, trimmed);
    if (newsIntent != null) return newsIntent;

    // E. Current Government / Public Officials / Positions
    final politicsIntent = _checkPoliticalIntent(lower, trimmed);
    if (politicsIntent != null) return politicsIntent;

    // F. Recent Technological & Product Releases
    final techReleaseIntent = _checkRecentTechReleaseIntent(lower, trimmed);
    if (techReleaseIntent != null) return techReleaseIntent;

    // G. General Time-Sensitive Facts with strong temporal anchors (today, right now, 2026)
    final timeSensitiveIntent = _checkGeneralTimeSensitiveIntent(
      lower,
      trimmed,
    );
    if (timeSensitiveIntent != null) return timeSensitiveIntent;

    // H. Game, App, and Product Recommendations (multiplayer games, best apps, etc.)
    final recommendationIntent = _checkRecommendationIntent(lower, trimmed);
    if (recommendationIntent != null) return recommendationIntent;

    // I. Product, Service, & Device Research (reviews, specs, comparisons)
    final productIntent = _checkProductResearchIntent(lower, trimmed);
    if (productIntent != null) return productIntent;

    // J. Ambiguous Intent: Short ambiguous expressions default to offline handling
    if (lower == 'maybe' ||
        lower == 'perhaps' ||
        lower == 'idk' ||
        lower == 'hmm' ||
        lower == 'ok' ||
        lower == 'okay') {
      return SearchIntentResult.noSearch(
        trimmed,
        intentType: SearchIntentType.ambiguousIntent,
        reason: 'Ambiguous statement with insufficient context',
      );
    }

    // Default: No search needed for general knowledge
    return SearchIntentResult.noSearch(
      trimmed,
      intentType: SearchIntentType.localKnowledge,
      reason: 'No current or time-sensitive information required',
    );
  }

  // =========================================================================
  // NEGATIVE GUARDS (Suppressing false positives)
  // =========================================================================

  /// Detects timeless concepts: UART, embedded systems, pointers in C, photosynthesis, math, coding.
  bool _isDefiniteTimelessOrConceptual(String lower, String original) {
    // Technical explanations
    final technicalConcepts = [
      'uart',
      'i2c',
      'spi',
      'embedded system',
      'pointer in c',
      'pointers in c',
      'photosynthesis',
      'binary search',
      'sorting algorithm',
      'quantum mechanics',
      'newton',
      'gravity',
      'ohm\'s law',
      'kirchhoff',
      'microcontroller',
      'microprocessor',
      'operating system',
      'linux kernel',
      'tcp/ip',
      'osi model',
      'compiler',
    ];

    for (final concept in technicalConcepts) {
      if (lower.contains(concept)) {
        // Unless explicitly paired with "today", "news", or "latest release"
        if (!_hasImmediateLiveTemporalAnchor(lower)) {
          return true;
        }
      }
    }

    // Pure math expressions: e.g. "2 + 2", "calculate 15 * 8", "derivative of sin(x)"
    if (RegExp(r'^\s*(\d+[\s\+\-\*\/\^\%]+\d+)+\s*\$?$').hasMatch(lower) ||
        lower.startsWith('solve ') ||
        lower.startsWith('calculate ') ||
        lower.startsWith('derive ')) {
      return true;
    }

    // Conceptual "Explain ...", "What is ...", "How does ...", "Why is ..." without live signals
    if ((lower.startsWith('explain ') ||
            lower.startsWith('what is ') ||
            lower.startsWith('how does ') ||
            lower.startsWith('why is ') ||
            lower.startsWith('difference between ') ||
            lower.startsWith('teach me ') ||
            lower.startsWith('help me learn ') ||
            lower.startsWith('write code ') ||
            lower.startsWith('write a function ')) &&
        !_containsLiveInfoSignal(lower, original) &&
        !_hasStrongCurrentAnchor(lower, original)) {
      return true;
    }

    // Evergreen science/climate explanations even if they mention "humid" or "cricket"
    if (RegExp(
          r'^(why\s+is\s+.+\s+humid|how\s+does\s+cricket\s+work|what\s+causes\s+humidity)',
          caseSensitive: false,
        ).hasMatch(lower) &&
        !_hasStrongCurrentAnchor(lower, original)) {
      return true;
    }

    // Tamil conceptual guards: "விளக்கு", "என்றால் என்ன", "எப்படி வேலை செய்கிறது"
    if (original.contains('என்றால் என்ன') ||
        original.contains('விளக்கு') ||
        original.contains('எப்படி வேலை செய்கிறது')) {
      if (!_hasTamilLiveAnchor(original)) {
        return true;
      }
    }

    // Hindi conceptual guards: "क्या होता है", "समझाइए", "कैसे काम करता है"
    if (original.contains('क्या होता है') ||
        original.contains('समझाइए') ||
        original.contains('कैसे काम करता है')) {
      if (!_hasHindiLiveAnchor(original)) {
        return true;
      }
    }

    return false;
  }

  /// Detects ordinary conversation, greetings, emotional statements, jokes.
  bool _isPurelyConversationalOrEmotional(String lower, String original) {
    // Never short-circuit to chitchat if the utterance also asks about live
    // weather, news, prices, sports, or contains an explicit question beyond
    // pure greeting chitchat.
    if (_containsLiveInfoSignal(lower, original)) {
      return false;
    }

    // English greetings and chitchat
    final chitchat = [
      'hello',
      'hi aria',
      'hey aria',
      'good morning',
      'good evening',
      'good night',
      'how are you',
      'what is your name',
      'who are you',
      'tell me a joke',
      'tell me a story',
      'tell a story',
      'i had a rough day',
      'i am feeling sad',
      'i am sad',
      'i feel sad',
      'i am happy',
      'you are cute',
      'i love you',
      'thank you',
      'thanks',
      'bye',
      'goodbye',
    ];

    final cleanLower = lower.replaceAll(RegExp(r'[?!.,\s]+$'), '').trim();
    for (final phrase in chitchat) {
      if (cleanLower == phrase ||
          cleanLower.startsWith('$phrase ') ||
          cleanLower.endsWith(' $phrase')) {
        return true;
      }
    }

    // Personal/self-referential chitchat even when combined with "today"
    if (RegExp(
          r"^(?:(?:i\s+am|i'm)\s+feeling|(?:i\s+am|i'm|i\s+feel|feeling))\s+(?:(?:so|very|really|super|quite|too|a\s+bit|extremely)\s+)?(?:tired|happy|sad|good|great|fine|okay|ok|busy|bored|excited|sleepy|stressed|exhausted|drained|lonely)\b",
          caseSensitive: false,
        ).hasMatch(lower) ||
        lower.contains('how is your day') ||
        lower.contains('how was your day') ||
        lower.contains('what are you doing')) {
      return true;
    }

    // Tamil chitchat & emotions
    if (original.contains('வணக்கம்') ||
        original.contains('எப்படி இருக்கீங்க') ||
        original.contains('உன் பெயர் என்ன') ||
        original.contains('கதை சொல்லு') ||
        original.contains('எனக்கு கஷ்டமா இருக்கு') ||
        original.contains('நன்றி')) {
      return true;
    }

    // Tanglish chitchat
    if (lower.startsWith('epdi iruka') ||
        lower.startsWith('epdi irukinga') ||
        lower.startsWith('vanakkam') ||
        lower.contains('oru joke sollu') ||
        lower.contains('romba sad-ah irukku') ||
        RegExp(
          r'\b(poitiya|saptiya|vandhiya|thoongitiya|enna\s+panra)\b',
          caseSensitive: false,
        ).hasMatch(lower)) {
      return true;
    }

    // Hindi chitchat & emotions
    if (original.contains('नमस्ते') ||
        original.contains('आप कैसी हो') ||
        original.contains('तुम्हारा नाम क्या है') ||
        original.contains('एक चुटकुला सुनाओ') ||
        original.contains('आज मेरा मूड खराब है')) {
      return true;
    }

    // Hinglish chitchat
    if (lower.startsWith('kaise ho') ||
        lower.startsWith('kya haal hai') ||
        lower.contains('joke sunao') ||
        lower.contains('mood kharab hai')) {
      return true;
    }

    return false;
  }

  static bool _containsLiveInfoSignal(String lower, String original) {
    return lower.contains('weather') ||
        lower.contains('forecast') ||
        lower.contains('temperature') ||
        lower.contains('rain') ||
        lower.contains('mazhai') ||
        lower.contains('mausam') ||
        lower.contains('barish') ||
        lower.contains('news') ||
        lower.contains('headline') ||
        lower.contains('price') ||
        lower.contains('stock') ||
        lower.contains('score') ||
        lower.contains('match') ||
        lower.contains('aqi') ||
        lower.contains('gold rate') ||
        lower.contains('petrol') ||
        lower.contains('chief minister') ||
        lower.contains('prime minister') ||
        lower.contains('president') ||
        lower.contains('governor') ||
        RegExp(r'\b(cm|pm|ceo|inaiku|ippo|aaj|abhi)\b', caseSensitive: false)
            .hasMatch(lower) ||
        original.contains('வானிலை') ||
        original.contains('மழை') ||
        original.contains('முதல்வர்') ||
        original.contains('பிரதமர்') ||
        original.contains('मौसम') ||
        original.contains('मुस्म') ||
        original.contains('बारिश') ||
        original.contains('समाचार') ||
        original.contains('ताजा खबर') ||
        original.contains('मुख्यमंत्री') ||
        original.contains('प्रधानमंत्री') ||
        original.contains('कीमत');
  }

  SearchIntentResult? _checkDeviceActionIntent(String lower, String original) {
    if (RegExp(
      r'^(?:set\s+(?:an?\s+)?(?:alarm|timer|reminder)|remind\s+me\s+to|turn\s+(?:on|off)\s+(?:wifi|wi-fi|bluetooth|flashlight|torch|do\s+not\s+disturb)|call\s+\w+|open\s+(?:settings|camera|clock|calendar|maps|youtube|whatsapp))\b',
      caseSensitive: false,
    ).hasMatch(lower)) {
      return SearchIntentResult.noSearch(
        original,
        intentType: SearchIntentType.deviceAction,
        reason: 'On-device action request',
      );
    }
    return null;
  }

  /// Returns true only when deterministic rules fell back to the generic default
  /// and the query looks like a factual/entity/temporal question that benefits
  /// from lightweight Gemma intent disambiguation.
  bool isAmbiguousForHybridClassifier(
    String query,
    SearchIntentResult ruleResult,
  ) {
    if (ruleResult.shouldSearch) return false;
    if (ruleResult.intentType != SearchIntentType.localKnowledge) return false;
    if (ruleResult.reason !=
        'No current or time-sensitive information required') {
      return false;
    }
    final trimmed = query.trim();
    if (trimmed.length < 8) return false;
    final lower = trimmed.toLowerCase();
    // Only invoke Gemma when the query has genuine live-vs-static ambiguity
    // (ownership, current status, recent outcome/event), never for ordinary chat.
    return RegExp(
      r'\b(who\s+(?:owns|runs|leads|heads|is\s+in\s+charge)|did\s+.+\s+(?:pass|win|launch|release|resign|die)|is\s+.+\s+(?:out\s+yet|released|open\s+now|available\s+now|still\s+alive|still\s+active|launched)|what\s+happened\s+(?:in|to|at)|current\s+status)\b',
      caseSensitive: false,
    ).hasMatch(lower);
  }

  /// Detects historical, evolutionary, or hypothetical usage of words like "latest".
  bool _isHistoricalOrHypotheticalContext(String lower, String original) {
    // Biological / evolutionary: "latest common ancestor", "most recent common ancestor"
    if (lower.contains('common ancestor')) {
      return true;
    }

    // Travel / general advice: "latest time to arrive / board"
    if (lower.contains('latest time to') ||
        lower.contains('latest check-in time')) {
      return true;
    }

    // Historical dynastic references: "latest king of chola", "latest emperor of rome"
    final historicalMarkers = [
      'chola',
      'pandya',
      'cheran',
      'pallava',
      'mughal',
      'maratha',
      'roman empire',
      'byzantine',
      'ottoman',
      'dynasty',
      'world war',
      'in the 19th century',
      'in the 20th century',
      'ancient',
    ];

    for (final marker in historicalMarkers) {
      if (lower.contains(marker)) {
        return true;
      }
    }

    // Specific historical officeholder-by-year questions (e.g. "Who was Tamil Nadu CM in 1995?")
    // are allowed through to targeted historical verification rather than blocked here.
    final isVerifiableHistoricalOfficeholder =
        RegExp(r'\bin\s+(19\d{2}|20\d{2})\b').hasMatch(lower) &&
        RegExp(
          r'\b(cm|pm|chief\s+minister|prime\s+minister|president|governor)\b',
          caseSensitive: false,
        ).hasMatch(lower) &&
        !lower.startsWith('suppose ');
    if (!isVerifiableHistoricalOfficeholder &&
        (lower.contains('in 18') || lower.contains('in 19'))) {
      return true;
    }

    // Hypothetical phrasing
    if (lower.startsWith('suppose ') ||
        lower.startsWith('in a hypothetical scenario') ||
        lower.startsWith('imagine if')) {
      return true;
    }

    return false;
  }

  // =========================================================================
  // POSITIVE CLASSIFIERS
  // =========================================================================

  /// Weather inquiries in English, Tamil, Tanglish, Hindi, Hinglish.
  /// Weather inquiries in English, Tamil, Tanglish, Hindi, Hinglish.
  SearchIntentResult? _checkWeatherIntent(
    String lower,
    String original, {
    SearchSettings settings = const SearchSettings(),
  }) {
    final isWeather =
        // English
        lower.contains('weather') ||
        lower.contains('forecast') ||
        lower.contains('temperature in') ||
        lower.contains('temperature for') ||
        lower.contains('temperature of') ||
        lower.contains('temperature at') ||
        lower.contains('raining in') ||
        lower.contains('will it rain') ||
        // Tamil native
        original.contains('வானிலை') ||
        original.contains('மழை பெய்யுமா') ||
        original.contains('வெப்பநிலை') ||
        // Tanglish
        lower.contains('weather epdi') ||
        lower.contains('mazhai varuma') ||
        lower.contains('rain varuma') ||
        // Hindi native
        original.contains('मौसम') ||
        original.contains('बारिश होगी क्या') ||
        original.contains('तापमान') ||
        // Hinglish
        lower.contains('mausam kaisa hai') ||
        lower.contains('barish hogi kya');

    if (!isWeather) return null;

    final explicitLocation = extractWeatherLocation(original);
    final defaultCity = settings.defaultCity?.trim();
    final hasDefaultCity = defaultCity != null && defaultCity.isNotEmpty;

    if (explicitLocation != null && explicitLocation.isNotEmpty) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.weather,
        query: original,
        resolvedLocation: explicitLocation,
        reason: 'Detected real-time weather inquiry for $explicitLocation',
      );
    } else if (hasDefaultCity) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.weather,
        query: 'weather in $defaultCity',
        resolvedLocation: defaultCity,
        reason:
            'Detected weather inquiry using default configured city: $defaultCity',
      );
    } else {
      // Weather inquiry without location: request user clarification directly without hitting SearchMob
      return SearchIntentResult(
        shouldSearch: false,
        intentType: SearchIntentType.weather,
        query: original,
        requiresLocationClarification: true,
        reason: 'Weather inquiry requires location clarification',
      );
    }
  }

  /// Extracts city or region location name from a weather inquiry.
  static String? extractWeatherLocation(String text) {
    // 1. English prepositions: "weather in Chennai", "forecast for San Francisco", "temperature in New York now"
    final prepMatch = RegExp(
      r'\b(?:in|for|at|around|of)\s+([a-zA-Z\u0B80-\u0BFF\u0900-\u097F\s.-]+?)(?:\s+(?:today|tomorrow|now|tonight|right\s+now|this\s+week))?[.?!]?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (prepMatch != null) {
      final cand = _cleanLocationCandidate(prepMatch.group(1)!);
      if (cand != null) return cand;
    }

    // 2. City prefix: "Chennai weather", "Tokyo forecast", "New York temperature"
    final prefixMatch = RegExp(
      r'^\s*([a-zA-Z\u0B80-\u0BFF\u0900-\u097F\s.-]+?)\s+(?:weather|forecast|temperature|rain|climate)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (prefixMatch != null) {
      final cand = _cleanLocationCandidate(prefixMatch.group(1)!);
      if (cand != null) return cand;
    }

    // 3. Postfix without preposition: "weather Chennai", "forecast London"
    final postfixMatch = RegExp(
      r'\b(?:weather|forecast|temperature)\s+([a-zA-Z\u0B80-\u0BFF\u0900-\u097F\s.-]+?)(?:\s+(?:today|tomorrow|now|tonight|right\s+now|this\s+week))?[.?!]?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (postfixMatch != null) {
      final cand = _cleanLocationCandidate(postfixMatch.group(1)!);
      if (cand != null) return cand;
    }

    // 4. Tamil native script: "சென்னை வானிலை", "மதுரையில் மழை"
    final tamilMatch = RegExp(
      r'([\u0B80-\u0BFF]+)\s*(?:-?இல்|-?ல)?\s*(?:வானிலை|மழை|வெப்பநிலை)',
    ).firstMatch(text);
    if (tamilMatch != null) {
      final cand = _cleanLocationCandidate(tamilMatch.group(1)!);
      if (cand != null) return cand;
    }

    // 5. Tanglish: "Chennai la mazhai varuma", "Madurai weather epdi"
    final tanglishMatch = RegExp(
      r'([a-zA-Z\s.-]+?)\s+(?:la|le)\s+(?:weather|mazhai|rain|temperature)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (tanglishMatch != null) {
      final cand = _cleanLocationCandidate(tanglishMatch.group(1)!);
      if (cand != null) return cand;
    }

    // 6. Hindi native script: "दिल्ली का मौसम", "मुंबई में बारिश"
    final hindiMatch = RegExp(
      r'([\u0900-\u097F]+)\s*(?:का|में)\s*(?:मौसम|बारिश|तापमान)',
    ).firstMatch(text);
    if (hindiMatch != null) {
      final cand = _cleanLocationCandidate(hindiMatch.group(1)!);
      if (cand != null) return cand;
    }

    // 7. Hinglish: "Delhi ka mausam kaisa hai", "Mumbai mein barish hogi kya"
    final hinglishMatch = RegExp(
      r'([a-zA-Z\s.-]+?)\s+(?:ka|mein|me)\s+(?:mausam|barish|temperature)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (hinglishMatch != null) {
      final cand = _cleanLocationCandidate(hinglishMatch.group(1)!);
      if (cand != null) return cand;
    }

    // 8. Sentence-ending postposition: "aaj mausam kaisa hai Delhi me?", "weather epdi irukku Chennai la?"
    final postpositionMatch = RegExp(
      r'([a-zA-Z\u0B80-\u0BFF\u0900-\u097F.-]+(?:\s+[a-zA-Z\u0B80-\u0BFF\u0900-\u097F.-]+){0,2})\s+(?:mein|me|ka|ki|ke|la|le)\s*[.?]?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (postpositionMatch != null) {
      final cand = _cleanLocationCandidate(postpositionMatch.group(1)!);
      if (cand != null) return cand;
    }

    return null;
  }

  static String? _cleanLocationCandidate(String candidate) {
    var cleaned = candidate
        .replaceAll(RegExp(r'^(the|a|an)\s+', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^\w\s\u0B80-\u0BFF\u0900-\u097F.-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length < 2) return null;

    final words = cleaned.split(RegExp(r'\s+'));

    const invalidCityTokens = {
      'can',
      'could',
      'tell',
      'me',
      'what',
      'whats',
      "what's",
      'is',
      'are',
      'was',
      'were',
      'how',
      'show',
      'check',
      'you',
      'your',
      'i',
      'please',
      'give',
      'want',
      'know',
      'see',
      'get',
      'like',
      'the',
      'a',
      'an',
      'current',
      'today',
      'now',
      'tonight',
      'tomorrow',
      'weather',
      'forecast',
      'temperature',
      'rain',
      'climate',
      'here',
      'there',
      'outside',
      'city',
      'region',
      'area',
      'place',
      'live',
      'epdi',
      'varuma',
      'kaisa',
      'hai',
      'hogi',
      'kya',
      'aaj',
      'mausam',
    };

    // Strip any leading question/filler tokens that may have been captured
    while (words.isNotEmpty &&
        invalidCityTokens.contains(words.first.toLowerCase())) {
      words.removeAt(0);
    }

    // Strip any trailing question/filler tokens
    while (words.isNotEmpty &&
        invalidCityTokens.contains(words.last.toLowerCase())) {
      words.removeLast();
    }

    if (words.isEmpty || words.length > 3) return null;

    final result = words.join(' ').trim();
    if (result.length < 2) return null;
    return result;
  }

  /// Live sports scores and match results.
  SearchIntentResult? _checkSportsIntent(String lower, String original) {
    final hasSportKeyword =
        lower.contains('cricket') ||
        RegExp(r'\bipl\b').hasMatch(lower) ||
        lower.contains('world cup') ||
        lower.contains('match score') ||
        lower.contains('live score') ||
        lower.contains('football match') ||
        RegExp(r'\bfifa\b').hasMatch(lower) ||
        lower.contains('who won the match') ||
        lower.contains('score of') ||
        lower.contains('tournament winner') ||
        // Tamil
        original.contains('கிரிக்கெட்') ||
        original.contains('ஸ்கோர்') ||
        original.contains('யார் வென்றது') ||
        original.contains('போட்டி முடிவு') ||
        // Tanglish
        lower.contains('match yaar jeyicha') ||
        lower.contains('match score enna') ||
        lower.contains('yaar win pannanga') ||
        // Hindi
        original.contains('मैच का स्कोर') ||
        original.contains('कौन जीता') ||
        original.contains('मैच का नतीजा') ||
        // Hinglish
        lower.contains('match kaun jeeta') ||
        lower.contains('score kya hai') ||
        lower.contains('match update');

    if (hasSportKeyword) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.sports,
        query: original,
        reason: 'Detected real-time sports score or tournament result inquiry',
      );
    }
    return null;
  }

  /// Prices, commodities, exchange rates, and stock markets.
  SearchIntentResult? _checkPriceMarketIntent(String lower, String original) {
    final hasPriceKeyword =
        // English
        lower.contains('stock price') ||
        lower.contains('share price') ||
        RegExp(
          r'\b(usd|eur|gbp|inr|jpy|aud|cad|btc|eth)\s+(to|in)\s+(usd|eur|gbp|inr|jpy|aud|cad)\b',
          caseSensitive: false,
        ).hasMatch(lower) ||
        ((lower.contains('price') ||
                lower.contains('rate') ||
                lower.contains('cost of')) &&
            (lower.contains('today') ||
                lower.contains('current') ||
                lower.contains('gold') ||
                lower.contains('silver') ||
                lower.contains('petrol') ||
                lower.contains('diesel') ||
                lower.contains('bitcoin') ||
                lower.contains('crypto') ||
                lower.contains('dollar') ||
                lower.contains('nifty') ||
                lower.contains('sensex'))) ||
        // Tamil
        original.contains('தங்கம் விலை') ||
        original.contains('தங்கத்தின் விலை') ||
        original.contains('வெள்ளி விலை') ||
        original.contains('பெட்ரோல் விலை') ||
        original.contains('விலை நிலவரம்') ||
        original.contains('பங்கு சந்தை') ||
        // Tanglish: e.g. "innaiku chennai gold rate enna", "ippo bitcoin price evlo"
        ((lower.contains('gold') ||
                lower.contains('silver') ||
                lower.contains('petrol') ||
                lower.contains('bitcoin') ||
                lower.contains('thangam')) &&
            (lower.contains('rate') ||
                lower.contains('price') ||
                lower.contains('vilai') ||
                lower.contains('evlo'))) ||
        lower.contains('gold rate') ||
        lower.contains('petrol price') ||
        // Hindi
        original.contains('सोने का भाव') ||
        original.contains('चांदी का भाव') ||
        original.contains('पेट्रोल का दाम') ||
        original.contains('शेयर मार्केट') ||
        // Hinglish
        lower.contains('sone ka bhav') ||
        lower.contains('gold ka rate') ||
        lower.contains('petrol ka rate') ||
        lower.contains('share market');

    if (hasPriceKeyword) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.priceMarket,
        query: original,
        reason: 'Detected real-time commodity, price, or market inquiry',
      );
    }
    return null;
  }

  /// News and breaking events.
  SearchIntentResult? _checkNewsIntent(String lower, String original) {
    // Flexible regex for "latest [topic] news", "current [topic] news", "breaking news", etc.
    // Handles e.g. "latest news", "latest AI news", "latest tech news", "breaking news today"
    final hasFlexibleNewsPhrase = RegExp(
      r'\b(latest|current|breaking|recent)\s+([a-zA-Z0-9\s]{0,25})\s*news\b',
      caseSensitive: false,
    ).hasMatch(lower);

    final hasNewsKeyword =
        hasFlexibleNewsPhrase ||
        lower.contains('news about') ||
        lower.contains('news on') ||
        lower.contains('recent developments') ||
        lower.contains('what happened today') ||
        lower.contains('what happened yesterday') ||
        RegExp(
          r'\bwhat\s+happened\b.{0,30}\b(today|yesterday|recently)\b',
          caseSensitive: false,
        ).hasMatch(lower) ||
        lower.contains('current headlines') ||
        // Tamil native
        original.contains('செய்திகள்') ||
        original.contains('முக்கிய செய்திகள்') ||
        original.contains('இன்றைய செய்தி') ||
        original.contains('இன்று என்ன நடந்தது') ||
        original.contains('நடப்பு நிகழ்வுகள்') ||
        // Tanglish: e.g. "ippo latest AI news enna", "inaiku news enna", "latest news sollu"
        ((lower.contains('latest') ||
                lower.contains('ippo') ||
                lower.contains('inaiku') ||
                lower.contains('innaiku') ||
                lower.contains('today') ||
                lower.contains('current')) &&
            (lower.contains('news') ||
                lower.contains('seithi') ||
                lower.contains('updates'))) ||
        lower.contains('enna nadandhuchu') ||
        lower.contains('enna nadakuthu') ||
        // Hindi native
        original.contains('ताज़ा खबर') ||
        original.contains('ताजा खबर') ||
        original.contains('ताज़ा समाचार') ||
        original.contains('ताजा समाचार') ||
        original.contains('मुख्य खबर') ||
        original.contains('आज की खबर') ||
        original.contains('आज का समाचार') ||
        original.contains('हालिया घटना') ||
        original.contains('लेटेस्ट न्यूज़') ||
        // Hinglish: e.g. "aaj ki latest khabar", "abhi ki taaza news"
        ((lower.contains('latest') ||
                lower.contains('aaj') ||
                lower.contains('abhi') ||
                lower.contains('taaza')) &&
            (lower.contains('khabar') ||
                lower.contains('samachar') ||
                lower.contains('update'))) ||
        lower.contains('aaj kya hua');

    if (hasNewsKeyword) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.currentNews,
        query: original,
        reason: 'Detected current news or real-time event inquiry',
      );
    }
    return null;
  }

  /// Current politicians, public officials, ministers, and CEOs.
  SearchIntentResult? _checkPoliticalIntent(String lower, String original) {
    final hasCurrentOfficialKeyword =
        (lower.contains('who is the current') ||
            lower.contains('who is current') ||
            lower.contains('current prime minister') ||
            lower.contains('current president') ||
            lower.contains('current chief minister') ||
            lower.contains('current governor') ||
            lower.contains('current ceo of') ||
            RegExp(
              r'\bwho\s+is\s+(?:the\s+)?ceo\s+of\b',
              caseSensitive: false,
            ).hasMatch(lower)) ||
        // Direct or historical officeholder queries ("cm of Tamil Nadu", "Who was Tamil Nadu CM in 1995?")
        RegExp(
          r'\b(cm|pm|chief\s+minister|prime\s+minister|president|governor)\s+(of|for)\s+[a-z]{2,}',
          caseSensitive: false,
        ).hasMatch(lower) ||
        RegExp(
          r'\b(who\s+was\s+(the\s+)?)(cm|pm|chief\s+minister|prime\s+minister|president|governor)\b',
          caseSensitive: false,
        ).hasMatch(lower) ||
        RegExp(
          r'\b[a-z]{3,}(?:\s+[a-z]{3,})?\s+(cm|pm|chief\s+minister|prime\s+minister|governor|president)\s+in\s+(19\d{2}|20\d{2})\b',
          caseSensitive: false,
        ).hasMatch(lower) ||
        RegExp(
          r'\b(tamil\s*nadu|tn|india|kerala|karnataka|andhra|telangana|maharashtra|delhi|usa|us|uk)\s+(cm|pm|chief\s+minister|prime\s+minister|governor|president)\b',
          caseSensitive: false,
        ).hasMatch(lower) ||
        // Tamil (with or without explicit "தற்போதைய")
        ((original.contains('தற்போதைய') ||
                original.contains('இப்போதைய') ||
                original.contains('நடப்பு') ||
                original.contains('யார்') ||
                original.contains('பெயர்')) &&
            (original.contains('முதல்வர்') ||
                original.contains('முதலமைச்சர்') ||
                original.contains('பிரதமர்') ||
                original.contains('ஆளுநர்'))) ||
        // Tanglish: "current cm", "ippo yaaru cm", "tamil nadu cm yaaru", "tn cm full name sollu"
        ((RegExp(r'\b(cm|pm)\b', caseSensitive: false).hasMatch(lower) ||
                lower.contains('chief minister') ||
                lower.contains('prime minister')) &&
            (lower.contains('current') ||
                lower.contains('ippo') ||
                lower.contains('ipo') ||
                lower.contains('yaaru') ||
                lower.contains('yaru') ||
                lower.contains('full name') ||
                lower.contains('sollu') ||
                lower.contains('who is'))) ||
        // Hindi
        ((original.contains('वर्तमान') || original.contains('अभी')) &&
            (original.contains('प्रधानमंत्री') ||
                original.contains('राष्ट्रपति') ||
                original.contains('मुख्यमंत्री'))) ||
        // Hinglish
        ((lower.contains('cm') ||
                lower.contains('pm') ||
                lower.contains('minister') ||
                lower.contains('chief minister') ||
                lower.contains('pradhan mantri')) &&
            (lower.contains('current') ||
                lower.contains('abhi') ||
                lower.contains('kaun')));

    if (hasCurrentOfficialKeyword) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.politicalPublicOfficial,
        query: original,
        reason:
            'Detected current public official or political leadership inquiry',
      );
    }
    return null;
  }

  /// Recent software, OS, smartphone, or hardware releases.
  SearchIntentResult? _checkRecentTechReleaseIntent(
    String lower,
    String original,
  ) {
    final hasTechRelease =
        (lower.contains('new features in') ||
            lower.contains('what is new in') ||
            lower.contains('release date of') ||
            (lower.contains('when was') && lower.contains('released')) ||
            lower.contains('latest update in') ||
            (lower.contains('latest') &&
                (lower.contains('model') ||
                    lower.contains('release') ||
                    lower.contains('version')))) &&
        (lower.contains('flutter') ||
            lower.contains('dart') ||
            lower.contains('android') ||
            lower.contains('ios') ||
            lower.contains('iphone') ||
            lower.contains('pixel') ||
            lower.contains('samsung') ||
            lower.contains('gemma') ||
            lower.contains('gemini') ||
            lower.contains('claude') ||
            lower.contains('chatgpt') ||
            lower.contains('deepseek') ||
            lower.contains('copilot') ||
            lower.contains('ai model') ||
            lower.contains('llm'));

    if (hasTechRelease) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.recentTechRelease,
        query: original,
        reason: 'Detected recent technological or product release inquiry',
      );
    }
    return null;
  }

  /// General time-sensitive queries anchored to current timeline (e.g. today, right now, 2026).
  SearchIntentResult? _checkGeneralTimeSensitiveIntent(
    String lower,
    String original,
  ) {
    final hasTimeAnchor =
        RegExp(r'\btoday\b').hasMatch(lower) ||
        lower.contains('right now') ||
        lower.contains('today\'s') ||
        lower.contains('happening today') ||
        lower.contains('scheduled for 2026') ||
        lower.contains('in 2026') ||
        RegExp(r'\b(inaiku|innaiku|aaj)\b').hasMatch(lower) ||
        original.contains('இன்று') ||
        original.contains('இப்போது') ||
        original.contains('2026 இல்') ||
        original.contains('आज') ||
        original.contains('अभी');

    if (hasTimeAnchor) {
      final isInfoSeeking =
          original.trim().endsWith('?') ||
          RegExp(
            r'\b(what|who|when|where|which|how|is|are|does|will|tell\s+me|enna|yaaru|eppo|kya|kaun|kab)\b',
            caseSensitive: false,
          ).hasMatch(lower) ||
          original.contains('என்ன') ||
          original.contains('யார்') ||
          original.contains('எப்போது') ||
          original.contains('எங்கே') ||
          original.contains('क्या') ||
          original.contains('कौन') ||
          original.contains('कब') ||
          original.contains('कहाँ');

      final hasLiveFactNoun =
          lower.contains('date') ||
          lower.contains('day') ||
          lower.contains('time') ||
          lower.contains('election') ||
          lower.contains('status') ||
          lower.contains('event') ||
          lower.contains('meeting') ||
          lower.contains('launch') ||
          lower.contains('exam date') ||
          lower.contains('winner') ||
          lower.contains('standings') ||
          lower.contains('result') ||
          lower.contains('nobel') ||
          lower.contains('oscar') ||
          lower.contains('holiday') ||
          lower.contains('aqi') ||
          lower.contains('air quality') ||
          lower.contains('schedule') ||
          lower.contains('sunrise') ||
          lower.contains('sunset') ||
          original.contains('தேதி') ||
          original.contains('தேர்தல்') ||
          original.contains('நிகழ்வு') ||
          original.contains('விருது') ||
          original.contains('முடிவு') ||
          original.contains('तारीख') ||
          original.contains('चुनाव') ||
          original.contains('पुरस्कार') ||
          original.contains('परिणाम');

      if (isInfoSeeking || hasLiveFactNoun) {
        return SearchIntentResult(
          shouldSearch: true,
          intentType: SearchIntentType.timeSensitiveFact,
          query: original,
          reason: 'Detected time-sensitive factual or today-anchored inquiry',
        );
      }
    }
    return null;
  }

  // =========================================================================
  // HELPER ANCHOR CHECKS
  // =========================================================================

  bool _hasImmediateLiveTemporalAnchor(String lower) {
    return lower.contains('today') ||
        lower.contains('right now') ||
        lower.contains('latest news') ||
        lower.contains('current version');
  }

  bool _hasStrongCurrentAnchor(String lower, String original) {
    return lower.contains('today') ||
        lower.contains('tomorrow') ||
        lower.contains('right now') ||
        lower.contains('currently') ||
        lower.contains('this week') ||
        lower.contains('weather') ||
        lower.contains('forecast') ||
        lower.contains('temperature') ||
        lower.contains('price') ||
        lower.contains('rate') ||
        lower.contains('score') ||
        lower.contains('2026') ||
        lower.contains('latest') ||
        lower.contains('current') ||
        lower.contains('newest') ||
        lower.contains('recent') ||
        lower.contains('version') ||
        lower.contains('release') ||
        _hasTamilLiveAnchor(original) ||
        _hasHindiLiveAnchor(original);
  }

  /// In-depth product, tool, and service research (e.g. reviews, comparisons, buying guides).
  SearchIntentResult? _checkProductResearchIntent(
    String lower,
    String original,
  ) {
    final hasProductKeyword =
        (lower.contains('review') ||
            lower.contains('comparison') ||
            lower.contains('specs') ||
            lower.contains('specifications') ||
            lower.contains('vs ') ||
            lower.contains('versus') ||
            lower.contains('buying guide') ||
            lower.contains('worth buying')) &&
        (lower.contains('best ') ||
            lower.contains('top ') ||
            lower.contains('phone') ||
            lower.contains('laptop') ||
            lower.contains('headphones') ||
            lower.contains('camera') ||
            lower.contains('gadget') ||
            lower.contains('2025') ||
            lower.contains('2026'));

    if (hasProductKeyword) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.productAndServiceResearch,
        query: original,
        reason: 'Detected in-depth product, tool, or service research inquiry',
        confidence: 0.95,
      );
    }
    return null;
  }

  /// Direct link and navigation requests (e.g. "SearchMob GitHub link", "official documentation").
  SearchIntentResult? _checkNavigationAndLinkIntent(
    String lower,
    String original,
  ) {
    final hasLinkKeywords =
        lower.contains('github link') ||
        lower.contains('github repo') ||
        lower.contains('github repository') ||
        lower.contains('official link') ||
        lower.contains('official website') ||
        lower.contains('download page') ||
        lower.contains('download link') ||
        lower.contains('official documentation') ||
        lower.contains('documentation link') ||
        // Tanglish
        lower.contains('github link venum') ||
        lower.contains('link venum') ||
        lower.contains('link kudunga') ||
        lower.contains('website link') ||
        // Hindi / Hinglish
        lower.contains('github link chahiye') ||
        lower.contains('official link chahiye') ||
        lower.contains('website batao');

    if (hasLinkKeywords) {
      var cleanQuery = original
          .replaceAll(
            RegExp(
              r'\b(give me the|give me|find the|enakku|venum|kudunga|chahiye|batao|open the)\b',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      if (cleanQuery.isEmpty) cleanQuery = original;

      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.navigationAndLinkRequest,
        query: cleanQuery,
        reason:
            'Detected direct navigation, official repository, or link retrieval request',
        confidence: 0.98,
      );
    }
    return null;
  }

  /// Explicit user instruction to search the web ("yeah search for that", "check online", "google this").
  SearchIntentResult? _checkExplicitSearchIntent(
    String lower,
    String original,
    List<ChatMessage>? history,
  ) {
    const resolver = ConversationContextResolver();
    if (!resolver.isExplicitSearchRequest(original)) return null;

    // If the user included an explicit topic (e.g. "search online for weather in Tokyo"),
    // extract and search for that topic rather than falling back to an earlier turn.
    final explicitTopicMatch = RegExp(
      r'^(?:please\s+)?(?:search(?:\s+online|\s+the\s+web)?|check\s+online|google)\s+(?:for|about)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(original.trim());
    final explicitTopic = explicitTopicMatch?.group(1)?.trim();
    final isAnaphoricTopic =
        explicitTopic == null ||
        RegExp(
          r'^(that|it|this|this\s+topic|for\s+me)(?:\s+(?:again|now|please|online))*$',
          caseSensitive: false,
        ).hasMatch(explicitTopic);

    final snapshot = resolver.resolve(history);
    final targetSubject = !isAnaphoricTopic
        ? explicitTopic
        : (snapshot.pendingSearchSubject ??
              snapshot.activeEntity ??
              snapshot.lastUserQuery ??
              original);

    return SearchIntentResult(
      shouldSearch: true,
      intentType: SearchIntentType.explicitSearchRequest,
      query: targetSubject,
      reason:
          'Explicit user instruction to search the web (target: $targetSubject)',
      confidence: 1.0,
      isManualOverride: true,
    );
  }

  /// Multi-turn contextual follow-up resolution using [ConversationContextResolver].
  SearchIntentResult? _checkContextualFollowUpIntent({
    required String lower,
    required String original,
    required List<ChatMessage>? history,
  }) {
    if (history == null || history.isEmpty) return null;

    const resolver = ConversationContextResolver();
    final snapshot = resolver.resolve(history);

    // 0. Location response to pending weather clarification ("Chennai", "in Tokyo", "Mumbai")
    if (snapshot.isAwaitingWeatherLocation &&
        resolver.isWeatherLocationReply(original, snapshot)) {
      final city = resolver.cleanLocationReply(original);
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.weather,
        query: 'weather in $city',
        resolvedLocation: city,
        reason: 'Resolved location "$city" for pending weather query',
        confidence: 0.98,
      );
    }

    // 1. Extraction or formatting follow-up (e.g. "Just tell his name.", "Summarize it.")
    // Strictly do NOT perform web search!
    if (resolver.isExtractionFollowUp(original, snapshot) ||
        _isExtractionOrFormattingFollowUp(lower, original)) {
      return SearchIntentResult.noSearch(
        original,
        intentType: SearchIntentType.localKnowledge,
        reason:
            'Contextual follow-up requests formatting, extraction, or summarization of previous response',
      );
    }

    // 2. Pending task continuation ("ok tell" after an unfulfilled search promise or failed search)
    // or explicit search retry ("yeah search for that", "check online")
    if (resolver.isPendingTaskContinuation(original, snapshot) ||
        resolver.isExplicitSearchRequest(original)) {
      final target =
          snapshot.pendingSearchSubject ??
          snapshot.activeEntity ??
          snapshot.lastUserQuery ??
          original;
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.explicitSearchRequest,
        query: target,
        reason: 'Pending or explicit search instruction for context: $target',
        confidence: 0.95,
      );
    }

    // 3. New factual follow-up that requires fresh web search (e.g. "When did he become CM?")
    if (resolver.isNewFactualFollowUp(original, snapshot)) {
      final enrichedQuery = resolver.resolveEnrichedSearchQuery(
        query: original,
        snapshot: snapshot,
      );

      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.contextualFollowUp,
        query: enrichedQuery,
        reason:
            'Contextual follow-up resolved with entity: ${snapshot.activeEntity}',
        confidence: 0.95,
      );
    }

    // 3b. "What about tomorrow?" / "What about Mumbai?" / "And tomorrow?" topic-carrying follow-ups
    final whatAboutMatch = RegExp(
      r'^(?:what|how)\s+about\s+(.+?)\??$|^and\s+(?:in\s+)?([A-Za-z][A-Za-z\s]{1,30}?)\s*\??$|^(?:and\s+)?(tomorrow|today|yesterday|this\s+weekend|next\s+week|நாளைக்கு?|कल)\s*\??$',
      caseSensitive: false,
    ).firstMatch(lower);
    if (whatAboutMatch != null && snapshot.lastUserQuery != null) {
      final tail =
          (whatAboutMatch.group(1) ??
                  whatAboutMatch.group(2) ??
                  whatAboutMatch.group(3) ??
                  '')
              .replaceAll(RegExp(r'[?!.]+$'), '')
              .trim();
      final prevLower = snapshot.lastUserQuery!.toLowerCase();
      final priorAssistantLower =
          (extractPriorAssistantText(history) ?? '').toLowerCase();
      final prevWasWeather =
          prevLower.contains('weather') ||
          prevLower.contains('forecast') ||
          prevLower.contains('temperature') ||
          prevLower.contains('mausam') ||
          snapshot.lastUserQuery!.contains('வானிலை') ||
          snapshot.lastUserQuery!.contains('मौसम') ||
          priorAssistantLower.contains('weather') ||
          priorAssistantLower.contains('forecast') ||
          priorAssistantLower.contains('°c') ||
          priorAssistantLower.contains('°f');
      if (prevWasWeather && tail.isNotEmpty) {
        final isTemporal = RegExp(
          r'^(?:tomorrow|today|yesterday|this\s+weekend|next\s+week|tonight|நாளைக்கு?|कल)$',
          caseSensitive: false,
        ).hasMatch(tail);
        if (isTemporal) {
          final prevLoc = extractWeatherLocation(snapshot.lastUserQuery!) ?? '';
          final resolved = prevLoc.isNotEmpty
              ? '$prevLoc weather $tail'
              : 'weather $tail';
          return SearchIntentResult(
            shouldSearch: true,
            intentType: SearchIntentType.weather,
            query: resolved,
            resolvedLocation: prevLoc.isNotEmpty ? prevLoc : null,
            reason: 'Resolved temporal follow-up "$tail" on prior weather topic',
            confidence: 0.94,
            decisionSource: 'context',
          );
        } else {
          final cleanLoc =
              tail.replaceAll(RegExp(r'^(?:in|at|for)\s+'), '').trim();
          final periodMatch = RegExp(
            r'\b(tomorrow|today|yesterday|this\s+weekend|next\s+week|tonight|நாளைக்கு?|कल)\b',
            caseSensitive: false,
          ).firstMatch('$prevLower $priorAssistantLower');
          final preservedPeriod = periodMatch?.group(1)?.toLowerCase();
          final resolvedQuery = preservedPeriod != null
              ? '$cleanLoc weather $preservedPeriod'
              : 'weather in $cleanLoc';
          return SearchIntentResult(
            shouldSearch: true,
            intentType: SearchIntentType.weather,
            query: resolvedQuery,
            resolvedLocation: cleanLoc,
            reason: preservedPeriod != null
                ? 'Resolved location follow-up "$cleanLoc" preserving "$preservedPeriod" on prior weather topic'
                : 'Resolved location follow-up "$cleanLoc" on prior weather topic',
            confidence: 0.94,
            decisionSource: 'context',
          );
        }
      }
    }

    // 4. Legacy pronoun fallback across turns (only if preceding turn had search or search failure)
    final hadPriorSearch =
        (snapshot.previousSources != null &&
            snapshot.previousSources!.isNotEmpty) ||
        snapshot.previousSearchFailed;
    if (!hadPriorSearch) return null;

    final hasLegacyFollowUp =
        RegExp(
          r'\b(he|she|they|it|his|her|their|this|that|him|the same)\b',
          caseSensitive: false,
        ).hasMatch(lower) ||
        lower.startsWith('when did ') ||
        RegExp(
          r'^who\s+is\s+(?:he|she|they|that|this|the\s+(?:ceo|president|pm|cm|owner|founder)\s*\??)$',
          caseSensitive: false,
        ).hasMatch(lower) ||
        lower.startsWith('what about ') ||
        lower.startsWith('how old is ') ||
        lower.startsWith('where did ') ||
        lower.startsWith('how much ') ||
        lower.startsWith('why did ') ||
        lower.startsWith('and ') ||
        // Tamil / Tanglish
        original.contains('அவர்') ||
        original.contains('இவர்') ||
        lower.contains('avaru') ||
        lower.contains('avar') ||
        lower.contains('adhu') ||
        lower.contains('idhu') ||
        lower.contains('eppo') ||
        // Hindi / Hinglish
        original.contains('वो') ||
        original.contains('वह') ||
        lower.contains('woh') ||
        lower.contains('kab');

    if (hasLegacyFollowUp && snapshot.activeEntity != null) {
      final enrichedQuery = '$original (${snapshot.activeEntity})';
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.contextualFollowUp,
        query: enrichedQuery,
        reason:
            'Contextual follow-up resolved with entity: ${snapshot.activeEntity}',
        confidence: 0.95,
      );
    }

    return null;
  }

  /// Extracts the focal entity/subject from the prior turn for follow-up search resolution.
  String _extractSubjectFromPreviousTurn(
    String prevUser,
    String? prevAssistant,
  ) {
    var subject = prevUser
        .replaceAll(
          RegExp(
            r'^(who is the current|who is current|who is the|who is|what is the current|what is the|what is|tell me about|who won the)\s+',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll('?', '')
        .trim();

    if (subject.isEmpty && prevAssistant != null && prevAssistant.isNotEmpty) {
      final firstLine = prevAssistant.split('\n').first;
      subject = firstLine.length > 50
          ? firstLine.substring(0, 50).trim()
          : firstLine.trim();
    }

    return subject.isEmpty ? 'previous topic' : subject;
  }

  bool _hasTamilLiveAnchor(String original) {
    return original.contains('இன்று') ||
        original.contains('இப்போது') ||
        original.contains('சமீபத்திய') ||
        original.contains('நடப்பு');
  }

  bool _hasHindiLiveAnchor(String original) {
    return original.contains('आज') ||
        original.contains('अभी') ||
        original.contains('ताज़ा') ||
        original.contains('वर्तमान');
  }

  /// Detects follow-up instructions requesting concise extraction, reformatting,
  /// elaboration, or summarization of what the assistant ALREADY answered.
  /// Such instructions should NOT execute a new web search!
  bool _isExtractionOrFormattingFollowUp(String lower, String original) {
    // Name extraction instructions: "Just tell his name", "Just the name", "Tell his name", "What is his name", "His name?"
    final isNameExtract =
        RegExp(
          r'^\s*(just\s+)?(tell\s+|give\s+|say\s+)?(me\s+)?(his|her|their|its|the)?\s*name\b',
          caseSensitive: false,
        ).hasMatch(lower) ||
        lower == 'his name' ||
        lower == 'his name?' ||
        lower == 'her name' ||
        lower == 'her name?' ||
        lower == 'just the name' ||
        lower == 'only the name' ||
        lower == 'name only' ||
        lower == 'just name';

    // Summarization or brevity instructions: "Summarize it", "In short", "Briefly", "Explain more"
    final isSummaryOrElaboration = RegExp(
      r'^\s*(summarize(\s+it)?|summary|in\s+short|briefly|explain\s+more|elaborate|tell\s+me\s+more|more\s+details|give\s+more\s+details)\b',
      caseSensitive: false,
    ).hasMatch(lower);

    // Simple date extraction: "Just tell the date", "Give me the date", "What date?"
    final isDateExtract = RegExp(
      r'^\s*(just\s+)?(tell|give|say)?\s*(me\s+)?(the\s+)?date\b',
      caseSensitive: false,
    ).hasMatch(lower);

    // Tamil / Tanglish: "name mattum sollu", "peru mattum", "short-ah sollu", "vilakkama sollu", "per enna"
    final isTamilExtract =
        lower.contains('name mattum') ||
        lower.contains('peru mattum') ||
        lower.contains('per enna') ||
        lower.contains('avaroda peru') ||
        lower.contains('short ah') ||
        lower.contains('short-ah') ||
        lower.contains('brief ah') ||
        lower.contains('vilakkama') ||
        original.contains('பெயர் மட்டும்') ||
        original.contains('சுருக்கமாக') ||
        original.contains('விளக்கமாக');

    // Hindi / Hinglish: "sirf naam", "naam batao", "unka naam", "chhote mein batao", "aur batao"
    final isHindiExtract =
        lower.contains('sirf naam') ||
        lower.contains('naam batao') ||
        lower.contains('unka naam') ||
        lower.contains('chhote mein') ||
        lower.contains('aur batao') ||
        original.contains('सिर्फ नाम') ||
        original.contains('नाम बताओ') ||
        original.contains('संक्षेप में');

    return isNameExtract ||
        isSummaryOrElaboration ||
        isDateExtract ||
        isTamilExtract ||
        isHindiExtract;
  }

  /// Game, app, and product recommendations (multiplayer games, mobile apps, etc.)
  SearchIntentResult? _checkRecommendationIntent(
    String lower,
    String original,
  ) {
    final hasGameInquiry =
        lower.contains('multiplayer game') ||
        lower.contains('multiplayer games') ||
        lower.contains('games to play with friends') ||
        lower.contains('games with friends') ||
        lower.contains('online game') ||
        lower.contains('online games') ||
        lower.contains('best games') ||
        lower.contains('mobile games') ||
        lower.contains('android games') ||
        lower.contains('pc games') ||
        lower.contains('co-op games') ||
        lower.contains('coop games') ||
        original.contains('விளையாட்டுகள்') ||
        original.contains('கேம்ஸ்') ||
        original.contains('खेल');

    final hasProductRecommendation =
        lower.contains('best smartphone') ||
        lower.contains('best phone') ||
        lower.contains('best laptop') ||
        lower.contains('recommend some games') ||
        lower.contains('recommend games') ||
        lower.contains('recommend multiplayer') ||
        lower.contains('suggest some games') ||
        lower.contains('suggest multiplayer');

    if (hasGameInquiry || hasProductRecommendation) {
      return SearchIntentResult(
        shouldSearch: true,
        intentType: SearchIntentType.recommendations,
        query: original,
        reason:
            'Detected game or product recommendation inquiry requiring current web knowledge',
        confidence: 0.95,
      );
    }
    return null;
  }

  /// Public helper to check whether [query] is an extraction/clarification follow-up on prior conversation.
  bool isExtractionOrFormattingFollowUp(String query) {
    return _isExtractionOrFormattingFollowUp(
      query.trim().toLowerCase(),
      query.trim(),
    );
  }

  /// Extracts the focal entity/subject from recent conversation history.
  String? extractPriorSubject(List<ChatMessage>? history) {
    if (history == null || history.isEmpty) return null;
    for (var i = history.length - 1; i >= 0; i--) {
      final msg = history[i];
      if (msg.sender == ChatSender.user) {
        return _extractSubjectFromPreviousTurn(msg.text, null);
      }
    }
    return null;
  }

  /// Extracts the immediately preceding assistant's response text.
  String? extractPriorAssistantText(List<ChatMessage>? history) {
    if (history == null || history.isEmpty) return null;
    for (var i = history.length - 1; i >= 0; i--) {
      final msg = history[i];
      if (msg.sender != ChatSender.user && msg.text.trim().isNotEmpty) {
        return msg.text.trim();
      }
    }
    return null;
  }
}
