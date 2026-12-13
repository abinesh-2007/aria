import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../../logging/app_logger.dart';
import '../domain/aria_search_provider.dart';
import '../domain/search_cancellation.dart';
import '../domain/search_result.dart';

/// Independent Wikimedia Action API search provider for English, Tamil, and Hindi.
///
/// Compliance & safety:
/// - Live network traffic is disabled unless [userAgent] is explicitly configured
///   with valid client/developer contact information (per Wikimedia User-Agent policy).
/// - Enforces HTTPS-only requests and redirect validation.
/// - Limits concurrent requests to at most [maxConcurrentRequests] (3).
/// - Respects HTTP 429 and `Retry-After` headers without aggressive retry loops.
/// - Caps response size to [maxResponseBytes] (256 KB).
class WikimediaSearchProvider implements AriaSearchProvider {
  static const int maxConcurrentRequests = 3;
  static const int maxResponseBytes = 256 * 1024;
  static const int maxQueryLength = 300;
  static const Set<String> supportedLanguages = {'en', 'ta', 'hi'};

  final HttpClient Function()? _clientFactory;
  final String? _userAgent;
  final bool _allowLiveNetwork;
  final DateTime Function() _now;

  int _activeRequests = 0;
  final List<Completer<void>> _waitQueue = [];
  DateTime? _rateLimitedUntil;

  WikimediaSearchProvider({
    HttpClient Function()? clientFactory,
    String? userAgent,
    bool allowLiveNetwork = false,
    DateTime Function()? now,
  }) : _clientFactory = clientFactory,
       _userAgent = userAgent?.trim(),
       _allowLiveNetwork = allowLiveNetwork,
       _now = now ?? DateTime.now;

  @override
  String get id => 'wikimedia';

  @override
  AriaSearchCapabilities get capabilities => const AriaSearchCapabilities(
    supportedCategories: {
      'encyclopedic',
      'general_knowledge',
      'entity_lookup',
    },
    supportedLanguages: {'en', 'ta', 'hi'},
    supportsBreakingNews: false,
    supportsFullArticleEvidence: true,
    reliability: AriaSearchReliability.high,
    attributionSummary: 'Source: Wikipedia (CC BY-SA 4.0)',
  );

  static String resolveLanguageCode(String query, String preferredLanguage) {
    final trimmedPref = preferredLanguage.trim().toLowerCase();
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(query)) return 'ta';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(query)) return 'hi';
    if (supportedLanguages.contains(trimmedPref)) return trimmedPref;
    return 'en';
  }

  static String sanitizeQuery(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return '';
    if (trimmed.length > maxQueryLength) {
      return trimmed.substring(0, maxQueryLength).trimRight();
    }
    return trimmed;
  }

  @override
  Future<bool> checkAvailability() async {
    if (_clientFactory == null && (!_allowLiveNetwork || !_hasValidUserAgent())) {
      return false;
    }
    return true;
  }

  @override
  void cancelSearch([SearchCancellation? cancellation]) {
    cancellation?.cancel();
  }

  bool _hasValidUserAgent() {
    final ua = _userAgent;
    return ua != null && ua.isNotEmpty && ua.contains('/');
  }

  @override
  Future<AriaSearchResponse> search(
    String rawQuery,
    AriaSearchOptions options,
  ) async {
    final cancellation = options.cancellation;
    if (cancellation?.isCancelled ?? false) {
      return const AriaSearchResponse(
        status: AriaSearchStatus.cancelled,
        providerName: 'wikimedia',
        errorMessage: 'Search cancelled before dispatch.',
      );
    }

    final cleanQuery = sanitizeQuery(rawQuery);
    if (cleanQuery.isEmpty) {
      return const AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: 'wikimedia',
        errorMessage: 'Search query cannot be empty.',
      );
    }

    if (_clientFactory == null &&
        (!_allowLiveNetwork || !_hasValidUserAgent())) {
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        errorMessage:
            'Wikimedia live requests require an explicitly configured User-Agent with valid contact details.',
      );
    }

    final rateUntil = _rateLimitedUntil;
    if (rateUntil != null && _now().isBefore(rateUntil)) {
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        statusCode: 429,
        retryAfter: rateUntil.difference(_now()),
        errorMessage: 'Wikimedia rate-limit backoff active.',
      );
    }

    await _acquireSlot();
    HttpClient? client;
    try {
      if (cancellation?.isCancelled ?? false) {
        return AriaSearchResponse(
          status: AriaSearchStatus.cancelled,
          providerName: id,
          query: cleanQuery,
        );
      }

      final lang = resolveLanguageCode(cleanQuery, options.languageCode);
      final limit = options.maxResults.clamp(1, 10);
      final uri = Uri(
        scheme: 'https',
        host: '$lang.wikipedia.org',
        path: '/w/api.php',
        queryParameters: {
          'action': 'query',
          'generator': 'search',
          'gsrsearch': cleanQuery,
          'gsrlimit': '$limit',
          'prop': 'extracts|info',
          'exintro': '1',
          'explaintext': '1',
          'exchars': '500',
          'inprop': 'url',
          'format': 'json',
          'utf8': '1',
        },
      );

      client = (_clientFactory ?? HttpClient.new)();
      client.connectionTimeout = options.timeout;
      client.autoUncompress = true;

      final req = await client.getUrl(uri).timeout(options.timeout);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (_hasValidUserAgent()) {
        req.headers.set(HttpHeaders.userAgentHeader, _userAgent!);
      }

      var requestFinished = false;
      void onCancel() {
        if (requestFinished) return;
        try {
          req.abort();
        } catch (_) {}
        try {
          client?.close(force: true);
        } catch (_) {}
      }

      if (cancellation != null) {
        unawaited(cancellation.whenCancelled.then((_) => onCancel()));
      }

      try {
        final resp = await req.close().timeout(options.timeout);

        if (resp.isRedirect ||
            (resp.statusCode >= 300 && resp.statusCode < 400)) {
          final loc = resp.headers.value(HttpHeaders.locationHeader) ?? '';
          if (!SearchResult.isValidSourceUrl(loc)) {
            return AriaSearchResponse(
              status: AriaSearchStatus.invalidResponse,
              providerName: id,
              query: cleanQuery,
              statusCode: resp.statusCode,
              errorMessage: 'Rejected unsafe redirect target.',
            );
          }
        }

        if (resp.statusCode == 429) {
          final retryAfter = _parseRetryAfter(
            resp.headers.value(HttpHeaders.retryAfterHeader),
          );
          _rateLimitedUntil = _now().add(
            retryAfter ?? const Duration(seconds: 30),
          );
          return AriaSearchResponse(
            status: AriaSearchStatus.unavailable,
            providerName: id,
            query: cleanQuery,
            statusCode: 429,
            retryAfter: retryAfter,
            errorMessage: 'Wikimedia rate limit exceeded (HTTP 429).',
          );
        }

        if (resp.statusCode != 200) {
          return AriaSearchResponse(
            status: AriaSearchStatus.unavailable,
            providerName: id,
            query: cleanQuery,
            statusCode: resp.statusCode,
            errorMessage: 'Wikimedia returned HTTP ${resp.statusCode}.',
          );
        }

        final bodyBytes = await _readBoundedBody(
          resp,
          maxResponseBytes,
        ).timeout(options.timeout);
        final decoded = jsonDecode(utf8.decode(bodyBytes));
        if (decoded is! Map<String, dynamic>) {
          return AriaSearchResponse(
            status: AriaSearchStatus.invalidResponse,
            providerName: id,
            query: cleanQuery,
            errorMessage: 'Malformed Wikimedia JSON envelope.',
          );
        }

        return _parsePages(decoded, cleanQuery, lang, limit);
      } finally {
        requestFinished = true;
      }
    } on TimeoutException {
      return AriaSearchResponse(
        status: AriaSearchStatus.timeout,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Wikimedia request timed out.',
      );
    } on SocketException catch (e) {
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Network unavailable: ${e.message}',
      );
    } on FormatException {
      return AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Malformed JSON from Wikimedia.',
      );
    } catch (e) {
      if (cancellation?.isCancelled ?? false) {
        return AriaSearchResponse(
          status: AriaSearchStatus.cancelled,
          providerName: id,
          query: cleanQuery,
        );
      }
      AppLogger.w('Wikimedia error: $e', tag: 'WikimediaSearchProvider');
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Wikimedia request failed.',
      );
    } finally {
      try {
        client?.close(force: true);
      } catch (_) {}
      _releaseSlot();
    }
  }

  AriaSearchResponse _parsePages(
    Map<String, dynamic> decoded,
    String query,
    String lang,
    int limit,
  ) {
    final queryObj = decoded['query'];
    if (queryObj == null) {
      return AriaSearchResponse(
        status: AriaSearchStatus.empty,
        providerName: id,
        query: query,
        statusCode: 200,
      );
    }
    if (queryObj is! Map<String, dynamic>) {
      return AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: id,
        query: query,
        errorMessage: 'Invalid Wikimedia query node.',
      );
    }
    final pages = queryObj['pages'];
    if (pages == null) {
      return AriaSearchResponse(
        status: AriaSearchStatus.empty,
        providerName: id,
        query: query,
        statusCode: 200,
      );
    }
    if (pages is! Map<String, dynamic>) {
      return AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: id,
        query: query,
        errorMessage: 'Invalid Wikimedia pages node.',
      );
    }

    final sortedEntries = pages.values.whereType<Map<String, dynamic>>().toList()
      ..sort((a, b) {
        final idxA = (a['index'] as num?)?.toInt() ?? 999;
        final idxB = (b['index'] as num?)?.toInt() ?? 999;
        return idxA.compareTo(idxB);
      });

    final seenUrls = <String>{};
    final results = <SearchResult>[];
    final attributed = <AriaSearchAttributedResult>[];
    final now = _now();

    for (final page in sortedEntries) {
      if (results.length >= limit) break;
      final title = (page['title'] as String?)?.trim() ?? '';
      final rawUrl = (page['fullurl'] as String?)?.trim() ?? '';
      if (title.isEmpty || !SearchResult.isValidSourceUrl(rawUrl)) continue;

      final normalizedUrl = rawUrl.toLowerCase();
      if (!seenUrls.add(normalizedUrl)) continue;

      final rawExtract = (page['extract'] as String?)?.trim() ?? '';
      final hasSummary = rawExtract.isNotEmpty;
      final snippet = hasSummary
          ? _truncate(rawExtract, SearchResult.maxSnippetLength)
          : 'Wikipedia article titled "$title" (summary unavailable).';

      final index = results.length + 1;
      final result = SearchResult(
        index: index,
        title: _truncate(title, SearchResult.maxTitleLength),
        url: rawUrl,
        snippet: snippet,
        engine: 'wikipedia:$lang',
        retrievedAt: now,
        isHeadlineOnly: !hasSummary,
        attributionText: 'Source: Wikipedia ($lang) — CC BY-SA 4.0',
        licenseUrl: 'https://creativecommons.org/licenses/by-sa/4.0/',
      );
      results.add(result);
      attributed.add(
        AriaSearchAttributedResult(
          result: result,
          hasVerifiedSummary: hasSummary,
          isRealTimeVerified: false,
          languageCode: lang,
          attribution: AriaSearchAttribution(
            providerName: 'Wikipedia ($lang)',
            licenseName: 'CC BY-SA 4.0',
            licenseUrl: 'https://creativecommons.org/licenses/by-sa/4.0/',
            attributionText: 'Source: Wikipedia ($lang) — CC BY-SA 4.0',
          ),
        ),
      );
    }

    if (results.isEmpty) {
      return AriaSearchResponse(
        status: AriaSearchStatus.empty,
        providerName: id,
        query: query,
        statusCode: 200,
      );
    }

    return AriaSearchResponse(
      status: AriaSearchStatus.success,
      results: results,
      attributedResults: attributed,
      providerName: id,
      query: query,
      statusCode: 200,
    );
  }

  static Duration? _parseRetryAfter(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final seconds = int.tryParse(raw.trim());
    if (seconds != null && seconds >= 0) {
      return Duration(seconds: seconds.clamp(0, 300));
    }
    return null;
  }

  static String _truncate(String text, int maxLen) =>
      text.length <= maxLen ? text : '${text.substring(0, maxLen - 1)}…';

  static Future<Uint8List> _readBoundedBody(
    HttpClientResponse resp,
    int maxBytes,
  ) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in resp) {
      if (builder.length + chunk.length > maxBytes) {
        final remaining = maxBytes - builder.length;
        if (remaining > 0) {
          builder.add(chunk.sublist(0, remaining));
        }
        break;
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<void> _acquireSlot() async {
    if (_activeRequests < maxConcurrentRequests) {
      _activeRequests++;
      return;
    }
    final completer = Completer<void>();
    _waitQueue.add(completer);
    await completer.future;
    _activeRequests++;
  }

  void _releaseSlot() {
    if (_activeRequests > 0) _activeRequests--;
    if (_waitQueue.isNotEmpty) {
      final next = _waitQueue.removeAt(0);
      next.complete();
    }
  }
}
