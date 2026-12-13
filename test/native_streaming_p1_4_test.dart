import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';

class _ControlledStreamRuntime implements AIRuntimeService {
  StreamController<String>? activeController;
  int streamCalls = 0;

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? get activeSessionKey => null;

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
  }) async => const AiResponse(text: '', latencyMs: 1, tokensGenerated: 0);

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
    streamCalls++;
    activeController = StreamController<String>();
    return activeController!.stream;
  }
}

void main() {
  group('P1.4 native streaming consumption regressions', () {
    test('first token renders immediately, rapid coalesced chunks concatenate in order', () async {
      final runtime = _ControlledStreamRuntime();
      final container = ProviderContainer(
        overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);
      final sendFuture = notifier.sendMessage('Hello Aria');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final ctrl = runtime.activeController!;
      ctrl.add('Hi');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(
        container.read(companionChatProvider).messages.last.text,
        equals('Hi'),
      );

      // Simulate coalesced native chunks arriving rapidly
      ctrl.add(' there! How');
      ctrl.add(' are you doing');
      ctrl.add(' today?');
      await ctrl.close();
      await sendFuture;

      expect(
        container.read(companionChatProvider).messages.last.text,
        equals('Hi there! How are you doing today?'),
      );
    });

    test('native error propagation surfaces clean fallback and preserves partial text', () async {
      final runtime = _ControlledStreamRuntime();
      final container = ProviderContainer(
        overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);
      final sendFuture = notifier.sendMessage('Tell me something');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final ctrl = runtime.activeController!;
      ctrl.add('Partial ');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      ctrl.addError(StateError('INFERENCE_ERROR: simulated failure'));
      await ctrl.close();
      await sendFuture;

      final lastText = container.read(companionChatProvider).messages.last.text;
      expect(lastText, contains('Partial '));
      expect(lastText, contains('Inference interrupted'));
      expect(container.read(companionChatProvider).isGenerating, isFalse);
    });

    test('empty response stream completes cleanly without crashing', () async {
      final runtime = _ControlledStreamRuntime();
      final container = ProviderContainer(
        overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);
      final sendFuture = notifier.sendMessage('Hi');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      await runtime.activeController!.close();
      await sendFuture;

      expect(container.read(companionChatProvider).isGenerating, isFalse);
    });

    test('conversation switching during streaming cancels old stream cleanly', () async {
      final runtime = _ControlledStreamRuntime();
      final container = ProviderContainer(
        overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);
      final firstConvId = container
          .read(companionChatProvider)
          .activeConversationId;

      final sendFuture = notifier.sendMessage('Stream 1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final ctrl1 = runtime.activeController!;
      ctrl1.add('First ');
      await Future<void>.delayed(const Duration(milliseconds: 5));

      // Switch to a brand new conversation mid-stream
      notifier.startNewChat();
      final secondConvId = container
          .read(companionChatProvider)
          .activeConversationId;
      expect(secondConvId, isNot(equals(firstConvId)));
      expect(container.read(companionChatProvider).isGenerating, isFalse);

      // Late token from old controller must not leak into new conversation
      ctrl1.add('leaked');
      await ctrl1.close();
      await sendFuture;

      expect(container.read(companionChatProvider).messages, isEmpty);
    });
  });
}
