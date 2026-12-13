import 'search_result.dart';

/// Execution status of a SearchMob query or connection test.
enum SearchMobStatus {
  healthy,
  cancelled,

  /// Search completed and yielded at least one valid HTTPS result.
  success,

  /// Service responded normally with HTTP 200, but no results matched the query.
  empty,

  /// Service could not be reached (connection refused, wrong port, offline, socket closed).
  unavailable,

  /// Request deadline was exceeded before connection or response completion.
  timeout,

  /// Service responded with an HTTP error code (4xx, 5xx) or returned malformed JSON.
  invalidResponse,
}

/// Immutable structured result from a SearchMob request.
class SearchMobResult {
  final SearchMobStatus status;
  final List<SearchResult> results;
  final String? errorMessage;
  final int? statusCode;
  final String? endpoint;
  final String? query;
  final String? didYouMean;
  final String? showingResultsFor;

  /// Even a one-letter correction can change an entity (Iran/Iraq).
  /// Never silently assume semantic equivalence from spelling similarity.
  bool needsQueryConfirmation(String requested) {
    String normalize(String text) =>
        text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final actual = showingResultsFor ?? query;
    return actual != null && normalize(actual) != normalize(requested);
  }

  const SearchMobResult({
    required this.status,
    this.results = const [],
    this.errorMessage,
    this.statusCode,
    this.endpoint,
    this.query,
    this.didYouMean,
    this.showingResultsFor,
  });

  bool get isSuccess => status == SearchMobStatus.success;
  bool get hasResults => results.isNotEmpty;

  factory SearchMobResult.success(
    List<SearchResult> results, {
    int? statusCode,
    String? endpoint,
    String? query,
    String? didYouMean,
    String? showingResultsFor,
  }) {
    if (results.isEmpty) {
      return SearchMobResult(
        status: SearchMobStatus.empty,
        results: const [],
        statusCode: statusCode ?? 200,
        endpoint: endpoint,
        query: query,
        didYouMean: didYouMean,
        showingResultsFor: showingResultsFor,
      );
    }
    return SearchMobResult(
      status: SearchMobStatus.success,
      query: query,
      didYouMean: didYouMean,
      showingResultsFor: showingResultsFor,
      results: results,
      statusCode: statusCode ?? 200,
      endpoint: endpoint,
    );
  }

  factory SearchMobResult.empty({int? statusCode, String? endpoint}) {
    return SearchMobResult(
      status: SearchMobStatus.empty,
      results: const [],
      statusCode: statusCode ?? 200,
      endpoint: endpoint,
    );
  }

  factory SearchMobResult.unavailable(
    String message, {
    int? statusCode,
    String? endpoint,
  }) {
    return SearchMobResult(
      status: SearchMobStatus.unavailable,
      results: const [],
      errorMessage: message,
      statusCode: statusCode,
      endpoint: endpoint,
    );
  }

  factory SearchMobResult.timeout(String message, {String? endpoint}) {
    return SearchMobResult(
      status: SearchMobStatus.timeout,
      results: const [],
      errorMessage: message,
      endpoint: endpoint,
    );
  }

  factory SearchMobResult.invalidResponse(
    String message, {
    int? statusCode,
    String? endpoint,
  }) {
    return SearchMobResult(
      status: SearchMobStatus.invalidResponse,
      results: const [],
      errorMessage: message,
      statusCode: statusCode,
      endpoint: endpoint,
    );
  }
}
