import 'search_cancellation.dart';
import 'search_result.dart';

/// Execution status of an [AriaSearchProvider] request or health check.
enum AriaSearchStatus {
  healthy,
  cancelled,
  success,
  empty,
  unsupportedQuery,
  unavailable,
  timeout,
  invalidResponse,
}

/// Expected reliability tier of a search provider.
enum AriaSearchReliability { high, medium, limited }

/// Explicit capability metadata advertised by an [AriaSearchProvider].
class AriaSearchCapabilities {
  final Set<String> supportedCategories;
  final Set<String> supportedLanguages;
  final bool supportsBreakingNews;
  final bool supportsFullArticleEvidence;
  final AriaSearchReliability reliability;
  final String attributionSummary;

  const AriaSearchCapabilities({
    this.supportedCategories = const {},
    this.supportedLanguages = const {'en'},
    this.supportsBreakingNews = false,
    this.supportsFullArticleEvidence = false,
    this.reliability = AriaSearchReliability.medium,
    this.attributionSummary = '',
  });

  bool supportsLanguage(String languageCode) {
    final normalized = languageCode.trim().toLowerCase();
    if (normalized.isEmpty) return true;
    return supportedLanguages.contains(normalized);
  }
}

/// Per-result licensing and attribution metadata.
class AriaSearchAttribution {
  final String providerName;
  final String licenseName;
  final String? licenseUrl;
  final String attributionText;
  final bool requiresAttribution;

  const AriaSearchAttribution({
    required this.providerName,
    required this.licenseName,
    this.licenseUrl,
    required this.attributionText,
    this.requiresAttribution = true,
  });
}

/// Wraps ARIA's validated [SearchResult] with per-result attribution and verification flags.
class AriaSearchAttributedResult {
  final SearchResult result;
  final AriaSearchAttribution? attribution;
  final bool hasVerifiedSummary;
  final bool isRealTimeVerified;
  final String? languageCode;

  const AriaSearchAttributedResult({
    required this.result,
    this.attribution,
    this.hasVerifiedSummary = false,
    this.isRealTimeVerified = false,
    this.languageCode,
  });
}

/// Provider-neutral options for executing an independent ARIA web search.
class AriaSearchOptions {
  final int maxResults;
  final Duration timeout;
  final String languageCode;
  final bool preferNews;
  final String timespan;
  final SearchCancellation? cancellation;

  const AriaSearchOptions({
    this.maxResults = SearchResult.defaultMaxResults,
    this.timeout = const Duration(seconds: 15),
    this.languageCode = 'en',
    this.preferNews = false,
    this.timespan = '7d',
    this.cancellation,
  });
}

/// Structured, provider-neutral search response compatible with ARIA's existing pipeline.
class AriaSearchResponse {
  final AriaSearchStatus status;
  final List<SearchResult> results;
  final List<AriaSearchAttributedResult> attributedResults;
  final String? errorMessage;
  final String? providerName;
  final String? query;
  final String? didYouMean;
  final String? showingResultsFor;
  final int? statusCode;
  final Duration? retryAfter;

  const AriaSearchResponse({
    required this.status,
    this.results = const [],
    this.attributedResults = const [],
    this.errorMessage,
    this.providerName,
    this.query,
    this.didYouMean,
    this.showingResultsFor,
    this.statusCode,
    this.retryAfter,
  });

  bool get isSuccess => status == AriaSearchStatus.success;
  bool get hasResults => results.isNotEmpty;

  bool needsQueryConfirmation(String requested) {
    String normalize(String text) =>
        text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final actual = showingResultsFor ?? query;
    return actual != null && normalize(actual) != normalize(requested);
  }
}

/// Provider-neutral interface for ARIA's built-in and fallback search transports.
abstract class AriaSearchProvider {
  String get id;

  AriaSearchCapabilities get capabilities => const AriaSearchCapabilities();

  Future<AriaSearchResponse> search(String query, AriaSearchOptions options);

  Future<bool> checkAvailability();

  void cancelSearch([SearchCancellation? cancellation]);
}
