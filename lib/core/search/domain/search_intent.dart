/// Categorization of real-time or current-information search needs.
///
/// Supports at minimum the 13 required intent categories:
/// 1. LocalKnowledge
/// 2. CurrentInformation
/// 3. News
/// 4. Weather
/// 5. Sports
/// 6. PricesAndMarkets
/// 7. Recommendations
/// 8. ProductAndServiceResearch
/// 9. NavigationAndLinkRequest
/// 10. ContextualFollowUp
/// 11. ExplicitSearchRequest
/// 12. NormalConversation
/// 13. AmbiguousIntent
enum SearchIntentType {
  /// Question can be answered from local offline knowledge (e.g. concepts, science, code).
  localKnowledge(
    'Local Knowledge',
    'Standard local offline knowledge without web search',
  ),

  /// Real-time or current information (current leaders, officials, time-sensitive facts).
  currentInformation(
    'Current Information',
    'Live factual status or current officials',
  ),

  /// Breaking news, global or local events, recent developments.
  news('News', 'Live news or recent events'),

  /// Live weather forecasts, current temperature, rain conditions.
  weather('Weather', 'Real-time weather reports and forecasts'),

  /// Live or recent sports scores, match results, tournament standings.
  sports('Sports', 'Live sports scores and match results'),

  /// Financial markets, commodity rates (gold, petrol, currency, stock prices).
  pricesAndMarkets(
    'Prices & Markets',
    'Current commodity prices or market rates',
  ),

  /// Recommendations (games, apps, books, movies, laptops, tech stacks).
  recommendations(
    'Recommendations',
    'Curated specific recommendations with evidence',
  ),

  /// In-depth product, tool, or service research (comparisons, compatibility, specs).
  productAndServiceResearch(
    'Product & Service Research',
    'Device compatibility and product specs',
  ),

  /// Direct link retrieval, GitHub repositories, official documentation, download pages.
  navigationAndLinkRequest(
    'Navigation & Link Request',
    'Direct URL or repository retrieval',
  ),

  /// Contextual multi-turn follow-up requiring information about a preceding entity.
  contextualFollowUp(
    'Contextual Follow-Up',
    'Follow-up query referencing prior conversation context',
  ),

  /// Explicit user instruction to search the web ("search for that", "check online").
  explicitSearchRequest(
    'Explicit Search Request',
    'User explicitly requested live web search',
  ),

  /// Ordinary conversational or emotional dialogue (greetings, feelings, casual banter).
  normalConversation(
    'Normal Conversation',
    'Casual banter, chitchat, or emotional expression',
  ),

  /// Ambiguous intent requiring clarification or careful local handling.
  ambiguousIntent(
    'Ambiguous Intent',
    'Ambiguous intent with insufficient context',
  ),

  /// On-device action or tool request (alarm, timer, reminder, toggle, call).
  deviceAction(
    'Device Action',
    'On-device action or tool request',
  ),

  /// Historical or evergreen factual question answered without live search.
  historicalResearch(
    'Historical Research',
    'Historical or evergreen factual question',
  ),

  // --- Aliases & specialized subtypes for backwards compatibility ---
  /// Backward-compatibility alias for [localKnowledge].
  none('None', 'Standard local offline knowledge'),

  /// Backward-compatibility alias for [news].
  currentNews('Current News', 'Live news or recent events'),

  /// Backward-compatibility alias for [pricesAndMarkets].
  priceMarket('Price & Market', 'Current commodity prices or market rates'),

  /// Backward-compatibility alias for [currentInformation].
  politicalPublicOfficial(
    'Public Official / Politics',
    'Current public officials or political status',
  ),

  /// Specialized subtype for software/hardware release tracking.
  recentTechRelease(
    'Recent Tech Release',
    'Recent technological releases or updates',
  ),

  /// Specialized subtype for general time-sensitive facts.
  timeSensitiveFact(
    'Time-Sensitive Fact',
    'General time-sensitive factual inquiries',
  );

  final String displayName;
  final String description;

  const SearchIntentType(this.displayName, this.description);

  /// Whether this intent category typically requires live web search.
  bool get requiresWebSearch {
    switch (this) {
      case SearchIntentType.localKnowledge:
      case SearchIntentType.none:
      case SearchIntentType.normalConversation:
      case SearchIntentType.ambiguousIntent:
      case SearchIntentType.deviceAction:
      case SearchIntentType.historicalResearch:
        return false;
      case SearchIntentType.currentInformation:
      case SearchIntentType.news:
      case SearchIntentType.currentNews:
      case SearchIntentType.weather:
      case SearchIntentType.sports:
      case SearchIntentType.pricesAndMarkets:
      case SearchIntentType.priceMarket:
      case SearchIntentType.recommendations:
      case SearchIntentType.productAndServiceResearch:
      case SearchIntentType.navigationAndLinkRequest:
      case SearchIntentType.contextualFollowUp:
      case SearchIntentType.explicitSearchRequest:
      case SearchIntentType.politicalPublicOfficial:
      case SearchIntentType.recentTechRelease:
      case SearchIntentType.timeSensitiveFact:
        return true;
    }
  }
}

/// Immutable result produced by the [SearchIntentRouter].
class SearchIntentResult {
  /// Whether search should be triggered for this query.
  final bool shouldSearch;

  /// The classified category of search intent.
  final SearchIntentType intentType;

  /// The cleaned and focused search query recommended for SearchMob.
  final String query;

  /// Deterministic explanation for the routing decision.
  final String reason;

  /// Confidence score between 0.0 and 1.0.
  final double confidence;

  /// Whether this search was explicitly forced by user action (e.g. Manual Search button).
  final bool isManualOverride;

  /// For location-sensitive queries (e.g. weather), the resolved city or region.
  final String? resolvedLocation;

  /// True when the intent (e.g. weather) requires a location but none was provided or configured.
  final bool requiresLocationClarification;

  /// Decision source ('rules', 'gemma_classifier', 'context', 'fallback').
  final String decisionSource;

  const SearchIntentResult({
    required this.shouldSearch,
    required this.intentType,
    required this.query,
    required this.reason,
    this.confidence = 1.0,
    this.isManualOverride = false,
    this.resolvedLocation,
    this.requiresLocationClarification = false,
    this.decisionSource = 'rules',
  });

  /// Factory for queries requiring no search.
  factory SearchIntentResult.noSearch(
    String query, {
    SearchIntentType intentType = SearchIntentType.localKnowledge,
    String reason = 'Query does not require current information',
    String decisionSource = 'rules',
  }) {
    return SearchIntentResult(
      shouldSearch: false,
      intentType: intentType,
      query: query,
      reason: reason,
      confidence: 1.0,
      decisionSource: decisionSource,
    );
  }

  /// Factory for manual user-forced search.
  factory SearchIntentResult.manualSearch(String query) {
    return SearchIntentResult(
      shouldSearch: true,
      intentType: SearchIntentType.explicitSearchRequest,
      query: query.trim(),
      reason: 'Manual search override requested by user',
      confidence: 1.0,
      isManualOverride: true,
      decisionSource: 'manual',
    );
  }

  /// Factory for contextual follow-up that executes web search with resolved query.
  factory SearchIntentResult.contextualSearch({
    required String query,
    required String resolvedSubject,
    required String reason,
    SearchIntentType intentType = SearchIntentType.contextualFollowUp,
    String decisionSource = 'context',
  }) {
    return SearchIntentResult(
      shouldSearch: true,
      intentType: intentType,
      query: query,
      reason: reason,
      confidence: 0.95,
      decisionSource: decisionSource,
    );
  }
}
