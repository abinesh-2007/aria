import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';

class _RecordingStreamRuntime implements AIRuntimeService {
  final List<String> recordedPrompts = [];
  final List<String?> recordedSessionKeys = [];
  final List<String?> recordedSystemPrompts = [];
  bool shouldErrorNext = false;
  List<String> chunksToEmit = ['Vanakkam ', 'da! ', 'Naan ', 'ready.'];

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? get activeSessionKey =>
      recordedSessionKeys.isNotEmpty ? recordedSessionKeys.last : null;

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
      text: chunksToEmit.join(),
      latencyMs: 5,
      tokensGenerated: chunksToEmit.length,
    );
  }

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
    recordedPrompts.add(prompt);
    recordedSessionKeys.add(sessionKey);
    recordedSystemPrompts.add(systemPrompt);
    if (shouldErrorNext) {
      shouldErrorNext = false;
      throw StateError('Simulated inference error');
    }
    for (final c in chunksToEmit) {
      yield c;
    }
  }
}

void main() {
  group('ARIA Phase A Prompt 1: Inference Performance & Session Reuse Tests', () {
    test(
      '1. Reuses stable sessionKey across turns and skips duplicate Recent conversation history on warm turns',
      () async {
        final runtime = _RecordingStreamRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);

        // Turn 1 (Cold native session): includes initial greeting history if present
        await notifier.sendMessage('Enna panra da?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedSessionKeys.length, 1);
        final key1 = runtime.recordedSessionKeys[0];
        expect(key1, startsWith('companion:'));

        // Turn 2 (Warm native session): same sessionKey, no redundant Recent conversation block
        await notifier.sendMessage('Innaiku college poitiya?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedSessionKeys.length, 2);
        final key2 = runtime.recordedSessionKeys[1];
        expect(key2, equals(key1));
        expect(
          runtime.recordedPrompts[1],
          isNot(contains('Recent conversation:')),
        );
        expect(
          runtime.recordedPrompts[1],
          contains('User: Innaiku college poitiya?'),
        );
      },
    );

    test(
      '2. Starting a new chat or clearing conversation creates/resets native session and re-hydrates when needed',
      () async {
        final runtime = _RecordingStreamRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);

        await notifier.sendMessage('Hi Aria!');
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final firstChatKey = runtime.recordedSessionKeys.last;

        // Start new chat -> different conversationId -> different sessionKey
        notifier.startNewChat();
        await notifier.sendMessage('Vanakkam');
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final secondChatKey = runtime.recordedSessionKeys.last;

        expect(secondChatKey, isNot(equals(firstChatKey)));
        expect(secondChatKey, startsWith('companion:'));
      },
    );

    test(
      '3. Error recovery resets primed native session so next turn safely re-hydrates history',
      () async {
        final runtime = _RecordingStreamRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);

        // Turn 1 succeeds -> primes session
        await notifier.sendMessage('Enna panra?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        // Turn 2 errors -> resets primed session state
        runtime.shouldErrorNext = true;
        await notifier.sendMessage('Tell me a joke');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        // Turn 3 -> re-hydrates Recent conversation:
        await notifier.sendMessage('Try again');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedPrompts.last, contains('Recent conversation:'));
      },
    );

    test(
      '4. Companion Mode and AI Chat Mode maintain strictly isolated sessionKeys',
      () async {
        final runtime = _RecordingStreamRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Enna panra?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        await container
            .read(aiChatProvider.notifier)
            .sendMessage('Explain pointers in C.');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.recordedSessionKeys[0], startsWith('companion:'));
        expect(runtime.recordedSessionKeys[1], startsWith('ai_chat:'));
        expect(
          runtime.recordedSessionKeys[0],
          isNot(equals(runtime.recordedSessionKeys[1])),
        );
      },
    );

    test(
      '5. Immediate first-token + throttled streaming delivers complete text without drops or duplicates',
      () async {
        final runtime = _RecordingStreamRuntime()
          ..chunksToEmit = List.generate(30, (i) => 'tok$i ');
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);
        await notifier.sendMessage('Stream test');
        // Wait beyond the 48ms coalescing window so onDone flushes completely
        await Future<void>.delayed(const Duration(milliseconds: 100));

        final lastMsg = container.read(companionChatProvider).messages.last;
        final expected = List.generate(30, (i) => 'tok$i ').join();
        expect(lastMsg.text, equals(expected));
      },
    );

    test(
      '6. Streamlined system prompts stay compact (< 1700 tokens) across all 5 languages',
      () {
        const detector = LanguageStyleDetector();
        const promptManager = AiPromptManager();
        const config = PromptConfiguration(
          companionName: 'Aria',
          companionPersonality: CompanionPersonality.cheerful,
          userName: 'Alex',
        );

        final inputs = [
          'Hi',
          'Enna panra da?',
          'எனக்குத் தமிழில் திருக்குறள் சொல்லு.',
          'मुझे एक कहानी सुनाओ।',
          'Aaj college gaya tha?',
        ];

        for (final input in inputs) {
          final style = detector.detectStyle(input);
          final sysPrompt = promptManager.getSystemPrompt(
            mode: AiMode.companion,
            config: config,
            detectedStyle: style,
          );
          final estTokens = ContextBudgetManager.estimateTokens(sysPrompt);
          expect(
            estTokens,
            lessThan(1700),
            reason: 'System prompt for "$input" exceeded compact token target',
          );
        }
      },
    );
  });
}
