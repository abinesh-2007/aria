import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_companion/core/voice/audio_permission_service.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/audio_recording_service.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/shared/widgets/app_voice_panel.dart';

/// Test mock provider implementing ExpressiveTtsProvider to verify
/// complete engine decoupling and contract behavior.
class MockExpressiveTtsEngine implements ExpressiveTtsProvider {
  bool initialized = false;
  bool isSynthesizing = false;

  @override
  String get providerId => 'mock_expressive_engine';

  @override
  String get providerName => 'Mock Expressive Engine';

  @override
  bool get isReady => initialized;

  @override
  Future<void> initialize() async {
    initialized = true;
  }

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    isSynthesizing = true;
    for (int i = 0; i < 3; i++) {
      yield TtsAudioChunk(
        pcmBytes: Uint8List(320),
        chunkIndex: i,
        isLastChunk: i == 2,
        sampleRate: 16000,
      );
    }
    isSynthesizing = false;
  }

  @override
  Future<AudioRecordingResult> synthesizeToFile(
    TtsSynthesisRequest request,
    String outputPath,
  ) async {
    return AudioRecordingResult(
      filePath: outputPath,
      durationMs: 1500,
      fileSizeBytes: 48044,
      sampleRate: 16000,
      channels: 1,
      format: 'wav',
    );
  }

  @override
  Future<void> stop() async {
    isSynthesizing = false;
  }

  @override
  Future<void> dispose() async {
    initialized = false;
    isSynthesizing = false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          switch (methodCall.method) {
            case 'checkPermission':
              return {'status': 'granted', 'granted': true};
            case 'requestPermission':
              return {'status': 'granted', 'granted': true};
            case 'startRecording':
              return {
                'started': true,
                'filePath': '/data/user/0/cache/audio_recordings/rec_test.wav',
              };
            case 'stopRecording':
              return {
                'filePath': '/data/user/0/cache/audio_recordings/rec_test.wav',
                'durationMs': 3420,
                'fileSizeBytes': 109484,
              };
            case 'cancelRecording':
              return {'cancelled': true, 'deleted': true};
            case 'isRecording':
              return false;
            case 'cleanTemporaryRecordings':
              return {'deletedCount': 2};
            case 'playFile':
              return {
                'started': true,
                'filePath': methodCall.arguments['filePath'],
              };
            case 'playTestTone':
              return {
                'started': true,
                'filePath': '/data/user/0/cache/audio_recordings/test_tone.wav',
              };
            case 'preparePlaybackStream':
              return {'prepared': true};
            case 'writePlaybackChunk':
              final bytes = methodCall.arguments['bytes'] as Uint8List?;
              return {'bytesWritten': bytes?.length ?? 0};
            case 'pausePlayback':
              return {'paused': true};
            case 'resumePlayback':
              return {'resumed': true};
            case 'stopPlayback':
              return {'stopped': true};
            case 'getPlaybackStatus':
              return 'idle';
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('Phase 7 Prompt 2: Permission & Audio Services Tests', () {
    test(
      'AudioPermissionService checks and requests microphone permission',
      () async {
        final permService = AudioPermissionService(channel: channel);

        final status = await permService.checkPermission();
        expect(status, AudioPermissionStatus.granted);

        final reqStatus = await permService.requestPermission();
        expect(reqStatus, AudioPermissionStatus.granted);
      },
    );

    test(
      'AudioRecordingService starts, stops, and cancels recordings cleanly',
      () async {
        final recService = AudioRecordingService(methodChannel: channel);

        final path = await recService.startRecording(maxDurationSeconds: 30);
        expect(path, contains('rec_test.wav'));
        expect(recService.isRecording, true);

        final result = await recService.stopRecording();
        expect(result, isNotNull);
        expect(result!.durationMs, 3420);
        expect(result.fileSizeBytes, 109484);
        expect(recService.isRecording, false);

        final deleted = await recService.cancelRecording();
        expect(deleted, true);

        final cleanedCount = await recService.cleanTemporaryRecordings();
        expect(cleanedCount, 2);

        recService.dispose();
      },
    );

    test(
      'AudioPlaybackService plays file, emits test tone, and manages streaming',
      () async {
        final playService = AudioPlaybackService(methodChannel: channel);

        final playPath = await playService.playFile('/cache/rec_test.wav');
        expect(playPath, '/cache/rec_test.wav');
        expect(playService.currentStatus, AudioPlaybackStatus.playing);

        final tonePath = await playService.playTestTone();
        expect(tonePath, contains('test_tone.wav'));

        final prepared = await playService.prepareStream(sampleRate: 16000);
        expect(prepared, true);

        final written = await playService.writeChunk(Uint8List(320));
        expect(written, 320);

        await playService.pause();
        expect(playService.currentStatus, AudioPlaybackStatus.paused);

        await playService.resume();
        expect(playService.currentStatus, AudioPlaybackStatus.playing);

        await playService.stop();
        expect(playService.currentStatus, AudioPlaybackStatus.stopped);

        playService.dispose();
      },
    );
  });

  group(
    'Phase 7 Prompt 2: Provider-Independent Expressive TTS Interface Tests',
    () {
      test(
        'Expressive TTS models serialize and support multi-language/emotion parameters',
        () {
          const request = TtsSynthesisRequest(
            text: 'வணக்கம்! Aria பேசுகிறேன். How can I help you today?',
            language: 'tanglish',
            emotion: VoiceEmotion.playful,
            style: SpeakingStyle.conversational,
            speed: 1.1,
            pitch: 1.05,
            emphasisWords: ['வணக்கம்', 'Aria'],
            pauseInstructions: [
              PauseInstruction(afterWordIndex: 0, durationMs: 250),
              PauseInstruction(afterWordIndex: 2, durationMs: 300),
            ],
          );

          final map = request.toMap();
          expect(map['language'], 'tanglish');
          expect(map['emotion'], 'playful');
          expect(map['style'], 'conversational');
          expect(map['speed'], 1.1);
          expect(map['pitch'], 1.05);
          expect(map['emphasisWords'], ['வணக்கம்', 'Aria']);
          expect((map['pauseInstructions'] as List).length, 2);

          expect(VoiceEmotion.fromString('playful'), VoiceEmotion.playful);
          expect(
            VoiceEmotion.fromString('empathetic'),
            VoiceEmotion.empathetic,
          );
          expect(
            SpeakingStyle.fromString('storytelling'),
            SpeakingStyle.storytelling,
          );
        },
      );

      test(
        'MockExpressiveTtsEngine validates decoupled streaming and file synthesis',
        () async {
          final engine = MockExpressiveTtsEngine();
          expect(engine.isReady, false);

          await engine.initialize();
          expect(engine.isReady, true);
          expect(engine.providerId, 'mock_expressive_engine');

          const request = TtsSynthesisRequest(
            text: 'Aria speaking in expressive conversational tone.',
            emotion: VoiceEmotion.happy,
          );

          final chunks = <TtsAudioChunk>[];
          await for (final chunk in engine.synthesizeStream(request)) {
            chunks.add(chunk);
          }
          expect(chunks.length, 3);
          expect(chunks.last.isLastChunk, true);

          final fileResult = await engine.synthesizeToFile(
            request,
            '/cache/out.wav',
          );
          expect(fileResult.filePath, '/cache/out.wav');
          expect(fileResult.durationMs, 1500);

          await engine.dispose();
          expect(engine.isReady, false);
        },
      );
    },
  );

  group('Phase 7 Prompt 2: Mode Isolation & VoiceStateManager Tests', () {
    testWidgets(
      'Companion and AI Chat voice states remain completely isolated',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final companionManager = container.read(
          companionVoiceProvider.notifier,
        );

        expect(container.read(companionVoiceProvider).isRecording, false);
        expect(container.read(aiChatVoiceProvider).isRecording, false);

        // Start recording on Companion Mode
        final started = await companionManager.startVoiceRecording();
        expect(started, true);
        expect(container.read(companionVoiceProvider).isRecording, true);

        // Strict Mode Isolation: AI Chat voice state MUST still be idle
        expect(container.read(aiChatVoiceProvider).isRecording, false);
        expect(
          container.read(aiChatVoiceProvider).recordingStatus,
          VoiceRecordingStatus.idle,
        );

        // Stop Companion recording
        final result = await companionManager.stopVoiceRecording();
        expect(result, isNotNull);
        expect(container.read(companionVoiceProvider).isRecording, false);
        expect(
          container.read(companionVoiceProvider).lastRecordingResult,
          isNotNull,
        );

        // AI Chat last recording must remain null
        expect(container.read(aiChatVoiceProvider).lastRecordingResult, isNull);
      },
    );

    testWidgets('VoiceStateManager handles speaker test tone playback', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final companionManager = container.read(companionVoiceProvider.notifier);
      await companionManager.playSpeakerTestTone();

      expect(container.read(companionVoiceProvider).isPlaying, true);

      await companionManager.stopPlayback();
      expect(container.read(companionVoiceProvider).isPlaying, false);
    });
  });

  group('Phase 7 Prompt 2: UI Widget Tests', () {
    testWidgets(
      'AppVoicePanel renders recording bar with live duration, amplitude, stop, and cancel',
      (tester) async {
        bool stopCalled = false;
        bool cancelCalled = false;

        const recordingState = VoiceState(
          recordingStatus: VoiceRecordingStatus.recording,
          recordingDurationMs: 4500,
          recordingAmplitude: 0.65,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppVoicePanel(
                voiceState: recordingState,
                onStopRecording: () => stopCalled = true,
                onCancelRecording: () => cancelCalled = true,
                onPlayRecordedAudio: () {},
                onPlaySpeakerTest: () {},
                onStopPlayback: () {},
              ),
            ),
          ),
        );

        expect(find.text('Listening (00:04)'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
        expect(find.byIcon(Icons.close_rounded), findsOneWidget);

        await tester.tap(find.byIcon(Icons.stop_rounded));
        await tester.pump();
        expect(stopCalled, true);

        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pump();
        expect(cancelCalled, true);
      },
    );

    testWidgets(
      'AppVoicePanel renders recorded note chip with play and test speaker buttons',
      (tester) async {
        bool playCalled = false;
        bool testSpeakerCalled = false;

        const readyState = VoiceState(
          lastRecordingResult: AudioRecordingResult(
            filePath: '/cache/rec_1.wav',
            durationMs: 3200,
            fileSizeBytes: 102400,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppVoicePanel(
                voiceState: readyState,
                onStopRecording: () {},
                onCancelRecording: () {},
                onPlayRecordedAudio: () => playCalled = true,
                onPlaySpeakerTest: () => testSpeakerCalled = true,
                onStopPlayback: () {},
              ),
            ),
          ),
        );

        expect(find.text('Voice Note (00:03)'), findsOneWidget);
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
        expect(find.text('Test Speaker'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.play_arrow_rounded));
        await tester.pump();
        expect(playCalled, true);

        await tester.tap(find.text('Test Speaker'));
        await tester.pump();
        expect(testSpeakerCalled, true);
      },
    );

    testWidgets('AppVoiceMicButton reflects idle vs recording visual states', (
      tester,
    ) async {
      bool buttonPressed = false;

      // 1. Idle state
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppVoiceMicButton(
              voiceState: const VoiceState(),
              onPressed: () => buttonPressed = true,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.mic_none_rounded));
      await tester.pump();
      expect(buttonPressed, true);

      // 2. Recording state
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppVoiceMicButton(
              voiceState: const VoiceState(
                recordingStatus: VoiceRecordingStatus.recording,
              ),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    });
  });
}
