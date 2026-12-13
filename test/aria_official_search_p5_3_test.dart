import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/search/data/composite_aria_search_provider.dart';
import 'package:ai_companion/core/search/data/gdelt_news_search_provider.dart';
import 'package:ai_companion/core/search/data/official_news_feed_provider.dart';
import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/data/wikimedia_search_provider.dart';
import 'package:ai_companion/core/search/domain/aria_search_provider.dart';
import 'package:ai_companion/core/search/domain/search_cancellation.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';

class _MockHeaders implements HttpHeaders {
  final Map<String, String> _values = {};

  _MockHeaders([Map<String, String>? initial]) {
    if (initial != null) {
      initial.forEach((k, v) => _values[k.toLowerCase()] = v);
    }
  }

  @override
  String? value(String name) => _values[name.toLowerCase()];

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = value.toString();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  @override
  final HttpHeaders headers;
  final List<int> _bytes;
  final Duration? delay;

  _MockResponse({
    required this.statusCode,
    required String body,
    Map<String, String>? headers,
    this.delay,
  }) : _bytes = utf8.encode(body),
       headers = _MockHeaders(headers);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final controller = StreamController<List<int>>();
    () async {
      if (delay != null) {
        await Future<void>.delayed(delay!);
      }
      if (!controller.isClosed) {
        controller.add(Uint8List.fromList(_bytes));
        await controller.close();
      }
    }();
    return controller.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockRequest implements HttpClientRequest {
  @override
  final Uri uri;
  @override
  final HttpHeaders headers = _MockHeaders();
  @override
  bool followRedirects = true;
  final Future<HttpClientResponse> Function(Uri uri) _responder;
  bool aborted = false;

  _MockRequest(this.uri, this._responder);

  @override
  Future<HttpClientResponse> close() => _responder(uri);

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    aborted = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpClient implements HttpClient {
  @override
  Duration? connectionTimeout;
  @override
  bool autoUncompress = true;
  final Future<HttpClientResponse> Function(Uri uri) _responder;
  int requestCount = 0;

  _MockHttpClient(this._responder);

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requestCount++;
    return _MockRequest(url, _responder);
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubProvider implements AriaSearchProvider {
  @override
  final String id;
  @override
  final AriaSearchCapabilities capabilities;
  final List<String> queries = [];
  final Future<AriaSearchResponse> Function(
    String query,
    AriaSearchOptions options,
  )
  _handler;

  _StubProvider(
    this.id,
    this.capabilities,
    this._handler,
  );

  @override
  Future<bool> checkAvailability() async => true;

  @override
  void cancelSearch([SearchCancellation? cancellation]) {
    cancellation?.cancel();
  }

  @override
  Future<AriaSearchResponse> search(String query, AriaSearchOptions options) {
    queries.add(query);
    return _handler(query, options);
  }
}

class _CountingSearchMobClient extends SearchMobClient {
  int calls = 0;

  @override
  Future<SearchMobResult> search(
    String query, {
    int port = 8787,
    int maxResults = 5,
    String? languageCode,
    SearchCancellation? cancellation,
  }) async {
    calls++;
    return SearchMobResult.unavailable('Should not be called');
  }
}

class _FakeRuntime implements AIRuntimeService {
  final List<String> prompts = [];

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? get activeSessionKey => 'companion:test';
  @override
  Future<String> getModelDirectory() async => '/tmp';
  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {};
  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };
  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async => true;
  @override
  Future<bool> unloadModel() async => true;
  @override
  Future<Map<String, dynamic>> getStatus() async => {'isLoaded': true};
  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async => const AiResponse(text: 'ok', latencyMs: 1, tokensGenerated: 1);

  @override
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) async* {
    prompts.add(prompt);
    yield 'Based on NASA updates, Artemis II preparations are underway [1].';
  }
}

const _sampleNasaRss = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
  <channel>
    <title>NASA Artemis Blog</title>
    <item>
      <title>Artemis II Crew Completes Orion Spacecraft Integration Check</title>
      <link>https://www.nasa.gov/blogs/artemis/2026/11/30/artemis-ii-orion-check/</link>
      <pubDate>Mon, 30 Nov 2026 08:00:00 +0000</pubDate>
      <description><![CDATA[<p>NASA engineers and the Artemis II crew completed key Orion spacecraft systems checks ahead of mission readiness reviews.</p>]]></description>
    </item>
    <item>
      <title>Unsafe Non-HTTPS Item</title>
      <link>http://www.nasa.gov/insecure-link/</link>
      <pubDate>Mon, 30 Nov 2026 07:00:00 +0000</pubDate>
      <description>Should be filtered out.</description>
    </item>
    <item>
      <title>Headline Without Description</title>
      <link>https://www.nasa.gov/news-release/short-item/</link>
      <pubDate>Sun, 29 Nov 2026 12:00:00 +0000</pubDate>
    </item>
  </channel>
</rss>''';

void main() {
  group('P5.3 Official News Feed & Capability Routing', () {
    test('1. Provider capability metadata accurately reflects Wikimedia, GDELT, and Official NASA RSS', () {
      final wiki = WikimediaSearchProvider();
      final gdelt = GdeltNewsSearchProvider();
      final nasa = OfficialNewsFeedProvider();
      final composite = CompositeAriaSearchProvider(
        wikimediaProvider: wiki,
        gdeltProvider: gdelt,
        officialNewsProvider: nasa,
      );

      expect(wiki.capabilities.supportsBreakingNews, isFalse);
      expect(wiki.capabilities.supportsLanguage('ta'), isTrue);
      expect(wiki.capabilities.supportsLanguage('hi'), isTrue);

      expect(gdelt.capabilities.supportsBreakingNews, isTrue);
      expect(gdelt.capabilities.supportsFullArticleEvidence, isFalse);
      expect(gdelt.capabilities.reliability, AriaSearchReliability.limited);

      expect(nasa.capabilities.supportedCategories, contains('artemis'));
      expect(nasa.capabilities.supportsLanguage('en'), isTrue);
      expect(nasa.capabilities.supportsLanguage('ta'), isFalse);

      expect(composite.capabilities.supportedCategories, containsAll(['encyclopedic', 'artemis', 'world_news']));
    });

    test('2. OfficialNewsFeedProvider parses RSS items, true pubDate, attribution, and filters non-HTTPS URLs', () async {
      final client = _MockHttpClient(
        (uri) async => _MockResponse(statusCode: 200, body: _sampleNasaRss),
      );
      final provider = OfficialNewsFeedProvider(clientFactory: () => client);

      final resp = await provider.search(
        'Latest NASA Artemis updates',
        const AriaSearchOptions(preferNews: true),
      );

      expect(resp.status, AriaSearchStatus.success);
      expect(resp.results.length, 2);
      final first = resp.results.first;
      expect(first.title, contains('Artemis II'));
      expect(first.url, startsWith('https://www.nasa.gov/'));
      expect(first.publishedDate, '2026-11-30T08:00:00.000Z');
      expect(first.isDiscoveredTimestamp, isFalse);
      expect(first.isHeadlineOnly, isFalse);
      expect(first.attributionText, contains('NASA (nasa.gov)'));

      // Item missing description is marked headline-only
      expect(resp.results[1].isHeadlineOnly, isTrue);
    });

    test('3. OfficialNewsFeedProvider blocks XXE DOCTYPE/ENTITY, invalid XML, empty feeds, and untrusted redirects', () async {
      final xxeClient = _MockHttpClient(
        (uri) async => _MockResponse(
          statusCode: 200,
          body: '<?xml version="1.0"?><!DOCTYPE foo [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><rss><channel></channel></rss>',
        ),
      );
      final xxeResp = await OfficialNewsFeedProvider(
        clientFactory: () => xxeClient,
      ).search('Latest NASA news', const AriaSearchOptions());
      expect(xxeResp.status, AriaSearchStatus.invalidResponse);

      final emptyClient = _MockHttpClient(
        (uri) async => _MockResponse(
          statusCode: 200,
          body: '<?xml version="1.0"?><rss><channel><title>NASA</title></channel></rss>',
        ),
      );
      final emptyResp = await OfficialNewsFeedProvider(
        clientFactory: () => emptyClient,
      ).search('Latest NASA news', const AriaSearchOptions());
      expect(emptyResp.status, AriaSearchStatus.empty);

      final redirectClient = _MockHttpClient(
        (uri) async => _MockResponse(
          statusCode: 302,
          body: '',
          headers: {'location': 'https://evil.example.com/feed.xml'},
        ),
      );
      final redirectResp = await OfficialNewsFeedProvider(
        clientFactory: () => redirectClient,
      ).search('Latest NASA news', const AriaSearchOptions());
      expect(redirectResp.status, AriaSearchStatus.invalidResponse);

      final allowRedirectClient = _MockHttpClient((uri) async {
        if (uri.host == 'www.nasa.gov') {
          return _MockResponse(
            statusCode: 301,
            body: '',
            headers: {'location': 'https://science.nasa.gov/feed/'},
          );
        }
        return _MockResponse(statusCode: 200, body: _sampleNasaRss);
      });
      final okRedirectResp = await OfficialNewsFeedProvider(
        clientFactory: () => allowRedirectClient,
      ).search('Latest NASA Artemis news', const AriaSearchOptions());
      expect(okRedirectResp.status, AriaSearchStatus.success);
    });

    test('4. OfficialNewsFeedProvider respects HTTP 429 Retry-After, timeouts, and cancellation', () async {
      var now = DateTime.utc(2026, 11, 30, 12, 0, 0);
      final client429 = _MockHttpClient(
        (uri) async => _MockResponse(
          statusCode: 429,
          body: '',
          headers: {'retry-after': '45'},
        ),
      );
      final p429 = OfficialNewsFeedProvider(
        clientFactory: () => client429,
        now: () => now,
      );
      final first429 = await p429.search(
        'Latest NASA news',
        const AriaSearchOptions(),
      );
      expect(first429.status, AriaSearchStatus.unavailable);
      expect(first429.statusCode, 429);
      // Subsequent call during backoff does not hit network
      final second429 = await p429.search(
        'Latest NASA news',
        const AriaSearchOptions(),
      );
      expect(second429.status, AriaSearchStatus.unavailable);
      expect(client429.requestCount, 1);

      final slowClient = _MockHttpClient(
        (uri) async => _MockResponse(
          statusCode: 200,
          body: _sampleNasaRss,
          delay: const Duration(milliseconds: 200),
        ),
      );
      final timeoutResp = await OfficialNewsFeedProvider(
        clientFactory: () => slowClient,
      ).search(
        'Latest NASA news',
        const AriaSearchOptions(timeout: Duration(milliseconds: 30)),
      );
      expect(timeoutResp.status, AriaSearchStatus.timeout);

      final token = SearchCancellation()..cancel();
      final cancelledResp = await OfficialNewsFeedProvider(
        clientFactory: () => slowClient,
      ).search(
        'Latest NASA news',
        AriaSearchOptions(cancellation: token),
      );
      expect(cancelledResp.status, AriaSearchStatus.cancelled);
    });

    test('5. Capability-based routing in CompositeAriaSearchProvider and cancellation isolation', () async {
      final wiki = _StubProvider(
        'wikimedia',
        const AriaSearchCapabilities(
          supportedCategories: {'encyclopedic'},
          supportedLanguages: {'en', 'ta', 'hi'},
        ),
        (q, opt) async => AriaSearchResponse(
          status: AriaSearchStatus.success,
          providerName: 'wikimedia',
          query: q,
          results: [
            SearchResult(
              index: 1,
              title: 'Albert Einstein',
              url: 'https://en.wikipedia.org/wiki/Albert_Einstein',
              snippet: 'Theoretical physicist.',
              attributionText: 'Source: Wikipedia (en) — CC BY-SA 4.0',
            ),
          ],
        ),
      );
      final gdelt = _StubProvider(
        'gdelt',
        const AriaSearchCapabilities(
          supportedCategories: {'world_news'},
          supportsBreakingNews: true,
        ),
        (q, opt) async => AriaSearchResponse(
          status: AriaSearchStatus.success,
          providerName: 'gdelt',
          query: q,
          results: [
            SearchResult(
              index: 1,
              title: 'World Summit Opens',
              url: 'https://example.com/world',
              snippet: 'News headline.',
              isHeadlineOnly: true,
              isDiscoveredTimestamp: true,
            ),
          ],
        ),
      );
      final nasa = _StubProvider(
        'official_nasa_rss',
        const AriaSearchCapabilities(
          supportedCategories: {'nasa', 'artemis', 'space'},
          supportsBreakingNews: true,
        ),
        (q, opt) async {
          if (opt.cancellation != null) {
            await Future<void>.delayed(const Duration(milliseconds: 40));
            if (opt.cancellation!.isCancelled) {
              return const AriaSearchResponse(
                status: AriaSearchStatus.cancelled,
                providerName: 'official_nasa_rss',
              );
            }
          }
          return AriaSearchResponse(
            status: AriaSearchStatus.success,
            providerName: 'official_nasa_rss',
            query: q,
            results: [
              SearchResult(
                index: 1,
                title: 'Artemis II Update',
                url: 'https://www.nasa.gov/blogs/artemis/1',
                snippet: 'Official NASA Artemis update.',
                publishedDate: '2026-11-30T08:00:00Z',
                isDiscoveredTimestamp: false,
                attributionText: 'Source: NASA (nasa.gov)',
              ),
            ],
          );
        },
      );

      final composite = CompositeAriaSearchProvider(
        wikimediaProvider: wiki,
        gdeltProvider: gdelt,
        officialNewsProvider: nasa,
      );

      // Encyclopedic queries -> Wikimedia
      final einstein = await composite.search(
        'Who is Albert Einstein?',
        const AriaSearchOptions(),
      );
      expect(einstein.providerName, 'wikimedia');

      final solar = await composite.search(
        'Tell me about the solar system',
        const AriaSearchOptions(),
      );
      expect(solar.providerName, 'wikimedia');

      // Official NASA news -> OfficialNewsFeedProvider
      final artemis = await composite.search(
        'Latest NASA Artemis updates',
        const AriaSearchOptions(),
      );
      expect(artemis.providerName, 'official_nasa_rss');

      // General world news -> GDELT
      final world = await composite.search(
        "Today's general world news",
        const AriaSearchOptions(),
      );
      expect(world.providerName, 'gdelt');

      // Unsupported live categories -> unsupportedQuery (zero calls to providers)
      final wikiBefore = wiki.queries.length;
      final gdeltBefore = gdelt.queries.length;
      final nasaBefore = nasa.queries.length;
      final cricket = await composite.search(
        'Latest cricket score',
        const AriaSearchOptions(),
      );
      expect(cricket.status, AriaSearchStatus.unsupportedQuery);
      expect(wiki.queries.length, wikiBefore);
      expect(gdelt.queries.length, gdeltBefore);
      expect(nasa.queries.length, nasaBefore);

      // Tamil & Hindi encyclopedic queries route to Wikimedia
      await composite.search('சூரிய குடும்பம் பற்றி சொல்', const AriaSearchOptions(languageCode: 'ta'));
      await composite.search('सौर मंडल के बारे में बताओ', const AriaSearchOptions(languageCode: 'hi'));
      expect(wiki.queries.last, 'सौर मंडल के बारे में बताओ');

      // Shared cancellation isolation: caller 1 cancelling does not abort caller 2
      final token1 = SearchCancellation();
      final token2 = SearchCancellation();
      final f1 = composite.search(
        'Latest NASA Artemis Orion mission news',
        AriaSearchOptions(cancellation: token1),
      );
      final f2 = composite.search(
        'Latest NASA Artemis Orion mission news',
        AriaSearchOptions(cancellation: token2),
      );
      token1.cancel();
      final r1 = await f1;
      final r2 = await f2;
      expect(r1.status, AriaSearchStatus.cancelled);
      expect(r2.status, AriaSearchStatus.success);
    });

    test('6. ModeChatNotifier routes built-in unsupportedQuery safely with zero SearchMob calls', () async {
      final countingSearchMob = _CountingSearchMobClient();
      final runtime = _FakeRuntime();
      final composite = CompositeAriaSearchProvider(
        wikimediaProvider: WikimediaSearchProvider(allowLiveNetwork: false),
        gdeltProvider: GdeltNewsSearchProvider(),
        officialNewsProvider: OfficialNewsFeedProvider(),
      );

      final container = ProviderContainer(
        overrides: [
          aiRuntimeServiceProvider.overrideWithValue(runtime),
          searchMobClientProvider.overrideWithValue(countingSearchMob),
          ariaSearchProvider.overrideWithValue(composite),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(searchSettingsProvider.notifier)
          .setProviderMode(SearchProviderMode.builtInExperimental);

      final chat = container.read(companionChatProvider.notifier);
      await chat.sendMessage('Latest cricket score', forceSearch: true);
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(
        container.read(companionChatProvider).searchState,
        SearchExecutionState.searchUnavailable,
      );
      expect(countingSearchMob.calls, 0);
      expect(
        runtime.prompts.last,
        contains('No authorized built-in live provider is configured'),
      );
    });
  });
}
