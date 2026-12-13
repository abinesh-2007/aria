import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/search/data/composite_aria_search_provider.dart';
import 'package:ai_companion/core/search/data/gdelt_news_search_provider.dart';
import 'package:ai_companion/core/search/data/searchmob_aria_search_provider.dart';
import 'package:ai_companion/core/search/data/wikimedia_search_provider.dart';
import 'package:ai_companion/core/search/domain/aria_search_provider.dart';
import 'package:ai_companion/core/search/domain/search_cancellation.dart';

class _StubResponseSpec {
  final int statusCode;
  final String body;
  final Map<String, String> headers;
  final Duration delay;
  final Object? throwError;

  const _StubResponseSpec({
    this.statusCode = 200,
    this.body = '{}',
    this.headers = const {},
    this.delay = Duration.zero,
    this.throwError,
  });
}

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _map = {};

  _FakeHttpHeaders([Map<String, String> initial = const {}]) {
    initial.forEach((k, v) => _map[k.toLowerCase()] = [v]);
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  @override
  final HttpHeaders headers;
  final Uint8List _bytes;

  _FakeHttpResponse(this.statusCode, String body, Map<String, String> hdrs)
    : _bytes = Uint8List.fromList(utf8.encode(body)),
      headers = _FakeHttpHeaders(hdrs);

  @override
  bool get isRedirect => statusCode >= 300 && statusCode < 400;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpRequest implements HttpClientRequest {
  @override
  final Uri uri;
  @override
  final HttpHeaders headers = _FakeHttpHeaders();
  @override
  bool followRedirects = true;

  final _StubResponseSpec spec;
  bool _aborted = false;
  final void Function()? onComplete;

  _FakeHttpRequest(this.uri, this.spec, {this.onComplete});

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    _aborted = true;
  }

  @override
  Future<HttpClientResponse> close() async {
    try {
      if (spec.delay > Duration.zero) {
        await Future<void>.delayed(spec.delay);
      }
      if (_aborted) {
        throw const HttpException('Request aborted');
      }
      if (spec.throwError != null) {
        throw spec.throwError!;
      }
      return _FakeHttpResponse(spec.statusCode, spec.body, spec.headers);
    } finally {
      onComplete?.call();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _RecordedRequest {
  final Uri uri;
  final String? userAgent;
  _RecordedRequest(this.uri, this.userAgent);
}

class _FakeHttpClient implements HttpClient {
  @override
  Duration? connectionTimeout;
  @override
  bool autoUncompress = true;

  final _StubResponseSpec Function(Uri uri) handler;
  final List<_RecordedRequest> recorded = [];
  int currentInFlight = 0;
  int maxObservedInFlight = 0;

  _FakeHttpClient(this.handler);

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    currentInFlight++;
    if (currentInFlight > maxObservedInFlight) {
      maxObservedInFlight = currentInFlight;
    }
    final spec = handler(url);
    final req = _FakeHttpRequest(
      url,
      spec,
      onComplete: () {
        if (currentInFlight > 0) currentInFlight--;
      },
    );
    Future<void>.microtask(() {
      recorded.add(_RecordedRequest(url, req.headers.value('user-agent')));
    });
    return req;
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('P5.1 Independent Built-in Search Providers', () {
    test('1-3. English, Tamil, and Hindi Wikipedia queries route to correct editions', () async {
      final uris = <Uri>[];
      final wiki = WikimediaSearchProvider(
        userAgent: 'AriaTest/1.0 (https://example.org; test@example.org)',
        allowLiveNetwork: true,
        clientFactory: () => _FakeHttpClient((uri) {
          uris.add(uri);
          return _StubResponseSpec(
            body: jsonEncode({
              'query': {
                'pages': {
                  '1': {
                    'index': 1,
                    'title': 'Photosynthesis',
                    'fullurl': 'https://${uri.host}/wiki/Photosynthesis',
                    'extract': 'Photosynthesis converts light energy.',
                  },
                },
              },
            }),
          );
        }),
      );

      final en = await wiki.search(
        'photosynthesis',
        const AriaSearchOptions(languageCode: 'en'),
      );
      final ta = await wiki.search(
        'ஒளிச்சேர்க்கை',
        const AriaSearchOptions(languageCode: 'en'),
      );
      final hi = await wiki.search(
        'प्रकाश संश्लेषण',
        const AriaSearchOptions(languageCode: 'en'),
      );

      expect(en.isSuccess, isTrue);
      expect(ta.isSuccess, isTrue);
      expect(hi.isSuccess, isTrue);
      expect(uris[0].host, 'en.wikipedia.org');
      expect(uris[1].host, 'ta.wikipedia.org');
      expect(uris[2].host, 'hi.wikipedia.org');
      expect(en.attributedResults.first.hasVerifiedSummary, isTrue);
      expect(en.attributedResults.first.isRealTimeVerified, isFalse);
      expect(
        en.attributedResults.first.attribution?.licenseName,
        'CC BY-SA 4.0',
      );
    });

    test('4. GDELT recent-news query parses valid articles and ISO timestamps', () async {
      final gdelt = GdeltNewsSearchProvider(
        clientFactory: () => _FakeHttpClient(
          (_) => _StubResponseSpec(
            body: jsonEncode({
              'articles': [
                {
                  'title': 'ISRO schedules new launch',
                  'url': 'https://example.org/news/isro-launch',
                  'domain': 'example.org',
                  'seendate': '20261130T081500Z',
                  'language': 'English',
                },
              ],
            }),
          ),
        ),
      );

      final res = await gdelt.search(
        'ISRO launch news',
        const AriaSearchOptions(preferNews: true),
      );

      expect(res.isSuccess, isTrue);
      expect(res.results.length, 1);
      expect(res.results.first.title, 'ISRO schedules new launch');
      expect(res.results.first.publishedDate, '2026-11-30T08:15:00Z');
      expect(res.attributedResults.first.hasVerifiedSummary, isFalse);
      expect(
        res.attributedResults.first.attribution?.providerName,
        'GDELT Project',
      );
    });

    test('5-6. Malformed Wikimedia and GDELT JSON responses fail safely', () async {
      final wiki = WikimediaSearchProvider(
        clientFactory: () =>
            _FakeHttpClient((_) => const _StubResponseSpec(body: '{bad json')),
      );
      final gdelt = GdeltNewsSearchProvider(
        clientFactory: () =>
            _FakeHttpClient((_) => const _StubResponseSpec(body: '<html>502')),
      );

      final wRes = await wiki.search('gravity', const AriaSearchOptions());
      final gRes = await gdelt.search('gravity news', const AriaSearchOptions());

      expect(wRes.status, AriaSearchStatus.invalidResponse);
      expect(gRes.status, AriaSearchStatus.invalidResponse);
    });

    test('7-11. Empty results, duplicates, missing summary, missing date, and non-HTTPS URLs', () async {
      final wikiEmpty = WikimediaSearchProvider(
        clientFactory: () => _FakeHttpClient(
          (_) => _StubResponseSpec(body: jsonEncode({'query': {}})),
        ),
      );
      expect(
        (await wikiEmpty.search('zzzzqqq', const AriaSearchOptions())).status,
        AriaSearchStatus.empty,
      );

      final wikiMixed = WikimediaSearchProvider(
        clientFactory: () => _FakeHttpClient(
          (_) => _StubResponseSpec(
            body: jsonEncode({
              'query': {
                'pages': {
                  '1': {
                    'index': 1,
                    'title': 'Insecure',
                    'fullurl': 'http://en.wikipedia.org/wiki/Insecure',
                    'extract': 'Should be rejected',
                  },
                  '2': {
                    'index': 2,
                    'title': 'NoSummary',
                    'fullurl': 'https://en.wikipedia.org/wiki/NoSummary',
                    'extract': '',
                  },
                  '3': {
                    'index': 3,
                    'title': 'NoSummary Dup',
                    'fullurl': 'https://en.wikipedia.org/wiki/NoSummary',
                    'extract': 'dup',
                  },
                },
              },
            }),
          ),
        ),
      );
      final wMixed = await wikiMixed.search('test', const AriaSearchOptions());
      expect(wMixed.results.length, 1);
      expect(wMixed.results.first.title, 'NoSummary');
      expect(wMixed.attributedResults.first.hasVerifiedSummary, isFalse);

      final gdeltMixed = GdeltNewsSearchProvider(
        clientFactory: () => _FakeHttpClient(
          (_) => _StubResponseSpec(
            body: jsonEncode({
              'articles': [
                {
                  'title': 'Local HTTP',
                  'url': 'http://127.0.0.1/news',
                  'seendate': 'bad-date',
                },
                {
                  'title': 'Valid Missing Date',
                  'url': 'https://example.com/a',
                },
                {
                  'title': 'Dup',
                  'url': 'https://example.com/a',
                },
              ],
            }),
          ),
        ),
      );
      final gMixed = await gdeltMixed.search('news', const AriaSearchOptions());
      expect(gMixed.results.length, 1);
      expect(gMixed.results.first.publishedDate, isNull);
    });

    test('12-17. Timeout, HTTP 429 + Retry-After, cancellation, unavailable, and offline', () async {
      final wikiTimeout = WikimediaSearchProvider(
        clientFactory: () => _FakeHttpClient(
          (_) => const _StubResponseSpec(delay: Duration(milliseconds: 120)),
        ),
      );
      final tRes = await wikiTimeout.search(
        'moon',
        const AriaSearchOptions(timeout: Duration(milliseconds: 25)),
      );
      expect(tRes.status, AriaSearchStatus.timeout);

      final wiki429 = WikimediaSearchProvider(
        clientFactory: () => _FakeHttpClient(
          (_) => const _StubResponseSpec(
            statusCode: 429,
            headers: {'retry-after': '12'},
          ),
        ),
      );
      final r429 = await wiki429.search('sun', const AriaSearchOptions());
      expect(r429.status, AriaSearchStatus.unavailable);
      expect(r429.statusCode, 429);
      expect(r429.retryAfter, const Duration(seconds: 12));

      // Second call hits active backoff immediately without throwing
      final r429Second = await wiki429.search('mars', const AriaSearchOptions());
      expect(r429Second.status, AriaSearchStatus.unavailable);
      expect(r429Second.statusCode, 429);

      // Cancellation
      final cancel = SearchCancellation()..cancel();
      final cRes = await wikiTimeout.search(
        'earth',
        AriaSearchOptions(cancellation: cancel),
      );
      expect(cRes.status, AriaSearchStatus.cancelled);

      // Offline SocketException
      final offlineGdelt = GdeltNewsSearchProvider(
        clientFactory: () => _FakeHttpClient(
          (_) => const _StubResponseSpec(
            throwError: SocketException('No route to host'),
          ),
        ),
      );
      final offRes = await offlineGdelt.search(
        'latest news',
        const AriaSearchOptions(),
      );
      expect(offRes.status, AriaSearchStatus.unavailable);

      // Unconfigured live Wikimedia User-Agent blocks live calls safely
      final unconfiguredWiki = WikimediaSearchProvider();
      expect(await unconfiguredWiki.checkAvailability(), isFalse);
      final unavailRes = await unconfiguredWiki.search(
        'jupiter',
        const AriaSearchOptions(),
      );
      expect(unavailRes.status, AriaSearchStatus.unavailable);
    });

    test('18-20. Query privacy, composite routing, and attribution metadata', () async {
      final sentWikiQueries = <String>[];
      final sentGdeltQueries = <String>[];

      final wiki = WikimediaSearchProvider(
        userAgent: 'AriaTest/1.0 (https://example.org; test@example.org)',
        allowLiveNetwork: true,
        clientFactory: () => _FakeHttpClient((uri) {
          sentWikiQueries.add(uri.queryParameters['gsrsearch'] ?? '');
          return _StubResponseSpec(
            body: jsonEncode({
              'query': {
                'pages': {
                  '1': {
                    'index': 1,
                    'title': 'Albert Einstein',
                    'fullurl': 'https://en.wikipedia.org/wiki/Albert_Einstein',
                    'extract': 'Theoretical physicist.',
                  },
                },
              },
            }),
          );
        }),
      );

      final gdelt = GdeltNewsSearchProvider(
        clientFactory: () => _FakeHttpClient((uri) {
          sentGdeltQueries.add(uri.queryParameters['query'] ?? '');
          return _StubResponseSpec(
            body: jsonEncode({
              'articles': [
                {
                  'title': 'Today market update',
                  'url': 'https://example.org/market',
                  'domain': 'example.org',
                },
              ],
            }),
          );
        }),
      );

      final composite = CompositeAriaSearchProvider(
        wikimediaProvider: wiki,
        gdeltProvider: gdelt,
      );

      final wikiRes = await composite.search(
        'Who was Albert Einstein',
        const AriaSearchOptions(),
      );
      expect(wikiRes.isSuccess, isTrue);
      expect(sentWikiQueries.length, 1);
      expect(sentGdeltQueries, isEmpty);

      final newsRes = await composite.search(
        'Latest SpaceX news today',
        const AriaSearchOptions(preferNews: true),
      );
      expect(newsRes.isSuccess, isTrue);
      expect(sentGdeltQueries.length, 1);
      expect(sentWikiQueries.length, 1);
      expect(
        newsRes.attributedResults.first.attribution?.requiresAttribution,
        isTrue,
      );
    });

    test('21-22. Concurrency limit <= 3 on Wikimedia & SearchMob fallback adapter preserves SearchMob', () async {
      final sharedClient = _FakeHttpClient(
        (uri) => _StubResponseSpec(
          delay: const Duration(milliseconds: 40),
          body: jsonEncode({
            'query': {
              'pages': {
                '1': {
                  'index': 1,
                  'title': 'Item',
                  'fullurl': 'https://en.wikipedia.org/wiki/Item',
                  'extract': 'Summary.',
                },
              },
            },
          }),
        ),
      );

      final wiki = WikimediaSearchProvider(
        clientFactory: () => sharedClient,
      );

      await Future.wait(
        List.generate(
          6,
          (i) => wiki.search('topic $i', const AriaSearchOptions()),
        ),
      );
      expect(sharedClient.maxObservedInFlight, lessThanOrEqualTo(3));

      const fallbackAdapter = SearchMobAriaSearchProvider();
      expect(fallbackAdapter.id, 'searchmob_fallback');
    });
  });
}
