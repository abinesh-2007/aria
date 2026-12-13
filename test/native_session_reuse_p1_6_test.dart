import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/memory/memory_category.dart';
import 'package:ai_companion/core/memory/memory_manager.dart';
import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/domain/search_cancellation.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

/// Simulates Kotlin's `GemmaLocalAiEngine.ensureConversation` exact reuse rule:
/// reused == (activeKey == targetKey && activeInstruction == targetInstruction.trim())
class _KotlinMirrorRuntime implements AIRuntimeService {
  String? _kotlinActiveKey;
  String? _kotlinActiveInstruction;
  final List<bool> kotlinReusedFlags = [];
  final List<String> recordedPrompts = [];
  final List<String?> recordedSystemPrompts = [];
  final List<String?> recordedSessionKeys = [];
  bool slowStream = false;

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? get activeSessionKey => _kotlinActiveKey;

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
  Future<bool> unloadModel() async {
    _kotlinActiveKey = null;
    _kotlinActiveInstruction = null;
    return true;
  }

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
    final targetKey = sessionKey ?? 'default';
    final targetInstr = (systemPrompt ?? '').trim();
    final reused =
        _kotlinActiveKey == targetKey &&
        _kotlinActiveInstruction == targetInstr;
    _kotlinActiveKey = targetKey;
    _kotlinActiveInstruction = targetInstr;

    kotlinReusedFlags.add(reused);
    recordedPrompts.add(prompt);
    recordedSystemPrompts.add(systemPrompt);
    recordedSessionKeys.add(sessionKey);

    if (slowStream) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    yield 'Okay ';
    if (slowStream) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    yield 'got it.';
  }
}

class _FakeSearchClient extends SearchMobClient {
  SearchMobResult nextResult = const SearchMobResult(
    status: SearchMobStatus.success,
    results: [
      SearchResult(
        index: 1,
        title: 'Live Update',
        url: 'https://example.com/live',
        snippet: 'Current verified fact from web.',
      ),
    ],
  );

  @override
  Future<SearchMobResult> search(
    String query, {
    int maxResults = 5,
    int port = 8080,
    SearchCancellation? cancellation,
  }) async => nextResult;
}

void main() {
  group('P1.6 native session reuse & cold-start optimization', () {
    test('1-5. Same-language continuation stays warm; language switches recreate cleanly', () async {
      final runtime = _KotlinMirrorRuntime();
      final container = ProviderContainer(
        overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);

      Future<void> turn(String text) async {
        await notifier.sendMessage(text);
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      // 1. English -> English (cold then warm)
      await turn('Hey Aria, good morning!');
      await turn('How are you doing today?');
      expect(runtime.kotlinReusedFlags[0], isFalse);
      expect(runtime.kotlinReusedFlags[1], isTrue);
      expect(runtime.recordedPrompts[1], isNot(contains('Recent conversation:')));

      // 2. English -> Tanglish
      await turn('Enna panra machan?');
      expect(runtime.kotlinReusedFlags[2], isFalse);
      expect(runtime.recordedSystemPrompts[2], contains('TANGLISH'));
      expect(runtime.recordedPrompts[2], contains('Recent conversation:'));

      // 3. Tanglish -> Tamil script
      await turn('இன்று வானிலை எப்படி இருக்கு?');
      // Note: Tamil weather may trigger search if enabled; use non-search Tamil:
      final tamilIdx = runtime.kotlinReusedFlags.length - 1;
      expect(runtime.kotlinReusedFlags[tamilIdx], isFalse);

      // 4. Tamil -> English
      await turn('Explain binary search trees.');
      expect(runtime.kotlinReusedFlags.last, isFalse);
      expect(runtime.recordedSystemPrompts.last, contains('ENGLISH'));

      // 5. Hindi -> Hinglish
      await turn('आज मेरा दिन बहुत अच्छा था');
      expect(runtime.kotlinReusedFlags.last, isFalse);
      expect(runtime.recordedSystemPrompts.last, contains('HINDI SCRIPT'));

      await turn('Arre bhai aaj bahut kaam tha yaar');
      expect(runtime.kotlinReusedFlags.last, isFalse);
      expect(runtime.recordedSystemPrompts.last, contains('HINGLISH'));
    });

    test('6. Emotion changes within same language keep native session warm', () async {
      final runtime = _KotlinMirrorRuntime();
      final container = ProviderContainer(
        overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);

      Future<void> turn(String text) async {
        await notifier.sendMessage(text);
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      await turn('Hey Aria!');
      await turn('I just got great news and passed my exam!');
      await turn('Actually I am feeling really sad about my friend moving away.');
      await turn('This bug is making me so frustrated!');

      expect(runtime.kotlinReusedFlags, equals([false, true, true, true]));
      expect(runtime.recordedPrompts[1], isNot(contains('Recent conversation:')));
      expect(runtime.recordedPrompts[2], isNot(contains('Recent conversation:')));
      expect(runtime.recordedPrompts[3], isNot(contains('Recent conversation:')));
    });

    test('7-8. Memory retrieval updates and deletions invalidate warm session safely', () async {
      final runtime = _KotlinMirrorRuntime();
      final container = ProviderContainer(
        overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);

      final memNotifier = container.read(memoryManagerProvider.notifier);
      final chatNotifier = container.read(companionChatProvider.notifier);

      await chatNotifier.sendMessage('Hello Aria!');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(runtime.kotlinReusedFlags.last, isFalse);

      // Add approved memory -> next query matching it must recreate session
      await memNotifier.addMemoryManual(
        content: 'User loves Flutter mobile development.',
        category: MemoryCategory.preferences,
        scope: MemoryScope.companionOnly,
      );
      final memId = container
          .read(memoryManagerProvider)
          .approvedMemories
          .first
          .id;

      await chatNotifier.sendMessage('Tell me about Flutter mobile development.');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(runtime.kotlinReusedFlags.last, isFalse);
      expect(
        runtime.recordedSystemPrompts.last,
        contains('User loves Flutter mobile development.'),
      );

      // Delete memory -> next turn must recreate session without deleted memory
      await memNotifier.deleteMemory(memId);
      await chatNotifier.sendMessage('What else about Flutter?');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(runtime.kotlinReusedFlags.last, isFalse);
      expect(
        runtime.recordedSystemPrompts.last,
        isNot(contains('User loves Flutter mobile development.')),
      );
    });

    test('9 & 15-16. Cold replay caps long history unless isRecall is true', () {
      const budget = ContextBudgetManager();
      final t0 = DateTime(2026, 1, 1, 10, 0);
      final longHistory = <ChatMessage>[
        for (var i = 1; i <= 20; i++) ...[
          ChatMessage(
            id: 'u$i',
            text: 'User question number $i about Flutter and Dart.',
            sender: ChatSender.user,
            timestamp: t0,
          ),
          ChatMessage(
            id: 'a$i',
            text: 'Assistant answer number $i explaining the concept.',
            sender: ChatSender.companion,
            timestamp: t0,
          ),
        ],
      ];

      final normalCold = budget.enforceBudget(
        mode: AiMode.companion,
        systemPrompt: 'System prompt.',
        userQuery: 'Continue please.',
        modeGuidance: '[Guidance]',
        history: longHistory,
        isRecall: false,
      );
      expect(
        normalCold.selectedHistory.length,
        lessThanOrEqualTo(ContextBudgetManager.defaultColdHistoryMaxMessages),
      );
      expect(normalCold.selectedHistory.last.text, contains('number 20'));

      final recallCold = budget.enforceBudget(
        mode: AiMode.companion,
        systemPrompt: 'System prompt.',
        userQuery: 'What was my first question?',
        modeGuidance: '[Recall]',
        history: longHistory,
        isRecall: true,
      );
      expect(
        recallCold.selectedHistory.length,
        greaterThan(ContextBudgetManager.defaultColdHistoryMaxMessages),
      );
      expect(recallCold.selectedHistory.first.text, contains('number 1'));
    });

    test('10-14. New chat, mode switch, search, search failure, and cancel enforce P0 resets', () async {
      final runtime = _KotlinMirrorRuntime();
      final searchClient = _FakeSearchClient();
      final container = ProviderContainer(
        overrides: [
          aiRuntimeServiceProvider.overrideWithValue(runtime),
          searchMobClientProvider.overrideWithValue(searchClient),
        ],
      );
      addTearDown(container.dispose);

      final companion = container.read(companionChatProvider.notifier);
      final aiChat = container.read(aiChatProvider.notifier);

      // 10. New chat isolation
      await companion.sendMessage('Hi Aria');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      final key1 = runtime.recordedSessionKeys.last;

      companion.startNewChat();
      await companion.sendMessage('Hi again');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(runtime.recordedSessionKeys.last, isNot(equals(key1)));
      expect(runtime.kotlinReusedFlags.last, isFalse);

      // 11. Companion <-> AI Chat switching
      await aiChat.sendMessage('Explain TCP vs UDP.');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(runtime.recordedSessionKeys.last, startsWith('ai_chat:'));
      expect(runtime.kotlinReusedFlags.last, isFalse);

      // 12. Search followed by ordinary conversation resets warm session
      await companion.sendMessage('What is the latest news about Flutter today?');
      await Future<void>.delayed(const Duration(milliseconds: 35));
      await companion.sendMessage('Thanks, how are you?');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(runtime.recordedPrompts.last, contains('Recent conversation:'));

      // 13. Search failure followed by ordinary conversation resets warm session
      searchClient.nextResult = const SearchMobResult(
        status: SearchMobStatus.unavailable,
        results: [],
      );
      await companion.sendMessage('What is the gold price today?');
      await Future<void>.delayed(const Duration(milliseconds: 35));
      await companion.sendMessage('Okay, tell me a joke!');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(runtime.recordedPrompts.last, contains('Recent conversation:'));

      // 14. Cancellation resets primed session
      runtime.slowStream = true;
      unawaited(companion.sendMessage('Write a long story'));
      await Future<void>.delayed(const Duration(milliseconds: 15));
      companion.cancelGeneration();
      runtime.slowStream = false;

      await companion.sendMessage('Hello after cancel');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(runtime.recordedPrompts.last, contains('Recent conversation:'));
    });
  });
}
