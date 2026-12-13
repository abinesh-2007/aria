import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/context_manager.dart';
import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/models/user_profile.dart';
import 'package:ai_companion/shared/providers/shared_providers.dart';

class RecordingAiRuntime implements AIRuntimeService {
  bool loaded;
  int initializeCalls = 0;
  final List<String?> recordedSystemPrompts = [];
  final List<String?> recordedSessionKeys = [];
  final List<String> recordedPrompts = [];
  String? _activeSessionKey;
  StreamController<String>? activeStreamController;

  RecordingAiRuntime({this.loaded = true});

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => true;

  @override
  String get visionState => 'ready';

  @override
  String? get visionFailureReason => null;

  @override
  String? get activeSessionKey => _activeSessionKey;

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
    recordedSystemPrompts.add(systemPrompt);
    recordedSessionKeys.add(sessionKey);
    _activeSessionKey = sessionKey;

    final controller = StreamController<String>();
    activeStreamController = controller;
    return controller.stream;
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    recordedPrompts.add(prompt);
    recordedSystemPrompts.add(systemPrompt);
    recordedSessionKeys.add(sessionKey);
    _activeSessionKey = sessionKey;
    return const AiResponse(text: 'ok', latencyMs: 10, tokensGenerated: 1);
  }

  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async {
    initializeCalls++;
    loaded = true;
    return true;
  }

  @override
  Future<bool> unloadModel() async {
    loaded = false;
    _activeSessionKey = null;
    return true;
  }

  @override
  Future<Map<String, dynamic>> getStatus() async => {'isLoaded': loaded};

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };

  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {};

  @override
  Future<String> getModelDirectory() async => '/mock/models';
}

void main() {
  group('Phase 4: Two Independent AI Modes', () {
    test(
      'Companion system prompt reflects personality, nickname, and languages',
      () {
        const manager = AiPromptManager();
        final prompt = manager.getSystemPrompt(
          mode: AiMode.companion,
          config: const PromptConfiguration(
            companionName: 'Kavi',
            companionPersonality: CompanionPersonality.playful,
            userName: 'Arjun',
            preferredLanguage: 'Tanglish',
          ),
        );

        expect(prompt, contains('Kavi'));
        expect(prompt, contains('Arjun'));
        expect(prompt, contains('Playful & Curious'));
        expect(prompt, contains('Tamil'));
        expect(prompt, contains('Tanglish'));
        expect(prompt, contains('Hindi'));
        expect(prompt, contains('English'));
        expect(prompt, contains('without pretending to be human'));
      },
    );

    test(
      'AI Chat system prompt is professional and unaffected by companion personality',
      () {
        const manager = AiPromptManager();
        final promptA = manager.getSystemPrompt(
          mode: AiMode.aiChat,
          config: const PromptConfiguration(
            companionName: 'Kavi',
            companionPersonality: CompanionPersonality.playful,
            preferredLanguage: 'English (US)',
          ),
        );
        final promptB = manager.getSystemPrompt(
          mode: AiMode.aiChat,
          config: const PromptConfiguration(
            companionName: 'Nova',
            companionPersonality: CompanionPersonality.calm,
            preferredLanguage: 'English (US)',
          ),
        );

        expect(promptA, equals(promptB));
        expect(promptA, isNot(contains('Kavi')));
        expect(promptA, isNot(contains('Playful & Curious')));
        expect(promptA, contains('Professional, accurate, structured'));
        expect(promptA, contains('general-purpose'));
      },
    );

    test(
      'ContextManager isolates modes and safely truncates long histories',
      () {
        const ctxManager = ContextManager(
          maxContextChars: 120,
          maxHistoryMessages: 3,
        );

        final longHistory = List.generate(
          8,
          (i) => ChatMessage(
            id: 'm_$i',
            text: 'Message number $i with enough text to trigger truncation',
            sender: i.isEven ? ChatSender.user : ChatSender.assistant,
            timestamp: DateTime.now(),
          ),
        );

        final result = ctxManager.buildContext(
          mode: AiMode.aiChat,
          history: longHistory,
          userMessage: 'Latest question',
          includeHistoryInPrompt: true,
        );

        expect(result.mode, AiMode.aiChat);
        expect(result.droppedMessageCount, greaterThan(0));
        expect(result.includedHistory.length, lessThanOrEqualTo(3));
        expect(result.promptForEngine, contains('Latest question'));
      },
    );

    test(
      'Companion Mode and AI Chat Mode maintain independent histories and share one engine',
      () async {
        final runtime = RecordingAiRuntime(loaded: true);
        final repo = LocalConversationRepository();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        // Send message in Companion Mode
        final companionFuture = container
            .read(companionChatProvider.notifier)
            .sendMessage('Vanakkam buddy!');
        await Future<void>.delayed(Duration.zero);
        runtime.activeStreamController!.add('Vanakkam! ');
        await runtime.activeStreamController!.close();
        await companionFuture;

        // Send message in AI Chat Mode (same shared runtime, no reload)
        final aiChatFuture = container
            .read(aiChatProvider.notifier)
            .sendMessage('Explain binary search');
        await Future<void>.delayed(Duration.zero);
        runtime.activeStreamController!.add(
          'Binary search splits sorted arrays.',
        );
        await runtime.activeStreamController!.close();
        await aiChatFuture;

        final companionMessages = container
            .read(companionChatProvider)
            .messages;
        final aiChatMessages = container.read(aiChatProvider).messages;

        expect(
          companionMessages.any((m) => m.text.contains('Vanakkam buddy!')),
          isTrue,
        );
        expect(
          companionMessages.any(
            (m) => m.text.contains('Explain binary search'),
          ),
          isFalse,
        );

        expect(
          aiChatMessages.any((m) => m.text.contains('Explain binary search')),
          isTrue,
        );
        expect(
          aiChatMessages.any((m) => m.text.contains('Vanakkam buddy!')),
          isFalse,
        );

        // Verify shared runtime was used with distinct mode prompts & session keys
        expect(runtime.initializeCalls, 0);
        expect(runtime.recordedSystemPrompts.length, 2);
        expect(runtime.recordedSystemPrompts[0], contains('Aria'));
        expect(runtime.recordedSystemPrompts[1], isNot(contains('Aria')));
        expect(runtime.recordedSessionKeys[0], startsWith('companion:'));
        expect(runtime.recordedSessionKeys[1], startsWith('ai_chat:'));
      },
    );

    test(
      'Personality configuration updates Companion prompt without affecting AI Chat',
      () async {
        final runtime = RecordingAiRuntime(loaded: true);
        final repo = LocalConversationRepository();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(currentUserProvider.notifier)
            .updateProfile(
              const UserProfile(
                id: 'u1',
                displayName: 'Sam',
                companionNickname: 'Milo',
                companionPersonality: 'Calm',
              ),
            );

        final cFuture = container
            .read(companionChatProvider.notifier)
            .sendMessage('Feeling tired');
        await Future<void>.delayed(Duration.zero);
        runtime.activeStreamController!.add('Take a slow breath.');
        await runtime.activeStreamController!.close();
        await cFuture;

        expect(runtime.recordedSystemPrompts.last, contains('Milo'));
        expect(runtime.recordedSystemPrompts.last, contains('Calm & Mindful'));
      },
    );

    test(
      'Independent conversation creation, restoration, and persistence across restarts',
      () async {
        final runtime = RecordingAiRuntime(loaded: true);
        final repo = LocalConversationRepository();

        final container1 = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(repo),
          ],
        );

        container1
            .read(aiChatProvider.notifier)
            .startNewChat(title: 'Dart Async');
        final f1 = container1
            .read(aiChatProvider.notifier)
            .sendMessage('What is a Future?');
        await Future<void>.delayed(Duration.zero);
        runtime.activeStreamController!.add('An async value.');
        await runtime.activeStreamController!.close();
        await f1;

        final savedChatId = container1
            .read(aiChatProvider)
            .activeConversationId;
        container1.read(aiChatProvider.notifier).startNewChat(title: 'Second');
        expect(
          container1.read(aiChatProvider).activeConversationId,
          isNot(savedChatId),
        );

        // Restore first conversation in AI Chat
        container1
            .read(aiChatProvider.notifier)
            .selectConversation(savedChatId);
        expect(
          container1.read(aiChatProvider).activeConversationId,
          savedChatId,
        );
        expect(
          container1
              .read(aiChatProvider)
              .messages
              .any((m) => m.text.contains('What is a Future?')),
          isTrue,
        );
        container1.dispose();

        // Simulate fresh app restart restoring from repository
        final container2 = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container2.dispose);
        container2.read(aiChatProvider);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(
          container2
              .read(aiChatProvider)
              .conversations
              .any((c) => c.id == savedChatId),
          isTrue,
        );
      },
    );

    test(
      'Model-not-loaded shows honest notice in both modes without faking AI replies',
      () async {
        final runtime = RecordingAiRuntime(loaded: false);
        final repo = LocalConversationRepository();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Hello Aria');
        await container
            .read(aiChatProvider.notifier)
            .sendMessage('Hello Assistant');

        expect(runtime.recordedPrompts, isEmpty);
        expect(
          container.read(companionChatProvider).messages.last.text,
          contains('not loaded in memory'),
        );
        expect(
          container.read(aiChatProvider).messages.last.text,
          contains('not loaded in memory'),
        );
      },
    );

    test('Streaming and cancellation work reliably in both modes', () async {
      final runtime = RecordingAiRuntime(loaded: true);
      final repo = LocalConversationRepository();

      final container = ProviderContainer(
        overrides: [
          aiRuntimeServiceProvider.overrideWithValue(runtime),
          conversationRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      unawaited(
        container
            .read(companionChatProvider.notifier)
            .sendMessage('Stream test'),
      );
      await Future<void>.delayed(Duration.zero);

      expect(container.read(companionChatProvider).isGenerating, isTrue);
      runtime.activeStreamController!.add('Partial ');
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(companionChatProvider).messages.last.text,
        'Partial ',
      );

      container.read(companionChatProvider.notifier).cancelGeneration();
      expect(container.read(companionChatProvider).isGenerating, isFalse);
      await runtime.activeStreamController!.close();
    });
  });
}
