import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../../logging/app_logger.dart';
import '../domain/search_mob_result.dart';
import '../domain/search_cancellation.dart';
import '../domain/search_result.dart';
import '../domain/search_settings.dart';

/// Pure-Dart asynchronous loopback HTTP client connecting to the on-device SearchMob service.
///
/// Features:
/// - Enforces loopback connection to `127.0.0.1`.
/// - Validates ports (1024-65535, default 8787).
/// - Enforces query truncation (max 512 chars) and URL-encoding.
/// - Sets `Accept: application/json` header.
/// - Bounded connection timeout (2,500 ms) and response timeout (5,000 ms).
/// - Enforces overall 8-second hard deadline.
/// - Caps response body to 256 KB to protect memory.
/// - Always safely closes HTTP sockets and releases resources.
/// - Never logs full search queries or raw response bodies in production.
class SearchMobClient {
  final HttpClient Function()? _clientFactory;
  final Duration? _readTimeoutOverride;
  final Duration? _overallDeadlineOverride;

  static int _nextRequestId = 0;

  const SearchMobClient({
    HttpClient Function()? clientFactory,
    Duration? readTimeoutOverride,
    Duration? overallDeadlineOverride,
  }) : _clientFactory = clientFactory,
       _readTimeoutOverride = readTimeoutOverride,
       _overallDeadlineOverride = overallDeadlineOverride;

  /// Official Android applicationId of upstream FlintWave/SearchMob.
  static const String officialPackageName = 'org.searchmob';

  /// Maximum allowed search query characters.
  static const int maxQueryLength = 512;

  /// Maximum allowed response size in bytes (256 KB).
  static const int maxResponseBytes = 256 * 1024;

  /// Bounded timeout for establishing loopback connection (2,500 ms).
  static const Duration connectionTimeout = Duration(milliseconds: 2500);

  /// Default bounded timeout for health checks (5,000 ms).
  static const Duration readTimeout = Duration(milliseconds: 5000);

  /// Default overall deadline for health checks (8,000 ms).
  static const Duration overallDeadline = Duration(milliseconds: 8000);

  /// Realistic read timeout for live multi-engine SearchMob `/api/search` fan-out (15,000 ms).
  static const Duration searchReadTimeout = Duration(milliseconds: 15000);

  /// Hard overall deadline for live `/api/search` requests (18,000 ms).
  static const Duration searchOverallDeadline = Duration(milliseconds: 18000);

  /// Dynamically cached preferred endpoint (/api/search vs /search).
  static String _preferredEndpoint = '/api/search';
  static String get preferredEndpoint => _preferredEndpoint;

  @visibleForTesting
  static void resetPreferredEndpoint() {
    _preferredEndpoint = '/api/search';
  }

  /// Sanitizes search queries to prevent oversized URLs and whitespace clutter.
  static String sanitizeQuery(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length > maxQueryLength) {
      return trimmed.substring(0, maxQueryLength).trimRight();
    }
    return trimmed;
  }

  /// Executes an asynchronous search query against local SearchMob.
  Future<SearchMobResult> search(
    String rawQuery, {
    int port = SearchSettings.defaultPort,
    int maxResults = SearchSettings.defaultMaxResults,
    SearchCancellation? cancellation,
  }) async {
    final cleanQuery = sanitizeQuery(rawQuery);
    if (cleanQuery.isEmpty) {
      return SearchMobResult.invalidResponse('Search query cannot be empty');
    }

    final safePort = SearchSettings.sanitizePort(port);
    final safeMaxResults = SearchSettings.sanitizeMaxResults(maxResults);

    // Logging only query length to protect privacy in production
    AppLogger.d(
      'Executing SearchMob query (length: ${cleanQuery.length}) on port $safePort using $_preferredEndpoint',
      tag: 'SearchMobClient',
    );

    return _executeRequestWithDeadline(
      cancellation: cancellation,
      path: _preferredEndpoint,
      queryParameters: {'q': cleanQuery},
      port: safePort,
      maxResults: safeMaxResults,
    );
  }

  /// Executes bounded concurrent SearchMob queries (max concurrency [maxConcurrency])
  /// after deduplicating identical and near-identical queries, merging unique
  /// results in completion order while respecting [cancellation].
  Future<SearchMobResult> searchParallel(
    List<String> rawQueries, {
    int port = SearchSettings.defaultPort,
    int maxResults = SearchSettings.defaultMaxResults,
    int maxConcurrency = 2,
    SearchCancellation? cancellation,
  }) async {
    final deduped = <String>[];
    final seenNormalized = <String>{};
    for (final q in rawQueries) {
      final clean = sanitizeQuery(q);
      if (clean.isEmpty) continue;
      final norm = clean.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (seenNormalized.add(norm)) {
        deduped.add(clean);
      }
    }
    if (deduped.isEmpty) {
      return SearchMobResult.invalidResponse('Search query cannot be empty');
    }
    if (deduped.length == 1) {
      return search(
        deduped.first,
        port: port,
        maxResults: maxResults,
        cancellation: cancellation,
      );
    }

    final cap = maxConcurrency.clamp(1, 3);
    final merged = <SearchResult>[];
    final seenUrls = <String>{};
    SearchMobResult? firstNonEmpty;
    SearchMobResult? lastResult;

    for (var offset = 0; offset < deduped.length; offset += cap) {
      if (cancellation?.isCancelled == true) {
        return const SearchMobResult(status: SearchMobStatus.cancelled);
      }
      final batch = deduped.sublist(
        offset,
        (offset + cap).clamp(0, deduped.length),
      );
      final batchResults = await Future.wait(
        batch.map(
          (q) => search(
            q,
            port: port,
            maxResults: maxResults,
            cancellation: cancellation,
          ),
        ),
      );
      for (final res in batchResults) {
        lastResult = res;
        if (res.status == SearchMobStatus.success) {
          firstNonEmpty ??= res;
          for (final item in res.results) {
            final normUrl = SearchResult.normalizeUrl(item.url);
            if (seenUrls.add(normUrl)) {
              merged.add(
                SearchResult(
                  index: merged.length + 1,
                  title: item.title,
                  url: item.url,
                  snippet: item.snippet,
                  engine: item.engine,
                  publishedDate: item.publishedDate,
                  retrievedAt: item.retrievedAt,
                  relevanceScore: item.relevanceScore,
                ),
              );
            }
          }
        }
      }
    }

    if (merged.isNotEmpty) {
      return SearchMobResult.success(
        merged,
        query: firstNonEmpty?.query ?? deduped.first,
        statusCode: firstNonEmpty?.statusCode ?? 200,
        endpoint: firstNonEmpty?.endpoint ?? _preferredEndpoint,
      );
    }
    return lastResult ?? SearchMobResult.empty();
  }

  /// Verifies connectivity to the local SearchMob service.
  /// Checks GET /healthz without contacting upstream search engines.
  Future<SearchMobResult> testConnection({
    int port = SearchSettings.defaultPort,
  }) async {
    final safePort = SearchSettings.sanitizePort(port);
    AppLogger.d(
      'Testing SearchMob connectivity on port $safePort using $_preferredEndpoint',
      tag: 'SearchMobClient',
    );

    return _executeRequestWithDeadline(
      path: '/healthz',
      queryParameters: const {},
      port: safePort,
      maxResults: 1,
    );
  }

  /// Executes an HTTP request with a bounded hard deadline and safe cancellation.
  Future<SearchMobResult> _executeRequestWithDeadline({
    SearchCancellation? cancellation,
    required String path,
    required Map<String, String> queryParameters,
    required int port,
    required int maxResults,
  }) async {
    final requestId = ++_nextRequestId;
    final isHealth = path == '/healthz';
    final effectiveReadTimeout =
        _readTimeoutOverride ?? (isHealth ? readTimeout : searchReadTimeout);
    final effectiveDeadline =
        _overallDeadlineOverride ??
        (isHealth ? overallDeadline : searchOverallDeadline);

    // Bounded single retry ONLY for transient socket/protocol resets (never ECONNREFUSED).
    for (var attempt = 1; attempt <= 2; attempt++) {
      final client = _clientFactory?.call() ?? HttpClient();
      try {
        if (cancellation?.isCancelled == true) {
          AppLogger.i(
            'SearchMob req#$requestId cancelled before connect (127.0.0.1:$port$path)',
            tag: 'SearchMobClient',
          );
          return const SearchMobResult(status: SearchMobStatus.cancelled);
        }

        final result =
            await Future.any<SearchMobResult>([
              _executeInternal(
                requestId: requestId,
                client: client,
                path: path,
                queryParameters: queryParameters,
                port: port,
                maxResults: maxResults,
                effectiveReadTimeout: effectiveReadTimeout,
              ),
              if (cancellation != null)
                cancellation.whenCancelled.then(
                  (_) =>
                      const SearchMobResult(status: SearchMobStatus.cancelled),
                ),
            ]).timeout(
              effectiveDeadline,
              onTimeout: () => SearchMobResult.timeout(
                'SearchMob on 127.0.0.1:$port timed out after ${effectiveDeadline.inSeconds}s. '
                'Check your internet connection or try again.',
              ),
            );

        final isTransientReset =
            attempt == 1 &&
            !isHealth &&
            cancellation?.isCancelled != true &&
            result.status == SearchMobStatus.invalidResponse &&
            (result.errorMessage?.contains('protocol error') ?? false);
        if (isTransientReset) {
          AppLogger.w(
            'SearchMob req#$requestId transient protocol reset on 127.0.0.1:$port; retrying once',
            tag: 'SearchMobClient',
          );
          continue;
        }
        return result;
      } finally {
        // Future.timeout alone does not stop IO, especially a stalled body stream.
        client.close(force: true);
      }
    }

    return SearchMobResult.unavailable(
      'SearchMob isn\'t running or isn\'t reachable on 127.0.0.1:$port. '
      'Open SearchMob and check its service.',
    );
  }

  /// Internal HTTP communication using dart:io HttpClient.
  Future<SearchMobResult> _executeInternal({
    required int requestId,
    required HttpClient client,
    required String path,
    required Map<String, String> queryParameters,
    required int port,
    required int maxResults,
    required Duration effectiveReadTimeout,
  }) async {
    client.connectionTimeout = connectionTimeout;

    try {
      final uri = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: port,
        path: path,
        queryParameters: queryParameters.isEmpty ? null : queryParameters,
      );

      AppLogger.i(
        'SearchMob req#$requestId -> 127.0.0.1:$port$path '
        '(queryLength=${queryParameters['q']?.length ?? 0}, '
        'connectMs=${connectionTimeout.inMilliseconds}, '
        'readMs=${effectiveReadTimeout.inMilliseconds})',
        tag: 'SearchMobClient',
      );

      final request = await client
          .getUrl(uri)
          .timeout(
            connectionTimeout,
            onTimeout: () {
              throw TimeoutException('Connection establishment timed out');
            },
          );

      // Set standard headers
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Aria-SearchMobClient/1.0',
      );

      var response = await request.close().timeout(
        effectiveReadTimeout,
        onTimeout: () {
          throw TimeoutException('Waiting for response timed out');
        },
      );

      var effectiveEndpoint = path;

      // If primary endpoint returns 404, gracefully try alternate endpoint
      if (path != '/healthz' && response.statusCode == HttpStatus.notFound) {
        final alternateEndpoint = (path == '/api/search')
            ? '/search'
            : '/api/search';
        AppLogger.i(
          'SearchMob returned HTTP 404 for $path on port $port; attempting fallback to $alternateEndpoint',
          tag: 'SearchMobClient',
        );
        await response.drain<void>().timeout(
          const Duration(milliseconds: 500),
          onTimeout: () => null,
        );
        final fallbackUri = Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: port,
          path: alternateEndpoint,
          queryParameters: queryParameters.isEmpty ? null : queryParameters,
        );
        final fallbackReq = await client
            .getUrl(fallbackUri)
            .timeout(
              connectionTimeout,
              onTimeout: () {
                throw TimeoutException(
                  'Fallback connection establishment timed out',
                );
              },
            );
        fallbackReq.followRedirects = false;
        fallbackReq.headers.set(HttpHeaders.acceptHeader, 'application/json');
        fallbackReq.headers.set(
          HttpHeaders.userAgentHeader,
          'Aria-SearchMobClient/1.0',
        );
        response = await fallbackReq.close().timeout(
          effectiveReadTimeout,
          onTimeout: () {
            throw TimeoutException('Waiting for fallback response timed out');
          },
        );
        if (response.statusCode == HttpStatus.ok) {
          effectiveEndpoint = alternateEndpoint;
          AppLogger.i(
            'SearchMob fallback to $alternateEndpoint returned HTTP 200; validating payload.',
            tag: 'SearchMobClient',
          );
        }
      }

      final statusCode = response.statusCode;

      // Handle non-200 HTTP statuses
      if (statusCode != HttpStatus.ok) {
        // Drain response stream safely
        await response.drain<void>().timeout(
          const Duration(milliseconds: 500),
          onTimeout: () => null,
        );
        AppLogger.w(
          'SearchMob returned non-200 status code: $statusCode',
          tag: 'SearchMobClient',
        );
        return SearchMobResult.invalidResponse(
          'SearchMob returned HTTP status $statusCode',
          statusCode: statusCode,
          endpoint: effectiveEndpoint,
        );
      }

      // Read response body with 256 KB memory guard
      var totalBytes = 0;
      final bytesBuilder = BytesBuilder(copy: false);

      await for (final chunk in response) {
        totalBytes += chunk.length;
        if (totalBytes > maxResponseBytes) {
          // Reject oversized payloads
          return SearchMobResult.invalidResponse(
            'SearchMob response exceeded maximum allowed payload of 256 KB',
            statusCode: statusCode,
            endpoint: effectiveEndpoint,
          );
        }
        bytesBuilder.add(chunk);
      }

      final bodyString = utf8.decode(
        bytesBuilder.takeBytes(),
        allowMalformed: false,
      );

      if (path == '/healthz') {
        return bodyString.trim() == 'ok'
            ? const SearchMobResult(
                status: SearchMobStatus.healthy,
                statusCode: 200,
                endpoint: '/healthz',
              )
            : SearchMobResult.invalidResponse('Invalid health response');
      }

      if (bodyString.trim().isEmpty) {
        AppLogger.i(
          'SearchMob returned empty response body (HTTP $statusCode)',
          tag: 'SearchMobClient',
        );
        return SearchMobResult.empty(
          statusCode: statusCode,
          endpoint: effectiveEndpoint,
        );
      }

      dynamic decodedJson;
      try {
        decodedJson = jsonDecode(bodyString);
      } catch (e) {
        return SearchMobResult.invalidResponse(
          'Failed to parse SearchMob JSON payload',
          statusCode: statusCode,
          endpoint: effectiveEndpoint,
        );
      }

      final items = decodedJson is Map
          ? (decodedJson['results'] ??
                decodedJson['data'] ??
                decodedJson['items'])
          : decodedJson;
      if (items is! List) {
        return SearchMobResult.invalidResponse(
          'Missing search results array',
          statusCode: statusCode,
          endpoint: effectiveEndpoint,
        );
      }

      _preferredEndpoint = effectiveEndpoint;
      final results = SearchResult.parseList(decodedJson, maxCount: maxResults);

      AppLogger.i(
        'SearchMob query processed: HTTP $statusCode, parsed ${results.length} valid results via $effectiveEndpoint',
        tag: 'SearchMobClient',
      );

      String? metadata(String key) {
        final value = decodedJson is Map ? decodedJson[key] : null;
        if (value is! String || value.trim().isEmpty) return null;
        return value
            .replaceAll(RegExp(r'[\x00-\x1f]'), ' ')
            .trim()
            .substring(
              0,
              value
                  .replaceAll(RegExp(r'[\x00-\x1f]'), ' ')
                  .trim()
                  .length
                  .clamp(0, maxQueryLength),
            );
      }

      return SearchMobResult.success(
        results,
        query: metadata('query'),
        didYouMean: metadata('didYouMean'),
        showingResultsFor: metadata('showingResultsFor'),
        statusCode: statusCode,
        endpoint: effectiveEndpoint,
      );
    } on SocketException catch (e) {
      AppLogger.w(
        'SearchMob req#$requestId connection refused on 127.0.0.1:$port: ${e.osError?.message ?? e.message}',
        tag: 'SearchMobClient',
      );
      return SearchMobResult.unavailable(
        'SearchMob isn\'t running or is unreachable on 127.0.0.1:$port. '
        'Open SearchMob and check its service.',
      );
    } on TimeoutException catch (e) {
      AppLogger.w(
        'SearchMob req#$requestId timed out on 127.0.0.1:$port: ${e.message}',
        tag: 'SearchMobClient',
      );
      return SearchMobResult.timeout(
        'SearchMob on 127.0.0.1:$port timed out waiting for live web results. '
        'Check your internet connection or try again.',
      );
    } on HttpException catch (e) {
      AppLogger.w(
        'SearchMob req#$requestId HTTP exception on 127.0.0.1:$port: ${e.message}',
        tag: 'SearchMobClient',
      );
      return SearchMobResult.invalidResponse(
        'SearchMob protocol error: ${e.message}',
      );
    } on FormatException catch (e) {
      AppLogger.w(
        'SearchMob req#$requestId format exception on 127.0.0.1:$port: ${e.message}',
        tag: 'SearchMobClient',
      );
      return SearchMobResult.invalidResponse(
        'Invalid SearchMob data format: ${e.message}',
      );
    } catch (e) {
      AppLogger.w(
        'SearchMob req#$requestId unexpected error on 127.0.0.1:$port: $e',
        tag: 'SearchMobClient',
      );
      return SearchMobResult.unavailable('SearchMob service error: $e');
    } finally {
      client.close(force: true);
    }
  }
}
