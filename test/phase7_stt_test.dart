import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_companion/core/voice/mock_stt_provider.dart';
import 'package:ai_companion/core/voice/stt_interface.dart';
import 'package:ai_companion/core/voice/stt_model_manager.dart';
import 'package:ai_companion/core/voice/stt_service.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/shared/widgets/app_voice_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sampleValidWav;
  late File sampleEmptyWav;

  const MethodChannel channel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('stt_test_dir_');
    sampleValidWav = File('${tempDir.path}/valid_sample.wav');
    // Write 44-byte WAV header + 1600 bytes of mock PCM samples
    final validBytes = List<int>.filled(1644, 1);
    await sampleValidWav.writeAsBytes(validBytes);

    sampleEmptyWav = File('${tempDir.path}/empty_sample.wav');
    // Header only (44 bytes), no PCM audio data
    final emptyBytes = List<int>.filled(44, 0);
    await sampleEmptyWav.writeAsBytes(emptyBytes);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          switch (methodCall.method) {
            case 'checkPermission':
              return {'status': 'granted', 'granted': true};
            case 'requestPermission':
              return {'status': 'granted', 'granted': true};
            case 'startRecording':
              return {'started': true, 'filePath': sampleValidWav.path};
            case 'stopRecording':
              return {
                'filePath': sampleValidWav.path,
                'durationMs': 2500,
                'fileSizeBytes': sampleValidWav.lengthSync(),
              };
            case 'cancelRecording':
              return {'cancelled': true, 'deleted': true};
            case 'isRecording':
              return false;
            case 'cleanTemporaryRecordings':
              return {'deletedCount': 1};
            case 'playFile':
              return {
                'started': true,
                'filePath': methodCall.arguments['filePath'],
              };
            case 'stopPlayback':
              return {'stopped': true};
            default:
              return null;
          }
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Phase 7 Prompt 3: STT Provider & Lifecycle Tests', () {
    test(
      'MockSttProvider initializes, tracks status, and handles disposal',
      () async {
        final mockProvider = MockSttProvider();
        expect(mockProvider.isReady, false);
        expect(mockProvider.status, SttEngineStatus.uninitialized);

        const config = SttModelConfig(
          modelId: 'whisper_tiny',
          modelName: 'Whisper Tiny (Int8)',
          encoderPath: '/dummy/encoder.onnx',
          decoderPath: '/dummy/decoder.onnx',
          tokensPath: '/dummy/tokens.txt',
        );

        final initialized = await mockProvider.initialize(config);
        expect(initialized, true);
        expect(mockProvider.isReady, true);
        expect(mockProvider.status, SttEngineStatus.ready);

        await mockProvider.dispose();
        expect(mockProvider.isReady, false);
        expect(mockProvider.status, SttEngineStatus.disposed);
      },
    );

    test(
      'Cancellation during transcription halts and reports cancellation',
      () async {
        final mockProvider = MockSttProvider();
        mockProvider.simulatedDelayMs = 50;
        await mockProvider.initialize(
          const SttModelConfig(
            modelId: 'whisper_tiny',
            modelName: 'Whisper Tiny',
            encoderPath: '',
            decoderPath: '',
            tokensPath: '',
          ),
        );

        // Trigger cancel asynchronously while transcribing
        final future = mockProvider.transcribeFile(sampleValidWav.path);
        await mockProvider.cancel();
        final result = await future;

        expect(result.isSuccess, false);
        expect(result.errorMessage, contains('cancelled'));
      },
    );
  });

  group('Phase 7 Prompt 3: Audio File Validation & Edge Cases', () {
    test('Valid WAV file returns non-empty transcription', () async {
      final mockProvider = MockSttProvider();
      await mockProvider.initialize(
        const SttModelConfig(
          modelId: 'whisper_tiny',
          modelName: 'Whisper Tiny',
          encoderPath: '',
          decoderPath: '',
          tokensPath: '',
        ),
      );

      final result = await mockProvider.transcribeFile(sampleValidWav.path);
      expect(result.isSuccess, true);
      expect(result.text, isNotEmpty);
      expect(result.detectedLanguage, 'en');
      expect(result.confidence, 0.98);
    });

    test(
      'Empty audio file (44-byte header only) returns friendly empty result',
      () async {
        final mockProvider = MockSttProvider();
        await mockProvider.initialize(
          const SttModelConfig(
            modelId: 'whisper_tiny',
            modelName: 'Whisper Tiny',
            encoderPath: '',
            decoderPath: '',
            tokensPath: '',
          ),
        );

        final result = await mockProvider.transcribeFile(sampleEmptyWav.path);
        expect(result.isSuccess, true);
        expect(result.text, isEmpty);
        expect(result.errorMessage, contains('too short'));
      },
    );

    test('Non-existent file returns failure gracefully', () async {
      final mockProvider = MockSttProvider();
      await mockProvider.initialize(
        const SttModelConfig(
          modelId: 'whisper_tiny',
          modelName: 'Whisper Tiny',
          encoderPath: '',
          decoderPath: '',
          tokensPath: '',
        ),
      );

      final result = await mockProvider.transcribeFile(
        '/non/existent/path.wav',
      );
      expect(result.text, isEmpty);
    });
  });

  group('Phase 7 Prompt 3: Multilingual & Tanglish Transcription Tests', () {
    test('English language request returns English transcript', () async {
      final mockProvider = MockSttProvider();
      await mockProvider.initialize(
        const SttModelConfig(
          modelId: 'whisper_tiny',
          modelName: 'Whisper Tiny',
          encoderPath: '',
          decoderPath: '',
          tokensPath: '',
        ),
      );

      final result = await mockProvider.transcribeFile(
        sampleValidWav.path,
        language: SttLanguage.english,
      );
      expect(result.isSuccess, true);
      expect(result.text, 'Hello Aria, what is the weather today?');
      expect(result.detectedLanguage, 'en');
    });

    test('Tamil language request returns Tamil Unicode transcript', () async {
      final mockProvider = MockSttProvider();
      await mockProvider.initialize(
        const SttModelConfig(
          modelId: 'whisper_tiny',
          modelName: 'Whisper Tiny',
          encoderPath: '',
          decoderPath: '',
          tokensPath: '',
        ),
      );

      final result = await mockProvider.transcribeFile(
        sampleValidWav.path,
        language: SttLanguage.tamil,
      );
      expect(result.isSuccess, true);
      expect(result.text, 'வணக்கம் Aria, எப்படி இருக்கீங்க?');
      expect(result.detectedLanguage, 'ta');
    });

    test(
      'Hindi language request returns Devanagari Hindi transcript',
      () async {
        final mockProvider = MockSttProvider();
        await mockProvider.initialize(
          const SttModelConfig(
            modelId: 'whisper_tiny',
            modelName: 'Whisper Tiny',
            encoderPath: '',
            decoderPath: '',
            tokensPath: '',
          ),
        );

        final result = await mockProvider.transcribeFile(
          sampleValidWav.path,
          language: SttLanguage.hindi,
        );
        expect(result.isSuccess, true);
        expect(result.text, 'नमस्ते Aria, आज का दिन कैसा है?');
        expect(result.detectedLanguage, 'hi');
      },
    );

    test(
      'Tanglish mixed-language speech returns conversational Tamil-English text',
      () async {
        final mockProvider = MockSttProvider();
        mockProvider.customResponse =
            'Aria inniku romba busy ah irundhuchu, can you summarize my tasks?';
        await mockProvider.initialize(
          const SttModelConfig(
            modelId: 'whisper_tiny',
            modelName: 'Whisper Tiny',
            encoderPath: '',
            decoderPath: '',
            tokensPath: '',
          ),
        );

        final result = await mockProvider.transcribeFile(
          sampleValidWav.path,
          language: SttLanguage.auto,
        );
        expect(result.isSuccess, true);
        expect(result.text, contains('inniku romba busy ah'));
        expect(result.text, contains('summarize my tasks'));
      },
    );
  });

  group('Phase 7 Prompt 3: SttService & Missing Model Handling', () {
    test(
      'SttService handles missing model files with clear guidance',
      () async {
        final emptyModelManager = SttModelManager(
          customStoragePath: '${tempDir.path}/empty_models',
        );
        final sttService = SttService(
          provider: MockSttProvider(),
          modelManager: emptyModelManager,
        );

        final result = await sttService.transcribeAudioFile(
          sampleValidWav.path,
        );
        expect(result.isSuccess, false);
        expect(result.errorMessage, contains('not installed'));
        expect(result.errorMessage, contains('AI Model Manager'));
      },
    );
  });

  group('Phase 7 Prompt 3: VoiceStateManager Workflow & Mode Isolation', () {
    testWidgets(
      'Full workflow: Recording -> Transcription -> Edit -> Send and File Cleanup',
      (tester) async {
        final mockStt = MockSttProvider();
        mockStt.customResponse = 'Tell me a bedtime story';
        await mockStt.initialize(
          const SttModelConfig(
            modelId: 'whisper_tiny',
            modelName: 'Whisper Tiny',
            encoderPath: '',
            decoderPath: '',
            tokensPath: '',
          ),
        );

        final container = ProviderContainer(
          overrides: [
            sttServiceProvider.overrideWithValue(
              SttService(provider: mockStt, modelManager: SttModelManager()),
            ),
          ],
        );
        addTearDown(container.dispose);

        final companionManager = container.read(
          companionVoiceProvider.notifier,
        );

        // 1. Start recording
        final started = await companionManager.startVoiceRecording();
        expect(started, true);
        expect(container.read(companionVoiceProvider).isRecording, true);

        // 2. Stop recording -> should automatically transcribe to pending transcript
        await companionManager.stopVoiceRecording();

        final state = container.read(companionVoiceProvider);
        expect(state.isRecording, false);
        expect(state.isPreviewingTranscript, true);
        expect(state.pendingTranscript, 'Tell me a bedtime story');

        // 3. User edits transcription
        companionManager.updatePendingTranscript('Tell me a fun bedtime story');
        expect(
          container.read(companionVoiceProvider).pendingTranscript,
          'Tell me a fun bedtime story',
        );

        // 4. User sends approved transcript
        String? sentMessage;
        await companionManager.sendApprovedTranscript(
          onSendMessage: (text) async {
            sentMessage = text;
          },
        );

        expect(sentMessage, 'Tell me a fun bedtime story');
        expect(
          container.read(companionVoiceProvider).recordingStatus,
          VoiceRecordingStatus.idle,
        );
        expect(
          container.read(companionVoiceProvider).hasPendingTranscript,
          false,
        );

        // Verify privacy: temporary recording file was deleted
        expect(sampleValidWav.existsSync(), false);
      },
    );

    testWidgets('Discard transcript deletes audio file and resets to idle', (
      tester,
    ) async {
      final mockStt = MockSttProvider();
      mockStt.customResponse = 'Cancelled draft';
      await mockStt.initialize(
        const SttModelConfig(
          modelId: 'whisper_tiny',
          modelName: 'Whisper Tiny',
          encoderPath: '',
          decoderPath: '',
          tokensPath: '',
        ),
      );

      final container = ProviderContainer(
        overrides: [
          sttServiceProvider.overrideWithValue(
            SttService(provider: mockStt, modelManager: SttModelManager()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final companionManager = container.read(companionVoiceProvider.notifier);
      await companionManager.startVoiceRecording();
      await companionManager.stopVoiceRecording();

      expect(container.read(companionVoiceProvider).hasPendingTranscript, true);

      // Discard
      companionManager.discardPendingTranscript();

      expect(
        container.read(companionVoiceProvider).hasPendingTranscript,
        false,
      );
      expect(
        container.read(companionVoiceProvider).recordingStatus,
        VoiceRecordingStatus.idle,
      );
      expect(sampleValidWav.existsSync(), false);
    });

    testWidgets(
      'Strict mode isolation: Companion transcript does not leak to AI Chat',
      (tester) async {
        final mockStt = MockSttProvider();
        mockStt.customResponse = 'Companion specific greeting';
        await mockStt.initialize(
          const SttModelConfig(
            modelId: 'whisper_tiny',
            modelName: 'Whisper Tiny',
            encoderPath: '',
            decoderPath: '',
            tokensPath: '',
          ),
        );

        final container = ProviderContainer(
          overrides: [
            sttServiceProvider.overrideWithValue(
              SttService(provider: mockStt, modelManager: SttModelManager()),
            ),
          ],
        );
        addTearDown(container.dispose);

        final companionManager = container.read(
          companionVoiceProvider.notifier,
        );
        await companionManager.startVoiceRecording();
        await companionManager.stopVoiceRecording();

        // Companion has transcript
        expect(
          container.read(companionVoiceProvider).pendingTranscript,
          'Companion specific greeting',
        );

        // AI Chat MUST remain idle with no pending transcript
        expect(container.read(aiChatVoiceProvider).hasPendingTranscript, false);
        expect(
          container.read(aiChatVoiceProvider).recordingStatus,
          VoiceRecordingStatus.idle,
        );
      },
    );
  });

  group('Phase 7 Prompt 3: UI Widget Rendering Tests', () {
    testWidgets('AppVoicePanel renders transcribing progress indicator', (
      tester,
    ) async {
      const transcribingState = VoiceState(
        recordingStatus: VoiceRecordingStatus.transcribing,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppVoicePanel(
              voiceState: transcribingState,
              onStopRecording: () {},
              onCancelRecording: () {},
              onPlayRecordedAudio: () {},
              onPlaySpeakerTest: () {},
              onStopPlayback: () {},
            ),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        find.text('Transcribing speech locally (Whisper)...'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    });

    testWidgets(
      'AppVoicePanel renders editable preview, language badge, and Send/Retry/Discard',
      (tester) async {
        bool sendTapped = false;
        bool discardTapped = false;
        bool retryTapped = false;
        String? updatedText;

        const previewState = VoiceState(
          recordingStatus: VoiceRecordingStatus.previewingTranscript,
          pendingTranscript: 'Aria inniku romba busy',
          detectedLanguage: 'ta',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppVoicePanel(
                voiceState: previewState,
                onStopRecording: () {},
                onCancelRecording: () {},
                onPlayRecordedAudio: () {},
                onPlaySpeakerTest: () {},
                onStopPlayback: () {},
                onSendTranscript: () => sendTapped = true,
                onDiscardTranscript: () => discardTapped = true,
                onRetryRecording: () => retryTapped = true,
                onUpdateTranscript: (text) => updatedText = text,
              ),
            ),
          ),
        );

        expect(find.text('Voice Transcription'), findsOneWidget);
        expect(find.text('Lang: ta'), findsOneWidget);
        expect(find.text('Aria inniku romba busy'), findsOneWidget);
        expect(find.text('Send'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Discard'), findsOneWidget);
        expect(find.byIcon(Icons.play_circle_outline_rounded), findsOneWidget);

        // Test Edit
        await tester.enterText(
          find.byType(TextFormField),
          'Aria inniku romba busy ah irundhuchu',
        );
        expect(updatedText, 'Aria inniku romba busy ah irundhuchu');

        // Test Send
        await tester.tap(find.text('Send'));
        await tester.pump();
        expect(sendTapped, true);

        // Test Discard
        await tester.tap(find.text('Discard'));
        await tester.pump();
        expect(discardTapped, true);

        // Test Retry
        await tester.tap(find.text('Retry'));
        await tester.pump();
        expect(retryTapped, true);
      },
    );
  });
}
