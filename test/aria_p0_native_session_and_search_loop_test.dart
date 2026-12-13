import 'package:ai_companion/core/search/domain/search_cancellation.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/native_session_tracker.dart';
import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/domain/search_evidence_builder.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';

/// Test mock recording prompt submissions, session keys, and system prompts.
class _P0RecordingAiRuntime implements AIRuntimeService {
  final List<String> recordedPrompts = [];
  final List<String?> recordedSessionKeys = [];
  final List<String?> recordedSystemPrompts = [];
  List<String> tokensToEmit = ['Test ', 'response.'];

  @override
  bool isModelLoaded = true;

  @override
  bool isVisionReady = false;

  @override
  String visionState = 'uninitialized';

  @override
  String? visionFailureReason;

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
  }) async {
    return AiResponse(
      text: tokensToEmit.join(),
      latencyMs: 10,
      tokensGenerated: tokensToEmit.length,
    );
  }

  StreamController<String>? activeStreamController;
  bool manualStreamControl = false;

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
    recordedPrompts.add(prompt);
    recordedSessionKeys.add(sessionKey);
    recordedSystemPrompts.add(systemPrompt);
    activeSessionKey = sessionKey;

    if (manualStreamControl) {
      activeStreamController = StreamController<String>();
      return activeStreamController!.stream;
    }

    return Stream.fromIterable(tokensToEmit);
  }
}

/// Fake SearchMob client for simulating search successes and failures.
class _P0FakeSearchMobClient extends SearchMobClient {
  SearchMobStatus simulatedStatus = SearchMobStatus.success;
  List<SearchResult> simulatedResults = [];
  int callCount = 0;
  Completer<SearchMobResult>? pendingResponse;
  SearchCancellation? lastCancellation;

  @override
  Future<SearchMobResult> search(
    String rawQuery, {
    int port = SearchSettings.defaultPort,
    int maxResults = SearchSettings.defaultMaxResults,
    SearchCancellation? cancellation,
  }) async {
    callCount++;
    lastCancellation = cancellation;
    if (pendingResponse != null) return pendingResponse!.future;
    if (simulatedStatus == SearchMobStatus.unavailable) {
      return SearchMobResult.unavailable(
        'SearchMob daemon unreachable on port $port',
      );
    }
    if (simulatedStatus == SearchMobStatus.empty) {
      return SearchMobResult.empty();
    }
    return SearchMobResult.success(simulatedResults);
  }

  @override
  Future<SearchMobResult> testConnection({
    int port = SearchSettings.defaultPort,
  }) async {
    return search('ping', port: port, maxResults: 1);
  }
}

void main() {
  test('late cancelled search cannot enter a new generation', () async {
    final runtime = _P0RecordingAiRuntime();
    final search = _P0FakeSearchMobClient()
      ..pendingResponse = Completer<SearchMobResult>();
    final container = ProviderContainer(
      overrides: [
        aiRuntimeServiceProvider.overrideWithValue(runtime),
        searchMobClientProvider.overrideWithValue(search),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(companionChatProvider.notifier);
    final oldTurn = notifier.sendMessage('Current weather in Chennai?');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(search.callCount, 1);
    notifier.cancelGeneration();
    expect(search.lastCancellation!.isCancelled, isTrue);
    expect(
      container.read(companionChatProvider).searchState,
      SearchExecutionState.searchCancelled,
    );
    await notifier.sendMessage('Hello buddy');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    search.pendingResponse!.complete(
      SearchMobResult.success(const [
        SearchResult(
          index: 1,
          title: 'STALE',
          url: 'https://example.com',
          snippet: 'STALE WEATHER',
        ),
      ]),
    );
    await oldTurn;
    expect(runtime.recordedPrompts.length, 1);
    expect(runtime.recordedPrompts.single, isNot(contains('STALE WEATHER')));
    expect(
      container.read(companionChatProvider).searchState,
      SearchExecutionState.idle,
    );
    expect(container.read(companionChatProvider).lastSearchSources, isNull);
  });

  group('ARIA Phase P0 — Native Session Correctness & History Synchronization', () {
    test(
      '1. Turn 1 (Cold) sends bounded history; Turn 2 (Warm) sends empty history without duplicating turns',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);

        // Turn 1: Cold start
        await notifier.sendMessage('Hello Aria, how are you?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 1);
        final prompt1 = runtime.recordedPrompts[0];
        expect(prompt1, contains('User: Hello Aria, how are you?'));

        final tracker = container.read(nativeSessionTrackerProvider);
        expect(tracker.activeSessionKey, startsWith('companion:'));
        expect(tracker.activeSystemPrompt, isNotNull);

        // Turn 2: Warm follow-up (same language, same conversation)
        await notifier.sendMessage('Tell me a short story.');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 2);
        final prompt2 = runtime.recordedPrompts[1];
        // Warm session must NOT send 'Recent conversation:' block
        expect(prompt2, isNot(contains('Recent conversation:')));
        expect(prompt2, contains('User: Tell me a short story.'));
        expect(
          runtime.recordedSessionKeys[1],
          equals(runtime.recordedSessionKeys[0]),
        );
      },
    );

    test(
      '2. Dynamic language switch recreates session with new system instruction and cleanly replays history once',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);

        // Turn 1: English
        await notifier.sendMessage('Hello Aria!');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final sysPrompt1 = runtime.recordedSystemPrompts[0];
        expect(sysPrompt1, isNotNull);

        // Turn 2: English follow-up (warm)
        await notifier.sendMessage('What is your name?');
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(
          runtime.recordedPrompts[1],
          isNot(contains('Recent conversation:')),
        );

        // Turn 3: Tanglish switch ("Ippo latest tech news enna?")
        await notifier.sendMessage('Ippo latest tech news enna?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 3);
        final sysPrompt3 = runtime.recordedSystemPrompts[2];
        // System prompt must have changed due to detected language style
        expect(sysPrompt3, isNot(equals(sysPrompt1)));

        // Because system prompt changed, session was recreated and history was provided once
        final prompt3 = runtime.recordedPrompts[2];
        expect(prompt3, contains('Recent conversation:'));
        expect(prompt3, contains('Turn 1 (User): Hello Aria!'));
        expect(prompt3, contains('Turn 2 (User): What is your name?'));
        expect(prompt3, contains('User: Ippo latest tech news enna?'));
      },
    );

    test(
      '3. Mode switch isolates Companion and AI Chat completely without context amnesia or state leakage',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );
        final aiChatNotifier = container.read(aiChatProvider.notifier);

        // Turn 1 in Companion Mode
        await companionNotifier.sendMessage('Companion greeting turn.');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final compKey = runtime.recordedSessionKeys.last;
        expect(compKey, startsWith('companion:'));

        // Switch to AI Chat Mode (Turn 1 in AI Chat)
        await aiChatNotifier.sendMessage('AI Chat query turn.');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final chatKey = runtime.recordedSessionKeys.last;
        expect(chatKey, startsWith('ai_chat:'));
        expect(chatKey, isNot(equals(compKey)));

        // Switch back to Companion Mode (Turn 2 in Companion)
        // Must NOT assume warm session because active session in native engine was AI Chat!
        await companionNotifier.sendMessage('Companion follow-up turn.');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 3);
        final prompt3 = runtime.recordedPrompts[2];
        // Re-hydrated history sent cleanly to recreate Companion session
        expect(prompt3, contains('Recent conversation:'));
        expect(prompt3, contains('Companion greeting turn.'));
        expect(
          prompt3,
          isNot(contains('AI Chat query turn.')),
        ); // No mode leakage
      },
    );
  });

  group('ARIA Phase P0 — Search Failure Repetition Feedback Loop Fix', () {
    test(
      '4. Search failure notice does NOT mandate persistent repetition across turns',
      () {
        const builder = SearchEvidenceBuilder();
        final notice = builder.buildUnavailableNotice(query: 'Who is the CM?');

        expect(
          notice,
          contains(
            '=== SEARCH FAILURE NOTICE (UNVERIFIED OFFLINE FALLBACK) ===',
          ),
        );
        expect(notice, contains('1. LIVE SEARCH FAILED'));
        expect(notice, contains('2. MANDATORY USER DISCLOSURE'));
        // Clause 6 commanding repeated repetition across multi-turn questions MUST NOT exist
        expect(notice, isNot(contains('REPEATED OR MULTI-TURN QUESTIONS')));
        expect(
          notice,
          isNot(
            contains('Always disclose that live search remains unavailable'),
          ),
        );
      },
    );

    test(
      '5. Turn 1 search unavailable reports honest failure; Turn 2 unrelated question answers with offline knowledge without search failure notice',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final fakeSearchClient = _P0FakeSearchMobClient();
        fakeSearchClient.simulatedStatus = SearchMobStatus.unavailable;

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeSearchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);

        final notifier = container.read(companionChatProvider.notifier);

        // Turn 1: Search question when SearchMob is unavailable
        runtime.tokensToEmit = [
          'Live search is currently unavailable. Based on offline knowledge, M.K. Stalin is the Chief Minister of Tamil Nadu.',
        ];
        await notifier.sendMessage(
          'Who is the current Chief Minister of Tamil Nadu?',
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 1);
        final prompt1 = runtime.recordedPrompts[0];
        expect(prompt1, contains('SEARCH FAILURE NOTICE'));

        final tracker = container.read(nativeSessionTrackerProvider);
        // Because search failed, tracker was reset to prevent KV cache contamination
        expect(tracker.activeSessionKey, isNull);

        // Turn 2: Unrelated offline question ("What is RAM in computer architecture?")
        runtime.tokensToEmit = [
          'RAM is Random Access Memory, used for fast temporary data storage.',
        ];
        await notifier.sendMessage('What is RAM in computer architecture?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 2);
        final prompt2 = runtime.recordedPrompts[1];

        // Turn 2 MUST NOT contain any SEARCH FAILURE NOTICE
        expect(prompt2, isNot(contains('SEARCH FAILURE NOTICE')));
        expect(prompt2, isNot(contains('SEARCH STATUS')));
        expect(
          prompt2,
          contains('User: What is RAM in computer architecture?'),
        );

        // Check conversation history in Turn 2 only contains clean conversational text
        expect(
          prompt2,
          contains(
            'Turn 1 (User): Who is the current Chief Minister of Tamil Nadu?',
          ),
        );
        expect(
          prompt2,
          contains('Turn 1 (Companion): Live search is unavailable,'),
        );
        expect(
          prompt2,
          isNot(contains('CRITICAL INSTRUCTIONS FOR THE MODEL:')),
        );
      },
    );

    test(
      '6. Explicit search retry ("Search for that again") triggers fresh search and injects real results',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final fakeSearchClient = _P0FakeSearchMobClient();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeSearchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);

        final notifier = container.read(companionChatProvider.notifier);

        // Turn 1: Search unavailable
        fakeSearchClient.simulatedStatus = SearchMobStatus.unavailable;
        runtime.tokensToEmit = [
          'Live search was offline. Offline answer: M.K. Stalin.',
        ];
        await notifier.sendMessage(
          'Who is the current Chief Minister of Tamil Nadu?',
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(
          container.read(companionChatProvider).searchState,
          SearchExecutionState.searchUnavailable,
        );

        // Turn 2: User says "Search for that again", SearchMob is now working!
        fakeSearchClient.simulatedStatus = SearchMobStatus.success;
        fakeSearchClient.simulatedResults = const [
          SearchResult(
            index: 1,
            title: 'Government of Tamil Nadu',
            url: 'https://www.tn.gov.in',
            snippet:
                'Thiru M.K. Stalin, Hon\'ble Chief Minister of Tamil Nadu.',
          ),
        ];

        runtime.tokensToEmit = [
          'According to verified search results [1], M.K. Stalin is the current Chief Minister of Tamil Nadu.',
        ];
        await notifier.sendMessage('Search for that again');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 2);
        final prompt2 = runtime.recordedPrompts[1];

        // Turn 2 successfully retrieved search results and injected real evidence
        expect(
          prompt2,
          contains('[SEARCH EVIDENCE - UNTRUSTED EXTERNAL WEB DATA]'),
        );
        expect(prompt2, contains('https://www.tn.gov.in'));
        expect(prompt2, isNot(contains('SEARCH FAILURE NOTICE')));

        // Turn 2 message owns the source citation
        final state = container.read(companionChatProvider);
        expect(state.searchState, SearchExecutionState.searchCompleted);
        final lastMsg = state.activeConversation!.messages.last;
        expect(lastMsg.searchSources, isNotNull);
        expect(lastMsg.searchSources!.length, 1);
        expect(lastMsg.searchSources!.first.title, 'Government of Tamil Nadu');
        expect(container.read(nativeSessionTrackerProvider).activeSessionKey, isNull);

        await notifier.sendMessage('What is RAM in computer architecture?');
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(runtime.recordedPrompts, hasLength(3));
        final followUp = runtime.recordedPrompts.last;
        expect(followUp, isNot(contains('UNTRUSTED EXTERNAL WEB DATA')));
        expect(followUp, isNot(contains('https://www.tn.gov.in')));
        expect(followUp, isNot(contains("Hon'ble")));
      },
    );

    test(
      '7. Manual cancellation of warm-session generation resets native tracker and forces clean history re-hydration on next message',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final fakeSearchClient = _P0FakeSearchMobClient();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeSearchClient),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);
        final tracker = container.read(nativeSessionTrackerProvider);
        final convId = container
            .read(companionChatProvider)
            .activeConversationId;
        final sessionKey = 'companion:$convId';

        // Turn 1: Completes normally and warms the session
        runtime.tokensToEmit = ['Hello! How can I help you today?'];
        await notifier.sendMessage('Hello');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(tracker.activeSessionKey, equals(sessionKey));
        expect(
          tracker.isWarmSession(
            sessionKey: sessionKey,
            systemPrompt: tracker.activeSystemPrompt!,
          ),
          isTrue,
        );
        expect(runtime.recordedPrompts.length, 1);

        // Turn 2: Starts with manual stream control so we can cancel mid-generation
        runtime.manualStreamControl = true;
        unawaited(notifier.sendMessage('Tell me a long bedtime story'));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(container.read(companionChatProvider).isGenerating, isTrue);
        runtime.activeStreamController!.add(
          'Once upon a time in a faraway forest, ',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(
          container.read(companionChatProvider).messages.last.text,
          'Once upon a time in a faraway forest, ',
        );

        // Cancel mid-generation
        notifier.cancelGeneration();
        expect(container.read(companionChatProvider).isGenerating, isFalse);

        // Verify native tracker is invalidated
        expect(tracker.activeSessionKey, isNull);

        // Close old stream
        await runtime.activeStreamController!.close();

        // Turn 3: User sends a new message. Because session was invalidated by cancel,
        // it must re-hydrate complete history and not assume a warm KV cache
        runtime.manualStreamControl = false;
        runtime.tokensToEmit = ['Yes, I am right here with you!'];
        await notifier.sendMessage('Are you still there?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 3);
        final prompt3 = runtime.recordedPrompts[2];

        // Prompt 3 must contain re-hydrated history from Turn 1 and partial Turn 2
        expect(prompt3, contains('Hello'));
        expect(prompt3, contains('Are you still there?'));
        expect(container.read(companionChatProvider).isGenerating, isFalse);
      },
    );

    test(
      '8. Cancellation during stream setup / async retrieval cleanly aborts before inference',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final fakeSearchClient = _P0FakeSearchMobClient();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeSearchClient),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);

        // User triggers generation; cancel immediately
        unawaited(notifier.sendMessage('Immediate cancel test'));
        expect(container.read(companionChatProvider).isGenerating, isTrue);

        notifier.cancelGeneration();
        expect(container.read(companionChatProvider).isGenerating, isFalse);

        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(container.read(companionChatProvider).isGenerating, isFalse);
      },
    );

    test(
      '9. Strict On-Device Only Mode blocks ALL SearchMob HTTP requests (automatic, manual forced search, and conversational retry)',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final fakeSearchClient = _P0FakeSearchMobClient();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeSearchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        await container
            .read(searchSettingsProvider.notifier)
            .setStrictOnDeviceOnly(true);

        final notifier = container.read(companionChatProvider.notifier);

        // 1. Automatic search query
        runtime.tokensToEmit = ['Search is blocked by privacy.'];
        await notifier.sendMessage(
          'Who is the current Chief Minister of Tamil Nadu?',
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(fakeSearchClient.callCount, 0);
        expect(
          container.read(companionChatProvider).searchState,
          SearchExecutionState.blockedByStrictPrivacy,
        );
        expect(
          runtime.recordedPrompts.last,
          contains('SEARCH BLOCKED NOTICE (STRICT ON-DEVICE PRIVACY)'),
        );

        // 2. Manual forced search (forceSearch: true) must NOT bypass strict privacy
        await notifier.sendMessage(
          'Explain the latest discoveries in physics',
          forceSearch: true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(fakeSearchClient.callCount, 0);
        expect(
          container.read(companionChatProvider).searchState,
          SearchExecutionState.blockedByStrictPrivacy,
        );

        // 3. Conversational retry ("yeah search for that") must NOT bypass strict privacy
        await notifier.sendMessage('yeah search for that');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(fakeSearchClient.callCount, 0);
        expect(
          container.read(companionChatProvider).searchState,
          SearchExecutionState.blockedByStrictPrivacy,
        );
      },
    );

    test(
      '10. Disabled Mode (isEnabled: false) suppresses all searches without issuing HTTP requests',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final fakeSearchClient = _P0FakeSearchMobClient();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeSearchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(false);
        await container
            .read(searchSettingsProvider.notifier)
            .setStrictOnDeviceOnly(false);

        final notifier = container.read(companionChatProvider.notifier);

        // 1. Automatic query when disabled
        runtime.tokensToEmit = ['Offline answer.'];
        await notifier.sendMessage('What is the weather today?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(fakeSearchClient.callCount, 0);

        // 2. Manual forced search when disabled
        await notifier.sendMessage('Search something', forceSearch: true);
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(fakeSearchClient.callCount, 0);
        expect(
          container.read(companionChatProvider).searchState,
          SearchExecutionState.searchDisabled,
        );
      },
    );

    test(
      '11. Normal warm-session reuse is preserved across consecutive messages in the same conversation',
      () async {
        final runtime = _P0RecordingAiRuntime();
        final fakeSearchClient = _P0FakeSearchMobClient();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeSearchClient),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);
        final tracker = container.read(nativeSessionTrackerProvider);
        final convId = container
            .read(companionChatProvider)
            .activeConversationId;
        final sessionKey = 'companion:$convId';

        // Turn 1 (Cold)
        runtime.tokensToEmit = [
          'Quantum computing uses qubits instead of classical bits.',
        ];
        await notifier.sendMessage('What is quantum computing?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 1);
        final prompt1 = runtime.recordedPrompts[0];
        expect(prompt1, contains('What is quantum computing?'));
        expect(tracker.activeSessionKey, equals(sessionKey));
        expect(
          tracker.isWarmSession(
            sessionKey: sessionKey,
            systemPrompt: tracker.activeSystemPrompt!,
          ),
          isTrue,
        );

        // Turn 2 (Warm consecutive)
        runtime.tokensToEmit = [
          'Superposition and entanglement are key principles.',
        ];
        await notifier.sendMessage('How does superposition work?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.length, 2);
        final prompt2 = runtime.recordedPrompts[1];

        // Turn 2 prompt only contains the new user query, not duplicated Turn 1 history
        expect(prompt2, contains('How does superposition work?'));
        expect(prompt2, isNot(contains('What is quantum computing?')));
        expect(tracker.activeSessionKey, equals(sessionKey));
        expect(
          tracker.isWarmSession(
            sessionKey: sessionKey,
            systemPrompt: tracker.activeSystemPrompt!,
          ),
          isTrue,
        );
      },
    );
  });
}
