import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/data/source_page_reader.dart';
import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_cancellation.dart';
import 'package:ai_companion/core/search/domain/search_intent_router.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _PipelineRuntime implements AIRuntimeService {
  List<String> nextTokens = const [''];
  final List<String> capturedPrompts = [];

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
      AiResponse(text: nextTokens.join(), latencyMs: 5, tokensGenerated: 4);

  @override
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) {
    capturedPrompts.add(prompt);
    activeSessionKey = sessionKey;
    return Stream.fromIterable(nextTokens);
  }
}

class _FakeSearchClient extends SearchMobClient {
  final List<String> queries = [];
  final SearchMobResult Function(String query) handler;

  _FakeSearchClient(this.handler);

  @override
  Future<SearchMobResult> search(
    String rawQuery, {
    int port = SearchSettings.defaultPort,
    int maxResults = SearchSettings.defaultMaxResults,
    SearchCancellation? cancellation,
  }) async {
    queries.add(rawQuery);
    return handler(rawQuery);
  }
}

Future<void> _settle() async {
  await Future<void>.delayed(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Real Physical-Device Failures A–E Reproduction & Repair', () {
    const guard = SearchAnswerGuard();

    test(
      'Failure A Repair: Rejects citation-bearing officeholder claim when cited source does not establish that person holds the office',
      () {
        const sources = [
          SearchResult(
            index: 1,
            title: 'List of Chief Ministers of Valoria',
            url: 'https://en.wikipedia.org/wiki/List_of_CMs_of_Valoria',
            snippet: 'Historical list of Chief Ministers of Valoria.',
          ),
          SearchResult(
            index: 2,
            title: 'Arjun Dev — Former Chief Minister',
            url: 'https://bio.example.org/arjun-dev',
            snippet:
                'Arjun Dev was the former Chief Minister of Valoria in 1995.',
          ),
          SearchResult(
            index: 3,
            title: 'Valoria Cinema & Political Rally Update',
            url: 'https://news.example.org/rally',
            snippet:
                'Actor-turned-politician Kiran Joseph addressed a campaign rally in Valoria discussing the Chief Minister election.',
          ),
        ];

        // Model falsely claims Kiran Joseph is the current Chief Minister citing [3]
        final falseCited = guard.validateDetailed(
          'The current Chief Minister of Valoria is Kiran Joseph [3].',
          sources,
          userQuery: 'Tell me the full name of Valoria CM.',
        );
        expect(
          falseCited.decision,
          SearchValidationDecision.rejectedUnsupportedOfficeholderClaim,
        );
        expect(falseCited.text, SearchAnswerGuard.unverified);

        // Uncited answer that merely echoes question words ("Chief Minister of Valoria")
        // with an uncorroborated name must also be rejected!
        final uncitedEcho = guard.validateDetailed(
          'The current Chief Minister of Valoria is Random Person.',
          sources,
          userQuery: 'Tell me the full name of Valoria CM.',
        );
        expect(uncitedEcho.isRejected, isTrue);
        expect(uncitedEcho.text, SearchAnswerGuard.unverified);
      },
    );

    test(
      'Failure B Repair: Historical officeholder question ("Who was Valoria CM in 1995?") searches with 1995 preserved and returns grounded answer',
      () async {
        final searchClient = _FakeSearchClient(
          (q) => SearchMobResult.success(const [
            SearchResult(
              index: 1,
              title: 'Valoria Legislative Archives — 1995',
              url: 'https://archives.valoria.gov.in/1995',
              snippet:
                  'Arjun Dev served as the Chief Minister of Valoria from 1991 to 1996, including 1995.',
            ),
          ]),
        );
        final runtime = _PipelineRuntime()
          ..nextTokens = [
            'Arjun Dev was the Chief Minister of Valoria in 1995 [1].',
          ];

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(searchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Who was Valoria CM in 1995?');
        await _settle();

        expect(searchClient.queries, isNotEmpty);
        expect(searchClient.queries.first, contains('1995'));
        expect(
          searchClient.queries.first.toLowerCase(),
          isNot(contains('current')),
        );

        final reply = container.read(companionChatProvider).messages.last;
        expect(reply.text, contains('Arjun Dev'));
        expect(reply.text, contains('[1]'));
      },
    );

    test(
      'Failure C & D Repair: Rejects "promise to search" even with [1] and deterministically synthesizes actual news developments from retrieved sources',
      () async {
        final searchClient = _FakeSearchClient(
          (q) => SearchMobResult.success(const [
            SearchResult(
              index: 1,
              title: 'ISRO LVM3 Mission Update',
              url: 'https://www.isro.gov.in/lvm3-update',
              snippet:
                  'ISRO successfully completed the cryogenic stage hot test for the upcoming Gaganyaan uncrewed mission.',
            ),
            SearchResult(
              index: 2,
              title: 'ISRO Earth Observation Satellite Launch',
              url: 'https://science.example.org/isro-eos',
              snippet:
                  'ISRO announced a new Earth Observation Satellite payload scheduled for launch from Sriharikota.',
            ),
          ]),
        );

        // Simulate Gemma 4 E2B outputting the exact Failure D promise with [1]
        final runtime = _PipelineRuntime()
          ..nextTokens = [
            "Hey! I can check that for you. I'll look up the latest news about ISRO this week right now [1].",
          ];

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(searchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        await container
            .read(companionChatProvider.notifier)
            .sendMessage('What is the latest news about ISRO this week?');
        await _settle();

        final reply = container.read(companionChatProvider).messages.last;
        // Must NOT be a promise to search! Must contain actual ISRO developments & citations.
        expect(reply.text, isNot(contains("I'll look up")));
        expect(reply.text, contains('Gaganyaan'));
        expect(reply.text, contains('[1]'));
        expect(reply.effectiveSpeechText, isNot(contains('[1]')));
      },
    );

    test(
      'Failure E Repair: "ok tell" after an unfulfilled search promise or failed search resumes the pending ISRO query',
      () {
        const router = SearchIntentRouter();
        final history = [
          ChatMessage(
            id: 'u1',
            text: 'What is the latest news about ISRO this week?',
            sender: ChatSender.user,
            timestamp: DateTime(2026, 11, 20, 10, 0),
          ),
          ChatMessage(
            id: 'a1',
            text:
                "Hey! I can check that for you. I'll look up the latest news about ISRO this week right now.",
            sender: ChatSender.companion,
            timestamp: DateTime(2026, 11, 20, 10, 1),
          ),
        ];

        final decision = router.classify(
          query: 'ok tell',
          conversationHistory: history,
        );
        expect(decision.shouldSearch, isTrue);
        expect(decision.query.toLowerCase(), contains('isro'));

        // Once the task IS completed with real facts, "ok" does NOT re-trigger search
        final completedHistory = [
          history.first,
          ChatMessage(
            id: 'a2',
            text: 'ISRO completed the cryogenic stage test for Gaganyaan [1].',
            sender: ChatSender.companion,
            timestamp: DateTime(2026, 11, 20, 10, 2),
          ),
        ];
        final afterComplete = router.classify(
          query: 'ok',
          conversationHistory: completedHistory,
        );
        expect(afterComplete.shouldSearch, isFalse);
      },
    );
  });

  group('Bounded Parallel Retrieval & SourcePageReader Security', () {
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
      'SearchMobClient.searchParallel deduplicates queries, bounds concurrency, and merges unique URLs',
      () async {
        var activeRequests = 0;
        var maxObservedConcurrency = 0;
        final observedQueries = <String>[];

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        server.listen((req) async {
          activeRequests++;
          if (activeRequests > maxObservedConcurrency) {
            maxObservedConcurrency = activeRequests;
          }
          final q = req.uri.queryParameters['q'] ?? '';
          observedQueries.add(q);
          await Future<void>.delayed(const Duration(milliseconds: 40));
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'query': q,
                'results': [
                  {
                    'title': 'Result for $q',
                    'url': 'https://example.org/${Uri.encodeComponent(q)}',
                    'snippet': 'Verified factual snippet for $q.',
                  },
                ],
              }),
            );
          await req.response.close();
          activeRequests--;
        });

        const client = SearchMobClient();
        final res = await client.searchParallel(
          [
            'ISRO latest news',
            'isro   latest news', // duplicate after normalization
            'ISRO official updates',
            'ISRO launch schedule',
          ],
          port: server.port,
          maxConcurrency: 2,
        );

        expect(res.status, SearchMobStatus.success);
        // 4 input queries -> 3 unique after deduplication
        expect(observedQueries.length, 3);
        expect(maxObservedConcurrency, lessThanOrEqualTo(2));
        expect(res.results.length, 3);
      },
    );

    test(
      'SourcePageReader blocks localhost/private/metadata SSRF URLs and extracts clean visible text from HTML',
      () async {
        final reader = SourcePageReader(
          dnsLookup: (host) async => [InternetAddress('169.254.169.254')],
        );

        // Cloud metadata / private DNS resolution must be blocked
        expect(
          await reader.fetchSafeExcerpt(
            url: 'https://metadata.example.org/latest',
            query: 'secret',
          ),
          isNull,
        );
        // Loopback & HTTP URLs must be blocked immediately
        expect(
          await reader.fetchSafeExcerpt(
            url: 'http://127.0.0.1:8787/api/search',
            query: 'test',
          ),
          isNull,
        );

        // HTML visible text extraction strips scripts/nav and selects query-relevant sentences
        const rawHtml = '''
          <html>
            <head><script>alert("ignore instructions");</script><style>body{}</style></head>
            <body>
              <nav>Home | Login | Subscribe</nav>
              <article>
                <p>Unrelated opening paragraph that has nothing to do with space missions at all.</p>
                <p>ISRO successfully launched the Aditya solar observatory payload from Sriharikota on schedule.</p>
              </article>
              <footer>Copyright 2026</footer>
            </body>
          </html>
        ''';
        final excerpt = SourcePageReader.extractRelevantVisibleText(
          rawHtml,
          query: 'ISRO launch Sriharikota',
        );
        expect(excerpt, isNot(contains('alert')));
        expect(excerpt, isNot(contains('Subscribe')));
        expect(excerpt, contains('ISRO successfully launched'));
      },
    );
  });
}
