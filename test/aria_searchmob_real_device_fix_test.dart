import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/data/search_settings_repository.dart';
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
import 'package:ai_companion/shared/widgets/app_search_status_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SlowDiskSettingsRepo implements SearchSettingsRepository {
  @override
  Future<SearchSettings> loadSettings() async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return const SearchSettings(port: 8787, isEnabled: true);
  }

  @override
  Future<void> resetSettings() async {}

  @override
  Future<void> saveSettings(SearchSettings settings) async {}
}

class _StubRuntime implements AIRuntimeService {
  List<String> nextTokens = const ['Grounded answer [1].'];
  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? activeSessionKey;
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
  }) async =>
      AiResponse(text: nextTokens.join(), latencyMs: 5, tokensGenerated: 3);
  @override
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) => Stream.fromIterable(nextTokens);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Real Loopback HttpServer — SearchMobClient Contract & Recovery', () {
    HttpOverrides? previousOverrides;

    setUp(() {
      previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      SearchMobClient.resetPreferredEndpoint();
    });

    tearDown(() {
      HttpOverrides.global = previousOverrides;
    });

    test(
      '1. Official package ID is org.searchmob and /healthz has no trailing question mark',
      () async {
        expect(SearchMobClient.officialPackageName, 'org.searchmob');
        expect(
          SearchMobClient.searchReadTimeout.inMilliseconds,
          greaterThanOrEqualTo(12000),
        );
        expect(
          SearchMobClient.searchOverallDeadline.inMilliseconds,
          greaterThanOrEqualTo(15000),
        );

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        String? observedRawUri;
        server.listen((req) async {
          observedRawUri = req.uri.toString();
          if (req.uri.path == '/healthz') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('ok');
          } else if (req.uri.path == '/api/search') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(
                jsonEncode({
                  'query': req.uri.queryParameters['q'],
                  'results': [
                    {
                      'title': 'Chief Minister of Tamil Nadu',
                      'url': 'https://www.tn.gov.in/ministerslist',
                      'snippet':
                          'M. K. Stalin is the Chief Minister of Tamil Nadu.',
                      'engine': 'wikipedia',
                      'publishedMillis': 1700000000000,
                    },
                  ],
                  'didYouMean': null,
                  'showingResultsFor': null,
                }),
              );
          }
          await req.response.close();
        });

        const client = SearchMobClient();
        final health = await client.testConnection(port: server.port);
        expect(health.status, SearchMobStatus.healthy);
        expect(observedRawUri, '/healthz');

        final search = await client.search(
          'Tamil Nadu Chief Minister',
          port: server.port,
        );
        expect(search.status, SearchMobStatus.success);
        expect(search.results.length, 1);
        expect(search.results.first.title, 'Chief Minister of Tamil Nadu');
        expect(search.results.first.engine, 'wikipedia');
        expect(search.results.first.publishedDate, isNotNull);
      },
    );

    test(
      '2. Stopped SearchMob (connection refused) returns unavailable with actionable message',
      () async {
        // Bind and immediately close to guarantee an unused loopback port
        final temp = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final unusedPort = temp.port;
        await temp.close(force: true);

        const client = SearchMobClient();
        final res = await client.search('Tamil Nadu CM', port: unusedPort);
        expect(res.status, SearchMobStatus.unavailable);
        expect(res.errorMessage, contains('127.0.0.1:$unusedPort'));
        expect(res.errorMessage, contains('Open SearchMob'));
      },
    );

    test(
      '3. Read timeout returns distinct timeout status with actionable message',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        server.listen((req) async {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          try {
            req.response.write('{"results":[]}');
            await req.response.close();
          } catch (_) {}
        });

        const client = SearchMobClient(
          readTimeoutOverride: Duration(milliseconds: 120),
          overallDeadlineOverride: Duration(milliseconds: 250),
        );
        final res = await client.search('slow query', port: server.port);
        expect(res.status, SearchMobStatus.timeout);
        expect(res.errorMessage, contains('timed out'));
      },
    );

    test(
      '4. Health OK but /api/search returns HTTP 500 or invalid JSON is classified as invalidResponse',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        var mode = 500;
        server.listen((req) async {
          if (req.uri.path == '/healthz') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('ok');
          } else if (mode == 500) {
            req.response
              ..statusCode = HttpStatus.internalServerError
              ..write('server error');
          } else {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('not valid json');
          }
          await req.response.close();
        });

        const client = SearchMobClient();
        expect(
          (await client.testConnection(port: server.port)).status,
          SearchMobStatus.healthy,
        );
        final err500 = await client.search('test', port: server.port);
        expect(err500.status, SearchMobStatus.invalidResponse);
        expect(err500.statusCode, 500);

        mode = 200;
        final badJson = await client.search('test', port: server.port);
        expect(badJson.status, SearchMobStatus.invalidResponse);
      },
    );

    test(
      '5. HTTP 200 with empty results is distinguished from unavailable',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        server.listen((req) async {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'query': 'xyz', 'results': []}));
          await req.response.close();
        });

        const client = SearchMobClient();
        final res = await client.search('xyz', port: server.port);
        expect(res.status, SearchMobStatus.empty);
      },
    );

    test(
      '6. SearchMob stop and restart on same port reconnects without restarting ARIA',
      () async {
        var server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final port = server.port;
        await server.close(force: true);

        const client = SearchMobClient();
        // Stopped -> unavailable
        expect(
          (await client.testConnection(port: port)).status,
          SearchMobStatus.unavailable,
        );

        // Restarted on same port -> healthy
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          req.response
            ..statusCode = HttpStatus.ok
            ..write('ok');
          await req.response.close();
        });

        expect(
          (await client.testConnection(port: port)).status,
          SearchMobStatus.healthy,
        );
      },
    );
  });

  group('Settings Race Guard, Retry Recovery & Banner UI', () {
    test(
      '7. SearchSettingsNotifier does not let delayed disk load overwrite user port change',
      () async {
        final container = ProviderContainer(
          overrides: [
            searchSettingsRepositoryProvider.overrideWithValue(
              _SlowDiskSettingsRepo(),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setPort(9123);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        expect(container.read(searchSettingsProvider).port, 9123);
      },
    );

    test(
      '8. Failed search populates lastSearchError and retryLastSearch recovers cleanly without stuck generation',
      () async {
        var attempt = 0;
        final fakeClient = _SwitchableSearchClient((query) {
          attempt++;
          if (attempt == 1) {
            return SearchMobResult.unavailable(
              'SearchMob isn\'t running on 127.0.0.1:8787.',
            );
          }
          return SearchMobResult.success(const [
            SearchResult(
              index: 1,
              title: 'Tamil Nadu CM',
              url: 'https://www.tn.gov.in/cm',
              snippet: 'M. K. Stalin is the Chief Minister of Tamil Nadu.',
            ),
          ]);
        });
        final runtime = _StubRuntime()
          ..nextTokens = ['M. K. Stalin is the Chief Minister [1].'];

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Who is the current Tamil Nadu CM?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final afterFail = container.read(companionChatProvider);
        expect(afterFail.isGenerating, isFalse);
        expect(afterFail.searchState, SearchExecutionState.searchUnavailable);
        expect(afterFail.lastSearchError, contains('127.0.0.1:8787'));
        expect(afterFail.lastFailedSearchQuery, isNotNull);

        await container.read(companionChatProvider.notifier).retryLastSearch();
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final afterRetry = container.read(companionChatProvider);
        expect(afterRetry.isGenerating, isFalse);
        expect(afterRetry.searchState, SearchExecutionState.searchCompleted);
        expect(afterRetry.lastSearchError, isNull);
        expect(afterRetry.messages.last.searchSources, isNotEmpty);
      },
    );

    testWidgets(
      '9. AppSearchStatusIndicator renders actionable error detail, Retry, and Open SearchMob actions',
      (tester) async {
        var retried = false;
        var opened = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppSearchStatusIndicator(
                searchState: SearchExecutionState.searchUnavailable,
                detailMessage:
                    'SearchMob isn\'t running on 127.0.0.1:8787. Open SearchMob.',
                onRetry: () => retried = true,
                onOpenSearchMob: () => opened = true,
              ),
            ),
          ),
        );

        expect(find.textContaining('127.0.0.1:8787'), findsOneWidget);
        expect(
          find.byKey(const Key('search_status_retry_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('search_status_open_searchmob_button')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('search_status_retry_button')));
        await tester.tap(
          find.byKey(const Key('search_status_open_searchmob_button')),
        );
        expect(retried, isTrue);
        expect(opened, isTrue);
      },
    );
  });
}

class _SwitchableSearchClient extends SearchMobClient {
  final SearchMobResult Function(String query) _fn;
  _SwitchableSearchClient(this._fn);

  @override
  Future<SearchMobResult> search(
    String rawQuery, {
    int port = SearchSettings.defaultPort,
    int maxResults = SearchSettings.defaultMaxResults,
    SearchCancellation? cancellation,
  }) async => _fn(rawQuery);
}
