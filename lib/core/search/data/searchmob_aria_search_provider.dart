import '../domain/aria_search_provider.dart';
import '../domain/search_cancellation.dart';
import '../domain/search_mob_result.dart';
import '../domain/search_settings.dart';
import 'search_mob_client.dart';

/// Development-fallback adapter wrapping the existing [SearchMobClient] behind [AriaSearchProvider].
/// Not wired into live routing during P5.1; preserved for P5.2 migration fallback.
class SearchMobAriaSearchProvider implements AriaSearchProvider {
  final SearchMobClient _client;
  final int _port;

  const SearchMobAriaSearchProvider({
    SearchMobClient client = const SearchMobClient(),
    int port = SearchSettings.defaultPort,
  }) : _client = client,
       _port = port;

  @override
  String get id => 'searchmob_fallback';

  @override
  AriaSearchCapabilities get capabilities => const AriaSearchCapabilities(
    supportedCategories: {'general_web', 'news_discovery', 'encyclopedic'},
    supportedLanguages: {'en', 'ta', 'hi'},
    supportsBreakingNews: true,
    supportsFullArticleEvidence: true,
    reliability: AriaSearchReliability.high,
    attributionSummary: 'Local SearchMob Dev Fallback',
  );

  @override
  Future<bool> checkAvailability() async {
    final health = await _client.testConnection(port: _port);
    return health.status == SearchMobStatus.healthy;
  }

  @override
  void cancelSearch([SearchCancellation? cancellation]) {
    cancellation?.cancel();
  }

  @override
  Future<AriaSearchResponse> search(
    String query,
    AriaSearchOptions options,
  ) async {
    final res = await _client.search(
      query,
      port: _port,
      maxResults: options.maxResults,
      cancellation: options.cancellation,
    );
    return AriaSearchResponse(
      status: _mapStatus(res.status),
      results: res.results,
      attributedResults: res.results
          .map(
            (r) => AriaSearchAttributedResult(
              result: r,
              hasVerifiedSummary: r.snippet.trim().isNotEmpty,
              isRealTimeVerified: false,
              attribution: const AriaSearchAttribution(
                providerName: 'SearchMob (Local)',
                licenseName: 'External Web Source',
                attributionText: 'Retrieved via local SearchMob service',
                requiresAttribution: false,
              ),
            ),
          )
          .toList(),
      errorMessage: res.errorMessage,
      providerName: id,
      query: res.query ?? query,
      didYouMean: res.didYouMean,
      showingResultsFor: res.showingResultsFor,
      statusCode: res.statusCode,
    );
  }

  static AriaSearchStatus _mapStatus(SearchMobStatus status) => switch (status) {
    SearchMobStatus.healthy => AriaSearchStatus.healthy,
    SearchMobStatus.cancelled => AriaSearchStatus.cancelled,
    SearchMobStatus.success => AriaSearchStatus.success,
    SearchMobStatus.empty => AriaSearchStatus.empty,
    SearchMobStatus.unavailable => AriaSearchStatus.unavailable,
    SearchMobStatus.timeout => AriaSearchStatus.timeout,
    SearchMobStatus.invalidResponse => AriaSearchStatus.invalidResponse,
  };
}
