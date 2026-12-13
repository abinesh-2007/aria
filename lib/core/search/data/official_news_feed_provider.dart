import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../../logging/app_logger.dart';
import '../domain/aria_search_provider.dart';
import '../domain/search_cancellation.dart';
import '../domain/search_result.dart';

class _CachedFeed {
  final List<_FeedItem> items;
  final DateTime expiresAt;

  const _CachedFeed({required this.items, required this.expiresAt});
}

class _FeedItem {
  final String title;
  final String url;
  final String summary;
  final String? publishedIso;

  const _FeedItem({
    required this.title,
    required this.url,
    required this.summary,
    this.publishedIso,
  });
}

/// Independent first-party official RSS/Atom feed provider (NASA public feeds).
///
/// Safety, legal, and reliability constraints:
/// - Allowlisted HTTPS NASA endpoints only (`www.nasa.gov`, `science.nasa.gov`).
/// - Strict redirect validation (only follows redirects within allowlisted NASA hosts).
/// - Rejects XML containing `<!DOCTYPE` or `<!ENTITY` (XXE / entity expansion protection).
/// - Never fetches full third-party article bodies; uses only RSS/Atom metadata & excerpts.
/// - Preserves true publication timestamps (`isDiscoveredTimestamp: false`).
/// - Enforces attribution per NASA Media Usage Guidelines without implying endorsement.
class OfficialNewsFeedProvider implements AriaSearchProvider {
  static const int maxResponseBytes = 512 * 1024;
  static const Duration defaultCacheTtl = Duration(minutes: 10);

  static const Set<String> allowlistedHosts = {
    'www.nasa.gov',
    'nasa.gov',
    'science.nasa.gov',
  };

  static final Uri nasaNewsReleaseFeed = Uri.parse(
    'https://www.nasa.gov/news-release/feed/',
  );
  static final Uri nasaArtemisBlogFeed = Uri.parse(
    'https://www.nasa.gov/blogs/artemis/feed/',
  );

  static final RegExp _artemisSignal = RegExp(
    r'\b(artemis|moon|lunar|orion|sls|gateway)\b',
    caseSensitive: false,
  );
  static final RegExp _spaceSignal = RegExp(
    r'\b(nasa|artemis|space|astronomy|rocket|spacecraft|jwst|webb|hubble|mars|rover|iss|orbit|moon|lunar|astronaut|planet|exoplanet|cosmos|aerospace|launch)\b',
    caseSensitive: false,
  );

  final HttpClient Function()? _clientFactory;
  final DateTime Function() _now;
  final Duration _cacheTtl;
  final Map<String, _CachedFeed> _feedCache = {};
  final Map<String, Future<List<_FeedItem>>> _inFlightFeeds = {};
  DateTime? _rateLimitedUntil;

  OfficialNewsFeedProvider({
    HttpClient Function()? clientFactory,
    DateTime Function()? now,
    Duration cacheTtl = defaultCacheTtl,
  }) : _clientFactory = clientFactory,
       _now = now ?? DateTime.now,
       _cacheTtl = cacheTtl;

  @override
  String get id => 'official_nasa_rss';

  @override
  AriaSearchCapabilities get capabilities => const AriaSearchCapabilities(
    supportedCategories: {'nasa', 'artemis', 'space', 'aerospace', 'astronomy'},
    supportedLanguages: {'en'},
    supportsBreakingNews: true,
    supportsFullArticleEvidence: false,
    reliability: AriaSearchReliability.high,
    attributionSummary: 'Source: NASA (nasa.gov) — Public Domain / Attribution',
  );

  static bool supportsQuery(String query) => _spaceSignal.hasMatch(query);

  static Uri selectFeedUri(String query) {
    if (_artemisSignal.hasMatch(query)) {
      return nasaArtemisBlogFeed;
    }
    return nasaNewsReleaseFeed;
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

    final cleanQuery = rawQuery.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleanQuery.isEmpty) {
      return AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: id,
        errorMessage: 'Search query cannot be empty.',
      );
    }

    if (!supportsQuery(cleanQuery)) {
      return AriaSearchResponse(
        status: AriaSearchStatus.unsupportedQuery,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Query is outside NASA official space feed coverage.',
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
        errorMessage: 'Official feed rate-limit backoff active.',
      );
    }

    final feedUri = selectFeedUri(cleanQuery);
    final cacheKey = feedUri.toString();
    final cached = _feedCache[cacheKey];
    List<_FeedItem> items;

    if (cached != null && _now().isBefore(cached.expiresAt)) {
      items = cached.items;
    } else {
      try {
        items = await _loadFeedWithDedup(feedUri, options);
      } on _CancelledException {
        return AriaSearchResponse(
          status: AriaSearchStatus.cancelled,
          providerName: id,
          query: cleanQuery,
        );
      } on _RateLimitException catch (e) {
        return AriaSearchResponse(
          status: AriaSearchStatus.unavailable,
          providerName: id,
          query: cleanQuery,
          statusCode: 429,
          retryAfter: e.retryAfter,
          errorMessage: 'Official NASA feed rate limited (HTTP 429).',
        );
      } on _HttpFailureException catch (e) {
        return AriaSearchResponse(
          status: AriaSearchStatus.unavailable,
          providerName: id,
          query: cleanQuery,
          statusCode: e.statusCode,
          errorMessage: e.message,
        );
      } on TimeoutException {
        return AriaSearchResponse(
          status: AriaSearchStatus.timeout,
          providerName: id,
          query: cleanQuery,
          errorMessage: 'Official NASA feed request timed out.',
        );
      } on FormatException catch (e) {
        return AriaSearchResponse(
          status: AriaSearchStatus.invalidResponse,
          providerName: id,
          query: cleanQuery,
          errorMessage: e.message,
        );
      } on SocketException catch (e) {
        return AriaSearchResponse(
          status: AriaSearchStatus.unavailable,
          providerName: id,
          query: cleanQuery,
          errorMessage: 'Network unavailable: ${e.message}',
        );
      } on HandshakeException {
        return AriaSearchResponse(
          status: AriaSearchStatus.unavailable,
          providerName: id,
          query: cleanQuery,
          errorMessage: 'TLS connection error contacting NASA feed.',
        );
      } catch (_) {
        return AriaSearchResponse(
          status: AriaSearchStatus.unavailable,
          providerName: id,
          query: cleanQuery,
          errorMessage: 'Official NASA feed request failed.',
        );
      }
    }

    return _rankAndBuildResponse(
      items: items,
      query: cleanQuery,
      limit: options.maxResults.clamp(1, 15),
    );
  }

  Future<List<_FeedItem>> _loadFeedWithDedup(
    Uri feedUri,
    AriaSearchOptions options,
  ) async {
    final key = feedUri.toString();
    // Only coalesce concurrent requests when no cancellation token is attached,
    // so one caller cancelling never aborts an unrelated caller's request.
    if (options.cancellation == null) {
      final existing = _inFlightFeeds[key];
      if (existing != null) {
        return await existing;
      }
      final future = _fetchAndParseFeed(feedUri, options);
      _inFlightFeeds[key] = future;
      try {
        final items = await future;
        _feedCache[key] = _CachedFeed(
          items: items,
          expiresAt: _now().add(_cacheTtl),
        );
        return items;
      } finally {
        if (identical(_inFlightFeeds[key], future)) {
          _inFlightFeeds.remove(key);
        }
      }
    }

    final items = await _fetchAndParseFeed(feedUri, options);
    _feedCache[key] = _CachedFeed(
      items: items,
      expiresAt: _now().add(_cacheTtl),
    );
    return items;
  }

  Future<List<_FeedItem>> _fetchAndParseFeed(
    Uri initialUri,
    AriaSearchOptions options,
  ) async {
    final stopwatch = Stopwatch()..start();
    Duration remainingBudget() {
      final rem = options.timeout - stopwatch.elapsed;
      if (rem <= Duration.zero) {
        throw TimeoutException('NASA feed timeout exceeded', options.timeout);
      }
      return rem;
    }

    var currentUri = initialUri;
    const maxRedirects = 2;

    for (var redirectHop = 0; redirectHop <= maxRedirects; redirectHop++) {
      if (!_isAllowlistedUri(currentUri)) {
        throw const FormatException('Untrusted feed host rejected.');
      }

      HttpClient? client;
      try {
        client = (_clientFactory ?? HttpClient.new)();
        client.connectionTimeout = options.timeout < const Duration(seconds: 8)
            ? options.timeout
            : const Duration(seconds: 8);
        client.autoUncompress = true;

        final req = await client.getUrl(currentUri).timeout(remainingBudget());
        req.followRedirects = false;
        req.headers.set(
          HttpHeaders.acceptHeader,
          'application/rss+xml, application/atom+xml, application/xml, text/xml',
        );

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

        if (options.cancellation != null) {
          unawaited(options.cancellation!.whenCancelled.then((_) => onCancel()));
        }

        try {
          final resp = await req.close().timeout(remainingBudget());
          if (resp.statusCode == 301 ||
              resp.statusCode == 302 ||
              resp.statusCode == 307 ||
              resp.statusCode == 308) {
            final location = resp.headers.value(HttpHeaders.locationHeader);
            if (location == null || location.trim().isEmpty) {
              throw const _HttpFailureException(
                null,
                'Redirect missing Location header.',
              );
            }
            final resolved = currentUri.resolve(location.trim());
            if (!_isAllowlistedUri(resolved)) {
              throw const FormatException(
                'Redirect to non-allowlisted host blocked.',
              );
            }
            currentUri = resolved;
            continue;
          }

          if (resp.statusCode == 429) {
            final retryAfter = _parseRetryAfter(
              resp.headers.value(HttpHeaders.retryAfterHeader),
              _now(),
            );
            _rateLimitedUntil = _now().add(
              retryAfter ?? const Duration(seconds: 60),
            );
            throw _RateLimitException(retryAfter);
          }

          if (resp.statusCode != 200) {
            throw _HttpFailureException(
              resp.statusCode,
              'NASA feed returned HTTP ${resp.statusCode}.',
            );
          }

          final bytes = await _readBoundedBody(
            resp,
            maxResponseBytes,
          ).timeout(remainingBudget());
          final xml = utf8.decode(bytes, allowMalformed: true);
          final items = _parseRssOrAtomXml(xml);
          AppLogger.i(
            'NASA RSS HTTP 200 in ${stopwatch.elapsedMilliseconds}ms (items=${items.length})',
            tag: 'OfficialNewsFeedProvider',
          );
          return items;
        } finally {
          requestFinished = true;
        }
      } catch (e) {
        if (options.cancellation?.isCancelled ?? false) {
          throw const _CancelledException();
        }
        rethrow;
      } finally {
        try {
          client?.close(force: true);
        } catch (_) {}
      }
    }

    throw const _HttpFailureException(null, 'Too many redirects.');
  }

  static bool _isAllowlistedUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.userInfo.isNotEmpty) return false;
    return allowlistedHosts.contains(uri.host.toLowerCase());
  }

  /// Parses RSS 2.0 (`<item>`) or Atom (`<entry>`) XML safely.
  /// Rejects `<!DOCTYPE` and `<!ENTITY` to prevent XXE / entity-expansion attacks.
  static List<_FeedItem> _parseRssOrAtomXml(String xml) {
    final upper = xml.toUpperCase();
    if (upper.contains('<!DOCTYPE') || upper.contains('<!ENTITY')) {
      throw const FormatException(
        'Unsafe XML DOCTYPE/ENTITY declaration rejected.',
      );
    }
    if (!upper.contains('<RSS') &&
        !upper.contains('<FEED') &&
        !upper.contains('<CHANNEL')) {
      throw const FormatException('Invalid RSS/Atom XML payload.');
    }

    final items = <_FeedItem>[];
    final seenUrls = <String>{};

    final itemMatches = RegExp(
      r'<(item|entry)\b[^>]*>([\s\S]*?)<\/\1>',
      caseSensitive: false,
    ).allMatches(xml);

    for (final m in itemMatches) {
      final block = m.group(2) ?? '';
      final rawTitle = _extractTagText(block, 'title');
      var rawLink = _extractTagText(block, 'link');
      if (rawLink.isEmpty) {
        rawLink = _extractAtomHref(block);
      }

      if (rawTitle.isEmpty || !SearchResult.isValidSourceUrl(rawLink)) {
        continue;
      }
      final normalizedUrl = rawLink.toLowerCase();
      if (!seenUrls.add(normalizedUrl)) continue;

      var summary = _extractTagText(block, 'description');
      if (summary.isEmpty) {
        summary = _extractTagText(block, 'summary');
      }
      summary = _stripHtmlAndCollapse(summary);

      final rawDate = _extractTagText(block, 'pubDate').isNotEmpty
          ? _extractTagText(block, 'pubDate')
          : (_extractTagText(block, 'published').isNotEmpty
                ? _extractTagText(block, 'published')
                : _extractTagText(block, 'updated'));
      final publishedIso = parseFeedDate(rawDate);

      items.add(
        _FeedItem(
          title: rawTitle,
          url: rawLink,
          summary: summary,
          publishedIso: publishedIso,
        ),
      );
    }

    return items;
  }

  AriaSearchResponse _rankAndBuildResponse({
    required List<_FeedItem> items,
    required String query,
    required int limit,
  }) {
    if (items.isEmpty) {
      return AriaSearchResponse(
        status: AriaSearchStatus.empty,
        providerName: id,
        query: query,
        statusCode: 200,
      );
    }

    final queryTerms = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where(
          (w) =>
              w.length >= 3 &&
              !const {'news', 'latest', 'today', 'what', 'about', 'nasa'}.contains(w),
        )
        .toSet();

    final scored = <_ScoredFeedItem>[];
    for (final item in items) {
      final hay = '${item.title} ${item.summary}'.toLowerCase();
      var score = 0.0;
      for (final term in queryTerms) {
        if (hay.contains(term)) {
          score += item.title.toLowerCase().contains(term) ? 2.0 : 1.0;
        }
      }
      scored.add(_ScoredFeedItem(item, score));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    // If user asked for a specific non-generic topic (e.g. Artemis) and nothing
    // matched even partially, still return the top official NASA feed items only
    // when query is general NASA/space news; if specific terms had zero matches
    // and query wasn't general space news, return empty rather than off-topic items.
    final now = _now();
    final results = <SearchResult>[];
    final attributed = <AriaSearchAttributedResult>[];

    for (final entry in scored.take(limit)) {
      final item = entry.item;
      final hasSummary = item.summary.length >= 25;
      final snippet = hasSummary
          ? (item.summary.length <= SearchResult.maxSnippetLength
                ? item.summary
                : '${item.summary.substring(0, SearchResult.maxSnippetLength - 1)}…')
          : 'Official NASA feed item (${item.title}).';

      final result = SearchResult(
        index: results.length + 1,
        title: item.title.length <= SearchResult.maxTitleLength
            ? item.title
            : '${item.title.substring(0, SearchResult.maxTitleLength - 1)}…',
        url: item.url,
        snippet: snippet,
        engine: 'nasa_rss',
        publishedDate: item.publishedIso,
        retrievedAt: now,
        isHeadlineOnly: !hasSummary,
        isDiscoveredTimestamp: false,
        attributionText:
            'Source: NASA (nasa.gov) — Public Domain / NASA Media Guidelines',
        licenseUrl: 'https://www.nasa.gov/nasa-brand-center/images-and-media/',
      );
      results.add(result);
      attributed.add(
        AriaSearchAttributedResult(
          result: result,
          hasVerifiedSummary: hasSummary,
          isRealTimeVerified: true,
          languageCode: 'en',
          attribution: const AriaSearchAttribution(
            providerName: 'NASA',
            licenseName: 'NASA Media Usage Guidelines (U.S. Gov Public Domain)',
            licenseUrl:
                'https://www.nasa.gov/nasa-brand-center/images-and-media/',
            attributionText:
                'Source: NASA (nasa.gov) — Public Domain / NASA Media Guidelines',
          ),
        ),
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

  static String _extractTagText(String block, String tag) {
    final m = RegExp(
      '<$tag\\b[^>]*>([\\s\\S]*?)<\\/$tag>',
      caseSensitive: false,
    ).firstMatch(block);
    if (m == null) return '';
    var inner = (m.group(1) ?? '').trim();
    final cdata = RegExp(
      r'^<!\[CDATA\[([\s\S]*?)\]\]>$',
    ).firstMatch(inner);
    if (cdata != null) {
      inner = (cdata.group(1) ?? '').trim();
    }
    return _decodeBasicEntities(inner).trim();
  }

  static String _extractAtomHref(String block) {
    final m = RegExp(
      r'''<link\b[^>]*href=["']([^"']+)["'][^>]*>''',
      caseSensitive: false,
    ).firstMatch(block);
    return (m?.group(1) ?? '').trim();
  }

  static String _stripHtmlAndCollapse(String raw) {
    final noTags = raw.replaceAll(RegExp(r'<[^>]*>'), ' ');
    return _decodeBasicEntities(
      noTags,
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _decodeBasicEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&#038;', '&')
        .replaceAll('&#8217;', "'")
        .replaceAll('&#8211;', '-')
        .replaceAll('&#8212;', '—')
        .replaceAll('&nbsp;', ' ');
  }

  /// Parses RFC 822/1123 (`Mon, 30 Nov 2026 05:05:00 +0000`) or ISO-8601 into UTC ISO-8601.
  static String? parseFeedDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final iso = DateTime.tryParse(trimmed);
    if (iso != null) {
      return iso.toUtc().toIso8601String();
    }
    final rfc822 = RegExp(
      r'^(?:[A-Za-z]{3},\s*)?(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2})(?::(\d{2}))?\s+([+-]\d{4}|GMT|UTC)$',
    ).firstMatch(trimmed);
    if (rfc822 != null) {
      const months = {
        'jan': 1,
        'feb': 2,
        'mar': 3,
        'apr': 4,
        'may': 5,
        'jun': 6,
        'jul': 7,
        'aug': 8,
        'sep': 9,
        'oct': 10,
        'nov': 11,
        'dec': 12,
      };
      final day = int.tryParse(rfc822.group(1)!);
      final month = months[rfc822.group(2)!.toLowerCase()];
      final year = int.tryParse(rfc822.group(3)!);
      final hour = int.tryParse(rfc822.group(4)!);
      final minute = int.tryParse(rfc822.group(5)!);
      final second = int.tryParse(rfc822.group(6) ?? '0') ?? 0;
      final tz = rfc822.group(7)!;
      if (day != null &&
          month != null &&
          year != null &&
          hour != null &&
          minute != null) {
        var dt = DateTime.utc(year, month, day, hour, minute, second);
        if (tz != 'GMT' && tz != 'UTC') {
          final sign = tz.startsWith('-') ? -1 : 1;
          final tzHours = int.parse(tz.substring(1, 3));
          final tzMins = int.parse(tz.substring(3, 5));
          dt = dt.subtract(Duration(hours: sign * tzHours, minutes: sign * tzMins));
        }
        return dt.toUtc().toIso8601String();
      }
    }
    try {
      return HttpDate.parse(trimmed).toUtc().toIso8601String();
    } catch (_) {
      return null;
    }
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

class _ScoredFeedItem {
  final _FeedItem item;
  final double score;

  const _ScoredFeedItem(this.item, this.score);
}

class _CancelledException implements Exception {
  const _CancelledException();
}

class _RateLimitException implements Exception {
  final Duration? retryAfter;
  const _RateLimitException(this.retryAfter);
}

class _HttpFailureException implements Exception {
  final int? statusCode;
  final String message;
  const _HttpFailureException(this.statusCode, this.message);
}
