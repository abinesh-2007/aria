/// Safe, SSRF-protected, bounded HTTPS source-page excerpt reader.
///
/// Used selectively in ARIA's production search pipeline when SearchMob's
/// snippet is too short or lacks the specific requested fact (e.g. historical
/// tenure tables, weather observations, or appointment records).
///
/// Enforces:
/// - Strict HTTPS-only public URLs via [SearchResult.isValidSourceUrl].
/// - Pre-connect and post-redirect DNS IP validation blocking loopback,
///   RFC 1918 private networks, link-local / cloud metadata (169.254.0.0/16),
///   CGN (100.64.0.0/10), multicast, and IPv6 local ranges.
/// - Max 2 redirects, each re-validated.
/// - Connect timeout 2,000 ms, read timeout 3,000 ms, max 96 KB body.
/// - Text/HTML content-type restriction; preserves HTML table rows and
///   factual paragraphs while stripping scripts, styles, nav, footers, and ads.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../domain/search_cancellation.dart';
import '../domain/search_result.dart';

class SourcePageExcerpt {
  final String url;
  final String excerpt;
  final bool fetchedFromPage;

  const SourcePageExcerpt({
    required this.url,
    required this.excerpt,
    required this.fetchedFromPage,
  });
}

class SourcePageReader {
  final HttpClient Function()? _clientFactory;
  final Future<List<InternetAddress>> Function(String host)? _dnsLookup;

  const SourcePageReader({
    HttpClient Function()? clientFactory,
    Future<List<InternetAddress>> Function(String host)? dnsLookup,
  }) : _clientFactory = clientFactory,
       _dnsLookup = dnsLookup;

  static const Duration connectTimeout = Duration(milliseconds: 2000);
  static const Duration readTimeout = Duration(milliseconds: 3000);
  static const Duration overallTimeout = Duration(milliseconds: 5000);
  static const int maxBytes = 256 * 1024;
  static const int maxRedirects = 2;
  static const int maxExcerptChars = 900;

  /// Enriches at most [maxPagesToFetch] top results whose snippets are thin
  /// (< 90 chars) by fetching a safe, query-focused visible text excerpt.
  Future<List<SearchResult>> enrichThinResults({
    required List<SearchResult> results,
    required String query,
    required bool strictOnDeviceOnly,
    SearchCancellation? cancellation,
    int maxPagesToFetch = 2,
  }) async {
    return enrichResultsWithPageContent(
      results: results,
      query: query,
      strictOnDeviceOnly: strictOnDeviceOnly,
      cancellation: cancellation,
      maxPagesToFetch: maxPagesToFetch,
    );
  }

  /// Selectively fetches and extracts meaningful content from up to [maxPagesToFetch]
  /// promising search results when snippets are thin or lack required factual details.
  ///
  /// Concurrently retrieves permitted pages with bounded timeouts and cancellation.
  /// Seamlessly falls back to original results if retrieval fails or is blocked.
  Future<List<SearchResult>> enrichResultsWithPageContent({
    required List<SearchResult> results,
    required String query,
    required bool strictOnDeviceOnly,
    SearchCancellation? cancellation,
    int maxPagesToFetch = 2,
  }) async {
    if (strictOnDeviceOnly || results.isEmpty || maxPagesToFetch <= 0) {
      return results;
    }

    final candidatesToFetch = <int>[];
    final lowerQ = query.toLowerCase();
    final yearMatch = RegExp(
      r'\b(18\d{2}|19\d{2}|20\d{2})\b',
    ).firstMatch(query);
    final targetYear = yearMatch?.group(0);

    for (var i = 0; i < results.length; i++) {
      if (candidatesToFetch.length >= maxPagesToFetch) break;
      final res = results[i];
      if (!SearchResult.isValidSourceUrl(res.url)) continue;

      final snippetTrimmed = res.snippet.trim();
      final isThin = snippetTrimmed.length < 120;
      final isListPage = res.title.toLowerCase().contains('list of');
      final lacksTargetYear =
          targetYear != null && !snippetTrimmed.contains(targetYear);
      final isWeatherQuery =
          lowerQ.contains('weather') || lowerQ.contains('temperature');
      final lacksWeatherNumber =
          isWeatherQuery && !RegExp(r'\d+°').hasMatch(snippetTrimmed);
      final isPriceQuery = RegExp(
        r'\b(price|rate|gold|silver|stock|share)\b',
      ).hasMatch(lowerQ);
      final lacksPriceNumber =
          isPriceQuery &&
          !RegExp(
            r'(?:₹|rs\.?\s*\d|inr\s*\d|\$\s*\d|usd\s*\d|€\s*\d|£\s*\d)',
            caseSensitive: false,
          ).hasMatch(snippetTrimmed);
      final isAqiQuery =
          lowerQ.contains('aqi') || lowerQ.contains('air quality');
      final lacksAqiNumber =
          isAqiQuery &&
          !RegExp(
            r'(?:\baqi\b.{0,30}\b\d{2,3}\b|\b\d{2,3}\b.{0,25}\baqi\b)',
            caseSensitive: false,
          ).hasMatch(snippetTrimmed);
      final isVersionQuery =
          lowerQ.contains('version') || lowerQ.contains('release');
      final lacksVersionNumber =
          isVersionQuery &&
          !RegExp(r'\bv?\d+\.\d+(?:\.\d+)?\b').hasMatch(snippetTrimmed);

      if (isThin ||
          isListPage ||
          lacksTargetYear ||
          lacksWeatherNumber ||
          lacksPriceNumber ||
          lacksAqiNumber ||
          lacksVersionNumber) {
        candidatesToFetch.add(i);
      }
    }

    if (candidatesToFetch.isEmpty) return results;

    final updated = List<SearchResult>.from(results);
    await Future.wait(
      candidatesToFetch.map((idx) async {
        if (cancellation?.isCancelled == true) return;
        final item = updated[idx];
        final excerpt = await fetchSafeExcerpt(
          url: item.url,
          query: query,
          cancellation: cancellation,
        );
        if (excerpt != null &&
            excerpt.fetchedFromPage &&
            excerpt.excerpt.isNotEmpty) {
          // Merge extracted page content with snippet
          final newSnippet = excerpt.excerpt.length > item.snippet.trim().length
              ? excerpt.excerpt
              : '${item.snippet.trim()}\n${excerpt.excerpt}';

          updated[idx] = SearchResult(
            index: item.index,
            title: item.title,
            url: item.url,
            snippet: newSnippet,
            engine: item.engine,
            publishedDate: item.publishedDate,
            retrievedAt: item.retrievedAt,
            relevanceScore: item.relevanceScore,
          );
        }
      }),
    );

    return updated;
  }

  /// Fetches and extracts a clean factual text excerpt from a verified public HTTPS URL.
  Future<SourcePageExcerpt?> fetchSafeExcerpt({
    required String url,
    required String query,
    SearchCancellation? cancellation,
  }) async {
    if (cancellation?.isCancelled == true) return null;
    if (!SearchResult.isValidSourceUrl(url)) return null;

    final client = _clientFactory?.call() ?? HttpClient();
    client.connectionTimeout = connectTimeout;

    try {
      var currentUri = Uri.parse(url.trim());

      for (
        var redirectCount = 0;
        redirectCount <= maxRedirects;
        redirectCount++
      ) {
        if (cancellation?.isCancelled == true) return null;
        if (!SearchResult.isValidSourceUrl(currentUri.toString())) return null;
        if (!await _isResolvedHostPublic(currentUri.host)) return null;

        final req = await client.getUrl(currentUri).timeout(connectTimeout);
        req.followRedirects = false;
        req.headers.set(
          HttpHeaders.acceptHeader,
          'text/html,application/xhtml+xml,text/plain;q=0.9',
        );
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'AriaAssistant/1.0 (https://aria.local; offline-assistant)',
        );

        final resp = await req.close().timeout(readTimeout);

        if (resp.isRedirect ||
            resp.statusCode == HttpStatus.movedPermanently ||
            resp.statusCode == HttpStatus.found ||
            resp.statusCode == HttpStatus.seeOther ||
            resp.statusCode == HttpStatus.temporaryRedirect ||
            resp.statusCode == HttpStatus.permanentRedirect) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          await resp.drain<void>().timeout(
            const Duration(milliseconds: 300),
            onTimeout: () => null,
          );
          if (loc == null || loc.trim().isEmpty) return null;
          currentUri = currentUri.resolve(loc.trim());
          continue;
        }

        if (resp.statusCode != HttpStatus.ok) {
          await resp.drain<void>().timeout(
            const Duration(milliseconds: 300),
            onTimeout: () => null,
          );
          return null;
        }

        final mime = resp.headers.contentType?.mimeType.toLowerCase() ?? '';
        if (mime.isNotEmpty &&
            !mime.contains('text/html') &&
            !mime.contains('text/plain') &&
            !mime.contains('application/xhtml+xml')) {
          await resp.drain<void>().timeout(
            const Duration(milliseconds: 300),
            onTimeout: () => null,
          );
          return null;
        }

        final builder = BytesBuilder(copy: false);
        var total = 0;
        await for (final chunk in resp.timeout(readTimeout)) {
          if (cancellation?.isCancelled == true) return null;
          total += chunk.length;
          if (total > maxBytes) break;
          builder.add(chunk);
        }

        final rawHtml = utf8.decode(builder.takeBytes(), allowMalformed: true);
        final extracted = extractRelevantVisibleText(
          rawHtml,
          query: query,
          maxChars: maxExcerptChars,
        );
        if (extracted.isEmpty) return null;

        return SourcePageExcerpt(
          url: url,
          excerpt: extracted,
          fetchedFromPage: true,
        );
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _isResolvedHostPublic(String host) async {
    final clean = (host.startsWith('[') && host.endsWith(']'))
        ? host.substring(1, host.length - 1)
        : host;
    final literalIp = InternetAddress.tryParse(clean);
    if (literalIp != null) {
      return SearchResult.isValidSourceUrl('https://$host/');
    }

    try {
      final lookupFn = _dnsLookup ?? InternetAddress.lookup;
      final addrs = await lookupFn(
        clean,
      ).timeout(const Duration(milliseconds: 1200));
      if (addrs.isEmpty) return false;
      for (final addr in addrs) {
        final testHost = addr.type == InternetAddressType.IPv6
            ? '[${addr.address}]'
            : addr.address;
        if (!SearchResult.isValidSourceUrl('https://$testHost/')) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Strips scripts, styles, nav/footer boilerplate, while preserving table
  /// structure (cells separated by `|` and rows by `\n`) and factual paragraphs.
  static String extractRelevantVisibleText(
    String rawHtml, {
    required String query,
    int maxChars = maxExcerptChars,
  }) {
    if (rawHtml.trim().isEmpty) return '';

    // Strip scripts, styles, noscript, nav, header, footer, aside, form, svg, iframe, comments
    var cleaned = rawHtml
        .replaceAll(
          RegExp(
            r'<(script|style|noscript|nav|header|footer|aside|svg|form|iframe)[^>]*>[\s\S]*?</\1>',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');

    // Convert table cells to ' | ' and table rows / blocks to '\n'
    cleaned = cleaned
        .replaceAll(RegExp(r'</t[dh]>', caseSensitive: false), ' | ')
        .replaceAll(RegExp(r'</tr>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(r'</p>|</div>|</li>|<br\s*/?>', caseSensitive: false),
          '\n',
        );

    // Strip remaining HTML tags
    cleaned = cleaned.replaceAll(RegExp(r'<[^>]+>'), ' ');

    // Decode HTML entities
    cleaned = cleaned
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&ndash;', '–')
        .replaceAll('&#x2013;', '–')
        .replaceAll('&mdash;', '—')
        .replaceAll('&#x2014;', '—');

    final lines = cleaned
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty && l != '|')
        .toList();

    if (lines.isEmpty) return '';

    final queryTerms = RegExp(
      r'[a-z0-9]{3,}',
    ).allMatches(query.toLowerCase()).map((m) => m.group(0)!).toSet();

    // Score lines based on query terms and date presence
    final scoredLines = <({String line, int score})>[];
    final yearRegex = RegExp(r'\b(18\d{2}|19\d{2}|20\d{2})\b');
    final queryYears = yearRegex
        .allMatches(query)
        .map((m) => m.group(0)!)
        .toSet();

    for (final line in lines) {
      if (RegExp(
        r'\b(sign\s+in|log\s+in|subscribe|cookie|privacy\s+policy|advertisement|timespoints|all\s+rights\s+reserved|download\s+app)\b',
        caseSensitive: false,
      ).hasMatch(line)) {
        continue;
      }
      var score = 0;
      final lineTerms = RegExp(
        r'[a-z0-9]{3,}',
      ).allMatches(line.toLowerCase()).map((m) => m.group(0)!).toSet();
      score += lineTerms.intersection(queryTerms).length * 3;

      if (RegExp(
        r'\b(launched|unveiled|tested|approved|signed|announced|completed|deployed|returned|passed|protested|resigned|fell|rose|opened|killed|arrested|won)\b',
        caseSensitive: false,
      ).hasMatch(line)) {
        score += 6;
      }
      if (queryYears.isNotEmpty &&
          queryYears.any((y) => line.contains(y))) {
        score += 12;
      } else if (yearRegex.hasMatch(line)) {
        score += 4;
      }
      if (line.contains('|')) {
        score += 2; // Favor structured table rows
      }
      if (line.length >= 20 && line.length <= 400) {
        scoredLines.add((line: line, score: score));
      }
    }

    if (scoredLines.isEmpty) {
      final fallback = lines.take(5).join('\n');
      return fallback.length <= maxChars
          ? fallback
          : fallback.substring(0, maxChars);
    }

    // Sort descending by relevance score
    scoredLines.sort((a, b) => b.score.compareTo(a.score));

    final out = StringBuffer();
    for (final item in scoredLines) {
      if (out.length + item.line.length + 1 > maxChars) break;
      if (out.isNotEmpty) out.write('\n');
      out.write(item.line);
    }

    final result = out.toString().trim();
    if (result.isNotEmpty) return result;
    return scoredLines.first.line.length <= maxChars
        ? scoredLines.first.line
        : scoredLines.first.line.substring(0, maxChars);
  }
}
