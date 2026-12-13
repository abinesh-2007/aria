import '../domain/aria_search_provider.dart';
import '../domain/search_cancellation.dart';
import '../domain/search_result.dart';
import 'official_news_feed_provider.dart';

class _CachedSearchEntry {
  final AriaSearchResponse response;
  final DateTime expiresAt;

  const _CachedSearchEntry({required this.response, required this.expiresAt});
}

/// Routes encyclopedic queries to Wikimedia and news/freshness queries to GDELT
/// without sending every query to both providers unnecessarily.
///
/// - Preserves multilingual query text (English, Tamil, Hindi).
/// - Applies bounded in-memory caching (max [maxCacheEntries], TTL [cacheTtl]).
/// - Never classifies Wikipedia results as verified real-time information.
/// - Never fabricates answers when neither provider has valid evidence.
class CompositeAriaSearchProvider implements AriaSearchProvider {
  static const int maxCacheEntries = 32;
  static const Duration defaultCacheTtl = Duration(minutes: 5);

  final AriaSearchProvider _wikimediaProvider;
  final AriaSearchProvider _gdeltProvider;
  final AriaSearchProvider? _officialNewsProvider;
  final Duration _cacheTtl;
  final DateTime Function() _now;
  final Map<String, _CachedSearchEntry> _cache = {};
  final Map<String, Future<AriaSearchResponse>> _inFlight = {};

  static final RegExp _newsSignalPattern = RegExp(
    r'\b(news|latest|today|yesterday|breaking|headline|headlines|current|live|update|updates|score|winner|won|election|launched|launch|price|stock|aqi)\b',
    caseSensitive: false,
  );

  static final RegExp _unsupportedLiveCategoryPattern = RegExp(
    r'\b(cricket\s+score|ipl\s+score|football\s+score|match\s+score|live\s+score|stock\s+price|share\s+price|nifty|sensex|nasdaq|bitcoin\s+price|weather\s+forecast|current\s+weather|aqi)\b',
    caseSensitive: false,
  );

  CompositeAriaSearchProvider({
    required AriaSearchProvider wikimediaProvider,
    required AriaSearchProvider gdeltProvider,
    AriaSearchProvider? officialNewsProvider,
    Duration cacheTtl = defaultCacheTtl,
    DateTime Function()? now,
  }) : _wikimediaProvider = wikimediaProvider,
       _gdeltProvider = gdeltProvider,
       _officialNewsProvider = officialNewsProvider,
       _cacheTtl = cacheTtl,
       _now = now ?? DateTime.now;

  @override
  String get id => 'composite_builtin';

  @override
  AriaSearchCapabilities get capabilities {
    final cats = <String>{
      ..._wikimediaProvider.capabilities.supportedCategories,
      ..._gdeltProvider.capabilities.supportedCategories,
      if (_officialNewsProvider != null)
        ..._officialNewsProvider.capabilities.supportedCategories,
    };
    final langs = <String>{
      ..._wikimediaProvider.capabilities.supportedLanguages,
      ..._gdeltProvider.capabilities.supportedLanguages,
      if (_officialNewsProvider != null)
        ..._officialNewsProvider.capabilities.supportedLanguages,
    };
    return AriaSearchCapabilities(
      supportedCategories: cats,
      supportedLanguages: langs,
      supportsBreakingNews:
          _gdeltProvider.capabilities.supportsBreakingNews ||
          (_officialNewsProvider?.capabilities.supportsBreakingNews ?? false),
      supportsFullArticleEvidence:
          _wikimediaProvider.capabilities.supportsFullArticleEvidence,
      reliability: AriaSearchReliability.medium,
      attributionSummary: 'Composite Built-in (Official RSS, Wikimedia, GDELT)',
    );
  }

  static bool isNewsOrFreshnessQuery(String query, AriaSearchOptions options) {
    if (options.preferNews) return true;
    return _newsSignalPattern.hasMatch(query);
  }

  @override
  Future<bool> checkAvailability() async {
    final wikiOk = await _wikimediaProvider.checkAvailability();
    final gdeltOk = await _gdeltProvider.checkAvailability();
    return wikiOk || gdeltOk;
  }

  @override
  void cancelSearch([SearchCancellation? cancellation]) {
    _wikimediaProvider.cancelSearch(cancellation);
    _gdeltProvider.cancelSearch(cancellation);
  }

  @override
  Future<AriaSearchResponse> search(
    String query,
    AriaSearchOptions options,
  ) async {
    if (options.cancellation?.isCancelled ?? false) {
      return AriaSearchResponse(
        status: AriaSearchStatus.cancelled,
        providerName: id,
        query: query,
      );
    }

    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: id,
        errorMessage: 'Search query cannot be empty.',
      );
    }

    if (_unsupportedLiveCategoryPattern.hasMatch(cleanQuery)) {
      return AriaSearchResponse(
        status: AriaSearchStatus.unsupportedQuery,
        providerName: id,
        query: cleanQuery,
        errorMessage:
            'No authorized built-in live provider is configured for this query category.',
      );
    }

    final routeToNews = isNewsOrFreshnessQuery(cleanQuery, options);
    final routeToOfficial =
        routeToNews &&
        _officialNewsProvider != null &&
        OfficialNewsFeedProvider.supportsQuery(cleanQuery);
    final routeTag = routeToOfficial
        ? 'official'
        : (routeToNews ? 'news' : 'wiki');
    final cacheKey =
        '$routeTag:${options.languageCode.toLowerCase()}:${cleanQuery.toLowerCase()}';

    final cached = _cache[cacheKey];
    if (cached != null && _now().isBefore(cached.expiresAt)) {
      return cached.response;
    }

    // Only coalesce in-flight requests when no cancellation token is attached
    // so one caller cancelling never aborts an unrelated caller's search.
    if (options.cancellation == null) {
      final existingFlight = _inFlight[cacheKey];
      if (existingFlight != null) {
        return await existingFlight;
      }

      final future = _executeSearch(
        cleanQuery,
        options,
        routeToNews: routeToNews,
        routeToOfficial: routeToOfficial,
        cacheKey: cacheKey,
      );
      _inFlight[cacheKey] = future;
      try {
        return await future;
      } finally {
        if (identical(_inFlight[cacheKey], future)) {
          _inFlight.remove(cacheKey);
        }
      }
    }

    return await _executeSearch(
      cleanQuery,
      options,
      routeToNews: routeToNews,
      routeToOfficial: routeToOfficial,
      cacheKey: cacheKey,
    );
  }

  Future<AriaSearchResponse> _executeSearch(
    String cleanQuery,
    AriaSearchOptions options, {
    required bool routeToNews,
    required bool routeToOfficial,
    required String cacheKey,
  }) async {
    if (routeToOfficial && _officialNewsProvider != null) {
      final officialResp = await _officialNewsProvider.search(
        cleanQuery,
        options,
      );
      if (officialResp.status == AriaSearchStatus.cancelled) {
        return officialResp;
      }
      if (officialResp.isSuccess && officialResp.hasResults) {
        final deduped = _deduplicateResponse(officialResp);
        _putCache(cacheKey, deduped);
        return deduped;
      }
      // Fall back to GDELT only if official feed failed/empty on a news query
      // (never fall back to Wikimedia for breaking news).
      final gdeltResp = await _gdeltProvider.search(cleanQuery, options);
      if (gdeltResp.isSuccess && gdeltResp.hasResults) {
        final deduped = _deduplicateResponse(gdeltResp);
        _putCache(cacheKey, deduped);
        return deduped;
      }
      return officialResp.status == AriaSearchStatus.empty &&
              gdeltResp.status != AriaSearchStatus.empty
          ? gdeltResp
          : officialResp;
    }

    final primary = routeToNews ? _gdeltProvider : _wikimediaProvider;
    final secondary = routeToNews ? _wikimediaProvider : _gdeltProvider;

    final primaryResp = await primary.search(cleanQuery, options);
    if (primaryResp.status == AriaSearchStatus.cancelled) {
      return primaryResp;
    }
    if (primaryResp.isSuccess && primaryResp.hasResults) {
      final deduped = _deduplicateResponse(primaryResp);
      _putCache(cacheKey, deduped);
      return deduped;
    }

    // Only fall back to secondary when primary failed/unavailable (never classify
    // Wikipedia as real-time news; if primary was news and empty/unavailable, do not
    // misrepresent Wikipedia as current live news).
    if (!routeToNews &&
        (primaryResp.status == AriaSearchStatus.unavailable ||
            primaryResp.status == AriaSearchStatus.timeout ||
            primaryResp.status == AriaSearchStatus.empty)) {
      final secondaryResp = await secondary.search(cleanQuery, options);
      if (secondaryResp.isSuccess && secondaryResp.hasResults) {
        final deduped = _deduplicateResponse(secondaryResp);
        _putCache(cacheKey, deduped);
        return deduped;
      }
      if (secondaryResp.status == AriaSearchStatus.cancelled) {
        return secondaryResp;
      }
    }

    return primaryResp;
  }

  AriaSearchResponse _deduplicateResponse(AriaSearchResponse raw) {
    final seenUrls = <String>{};
    final dedupResults = <SearchResult>[];
    final dedupAttributed = <AriaSearchAttributedResult>[];

    for (var i = 0; i < raw.results.length; i++) {
      final r = raw.results[i];
      final key = r.url.trim().toLowerCase();
      if (!seenUrls.add(key)) continue;

      final reindexed = r.copyWith(index: dedupResults.length + 1);
      dedupResults.add(reindexed);
      if (i < raw.attributedResults.length) {
        final attr = raw.attributedResults[i];
        dedupAttributed.add(
          AriaSearchAttributedResult(
            result: reindexed,
            attribution: attr.attribution,
            hasVerifiedSummary: attr.hasVerifiedSummary,
            isRealTimeVerified: attr.isRealTimeVerified,
            languageCode: attr.languageCode,
          ),
        );
      }
    }

    return AriaSearchResponse(
      status: dedupResults.isEmpty
          ? AriaSearchStatus.empty
          : AriaSearchStatus.success,
      results: dedupResults,
      attributedResults: dedupAttributed,
      errorMessage: raw.errorMessage,
      providerName: raw.providerName,
      query: raw.query,
      statusCode: raw.statusCode,
      retryAfter: raw.retryAfter,
    );
  }

  void _putCache(String key, AriaSearchResponse response) {
    if (_cache.length >= maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = _CachedSearchEntry(
      response: response,
      expiresAt: _now().add(_cacheTtl),
    );
  }
}
