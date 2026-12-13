import 'dart:async';
import 'package:flutter/services.dart';
import '../domain/aria_search_provider.dart';
import '../domain/search_cancellation.dart';
import '../domain/search_result.dart';

/// Development-only [AriaSearchProvider] backed by the embedded SearchMob Kotlin
/// engine (`org.searchmob.engine.*`, AGPL-3.0-or-later) via Flutter [MethodChannel].
///
/// Never connects to localhost port 8787 and never requires the standalone SearchMob APK.
/// Release builds compile a stub bridge that reports unavailable.
class EmbeddedSearchMobProvider implements AriaSearchProvider {
  static const MethodChannel _channel = MethodChannel(
    'com.aicompanion.app/embedded_search',
  );

  final MethodChannel? _overrideChannel;
  int _nextRequestId = 0;

  EmbeddedSearchMobProvider({MethodChannel? channel})
    : _overrideChannel = channel;

  MethodChannel get _effectiveChannel => _overrideChannel ?? _channel;

  @override
  String get id => 'embedded_searchmob';

  @override
  AriaSearchCapabilities get capabilities => const AriaSearchCapabilities(
    supportedCategories: {
      'general_web',
      'news_discovery',
      'encyclopedic',
      'world_news',
      'current_events',
    },
    supportedLanguages: {'en', 'ta', 'hi'},
    supportsBreakingNews: true,
    supportsFullArticleEvidence: true,
    reliability: AriaSearchReliability.high,
    attributionSummary: 'Embedded SearchMob Engine (Dev AGPL Build)',
  );

  @override
  Future<bool> checkAvailability() async {
    try {
      final result = await _effectiveChannel.invokeMethod<bool>('isAvailable');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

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
      return const AriaSearchResponse(
        status: AriaSearchStatus.cancelled,
        providerName: 'embedded_searchmob',
        errorMessage: 'Search cancelled before dispatch.',
      );
    }

    final cleanQuery = rawQuery.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleanQuery.isEmpty) {
      return const AriaSearchResponse(
        status: AriaSearchStatus.invalidResponse,
        providerName: 'embedded_searchmob',
        errorMessage: 'Search query cannot be empty.',
      );
    }

    final requestId = 'emb_${++_nextRequestId}_${DateTime.now().microsecondsSinceEpoch}';
    var finished = false;
    if (cancellation != null) {
      unawaited(
        cancellation.whenCancelled.then((_) async {
          if (finished) return;
          try {
            await _effectiveChannel.invokeMethod<void>('cancel', {
              'requestId': requestId,
            });
          } catch (_) {}
        }),
      );
    }

    try {
      final raw = await _effectiveChannel
          .invokeMapMethod<String, dynamic>('search', {
            'requestId': requestId,
            'query': cleanQuery,
            'maxResults': options.maxResults.clamp(1, 15),
            'timeoutMs': options.timeout.inMilliseconds,
            'languageCode': options.languageCode,
          })
          .timeout(options.timeout + const Duration(seconds: 2));

      if (cancellation?.isCancelled ?? false) {
        return AriaSearchResponse(
          status: AriaSearchStatus.cancelled,
          providerName: id,
          query: cleanQuery,
        );
      }

      if (raw == null) {
        return AriaSearchResponse(
          status: AriaSearchStatus.invalidResponse,
          providerName: id,
          query: cleanQuery,
          errorMessage: 'Embedded SearchMob returned null payload.',
        );
      }

      final statusStr = (raw['status'] as String?) ?? 'unavailable';
      final errorMsg = raw['errorMessage'] as String?;
      final didYouMean = (raw['didYouMean'] as String?)?.trim();
      final showingFor = (raw['showingResultsFor'] as String?)?.trim();

      if (statusStr == 'cancelled') {
        return AriaSearchResponse(
          status: AriaSearchStatus.cancelled,
          providerName: id,
          query: cleanQuery,
        );
      }
      if (statusStr == 'timeout') {
        return AriaSearchResponse(
          status: AriaSearchStatus.timeout,
          providerName: id,
          query: cleanQuery,
          errorMessage: errorMsg ?? 'Embedded SearchMob request timed out.',
        );
      }
      if (statusStr == 'unavailable') {
        return AriaSearchResponse(
          status: AriaSearchStatus.unavailable,
          providerName: id,
          query: cleanQuery,
          errorMessage: errorMsg ?? 'Embedded SearchMob unavailable.',
        );
      }
      if (statusStr == 'invalidResponse') {
        return AriaSearchResponse(
          status: AriaSearchStatus.invalidResponse,
          providerName: id,
          query: cleanQuery,
          errorMessage: errorMsg ?? 'Invalid embedded SearchMob response.',
        );
      }

      final rawResults = raw['results'] as List<dynamic>? ?? const [];
      final seenUrls = <String>{};
      final results = <SearchResult>[];
      final now = DateTime.now();

      for (final item in rawResults) {
        if (item is! Map) continue;
        final title = (item['title'] as String?)?.trim() ?? '';
        final url = (item['url'] as String?)?.trim() ?? '';
        if (title.isEmpty || !SearchResult.isValidSourceUrl(url)) continue;
        if (!seenUrls.add(url.toLowerCase())) continue;

        final rawSnippet = (item['snippet'] as String?)?.trim() ?? '';
        final snippet = rawSnippet.isNotEmpty
            ? (rawSnippet.length <= SearchResult.maxSnippetLength
                  ? rawSnippet
                  : '${rawSnippet.substring(0, SearchResult.maxSnippetLength - 1)}…')
            : title;
        final engine = (item['engine'] as String?)?.trim();
        final pubMs = (item['publishedMillis'] as num?)?.toInt();
        final pubIso = (pubMs != null && pubMs > 0)
            ? DateTime.fromMillisecondsSinceEpoch(
                pubMs,
                isUtc: true,
              ).toIso8601String()
            : null;

        results.add(
          SearchResult(
            index: results.length + 1,
            title: title.length <= SearchResult.maxTitleLength
                ? title
                : '${title.substring(0, SearchResult.maxTitleLength - 1)}…',
            url: url,
            snippet: snippet,
            engine: (engine != null && engine.isNotEmpty)
                ? engine
                : 'embedded_searchmob',
            publishedDate: pubIso,
            retrievedAt: now,
          ),
        );
      }

      if (results.isEmpty) {
        return AriaSearchResponse(
          status: AriaSearchStatus.empty,
          providerName: id,
          query: cleanQuery,
          didYouMean: (didYouMean != null && didYouMean.isNotEmpty)
              ? didYouMean
              : null,
          showingResultsFor: (showingFor != null && showingFor.isNotEmpty)
              ? showingFor
              : null,
        );
      }

      return AriaSearchResponse(
        status: AriaSearchStatus.success,
        results: results,
        providerName: id,
        query: cleanQuery,
        didYouMean: (didYouMean != null && didYouMean.isNotEmpty)
            ? didYouMean
            : null,
        showingResultsFor: (showingFor != null && showingFor.isNotEmpty)
            ? showingFor
            : null,
      );
    } on TimeoutException {
      unawaited(
        _effectiveChannel
            .invokeMethod<void>('cancel', {'requestId': requestId})
            .catchError((_) {}),
      );
      return AriaSearchResponse(
        status: AriaSearchStatus.timeout,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Embedded SearchMob timed out.',
      );
    } on MissingPluginException {
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Embedded SearchMob channel is unavailable on this platform.',
      );
    } catch (e) {
      return AriaSearchResponse(
        status: AriaSearchStatus.unavailable,
        providerName: id,
        query: cleanQuery,
        errorMessage: 'Embedded SearchMob error: $e',
      );
    } finally {
      finished = true;
    }
  }
}
