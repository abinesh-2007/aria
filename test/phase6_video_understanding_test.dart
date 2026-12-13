import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/multimodal/media_models.dart';
import 'package:ai_companion/core/multimodal/video_processing_service.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_attachment_preview.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';

/// Mock platform bridge for testing video validation, extraction, cancellation, and cleanup.
class MockVideoPlatformBridge implements VideoPlatformBridge {
  bool shouldThrowCorrupted = false;
  bool shouldThrowCancelled = false;
  bool shouldThrowInsufficientStorage = false;
  bool cancelCalled = false;
  bool cleanupCalled = false;
  List<String> cleanedFramePaths = [];
  int durationMsToReturn = 45000;
  List<Map<String, dynamic>>? customFrames;
  final Directory tempDir;

  MockVideoPlatformBridge(this.tempDir);

  @override
  Future<Map<String, dynamic>?> pickVideoFile() async => null;

  @override
  Future<Map<String, dynamic>> extractVideoMetadataAndKeyframes({
    required String videoPath,
    required int maxDurationSeconds,
    required int maxFrames,
    required int maxDimensionPx,
  }) async {
    if (shouldThrowCancelled) {
      throw PlatformException(
        code: 'CANCELLED',
        message: 'Video processing was cancelled.',
      );
    }
    if (shouldThrowCorrupted) {
      throw PlatformException(
        code: 'CORRUPTED_VIDEO',
        message: 'Corrupted video stream.',
      );
    }
    if (shouldThrowInsufficientStorage) {
      throw PlatformException(
        code: 'INSUFFICIENT_STORAGE',
        message: 'Not enough storage.',
      );
    }

    if (customFrames != null) {
      return {
        'durationMs': durationMsToReturn,
        'width': 1920,
        'height': 1080,
        'mimeType': 'video/mp4',
        'frames': customFrames,
      };
    }

    // Create dummy temporary JPEG frame files on disk
    final frames = <Map<String, dynamic>>[];
    final timestamps = [3000, 15000, 28000, 41000];
    final formatted = ['00:03', '00:15', '00:28', '00:41'];

    for (var i = 0; i < timestamps.length && i < maxFrames; i++) {
      final frameFile = File('${tempDir.path}/mock_frame_${i + 1}.jpg');
      frameFile.writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, i]);
      frames.add({
        'index': i + 1,
        'timestampMs': timestamps[i],
        'formattedTimestamp': formatted[i],
        'framePath': frameFile.path,
        'width': maxDimensionPx,
        'height': (maxDimensionPx * 9 / 16).round(),
        'fileSizeBytes': frameFile.lengthSync(),
      });
    }

    return {
      'durationMs': durationMsToReturn,
      'width': 1920,
      'height': 1080,
      'mimeType': 'video/mp4',
      'frames': frames,
    };
  }

  @override
  Future<void> cancelVideoProcessing() async {
    cancelCalled = true;
  }

  @override
  Future<void> cleanupVideoFrames({
    required List<String> framePaths,
    String? videoCachePath,
  }) async {
    cleanupCalled = true;
    cleanedFramePaths = List<String>.from(framePaths);
  }
}

/// Mock AI runtime recording prompts and imagePaths for video inference tests.
class MockVideoAiRuntime implements AIRuntimeService {
  bool loaded = true;
  bool visionReady = true;
  bool shouldThrowInferenceError = false;
  final List<String> recordedPrompts = [];
  final List<List<String>?> recordedImagePaths = [];

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => visionReady;

  @override
  String get visionState => visionReady ? 'VISION_READY' : 'VISION_FAILED';

  @override
  String? get visionFailureReason =>
      visionReady ? null : 'Vision executor unavailable in test';

  @override
  String? get activeSessionKey => 'video-test-session';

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

    if (shouldThrowInferenceError) {
      throw PlatformException(
        code: 'INFERENCE_ERROR',
        message: 'Native C++ execution failure',
      );
    }

    yield 'The video shows chronological events ';
    yield 'across the sampled frames.';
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
      text: 'Video summary',
      latencyMs: 25,
      tokensGenerated: 10,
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

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('phase6_video_test_');
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  File createDummyVideoFile(String name, {int bytes = 1024}) {
    final file = File('${tempDir.path}/$name');
    file.writeAsBytesSync(List<int>.filled(bytes, 0x42));
    return file;
  }

  group('Phase 6 Prompt 4: VideoProcessingService Unit Tests', () {
    test(
      '1. Valid MP4 processes into 1-4 chronological resized keyframes',
      () async {
        final mp4File = createDummyVideoFile('sample.mp4', bytes: 2048);
        final bridge = MockVideoPlatformBridge(tempDir);
        final service = DefaultVideoProcessingService(bridge: bridge);

        final stages = <VideoProcessingStage>[];
        final attachment = await service.processVideo(
          MediaInput(
            sourcePath: mp4File.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: mp4File.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'sample.mp4',
          ),
          onProgress: (stage, _) => stages.add(stage),
        );

        expect(attachment.type, MediaType.video);
        expect(attachment.fileName, 'sample.mp4');
        expect(attachment.duration, const Duration(seconds: 45));
        expect(attachment.videoKeyframes, isNotNull);
        expect(attachment.videoKeyframes!.length, 4);
        expect(attachment.estimatedVisionTokens, 4 * 256);

        // Verify chronological timestamps and resized dimensions
        final frames = attachment.videoKeyframes!;
        expect(frames[0].formattedTimestamp, '00:03');
        expect(frames[1].formattedTimestamp, '00:15');
        expect(frames[2].formattedTimestamp, '00:28');
        expect(frames[3].formattedTimestamp, '00:41');
        for (final f in frames) {
          expect(
            f.width,
            lessThanOrEqualTo(
              DefaultVideoProcessingService.maxFrameDimensionPx,
            ),
          );
          expect(
            f.height,
            lessThanOrEqualTo(
              DefaultVideoProcessingService.maxFrameDimensionPx,
            ),
          );
        }

        expect(stages, contains(VideoProcessingStage.validating));
        expect(stages, contains(VideoProcessingStage.extractingMetadata));
        expect(stages, contains(VideoProcessingStage.samplingKeyframes));
        expect(stages, contains(VideoProcessingStage.completed));
      },
    );

    test('2. Supported MOV format is accepted and processed', () async {
      final movFile = createDummyVideoFile('clip.mov', bytes: 4096);
      final bridge = MockVideoPlatformBridge(tempDir);
      final service = DefaultVideoProcessingService(bridge: bridge);

      final attachment = await service.processVideo(
        MediaInput(
          sourcePath: movFile.path,
          type: MediaType.video,
          sourceType: MediaSourceType.fileSystem,
          mimeType: 'video/quicktime',
          rawFileSizeBytes: movFile.lengthSync(),
          capturedAt: DateTime.now(),
          originalFileName: 'clip.mov',
        ),
      );

      expect(attachment.type, MediaType.video);
      expect(attachment.fileName, 'clip.mov');
      expect(attachment.videoKeyframes!.length, 4);
    });

    test(
      '3. Unsupported video format (e.g. .avi) is rejected cleanly',
      () async {
        final aviFile = createDummyVideoFile('unsupported.avi', bytes: 1024);
        final bridge = MockVideoPlatformBridge(tempDir);
        final service = DefaultVideoProcessingService(bridge: bridge);

        expect(
          () => service.processVideo(
            MediaInput(
              sourcePath: aviFile.path,
              type: MediaType.video,
              sourceType: MediaSourceType.fileSystem,
              mimeType: 'video/x-msvideo',
              rawFileSizeBytes: aviFile.lengthSync(),
              capturedAt: DateTime.now(),
              originalFileName: 'unsupported.avi',
            ),
          ),
          throwsA(
            isA<VideoProcessingException>().having(
              (e) => e.code,
              'code',
              VideoErrorCode.unsupportedFormat,
            ),
          ),
        );
      },
    );

    test('4. Empty (0-byte) video file is rejected', () async {
      final emptyFile = createDummyVideoFile('empty.mp4', bytes: 0);
      final bridge = MockVideoPlatformBridge(tempDir);
      final service = DefaultVideoProcessingService(bridge: bridge);

      expect(
        () => service.processVideo(
          MediaInput(
            sourcePath: emptyFile.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: 0,
            capturedAt: DateTime.now(),
            originalFileName: 'empty.mp4',
          ),
        ),
        throwsA(
          isA<VideoProcessingException>().having(
            (e) => e.code,
            'code',
            VideoErrorCode.emptyFile,
          ),
        ),
      );
    });

    test(
      '5. Corrupted video maps to user-friendly VideoProcessingException',
      () async {
        final badFile = createDummyVideoFile('corrupted.mp4', bytes: 512);
        final bridge = MockVideoPlatformBridge(tempDir)
          ..shouldThrowCorrupted = true;
        final service = DefaultVideoProcessingService(bridge: bridge);

        expect(
          () => service.processVideo(
            MediaInput(
              sourcePath: badFile.path,
              type: MediaType.video,
              sourceType: MediaSourceType.fileSystem,
              mimeType: 'video/mp4',
              rawFileSizeBytes: badFile.lengthSync(),
              capturedAt: DateTime.now(),
              originalFileName: 'corrupted.mp4',
            ),
          ),
          throwsA(
            isA<VideoProcessingException>().having(
              (e) => e.code,
              'code',
              VideoErrorCode.corruptedVideo,
            ),
          ),
        );
      },
    );

    test('6. Enforces 120-second video duration limit', () async {
      final longFile = createDummyVideoFile('long_video.mp4', bytes: 2048);
      final bridge = MockVideoPlatformBridge(tempDir)
        ..durationMsToReturn = 155000; // 2m 35s > 120s
      final service = DefaultVideoProcessingService(bridge: bridge);

      expect(
        () => service.processVideo(
          MediaInput(
            sourcePath: longFile.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: longFile.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'long_video.mp4',
          ),
        ),
        throwsA(
          isA<VideoProcessingException>().having(
            (e) => e.code,
            'code',
            VideoErrorCode.durationExceeded,
          ),
        ),
      );
    });

    test(
      '7. Builds structured chronological prompt context with timestamps',
      () async {
        final mp4File = createDummyVideoFile('prompt_test.mp4', bytes: 1024);
        final bridge = MockVideoPlatformBridge(tempDir);
        final service = DefaultVideoProcessingService(bridge: bridge);

        final attachment = await service.processVideo(
          MediaInput(
            sourcePath: mp4File.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: mp4File.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'prompt_test.mp4',
          ),
        );

        final promptContext = service.buildVideoPromptContext(
          video: attachment,
          mode: AiMode.aiChat,
        );

        expect(promptContext, contains('Video duration: 00:45'));
        expect(promptContext, contains('Frame 1 — 00:03'));
        expect(promptContext, contains('Frame 2 — 00:15'));
        expect(promptContext, contains('Frame 3 — 00:28'));
        expect(promptContext, contains('Frame 4 — 00:41'));
        expect(
          promptContext,
          contains('Analyze these frames in chronological order'),
        );
        expect(
          promptContext,
          contains('Do not invent events between sampled frames.'),
        );
      },
    );

    test(
      '8. Memory and temporary keyframe cleanup removes cached frame files',
      () async {
        final mp4File = createDummyVideoFile('cleanup_test.mp4', bytes: 1024);
        final bridge = MockVideoPlatformBridge(tempDir);
        final service = DefaultVideoProcessingService(bridge: bridge);

        final attachment = await service.processVideo(
          MediaInput(
            sourcePath: mp4File.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: mp4File.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'cleanup_test.mp4',
          ),
        );

        for (final f in attachment.videoKeyframes!) {
          expect(File(f.framePath).existsSync(), isTrue);
        }

        await service.disposeVideo(attachment);

        expect(bridge.cleanupCalled, isTrue);
        expect(bridge.cleanedFramePaths.length, 4);
        for (final f in attachment.videoKeyframes!) {
          expect(File(f.framePath).existsSync(), isFalse);
        }
      },
    );

    test(
      '9. Cancellation invokes native cancel and maps CANCELLED exception',
      () async {
        final mp4File = createDummyVideoFile('cancel_test.mp4', bytes: 1024);
        final bridge = MockVideoPlatformBridge(tempDir)
          ..shouldThrowCancelled = true;
        final service = DefaultVideoProcessingService(bridge: bridge);

        await service.cancelProcessing();
        expect(bridge.cancelCalled, isTrue);

        expect(
          () => service.processVideo(
            MediaInput(
              sourcePath: mp4File.path,
              type: MediaType.video,
              sourceType: MediaSourceType.fileSystem,
              mimeType: 'video/mp4',
              rawFileSizeBytes: mp4File.lengthSync(),
              capturedAt: DateTime.now(),
              originalFileName: 'cancel_test.mp4',
            ),
          ),
          throwsA(
            isA<VideoProcessingException>().having(
              (e) => e.code,
              'code',
              VideoErrorCode.cancelled,
            ),
          ),
        );
      },
    );
  });

  group('Phase 6 Prompt 4: Dual-Mode Video Inference & Error Guard Tests', () {
    test(
      '1. AI Chat Mode sends video keyframes + objective prompt and cleans up',
      () async {
        final mp4File = createDummyVideoFile('aichat_video.mp4', bytes: 2048);
        final bridge = MockVideoPlatformBridge(tempDir);
        final videoService = DefaultVideoProcessingService(bridge: bridge);
        final runtime = MockVideoAiRuntime();

        final container = ProviderContainer(
          overrides: [
            videoProcessingServiceProvider.overrideWithValue(videoService),
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(aiChatProvider.notifier);
        final attached = await notifier.attachMedia(
          MediaInput(
            sourcePath: mp4File.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: mp4File.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'aichat_video.mp4',
          ),
        );
        expect(attached, isTrue);

        await notifier.sendMessage(
          'What activities are happening in this video?',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(runtime.recordedPrompts.length, 1);
        final sentPrompt = runtime.recordedPrompts.first;
        expect(sentPrompt, contains('Video duration: 00:45'));
        expect(sentPrompt, contains('Frame 1 — 00:03'));
        expect(sentPrompt, contains('detailed, objective video analysis'));
        expect(runtime.recordedImagePaths.first!.length, 4);

        // Verify vision token budget respected
        final budgetTokens =
            ContextBudgetManager.estimateTokens(sentPrompt) + (4 * 256);
        expect(
          budgetTokens,
          lessThanOrEqualTo(ContextBudgetManager.maxEffectiveInputTokens),
        );

        // Verify temporary frames cleaned up after completion
        expect(bridge.cleanupCalled, isTrue);
      },
    );

    test('2. Companion Mode uses warm conversational tone for video', () async {
      final movFile = createDummyVideoFile('companion_video.mov', bytes: 2048);
      final bridge = MockVideoPlatformBridge(tempDir);
      final videoService = DefaultVideoProcessingService(bridge: bridge);
      final runtime = MockVideoAiRuntime();

      final container = ProviderContainer(
        overrides: [
          videoProcessingServiceProvider.overrideWithValue(videoService),
          aiRuntimeServiceProvider.overrideWithValue(runtime),
          conversationRepositoryProvider.overrideWithValue(
            LocalConversationRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);
      await notifier.attachMedia(
        MediaInput(
          sourcePath: movFile.path,
          type: MediaType.video,
          sourceType: MediaSourceType.fileSystem,
          mimeType: 'video/quicktime',
          rawFileSizeBytes: movFile.lengthSync(),
          capturedAt: DateTime.now(),
          originalFileName: 'companion_video.mov',
        ),
      );

      await notifier.sendMessage('Summarize this video!');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(runtime.recordedPrompts.length, 1);
      expect(
        runtime.recordedPrompts.first,
        contains('Respond naturally and warmly as a friendly companion'),
      );
      expect(runtime.recordedImagePaths.first!.length, 4);
    });

    test(
      '3. Model unavailable preserves video attachment and shows clear prompt',
      () async {
        final mp4File = createDummyVideoFile('unloaded_video.mp4', bytes: 1024);
        final bridge = MockVideoPlatformBridge(tempDir);
        final videoService = DefaultVideoProcessingService(bridge: bridge);
        final runtime = MockVideoAiRuntime()..loaded = false;

        final container = ProviderContainer(
          overrides: [
            videoProcessingServiceProvider.overrideWithValue(videoService),
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(aiChatProvider.notifier);
        await notifier.attachMedia(
          MediaInput(
            sourcePath: mp4File.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: mp4File.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'unloaded_video.mp4',
          ),
        );

        await notifier.sendMessage('Describe the environment');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final state = container.read(aiChatProvider);
        expect(state.pendingAttachments.isNotEmpty, isTrue);
        expect(runtime.recordedPrompts.isEmpty, isTrue);
        expect(
          state.messages.last.text,
          contains('Local Gemma 4 E2B model is not loaded in memory'),
        );
      },
    );

    test(
      '4. Inference error is mapped cleanly without raw exceptions',
      () async {
        final mp4File = createDummyVideoFile('err_video.mp4', bytes: 1024);
        final bridge = MockVideoPlatformBridge(tempDir);
        final videoService = DefaultVideoProcessingService(bridge: bridge);
        final runtime = MockVideoAiRuntime()..shouldThrowInferenceError = true;

        final container = ProviderContainer(
          overrides: [
            videoProcessingServiceProvider.overrideWithValue(videoService),
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(aiChatProvider.notifier);
        await notifier.attachMedia(
          MediaInput(
            sourcePath: mp4File.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: mp4File.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'err_video.mp4',
          ),
        );

        await notifier.sendMessage('Identify objects visible');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final reply = container.read(aiChatProvider).messages.last.text;
        expect(reply, isNot(contains('PlatformException')));
        expect(reply, contains('Inference was interrupted'));
        expect(bridge.cleanupCalled, isTrue);
      },
    );

    test(
      '5. Follow-up questions reuse activeVideo keyframes and stay isolated per conversation/mode',
      () async {
        final mp4File = createDummyVideoFile('followup_video.mp4', bytes: 2048);
        final bridge = MockVideoPlatformBridge(tempDir);
        final videoService = DefaultVideoProcessingService(bridge: bridge);
        final runtime = MockVideoAiRuntime();

        final container = ProviderContainer(
          overrides: [
            videoProcessingServiceProvider.overrideWithValue(videoService),
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final aiNotifier = container.read(aiChatProvider.notifier);
        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );

        await aiNotifier.attachMedia(
          MediaInput(
            sourcePath: mp4File.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: mp4File.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'followup_video.mp4',
          ),
        );

        // Turn 1: initial video analysis
        await aiNotifier.sendMessage('What happens in this video?');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(runtime.recordedImagePaths.first!.length, 4);
        expect(
          container.read(aiChatProvider).activeConversation?.activeVideo,
          isNotNull,
        );

        // Turn 2: follow-up question WITHOUT re-attaching video
        await aiNotifier.sendMessage('Explain what happens at 00:15');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(runtime.recordedPrompts.length, 2);
        expect(runtime.recordedPrompts.last, contains('Frame 2 — 00:15'));
        expect(runtime.recordedImagePaths.last!.length, 4);

        // Isolation check: Companion Mode must NOT inherit AI Chat's video
        expect(
          container.read(companionChatProvider).activeConversation?.activeVideo,
          isNull,
        );
        await companionNotifier.sendMessage('Hi Aria!');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(runtime.recordedImagePaths.last, isNull);

        // New chat in AI Chat clears activeVideo and disposes frames
        aiNotifier.startNewChat();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          container.read(aiChatProvider).activeConversation?.activeVideo,
          isNull,
        );
      },
    );

    test(
      '6. Vision executor unavailable blocks video inference with clear guidance',
      () async {
        final mp4File = createDummyVideoFile('novision_video.mp4', bytes: 1024);
        final bridge = MockVideoPlatformBridge(tempDir);
        final videoService = DefaultVideoProcessingService(bridge: bridge);
        final runtime = MockVideoAiRuntime()..visionReady = false;

        final container = ProviderContainer(
          overrides: [
            videoProcessingServiceProvider.overrideWithValue(videoService),
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(aiChatProvider.notifier);
        await notifier.attachMedia(
          MediaInput(
            sourcePath: mp4File.path,
            type: MediaType.video,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'video/mp4',
            rawFileSizeBytes: mp4File.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'novision_video.mp4',
          ),
        );

        await notifier.sendMessage('Summarize this video');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(runtime.recordedPrompts, isEmpty);
        expect(
          container.read(aiChatProvider).messages.last.text,
          contains('Vision understanding is currently unavailable'),
        );
      },
    );
  });

  group('Phase 6 Prompt 4: Video UI Widget Tests', () {
    testWidgets(
      '1. AppAttachmentPreview renders video card with duration and keyframes',
      (tester) async {
        String? removedId;
        final videoAttachment = MediaAttachment(
          id: 'vid_ui_1',
          type: MediaType.video,
          normalizedPath: '${tempDir.path}/nonexistent_thumb.jpg',
          fileSizeBytes: 3 * 1024 * 1024,
          duration: const Duration(seconds: 45),
          estimatedVisionTokens: 1024,
          fileName: 'robotics_demo.mp4',
          videoKeyframes: const [
            VideoKeyframe(
              index: 1,
              timestampMs: 3000,
              formattedTimestamp: '00:03',
              framePath: '/tmp/f1.jpg',
              width: 768,
              height: 432,
              fileSizeBytes: 12000,
            ),
            VideoKeyframe(
              index: 2,
              timestampMs: 25000,
              formattedTimestamp: '00:25',
              framePath: '/tmp/f2.jpg',
              width: 768,
              height: 432,
              fileSizeBytes: 12000,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppAttachmentPreview(
                attachments: [videoAttachment],
                onRemove: (id) => removedId = id,
              ),
            ),
          ),
        );

        expect(find.text('robotics_demo.mp4'), findsOneWidget);
        expect(find.text('00:45 • 3.0 MB'), findsOneWidget);
        expect(find.text('2 keyframes ready'), findsOneWidget);
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();
        expect(removedId, 'vid_ui_1');
      },
    );

    testWidgets(
      '2. AppChatBubble renders video badge without broken image frames',
      (tester) async {
        final msg = ChatMessage(
          id: 'msg_vid_1',
          text: 'Summarize this video',
          sender: ChatSender.user,
          timestamp: DateTime(2026, 11, 17, 3, 40),
          attachmentName: 'demo_clip.mp4 (00:30)',
          attachmentPaths: const ['/tmp/f1.jpg', '/tmp/f2.jpg', '/tmp/f3.jpg'],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AppChatBubble(message: msg)),
          ),
        );

        expect(find.text('demo_clip.mp4 (00:30)'), findsWidgets);
        expect(find.text('3 keyframes analyzed'), findsOneWidget);
        expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
      },
    );
  });
}
