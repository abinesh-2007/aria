/// Deterministic, timezone-safe Search Query Planner for ARIA SearchMob.
///
/// Transforms short, ambiguous, or multilingual user questions (e.g.
/// "cm of Tamil Nadu", "தமிழ்நாடு முதல்வர் யார்?", "TN CM full name sollu")
/// into clean primary and bounded recovery queries without hardcoding any
/// factual answers or political names.
library;

import 'search_intent.dart';

/// Structured plan produced for a single SearchMob turn.
class SearchQueryPlan {
  /// Original user question.
  final String originalQuery;

  /// Ordered, deduplicated search queries (index 0 = primary, 1..2 = bounded recovery).
  final List<String> candidates;

  /// Whether the question asks for a current political/public officeholder.
  final bool isCurrentOfficeholder;

  /// Whether the question explicitly targets a historical period/year.
  final bool isHistorical;

  /// Search category from intent routing.
  final SearchIntentType intentType;

  /// Optional resolved geographic location for location-sensitive searches (e.g. weather).
  final String? resolvedLocation;

  /// Maximum recovery follow-up queries allowed after the primary query.
  static const int maxRecoveryQueries = 2;

  const SearchQueryPlan({
    required this.originalQuery,
    required this.candidates,
    required this.isCurrentOfficeholder,
    required this.isHistorical,
    required this.intentType,
    this.resolvedLocation,
  });

  String get primaryQuery =>
      candidates.isNotEmpty ? candidates.first : originalQuery;

  List<String> get recoveryQueries => candidates.length > 1
      ? candidates.sublist(
          1,
          candidates.length.clamp(1, 1 + maxRecoveryQueries),
        )
      : const [];
}

class SearchQueryPlanner {
  const SearchQueryPlanner();

  static final RegExp _historicalYearRegex = RegExp(
    r'\b(18\d{2}|19\d{2}|200\d|201\d)\b',
  );
  static final RegExp _pastTenseOfficeRegex = RegExp(
    r'\b(was|were|former|previous|ex-|first|who\s+was)\b',
    caseSensitive: false,
  );
  static final RegExp _officeholderRegex = RegExp(
    r'\b(chief\s+minister|prime\s+minister|president|governor|cm|pm|ceo|mayor|minister)\b',
    caseSensitive: false,
  );

  /// Plans a primary search query and up to 2 distinct bounded recovery queries.
  ///
  /// Uses an injectable [now] clock for deterministic year formatting when
  /// freshness refinement is appropriate.
  SearchQueryPlan plan({
    required String query,
    required SearchIntentType intentType,
    String? resolvedLocation,
    DateTime? now,
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchQueryPlan(
        originalQuery: trimmed,
        candidates: const [],
        isCurrentOfficeholder: false,
        isHistorical: false,
        intentType: intentType,
        resolvedLocation: resolvedLocation,
      );
    }

    final currentYear = (now ?? DateTime.now()).year;
    final lower = trimmed.toLowerCase();

    final isHistorical =
        _historicalYearRegex.hasMatch(lower) ||
        _pastTenseOfficeRegex.hasMatch(lower);

    final hasTamilOffice =
        trimmed.contains('முதல்வர்') ||
        trimmed.contains('முதலமைச்சர்') ||
        trimmed.contains('பிரதமர்') ||
        trimmed.contains('ஆளுநர்');
    final hasHindiOffice =
        trimmed.contains('मुख्यमंत्री') ||
        trimmed.contains('प्रधानमंत्री') ||
        trimmed.contains('राष्ट्रपति');

    final isOfficeholder =
        _officeholderRegex.hasMatch(lower) || hasTamilOffice || hasHindiOffice;
    final isCurrentOfficeholder = isOfficeholder && !isHistorical;

    final normalized = _normalizeQuery(trimmed);
    final candidates = <String>[];

    void addCandidate(String candidate) {
      final clean = candidate.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isEmpty) return;
      final key = clean.toLowerCase();
      if (candidates.any((c) => c.toLowerCase() == key)) return;
      if (candidates.length < 1 + SearchQueryPlan.maxRecoveryQueries) {
        candidates.add(clean);
      }
    }

    if (isCurrentOfficeholder) {
      // Primary: clean explicit current officeholder query with official/current anchor
      final coreSubject = _stripQuestionFiller(normalized);
      final withCurrent = coreSubject.toLowerCase().contains('current')
          ? '$coreSubject official government'
          : '$coreSubject current official government';
      addCandidate(withCurrent);

      // Recovery 1: clean core subject (e.g. "current Prime Minister of India")
      final simpleCurrent = coreSubject.toLowerCase().contains('current')
          ? coreSubject
          : 'current $coreSubject';
      if (simpleCurrent.length >= 4 &&
          simpleCurrent.toLowerCase() != withCurrent.toLowerCase()) {
        addCandidate(simpleCurrent);
      }

      // Recovery 2: explicit full-name / incumbent confirmation with current year
      addCandidate('who is current $coreSubject $currentYear');
    } else if (isHistorical) {
      // Historical queries MUST NOT inject "current" or the present year
      addCandidate(normalized);
      final stripped = _stripQuestionFiller(normalized);
      if (isOfficeholder) {
        if (stripped != normalized) {
          addCandidate(stripped);
        }
        addCandidate('$stripped tenure list');
      } else if (stripped != normalized) {
        addCandidate('$stripped history');
      }
    } else if (intentType == SearchIntentType.weather) {
      final loc = (resolvedLocation != null && resolvedLocation.trim().isNotEmpty)
          ? resolvedLocation.trim()
          : _extractLocationHint(normalized);
      final hasTomorrow = RegExp(r'\b(tomorrow|nalai|naalai|kal|நாளை|कल)\b',
              caseSensitive: false)
          .hasMatch(trimmed);
      final period = hasTomorrow ? 'tomorrow forecast' : 'today current weather temperature';
      if (loc != null && loc.isNotEmpty) {
        addCandidate('$loc weather $period');
      } else {
        addCandidate(_stripQuestionFiller(normalized));
      }
    } else if (intentType == SearchIntentType.pricesAndMarkets ||
        intentType == SearchIntentType.priceMarket) {
      var stripped = _stripQuestionFiller(normalized);
      // Normalize Hinglish/Tanglish/Hindi/Tamil gold & commodity phrasing
      stripped = stripped
          .replaceAll('தங்கம் விலை', 'gold rate')
          .replaceAll('சோனே கா பாவ்', 'gold rate')
          .replaceAll('सोने का भाव', 'gold rate')
          .replaceAll('कीमत', 'price')
          .replaceAll(
            RegExp(r'\b(sone\s+ka\s+bhav|sona\s+rate)\b', caseSensitive: false),
            'gold rate',
          )
          .replaceAll(
            RegExp(r'\b(aaj|inaiku)\b', caseSensitive: false),
            'today',
          )
          .replaceAll(
            RegExp(r'\b(kya\s+hai|kya|hai|ka|ki|ke)\b', caseSensitive: false),
            ' ',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      final hasUnit = RegExp(
        r'\b(22k|24k|22\s*carat|24\s*carat|gram|grams|10g|10\s*grams|litre|liter|usd|inr|rupee)\b',
        caseSensitive: false,
      ).hasMatch(stripped);
      final hasCityOrCountry = RegExp(
        r'\b(india|chennai|mumbai|delhi|bangalore|bengaluru|hyderabad|kolkata|pune|lucknow|jaipur|us|usa|uk)\b',
        caseSensitive: false,
      ).hasMatch(stripped);
      if (stripped.toLowerCase().contains('gold') && !hasUnit) {
        final prefix = hasCityOrCountry ? '' : 'India ';
        final reordered = stripped.toLowerCase().startsWith('today ')
            ? '${stripped.substring(6).trim()} today'
            : stripped;
        addCandidate('$prefix$reordered 22 carat 24 carat INR per 10 grams');
      } else {
        addCandidate(stripped);
      }
      if (!stripped.toLowerCase().contains('$currentYear')) {
        addCandidate('$stripped $currentYear');
      }
    } else if (intentType == SearchIntentType.sports) {
      final stripped = _stripQuestionFiller(normalized);
      if (stripped.toLowerCase().contains('score') ||
          stripped.toLowerCase().contains('result')) {
        addCandidate(stripped);
      } else {
        addCandidate('$stripped live score schedule');
        addCandidate(stripped);
      }
    } else if (intentType == SearchIntentType.news ||
        intentType == SearchIntentType.currentNews) {
      final stripped = _stripQuestionFiller(normalized);
      final currentDate = now ?? DateTime.now();
      const months = [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ];
      final monthName = months[currentDate.month - 1];
      if (stripped.toLowerCase().contains('india') &&
          RegExp(r'\b(latest|today|breaking)\b', caseSensitive: false)
              .hasMatch(stripped)) {
        addCandidate(
          'India breaking news top stories $monthName ${currentDate.day} $currentYear',
        );
      }
      addCandidate(stripped);
      if (!stripped.toLowerCase().contains('$currentYear')) {
        addCandidate('$stripped $currentYear');
      }
    } else {
      final stripped = _stripQuestionFiller(normalized);
      addCandidate(stripped);
      if (stripped != normalized) {
        addCandidate(normalized);
      }
    }

    if (candidates.isEmpty) {
      addCandidate(trimmed);
    }

    return SearchQueryPlan(
      originalQuery: trimmed,
      candidates: List.unmodifiable(candidates),
      isCurrentOfficeholder: isCurrentOfficeholder,
      isHistorical: isHistorical,
      intentType: intentType,
      resolvedLocation: resolvedLocation,
    );
  }

  /// Expands common abbreviations and Tamil/Tanglish/Hindi office terms
  /// into high-recall search phrases while preserving entity names.
  String _normalizeQuery(String raw) {
    var text = raw.trim();

    // Strip greeting prefixes ("Hello Aria,", "Vanakkam,", "Namaste,")
    text = text.replaceFirst(
      RegExp(
        r'^(?:(?:hello|hi|hey|good\s+morning|good\s+evening|vanakkam|namaste|வணக்கம்|नमस्ते)\s*(?:aria|aarya|da|bro)?[\s,!.:;-]+)+',
        caseSensitive: false,
      ),
      '',
    );

    // Multilingual office & region normalization for high-recall web search
    text = text
        .replaceAll('தமிழ்நாடு', 'Tamil Nadu')
        .replaceAll('தமிழக', 'Tamil Nadu')
        .replaceAll('முதலமைச்சர்', 'Chief Minister')
        .replaceAll('முதல்வர்', 'Chief Minister')
        .replaceAll('பிரதமர்', 'Prime Minister')
        .replaceAll('ஆளுநர்', 'Governor')
        .replaceAll('இந்தியா', 'India')
        .replaceAll('தற்போதைய', 'current')
        .replaceAll('இப்போதைய', 'current')
        .replaceAll('யார்', '')
        .replaceAll('मुख्यमंत्री', 'Chief Minister')
        .replaceAll('प्रधानमंत्री', 'Prime Minister')
        .replaceAll('राष्ट्रपति', 'President')
        .replaceAll('भारत के', 'India')
        .replaceAll('भारत का', 'India')
        .replaceAll('भारत की', 'India')
        .replaceAll('वर्तमान', 'current')
        .replaceAll('कौन हैं', '')
        .replaceAll('कौन है', '')
        .replaceAll('हैं', '')
        .replaceAll('है', '');

    // Remove Tanglish / Hinglish conversational request tails
    text = text.replaceAll(
      RegExp(
        r'\b(yaaru|yaru|sollu|sollunga|enna|ippo|ipo|batao|kaun\s+hai)\b',
        caseSensitive: false,
      ),
      ' ',
    );

    // Expand common short acronyms cleanly with word boundaries
    text = text
        .replaceAll(RegExp(r'\bcm\b', caseSensitive: false), 'Chief Minister')
        .replaceAll(RegExp(r'\bpm\b', caseSensitive: false), 'Prime Minister')
        .replaceAll(RegExp(r'\btn\b', caseSensitive: false), 'Tamil Nadu')
        .replaceAll(
          RegExp(r'\btamilnadu\b', caseSensitive: false),
          'Tamil Nadu',
        );

    // Clean punctuation clutter at edges
    text = text
        .replaceAll(RegExp(r'[?!]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return text.isEmpty ? raw.trim() : text;
  }

  String _stripQuestionFiller(String text) {
    var clean = text.replaceFirst(
      RegExp(
        r'^(?:i\s+want\s+to\s+know\s+(?:the\s+)?|tell\s+me\s+(?:about\s+)?(?:the\s+)?|can\s+you\s+(?:tell\s+me|check)\s+(?:the\s+)?|who\s+(?:is|was)\s+(?:the\s+)?|what\s+(?:is|was)\s+(?:the\s+)?|what\x27s\s+(?:the\s+)?|please\s+(?:find|check)\s+(?:the\s+)?)',
        caseSensitive: false,
      ),
      '',
    );
    clean = clean.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.isEmpty ? text : clean;
  }

  String? _extractLocationHint(String normalized) {
    final match = RegExp(
      r'\b(?:in|at|for|of)\s+([A-Za-z][A-Za-z\s]{1,25}?)(?:\s+(?:today|tomorrow|right\s+now|now|weather|temperature|forecast)|$)',
      caseSensitive: false,
    ).firstMatch(normalized);
    return match?.group(1)?.trim();
  }
}
