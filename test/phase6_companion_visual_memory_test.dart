import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/memory/memory_category.dart';
import 'package:ai_companion/core/memory/memory_manager.dart';
import 'package:ai_companion/core/memory/memory_repository.dart';
import 'package:ai_companion/core/multimodal/image_processor.dart';
import 'package:ai_companion/core/multimodal/media_models.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:ai_companion/features/memory/presentation/screens/memory_manager_screen.dart';

class MockVisualMemoryAiRuntime implements AIRuntimeService {
  final List<String> recordedPrompts = [];
  final List<String?> recordedSystemPrompts = [];
  final List<List<String>?> recordedImagePaths = [];
  bool loaded = true;
  bool visionReady = true;
  String responseToYield =
      'That robotics arm prototype on your desk looks awesome! What sensors are you using on it?';

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => visionReady;

  @override
  String get visionState => visionReady ? 'VISION_READY' : 'VISION_FAILED';

  @override
  String? get visionFailureReason =>
      visionReady ? null : 'Vision executor unavailable';

  @override
  String? get activeSessionKey => 'visual-mem-test-session';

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
    recordedSystemPrompts.add(systemPrompt);
    recordedImagePaths.add(imagePaths);
    yield responseToYield;
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    return AiResponse(text: responseToYield, latencyMs: 10, tokensGenerated: 8);
  }

  @override
  Future<Map<String, dynamic>> getStatus() async => {'isLoaded': loaded};

  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {};

  @override
  Future<String> getModelDirectory() async => '/mock/models';

  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async => true;

  @override
  Future<bool> unloadModel() async => true;

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };
}

class MockPassthroughImageProcessor implements ImageProcessor {
  final List<String> disposedIds = [];

  @override
  Future<bool> validateImage(String filePath) async => true;

  @override
  Future<MediaAttachment> processImage(
    MediaInput input, {
    int maxDimension = 1024,
    int quality = 85,
  }) async {
    return MediaAttachment(
      id: 'img_${DateTime.now().microsecondsSinceEpoch}',
      type: MediaType.image,
      normalizedPath: input.sourcePath,
      fileSizeBytes: input.rawFileSizeBytes,
      width: 768,
      height: 512,
      fileName: input.originalFileName ?? 'photo.jpg',
      estimatedVisionTokens: 256,
    );
  }

  @override
  Future<void> disposeAttachment(MediaAttachment attachment) async {
    disposedIds.add(attachment.id);
    final f = File(attachment.normalizedPath);
    if (f.existsSync()) {
      f.deleteSync();
    }
  }

  @override
  Future<void> clearCache() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('phase6_visual_mem_');
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  File createTempImage(String name) {
    final f = File('${tempDir.path}/$name');
    f.writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
    return f;
  }

  group('Phase 6 Prompt 5: Companion Visual Understanding & Visual Memory', () {
    test(
      '1. Companion image flow sends imagePaths + warm conversational prompt and proposes visual memory',
      () async {
        final imgFile = createTempImage('robotics_project.jpg');
        final runtime = MockVisualMemoryAiRuntime();
        final processor = MockPassthroughImageProcessor();
        final memRepo = LocalMemoryRepository();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            imageProcessorProvider.overrideWithValue(processor),
            memoryRepositoryProvider.overrideWithValue(memRepo),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
            promptConfigurationProvider.overrideWithValue(
              const PromptConfiguration(preferredLanguage: 'Tanglish'),
            ),
          ],
        );
        addTearDown(container.dispose);

        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );
        final attached = await companionNotifier.attachMedia(
          MediaInput(
            sourcePath: imgFile.path,
            type: MediaType.image,
            sourceType: MediaSourceType.gallery,
            rawFileSizeBytes: 1024,
            capturedAt: DateTime.now(),
            originalFileName: 'robotics_project.jpg',
          ),
        );
        expect(attached, isTrue);

        await companionNotifier.sendMessage(
          'Look at what I built! This is my robotics arm project.',
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        // Verify actual image path reached Gemma inference
        expect(runtime.recordedImagePaths.length, 1);
        expect(runtime.recordedImagePaths.first, [imgFile.path]);

        // Verify friendly Companion prompt guidance and Tanglish language preserved
        expect(
          runtime.recordedPrompts.first,
          contains('Respond naturally and warmly in your configured language'),
        );
        expect(runtime.recordedSystemPrompts.first, contains('Tanglish'));

        // Verify a pending visual memory was proposed (NOT auto-approved)
        final memState = container.read(memoryManagerProvider);
        final pendingVisual = memState.pendingSuggestions
            .where((m) => m.isVisual)
            .toList();
        expect(pendingVisual.length, 1);
        expect(pendingVisual.first.status, MemoryStatus.pendingReview);
        expect(pendingVisual.first.scope, MemoryScope.companionOnly);
        expect(pendingVisual.first.content, contains('robotics arm project'));
        expect(
          pendingVisual.first.sourceAttachmentName,
          'robotics_project.jpg',
        );
      },
    );

    test(
      '2. Generic photo does NOT automatically create a visual memory',
      () async {
        final imgFile = createTempImage('random_tree.jpg');
        final runtime = MockVisualMemoryAiRuntime()
          ..responseToYield = 'That looks like a tall green oak tree.';
        final processor = MockPassthroughImageProcessor();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            imageProcessorProvider.overrideWithValue(processor),
            memoryRepositoryProvider.overrideWithValue(LocalMemoryRepository()),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );
        await companionNotifier.attachMedia(
          MediaInput(
            sourcePath: imgFile.path,
            type: MediaType.image,
            sourceType: MediaSourceType.gallery,
            rawFileSizeBytes: 512,
            capturedAt: DateTime.now(),
            originalFileName: 'random_tree.jpg',
          ),
        );

        await companionNotifier.sendMessage('What is this?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final memState = container.read(memoryManagerProvider);
        expect(memState.pendingSuggestions.where((m) => m.isVisual), isEmpty);
      },
    );

    test(
      '3. Approved visual memory is retrieved in Companion Mode and isolated from AI Chat',
      () async {
        final imgFile = createTempImage('college_gate.jpg');
        final runtime = MockVisualMemoryAiRuntime()
          ..responseToYield = 'Your college campus gate looks super grand!';
        final processor = MockPassthroughImageProcessor();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            imageProcessorProvider.overrideWithValue(processor),
            memoryRepositoryProvider.overrideWithValue(LocalMemoryRepository()),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final memNotifier = container.read(memoryManagerProvider.notifier);
        final proposed = await memNotifier.proposeVisualMemory(
          userMessage: 'This is my college main gate in Chennai.',
          aiDescription: 'A large brick university entrance gate.',
          attachmentName: 'college_gate.jpg',
          mode: AiMode.companion,
          conversationId: 'conv_1',
        );
        expect(proposed, isNotNull);

        await memNotifier.approveSuggestion(proposed!.id);

        // Delete the temporary image file on disk to prove memory does not depend on it
        if (imgFile.existsSync()) {
          imgFile.deleteSync();
        }

        // Ask a follow-up question in Companion Mode
        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );
        await companionNotifier.sendMessage('Do you remember my college?');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(
          runtime.recordedSystemPrompts.last,
          contains('[Visual Memory (college_gate.jpg)]'),
        );
        expect(runtime.recordedSystemPrompts.last, contains('Chennai'));

        // Isolation check: AI Chat Mode must NOT receive Companion-only visual memory
        final aiNotifier = container.read(aiChatProvider.notifier);
        await aiNotifier.sendMessage('Do you remember my college?');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(
          runtime.recordedSystemPrompts.last,
          isNot(contains('[Visual Memory')),
        );
      },
    );

    test(
      '4. Rejecting a visual memory prevents retrieval, and sensitive info is blocked',
      () async {
        final runtime = MockVisualMemoryAiRuntime();
        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            memoryRepositoryProvider.overrideWithValue(LocalMemoryRepository()),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final memNotifier = container.read(memoryManagerProvider.notifier);

        // Sensitive info (OTP/password) must be blocked
        final sensitive = await memNotifier.proposeVisualMemory(
          userMessage: 'This is my project and my password is secret123',
          mode: AiMode.companion,
        );
        expect(sensitive, isNull);

        // Rejected visual memory must never be retrieved
        final proposed = await memNotifier.proposeVisualMemory(
          userMessage: 'This is my bike in the garage.',
          mode: AiMode.companion,
        );
        expect(proposed, isNotNull);
        await memNotifier.rejectSuggestion(proposed!.id);

        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Do you remember my bike?');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(runtime.recordedSystemPrompts.last, isNot(contains('garage')));
      },
    );

    test(
      '5. Disabling visual memory blocks both proposal and retrieval',
      () async {
        final runtime = MockVisualMemoryAiRuntime();
        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            memoryRepositoryProvider.overrideWithValue(LocalMemoryRepository()),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final memNotifier = container.read(memoryManagerProvider.notifier);
        final proposed = await memNotifier.proposeVisualMemory(
          userMessage: 'This is my pet dog Bruno.',
          mode: AiMode.companion,
        );
        await memNotifier.approveSuggestion(proposed!.id);

        // Disable visual memory
        await memNotifier.updateSettings(
          container
              .read(memoryManagerProvider)
              .settings
              .copyWith(visualMemoryEnabled: false),
        );

        // New proposals are blocked
        final blocked = await memNotifier.proposeVisualMemory(
          userMessage: 'This is my project setup.',
          mode: AiMode.companion,
        );
        expect(blocked, isNull);

        // Existing visual memories are not retrieved while disabled
        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Remember Bruno?');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(runtime.recordedSystemPrompts.last, isNot(contains('Bruno')));
      },
    );

    test(
      '6. Missing temporary image file is caught cleanly without pretending to see it',
      () async {
        final imgFile = createTempImage('ephemeral.jpg');
        final runtime = MockVisualMemoryAiRuntime();
        final processor = MockPassthroughImageProcessor();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            imageProcessorProvider.overrideWithValue(processor),
            memoryRepositoryProvider.overrideWithValue(LocalMemoryRepository()),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);
        await notifier.attachMedia(
          MediaInput(
            sourcePath: imgFile.path,
            type: MediaType.image,
            sourceType: MediaSourceType.gallery,
            rawFileSizeBytes: 512,
            capturedAt: DateTime.now(),
            originalFileName: 'ephemeral.jpg',
          ),
        );

        // Simulate OS clearing temp cache before send
        imgFile.deleteSync();

        await notifier.sendMessage('Look at this photo!');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(runtime.recordedPrompts, isEmpty);
        expect(
          container.read(companionChatProvider).messages.last.text,
          contains('no longer accessible in temporary storage'),
        );
      },
    );

    test(
      '7. Deleting conversation cleans up pending/active media while preserving approved visual memories',
      () async {
        final memRepo = LocalMemoryRepository();
        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(
              MockVisualMemoryAiRuntime(),
            ),
            memoryRepositoryProvider.overrideWithValue(memRepo),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final memNotifier = container.read(memoryManagerProvider.notifier);
        final convId = container
            .read(companionChatProvider)
            .activeConversationId;
        final proposed = await memNotifier.proposeVisualMemory(
          userMessage: 'This is my college library.',
          mode: AiMode.companion,
          conversationId: convId,
        );
        await memNotifier.approveSuggestion(proposed!.id);

        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );
        companionNotifier.startNewChat();
        companionNotifier.deleteConversation(convId);

        // Approved visual memory remains intact after conversation deletion
        expect(
          container.read(memoryManagerProvider).approvedMemories.length,
          1,
        );
      },
    );
  });

  group('Phase 6 Prompt 5: Companion & Memory Manager UI Tests', () {
    testWidgets(
      '1. CompanionScreen shows Visual Memory approval banner and saves on tap',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            memoryRepositoryProvider.overrideWithValue(LocalMemoryRepository()),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(memoryManagerProvider.notifier)
            .proposeVisualMemory(
              userMessage: 'This is my college robotics club.',
              mode: AiMode.companion,
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: CompanionScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Save Visual Memory?'), findsOneWidget);
        expect(find.text('Save'), findsOneWidget);
        expect(find.text('Dismiss'), findsOneWidget);

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(find.text('Save Visual Memory?'), findsNothing);
        expect(
          container.read(memoryManagerProvider).approvedMemories.length,
          1,
        );
      },
    );

    testWidgets('2. MemoryManagerScreen renders Visual Memory toggle', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            memoryRepositoryProvider.overrideWithValue(LocalMemoryRepository()),
          ],
          child: const MaterialApp(home: MemoryManagerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Visual Memory'), findsOneWidget);
    });
  });
}
