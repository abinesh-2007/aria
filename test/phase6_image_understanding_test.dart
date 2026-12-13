import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/multimodal/image_processor.dart';
import 'package:ai_companion/core/multimodal/media_models.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/core/services/gemma_engine.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_attachment_preview.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';

/// Test implementation of AIRuntimeService recording calls
class MockMultimodalAiRuntime implements AIRuntimeService {
  final List<String> recordedPrompts = [];
  final List<List<String>?> recordedImagePaths = [];
  bool loaded = true;
  bool visionReady = true;
  String currentVisionState = 'ready';
  String? currentVisionFailureReason;

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => visionReady;

  @override
  String get visionState => currentVisionState;

  @override
  String? get visionFailureReason => currentVisionFailureReason;

  @override
  String? get activeSessionKey => 'test-session';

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
    recordedImagePaths.add(imagePaths);
    yield 'Image ';
    yield 'analysis ';
    yield 'response.';
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    recordedPrompts.add(prompt);
    recordedImagePaths.add(imagePaths);
    return const AiResponse(
      text: 'Mock response',
      latencyMs: 20,
      tokensGenerated: 2,
    );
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
  }) async {
    loaded = true;
    return true;
  }

  @override
  Future<bool> unloadModel() async {
    loaded = false;
    return true;
  }

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDir;
  late Directory cacheDir;
  late DefaultImageProcessor processor;

  setUp(() async {
    testDir = await Directory.systemTemp.createTemp('multimodal_test_');
    cacheDir = Directory('${testDir.path}/cache');
    await cacheDir.create();
    processor = DefaultImageProcessor(overrideCacheDir: cacheDir);
  });

  tearDown(() async {
    if (await testDir.exists()) {
      await testDir.delete(recursive: true);
    }
  });

  File createTestImageFile(String name, int width, int height) {
    final image = img.Image(width: width, height: height);
    // Draw some pixels
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        image.setPixelRgba(
          x,
          y,
          (x * 255 / width).round(),
          (y * 255 / height).round(),
          100,
          255,
        );
      }
    }
    final jpg = img.encodeJpg(image);
    final file = File('${testDir.path}/$name.jpg');
    file.writeAsBytesSync(jpg);
    return file;
  }

  group('Phase 6: Image Understanding & Processing Tests', () {
    test(
      '1. Image validation accepts valid images and rejects invalid/missing files',
      () async {
        final validFile = createTestImageFile('valid_test', 400, 300);
        expect(await processor.validateImage(validFile.path), isTrue);

        expect(
          await processor.validateImage('${testDir.path}/missing.jpg'),
          isFalse,
        );

        final emptyFile = File('${testDir.path}/empty.jpg');
        await emptyFile.writeAsBytes([]);
        expect(await processor.validateImage(emptyFile.path), isFalse);

        final txtFile = File('${testDir.path}/test.txt');
        await txtFile.writeAsString('not an image');
        expect(await processor.validateImage(txtFile.path), isFalse);
      },
    );

    test(
      '2. Image resizing downscales large images to maxDimension preserving aspect ratio',
      () async {
        // 1600x1200 landscape image (4:3 ratio)
        final largeFile = createTestImageFile('large_1600x1200', 1600, 1200);

        final input = MediaInput(
          sourcePath: largeFile.path,
          type: MediaType.image,
          sourceType: MediaSourceType.gallery,
          rawFileSizeBytes: largeFile.lengthSync(),
          capturedAt: DateTime.now(),
        );

        final processed = await processor.processImage(
          input,
          maxDimension: 768,
          quality: 85,
        );

        expect(processed.width, equals(768));
        expect(processed.height, equals(576)); // 768 * (1200 / 1600) = 576
        expect(processed.fileSizeBytes, greaterThan(0));
        expect(File(processed.normalizedPath).existsSync(), isTrue);
        expect(processed.estimatedVisionTokens, greaterThanOrEqualTo(256));
      },
    );

    test(
      '3. Invalid or corrupted image handling throws FormatException cleanly',
      () async {
        final corruptFile = File('${testDir.path}/corrupt.jpg');
        await corruptFile.writeAsBytes([
          0xFF,
          0xD8,
          0x00,
          0x12,
          0x34,
        ]); // Malformed header

        final input = MediaInput(
          sourcePath: corruptFile.path,
          type: MediaType.image,
          sourceType: MediaSourceType.camera,
          rawFileSizeBytes: 5,
          capturedAt: DateTime.now(),
        );

        expect(
          () => processor.processImage(input),
          throwsA(isA<FormatException>()),
        );
      },
    );

    test(
      '4. Temporary media cleanup deletes normalized files and clears cache folder',
      () async {
        final file1 = createTestImageFile('test_clean_1', 300, 300);
        final file2 = createTestImageFile('test_clean_2', 300, 300);

        final input1 = MediaInput(
          sourcePath: file1.path,
          type: MediaType.image,
          sourceType: MediaSourceType.gallery,
          rawFileSizeBytes: file1.lengthSync(),
          capturedAt: DateTime.now(),
        );
        final input2 = MediaInput(
          sourcePath: file2.path,
          type: MediaType.image,
          sourceType: MediaSourceType.camera,
          rawFileSizeBytes: file2.lengthSync(),
          capturedAt: DateTime.now(),
        );

        final att1 = await processor.processImage(input1);
        final att2 = await processor.processImage(input2);

        expect(File(att1.normalizedPath).existsSync(), isTrue);
        expect(File(att2.normalizedPath).existsSync(), isTrue);

        // Dispose single attachment
        await processor.disposeAttachment(att1);
        expect(File(att1.normalizedPath).existsSync(), isFalse);
        expect(File(att2.normalizedPath).existsSync(), isTrue);

        // Clear entire cache
        await processor.clearCache();
        expect(File(att2.normalizedPath).existsSync(), isFalse);
      },
    );

    test(
      '5. MediaAttachment JSON serialization and vision token estimation',
      () {
        const attachment = MediaAttachment(
          id: 'att_123',
          type: MediaType.image,
          normalizedPath: '/cache/img_123.jpg',
          fileSizeBytes: 102400,
          width: 768,
          height: 576,
          estimatedVisionTokens: 384,
        );

        final json = attachment.toJson();
        final restored = MediaAttachment.fromJson(json);

        expect(restored.id, equals('att_123'));
        expect(restored.type, equals(MediaType.image));
        expect(restored.normalizedPath, equals('/cache/img_123.jpg'));
        expect(restored.fileSizeBytes, equals(102400));
        expect(restored.width, equals(768));
        expect(restored.height, equals(576));
        expect(restored.estimatedVisionTokens, equals(384));
      },
    );

    test(
      '6. Mode limits: Companion Mode allows 1 image; AI Chat Mode allows up to 3 images',
      () async {
        final mockRuntime = MockMultimodalAiRuntime();
        final container = ProviderContainer(
          overrides: [
            imageProcessorProvider.overrideWithValue(processor),
            aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );
        final aiChatNotifier = container.read(aiChatProvider.notifier);

        final f1 = createTestImageFile('img1', 200, 200);
        final f2 = createTestImageFile('img2', 200, 200);
        final f3 = createTestImageFile('img3', 200, 200);
        final f4 = createTestImageFile('img4', 200, 200);

        final in1 = MediaInput(
          sourcePath: f1.path,
          type: MediaType.image,
          sourceType: MediaSourceType.camera,
          rawFileSizeBytes: f1.lengthSync(),
          capturedAt: DateTime.now(),
        );
        final in2 = MediaInput(
          sourcePath: f2.path,
          type: MediaType.image,
          sourceType: MediaSourceType.gallery,
          rawFileSizeBytes: f2.lengthSync(),
          capturedAt: DateTime.now(),
        );
        final in3 = MediaInput(
          sourcePath: f3.path,
          type: MediaType.image,
          sourceType: MediaSourceType.gallery,
          rawFileSizeBytes: f3.lengthSync(),
          capturedAt: DateTime.now(),
        );
        final in4 = MediaInput(
          sourcePath: f4.path,
          type: MediaType.image,
          sourceType: MediaSourceType.gallery,
          rawFileSizeBytes: f4.lengthSync(),
          capturedAt: DateTime.now(),
        );

        // Companion Mode: attaching second replaces the first (limit 1)
        await companionNotifier.attachMedia(in1);
        expect(
          container.read(companionChatProvider).pendingAttachments.length,
          equals(1),
        );
        await companionNotifier.attachMedia(in2);
        expect(
          container.read(companionChatProvider).pendingAttachments.length,
          equals(1),
        );

        // AI Chat Mode: allows up to 3
        expect(await aiChatNotifier.attachMedia(in1), isTrue);
        expect(await aiChatNotifier.attachMedia(in2), isTrue);
        expect(await aiChatNotifier.attachMedia(in3), isTrue);
        expect(
          container.read(aiChatProvider).pendingAttachments.length,
          equals(3),
        );

        // 4th attachment should be rejected
        final fourthResult = await aiChatNotifier.attachMedia(in4);
        expect(fourthResult, isFalse);
        expect(
          container.read(aiChatProvider).pendingAttachments.length,
          equals(3),
        );
        expect(
          container.read(aiChatProvider).attachmentError,
          contains('Maximum of 3'),
        );
      },
    );

    test(
      '7. Message sending associates attachments and forwards image paths to runtime',
      () async {
        final mockRuntime = MockMultimodalAiRuntime();
        final container = ProviderContainer(
          overrides: [
            imageProcessorProvider.overrideWithValue(processor),
            aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final aiChatNotifier = container.read(aiChatProvider.notifier);
        final f1 = createTestImageFile('diagram', 400, 300);
        final input = MediaInput(
          sourcePath: f1.path,
          type: MediaType.image,
          sourceType: MediaSourceType.gallery,
          rawFileSizeBytes: f1.lengthSync(),
          capturedAt: DateTime.now(),
        );

        await aiChatNotifier.attachMedia(input);
        expect(
          container.read(aiChatProvider).pendingAttachments.length,
          equals(1),
        );

        // Send query with image
        await aiChatNotifier.sendMessage('Explain this diagram');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // Composer attachments cleared
        expect(container.read(aiChatProvider).pendingAttachments, isEmpty);

        // Sent message has attachment recorded
        final messages = container.read(aiChatProvider).messages;
        expect(messages.length, greaterThanOrEqualTo(2));
        final userMessage = messages.firstWhere(
          (m) => m.sender == ChatSender.user,
        );
        expect(userMessage.hasAttachments, isTrue);
        expect(userMessage.allAttachmentPaths.length, equals(1));

        // Runtime received imagePaths
        expect(mockRuntime.recordedImagePaths.isNotEmpty, isTrue);
        expect(mockRuntime.recordedImagePaths.first?.length, equals(1));
      },
    );

    test(
      '8. Separate Companion and AI Chat histories with attachments',
      () async {
        final mockRuntime = MockMultimodalAiRuntime();
        final container = ProviderContainer(
          overrides: [
            imageProcessorProvider.overrideWithValue(processor),
            aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );

        final f1 = createTestImageFile('pet_photo', 200, 200);
        final input = MediaInput(
          sourcePath: f1.path,
          type: MediaType.image,
          sourceType: MediaSourceType.camera,
          rawFileSizeBytes: f1.lengthSync(),
          capturedAt: DateTime.now(),
        );

        await companionNotifier.attachMedia(input);
        await companionNotifier.sendMessage('Look at my cute dog!');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final companionMessages = container
            .read(companionChatProvider)
            .messages;
        final aiChatMessages = container.read(aiChatProvider).messages;

        // Companion message recorded with image
        expect(
          companionMessages.any((m) => m.text == 'Look at my cute dog!'),
          isTrue,
        );

        // AI Chat history is completely isolated and does not contain companion's message or image
        expect(
          aiChatMessages.any((m) => m.text == 'Look at my cute dog!'),
          isFalse,
        );
      },
    );
  });

  group('Phase 6: Multimodal UI Widget Tests', () {
    testWidgets(
      '9. AppAttachmentPreview renders pending thumbnails, size, and remove button',
      (tester) async {
        final testFile = createTestImageFile('preview_ui_test', 200, 200);
        final attachment = MediaAttachment(
          id: 'test_preview_1',
          type: MediaType.image,
          normalizedPath: testFile.path,
          fileSizeBytes: testFile.lengthSync(),
          width: 200,
          height: 200,
          estimatedVisionTokens: 256,
        );

        String? removedId;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppAttachmentPreview(
                attachments: [attachment],
                isProcessing: false,
                onRemove: (id) => removedId = id,
              ),
            ),
          ),
        );

        expect(find.byType(Image), findsOneWidget);
        expect(
          find.text('${(testFile.lengthSync() / 1024).round()} KB'),
          findsOneWidget,
        );

        // Tap remove button
        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();

        expect(removedId, equals('test_preview_1'));
      },
    );

    testWidgets('10. AppChatBubble renders attached image from ChatMessage', (
      tester,
    ) async {
      final testFile = createTestImageFile('bubble_img_test', 300, 200);
      final message = ChatMessage(
        id: 'msg_bubble_1',
        text: 'What is this diagram?',
        sender: ChatSender.user,
        timestamp: DateTime.now(),
        attachmentPath: testFile.path,
        attachmentPaths: [testFile.path],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AppChatBubble(message: message)),
        ),
      );

      expect(find.text('What is this diagram?'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    test(
      '11. Text chat works smoothly even when vision initialization has failed',
      () async {
        final mockRuntime = MockMultimodalAiRuntime()
          ..loaded = true
          ..visionReady = false
          ..currentVisionState = 'failed'
          ..currentVisionFailureReason =
              'Vision executor should not be null, please TryLoadingVisionExecutor() first';

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);
        await notifier.sendMessage('Hello Aria, how are you?');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final state = container.read(companionChatProvider);
        expect(
          state.messages.any(
            (m) => m.text.contains('Image analysis response.'),
          ),
          isTrue,
        );
        expect(mockRuntime.recordedPrompts.length, equals(1));
        expect(mockRuntime.recordedImagePaths.first, isNull);
      },
    );

    test(
      '12. Image submission is blocked with user-facing message when vision is unavailable',
      () async {
        final mockRuntime = MockMultimodalAiRuntime()
          ..loaded = true
          ..visionReady = false
          ..currentVisionState = 'failed'
          ..currentVisionFailureReason =
              'Vision executor should not be null, please TryLoadingVisionExecutor() first';

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final testFile = createTestImageFile('vision_fail_img', 200, 200);
        final notifier = container.read(companionChatProvider.notifier);
        await notifier.sendMessage(
          'What is in this image?',
          explicitImagePaths: [testFile.path],
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final state = container.read(companionChatProvider);
        expect(
          state.messages.any(
            (m) =>
                m.text.contains(
                  'Vision understanding is currently unavailable',
                ) &&
                m.text.contains('Vision executor should not be null'),
          ),
          isTrue,
        );
        expect(mockRuntime.recordedPrompts.isEmpty, isTrue);
      },
    );

    test(
      '13. GemmaEngine vision state transitions uninitialized -> initializing -> ready / failed',
      () async {
        final engine = GemmaEngine();
        expect(engine.isVisionReady, isFalse);
        expect(engine.visionState, equals('uninitialized'));
        expect(engine.visionFailureReason, isNull);

        final loaded = await engine.initializeModel(
          modelPath: '/mock/path/gemma-4-E2B-it.litertlm',
        );
        expect(loaded, isTrue);
        expect(engine.isModelLoaded, isTrue);
        expect(engine.isVisionReady, isTrue);
        expect(engine.visionState, equals('ready'));

        await engine.unloadModel();
        expect(engine.isModelLoaded, isFalse);
        expect(engine.isVisionReady, isFalse);
        expect(engine.visionState, equals('uninitialized'));
      },
    );

    test(
      '14. Attaching media when vision is not ready warns user in preview strip',
      () async {
        final mockRuntime = MockMultimodalAiRuntime()
          ..loaded = true
          ..visionReady = false
          ..currentVisionState = 'failed'
          ..currentVisionFailureReason = 'Vision backend not initialized';

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
            imageProcessorProvider.overrideWithValue(processor),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final testFile = createTestImageFile('warn_img_test', 200, 200);
        final notifier = container.read(companionChatProvider.notifier);
        final success = await notifier.attachMedia(
          MediaInput(
            sourcePath: testFile.path,
            type: MediaType.image,
            sourceType: MediaSourceType.gallery,
            rawFileSizeBytes: testFile.lengthSync(),
            capturedAt: DateTime.now(),
          ),
        );
        expect(success, isTrue);

        final state = container.read(companionChatProvider);
        expect(state.pendingAttachments.length, equals(1));
        expect(state.attachmentError, contains('Vision executor is not ready'));
      },
    );
  });
}
