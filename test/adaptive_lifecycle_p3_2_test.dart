import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/native_session_tracker.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';

class _LifecycleFakeRuntime implements AIRuntimeService {
  bool loaded = true;
  bool failNextLoad = false;
  String policyState = 'BALANCED';
  String? lastPolicyUnloadReason;
  int initializeCalls = 0;
  String? _activeKey;
  String? _activeInstruction;
  final List<bool> reusedFlags = [];
  final List<String> prompts = [];

  @override
  bool get isModelLoaded => loaded;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? get activeSessionKey => _activeKey;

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
  }) async {
    initializeCalls++;
    if (failNextLoad) {
      failNextLoad = false;
      loaded = false;
      return false;
    }
    loaded = true;
    lastPolicyUnloadReason = null;
    return true;
  }

  @override
  Future<bool> unloadModel() async {
    loaded = false;
    _activeKey = null;
    _activeInstruction = null;
    return true;
  }

  void simulateBackgroundNativeUnload({String reason = 'background_low_available_ram_800mb'}) {
    loaded = false;
    lastPolicyUnloadReason = reason;
    _activeKey = null;
    _activeInstruction = null;
  }

  @override
  Future<Map<String, dynamic>> getStatus() async => {
    'isLoaded': loaded,
    'policyState': policyState,
    if (lastPolicyUnloadReason != null)
      'lastPolicyUnloadReason': lastPolicyUnloadReason,
  };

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
        _activeKey == targetKey && _activeInstruction == targetInstr;
    _activeKey = targetKey;
    _activeInstruction = targetInstr;
    reusedFlags.add(reused);
    prompts.add(prompt);
    yield 'Hello ';
    yield 'there.';
  }
}

void main() {
  group('P3.2 Dart/Native lifecycle state synchronization', () {
    test(
      'syncRuntimeLifecycleOnResume preserves warm session when model stays loaded',
      () async {
        final runtime = _LifecycleFakeRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final chat = container.read(companionChatProvider.notifier);
        await chat.sendMessage('Hey Aria');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(runtime.reusedFlags, [false]);

        final stillLoaded = await chat.syncRuntimeLifecycleOnResume();
        expect(stillLoaded, isTrue);

        await chat.sendMessage('How are you?');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(runtime.reusedFlags, [false, true]);
        expect(runtime.prompts.last, isNot(contains('Recent conversation:')));
      },
    );

    test(
      'syncRuntimeLifecycleOnResume resets session tracker when native unloaded in background',
      () async {
        final runtime = _LifecycleFakeRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final chat = container.read(companionChatProvider.notifier);
        final tracker = container.read(nativeSessionTrackerProvider);

        await chat.sendMessage('My favorite color is blue');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(tracker.activeSessionKey, isNotNull);

        // Simulate native background policy unloading Gemma
        runtime.simulateBackgroundNativeUnload();
        final stillLoaded = await chat.syncRuntimeLifecycleOnResume();
        expect(stillLoaded, isFalse);
        expect(tracker.activeSessionKey, isNull);

        // Reload Gemma and send next message -> must replay cold history cleanly
        await runtime.initializeModel(modelPath: '/tmp/gemma.litertlm');
        await chat.sendMessage('What did I just say?');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(runtime.reusedFlags.last, isFalse);
        expect(runtime.prompts.last, contains('Recent conversation:'));
        expect(runtime.prompts.last, contains('My favorite color is blue'));
      },
    );

    test(
      'ModelManagerController.syncLoadedStateFromRuntime clears stale loaded state',
      () async {
        final runtime = _LifecycleFakeRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final controller = container.read(modelManagerProvider.notifier);
        final firstId = controller.state.models.first.id;
        controller.state = controller.state.copyWith(
          models: controller.state.models
              .map((m) => m.copyWith(isLoaded: m.id == firstId))
              .toList(),
        );
        expect(controller.state.models.any((m) => m.isLoaded), isTrue);

        runtime.simulateBackgroundNativeUnload();
        await controller.syncLoadedStateFromRuntime();
        expect(controller.state.models.any((m) => m.isLoaded), isFalse);
        expect(
          controller.state.readinessStatus,
          ModelReadinessStatus.unloadedByPolicy,
        );
      },
    );

    test(
      'P3.3 ModelReadinessStatus, safe auto-load guard, and failure recovery',
      () async {
        final runtime = _LifecycleFakeRuntime();
        runtime.loaded = false;
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final controller = container.read(modelManagerProvider.notifier);
        final firstId = controller.state.models.first.id;
        controller.state = controller.state.copyWith(
          models: controller.state.models
              .map((m) => m.copyWith(isDownloaded: m.id == firstId, isLoaded: false))
              .toList(),
        );
        expect(controller.state.readinessStatus, ModelReadinessStatus.unavailable);

        // Constrained policy must skip auto-load
        runtime.policyState = 'RESOURCE_CONSTRAINED';
        final skipped = await controller.ensureModelLoadedForConversation();
        expect(skipped, isFalse);
        expect(runtime.initializeCalls, 0);

        // Load failure sets loadFailed cleanly, and retry recovers to ready
        runtime.policyState = 'BALANCED';
        runtime.failNextLoad = true;
        final failed = await controller.loadModel(firstId);
        expect(failed, isFalse);
        expect(controller.state.readinessStatus, ModelReadinessStatus.loadFailed);

        final recovered = await controller.loadModel(firstId);
        expect(recovered, isTrue);
        expect(controller.state.readinessStatus, ModelReadinessStatus.ready);
      },
    );
  });
}
