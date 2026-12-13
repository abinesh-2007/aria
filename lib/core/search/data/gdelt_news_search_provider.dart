import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../../logging/app_logger.dart';
import '../domain/aria_search_provider.dart';
import '../domain/search_cancellation.dart';
import '../domain/search_result.dart';

/// Independent GDELT DOC 2.0 API news search provider.
///
/// Safety & licensing constraints:
/// - Queries `https://api.gdeltproject.org/api/v2/doc/doc` (mode=artlist, format=json).
/// - Never fetches or redistributes full third-party publisher articles.
/// - Never fabricates article snippets beyond verified headline/domain metadata.
/// - Enforces HTTPS-only URLs, deduplication, bounded responses, cancellation, and 429 backoff.
class GdeltNewsSearchProvider implements AriaSearchProvider {
  static const int maxResponseBytes = 256 * 1024;
  static const int maxQueryLength = 256;

  final HttpClient Function()? _clientFactory;
  final DateTime Function() _now;
  DateTime? _rateLimitedUntil;
  final Map<String, Future<AriaSearchResponse>> _inFlight = {};

  GdeltNewsSearchProvider({
    HttpClient Function()? clientFactory,
    DateTime Function()? now,
  }) : _clientFactory = clientFactory,
       _now = now ?? DateTime.now;

  @override
  String get id => 'gdelt';

  @override
  AriaSearchCapabilities get capabilities => const AriaSearchCapabilities(
    supportedCategories: {'news_discovery', 'world_news', 'current_events'},
    supportedLanguages: {'en', 'ta', 'hi'},
    supportsBreakingNews: true,
    supportsFullArticleEvidence: false,
    reliability: AriaSearchReliability.limited,
    attributionSummary: 'News index via GDELT Project (headline metadata)',
  );

  static String sanitizeQuery(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return '';
    if (trimmed.length > maxQueryLength) {
      return trimmed.substring(0, maxQueryLength).trimRight();
    }
    return trimmed;
  }

  @override
  Future<bool> checkAvailability() async => true;

  @override
  void cancelSearch([SearchCancellation? cancellation]) {
    cancellation?.cancel();
  }

  @override
  Future<AriaSearchResponse> search(
    String rawQuery,
    AriaSearchOptions options,
  ) async {
    final cancellation = options.cancellation;
    if (cancellation?.isCancelled ?? false) {
      return AriaSearchResponse(
        status: AriaSearchStatus.cancelled,
        providerName: id,
        errorMessage: 'Search cancelled before dispatch.',
      );
    }

    final cleanQuery = sanitizeQuery(rawQuery);
    if (cleanQuery.isEmpty) {
      return AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: id,
        errorMessage: 'Search query cannot be empty.',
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
        errorMessage: 'GDELT rate-limit backoff active.',
      );
    }

    final flightKey =
        '${cleanQuery.toLowerCase()}|${options.timespan}|${options.maxResults}';
    if (cancellation == null) {
      final existingFlight = _inFlight[flightKey];
      if (existingFlight != null) {
        return await existingFlight;
      }

      final future = _executeSearch(cleanQuery, options, null);
      _inFlight[flightKey] = future;
      try {
        return await future;
      } finally {
        if (identical(_inFlight[flightKey], future)) {
          _inFlight.remove(flightKey);
        }
      }
    }

    return await _executeSearch(cleanQuery, options, cancellation);
  }

  Future<AriaSearchResponse> _executeSearch(
    String cleanQuery,
    AriaSearchOptions options,
    SearchCancellation? cancellation,
  ) async {
    final stopwatch = Stopwatch()..start();
    Duration remainingBudget() {
      final rem = options.timeout - stopwatch.elapsed;
      if (rem <= Duration.zero) {
        throw TimeoutException('GDELT overall timeout exceeded', options.timeout);
      }
      return rem;
    }

    HttpClient? client;
    try {
      final limit = options.maxResults.clamp(1, 15);
      final uri = Uri(
        scheme: 'https',
        host: 'api.gdeltproject.org',
        path: '/api/v2/doc/doc',
        queryParameters: {
          'query': cleanQuery,
          'mode': 'artlist',
          'format': 'json',
          'maxrecords': '$limit',
          'timespan': options.timespan,
        },
      );

      client = (_clientFactory ?? HttpClient.new)();
      client.connectionTimeout = options.timeout < const Duration(seconds: 8)
          ? options.timeout
          : const Duration(seconds: 8);
      client.autoUncompress = true;

      final req = await client.getUrl(uri).timeout(remainingBudget());
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');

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
        final resp = await req.close().timeout(remainingBudget());
        if (resp.statusCode == 429) {
          final retryAfter = _parseRetryAfter(
            resp.headers.value(HttpHeaders.retryAfterHeader),
            _now(),
          );
          _rateLimitedUntil = _now().add(
            retryAfter ?? const Duration(seconds: 60),
          );
          AppLogger.w(
            'GDELT HTTP 429 in ${stopwatch.elapsedMilliseconds}ms',
            tag: 'GdeltNewsSearchProvider',
          );
          return AriaSearchResponse(
            status: AriaSearchStatus.unavailable,
            providerName: id,
            query: cleanQuery,
            statusCode: 429,
            retryAfter: retryAfter,
            errorMessage: 'GDELT rate limit exceeded (HTTP 429).',
          );
        }

        if (resp.statusCode != 200) {
          AppLogger.w(
            'GDELT HTTP ${resp.statusCode} in ${stopwatch.elapsedMilliseconds}ms',
            tag: 'GdeltNewsSearchProvider',
          );
          return AriaSearchResponse(
            status: AriaSearchStatus.unavailable,
            providerName: id,
            query: cleanQuery,
            statusCode: resp.statusCode,
            errorMessage: 'GDELT returned HTTP ${resp.statusCode}.',
          );
        }

        final bodyBytes = await _readBoundedBody(
          resp,
          maxResponseBytes,
        ).timeout(remainingBudget());
        final decoded = jsonDecode(utf8.decode(bodyBytes));
        if (decoded is! Map<String, dynamic>) {
          return AriaSearchResponse(
            status: AriaSearchStatus.invalidResponse,
            providerName: id,
            query: cleanQuery,
            errorMessage: 'Malformed GDELT JSON envelope.',
          );
        }

        final parsed = _parseArticles(decoded, cleanQuery, limit);
        AppLogger.i(
          'GDELT HTTP 200 in ${stopwatch.elapsedMilliseconds}ms (results=${parsed.results.length})',
          tag: 'GdeltNewsSearchProvider',
        );
        return parsed;
      } finally {
        requestFinished = true;
      }
    } on TimeoutException {
      AppLogger.w(
        'GDELT timeout after ${stopwatch.elapsedMilliseconds}ms',
        tag: 'GdeltNewsSearchProvider',
      );
      return AriaSearchResponse(
        status: AriaSearchStatus.timeout,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'GDELT request timed out.',
      );
    } on SocketException catch (e) {
      AppLogger.w(
        'GDELT connection error (${e.osError?.errorCode ?? "socket"}) after ${stopwatch.elapsedMilliseconds}ms',
        tag: 'GdeltNewsSearchProvider',
      );
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Network unavailable: ${e.message}',
      );
    } on HandshakeException {
      AppLogger.w(
        'GDELT TLS handshake error after ${stopwatch.elapsedMilliseconds}ms',
        tag: 'GdeltNewsSearchProvider',
      );
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'TLS connection error contacting GDELT.',
      );
    } on FormatException {
      return AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Malformed JSON from GDELT.',
      );
    } catch (e) {
      if (cancellation?.isCancelled ?? false) {
        return AriaSearchResponse(
          status: AriaSearchStatus.cancelled,
          providerName: id,
          query: cleanQuery,
        );
      }
      AppLogger.w(
        'GDELT error (${e.runtimeType}) after ${stopwatch.elapsedMilliseconds}ms',
        tag: 'GdeltNewsSearchProvider',
      );
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'GDELT request failed.',
      );
    } finally {
      try {
        client?.close(force: true);
      } catch (_) {}
    }
  }

  AriaSearchResponse _parseArticles(
    Map<String, dynamic> decoded,
    String query,
    int limit,
  ) {
    final articles = decoded['articles'];
    if (articles == null) {
      return AriaSearchResponse(
        status: AriaSearchStatus.empty,
        providerName: id,
        query: query,
        statusCode: 200,
      );
    }
    if (articles is! List) {
      return AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: id,
        query: query,
        errorMessage: 'Invalid GDELT articles array.',
      );
    }

    final seenUrls = <String>{};
    final results = <SearchResult>[];
    final attributed = <AriaSearchAttributedResult>[];
    final now = _now();

    for (final rawItem in articles) {
      if (results.length >= limit) break;
      if (rawItem is! Map<String, dynamic>) continue;

      final title = (rawItem['title'] as String?)?.trim() ?? '';
      final rawUrl = (rawItem['url'] as String?)?.trim() ?? '';
      if (title.isEmpty || !SearchResult.isValidSourceUrl(rawUrl)) continue;

      final normalizedUrl = rawUrl.toLowerCase();
      if (!seenUrls.add(normalizedUrl)) continue;

      final domain = (rawItem['domain'] as String?)?.trim();
      final language = (rawItem['language'] as String?)?.trim();
      final publishedIso = _parseGdeltSeenDate(
        rawItem['seendate'] as String?,
      );
      final sourceDomain = (domain != null && domain.isNotEmpty)
          ? domain
          : (Uri.tryParse(rawUrl)?.host ?? 'news');

      final snippet =
          'News headline from $sourceDomain (GDELT metadata only; full article not fetched).';

      final result = SearchResult(
        index: results.length + 1,
        title: title.length <= SearchResult.maxTitleLength
            ? title
            : '${title.substring(0, SearchResult.maxTitleLength - 1)}…',
        url: rawUrl,
        snippet: snippet,
        engine: 'gdelt:$sourceDomain',
        publishedDate: publishedIso,
        retrievedAt: now,
        isHeadlineOnly: true,
        isDiscoveredTimestamp: publishedIso != null,
        attributionText: 'News index via GDELT Project (gdeltproject.org)',
        licenseUrl: 'https://www.gdeltproject.org/',
      );

      results.add(result);
      attributed.add(
        AriaSearchAttributedResult(
          result: result,
          hasVerifiedSummary: false,
          isRealTimeVerified: false,
          languageCode: language,
          attribution: const AriaSearchAttribution(
            providerName: 'GDELT Project',
            licenseName: 'GDELT Open Data',
            licenseUrl: 'https://www.gdeltproject.org/',
            attributionText: 'News index via GDELT Project (gdeltproject.org)',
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

  /// Parses GDELT `YYYYMMDDTHHMMSSZ` timestamps into ISO-8601 when valid.
  static String? _parseGdeltSeenDate(String? raw) {
    if (raw == null) return null;
    final m = RegExp(
      r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$',
    ).firstMatch(raw.trim());
    if (m == null) return null;
    return '${m.group(1)}-${m.group(2)}-${m.group(3)}T'
        '${m.group(4)}:${m.group(5)}:${m.group(6)}Z';
  }

  static Duration? _parseRetryAfter(String? raw, DateTime now) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    final seconds = int.tryParse(trimmed);
    if (seconds != null && seconds >= 0) {
      return Duration(seconds: seconds.clamp(1, 300));
    }
    try {
      final target = HttpDate.parse(trimmed);
      final diff = target.difference(now);
      if (diff.inSeconds > 0) {
        return Duration(seconds: diff.inSeconds.clamp(1, 300));
      }
    } catch (_) {}
    return null;
  }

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
}
