import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_companion/core/voice/android_native_tts_provider.dart';
import 'package:ai_companion/core/voice/mock_tts_provider.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_model_manager.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/tts_text_preprocessor.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';
import 'package:ai_companion/shared/widgets/app_voice_panel.dart';
import 'package:ai_companion/shared/widgets/app_voice_settings_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tts_test_dir_');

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
                'filePath': '/data/user/0/cache/rec.wav',
              };
            case 'cancelRecording':
              return {'cancelled': true, 'deleted': true};
            case 'initNativeTts':
              return {'initialized': true};
            case 'speakNativeTts':
              return {
                'started': true,
                'utteranceId': methodCall.arguments['utteranceId'] ?? 'utt_1',
              };
            case 'synthesizeNativeTtsToFile':
              final outputPath = methodCall.arguments['outputPath'] as String?;
              if (outputPath != null) {
                final f = File(outputPath);
                f.parent.createSync(recursive: true);
                f.writeAsBytesSync(List<int>.filled(364, 0));
              }
              return {
                'success': true,
                'outputPath': outputPath,
                'utteranceId': methodCall.arguments['utteranceId'] ?? 'utt_1',
              };
            case 'stopNativeTts':
              return {'stopped': true};
            case 'isLanguageAvailableNativeTts':
              return {
                'available': true,
                'language': methodCall.arguments['language'],
              };
            case 'getAvailableNativeTtsVoices':
              return {
                'voices': [
                  {
                    'name': 'ta-in-x-female-local',
                    'locale': 'ta-IN',
                    'language': 'ta',
                    'country': 'IN',
                    'isNetwork': false,
                  },
                  {
                    'name': 'hi-in-x-female-local',
                    'locale': 'hi-IN',
                    'language': 'hi',
                    'country': 'IN',
                    'isNetwork': false,
                  },
                ],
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

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Phase 7 Prompt 4: Conversational Text Preprocessor Tests', () {
    test(
      'Companion Mode strips markdown, code blocks, emojis, and expands abbreviations',
      () {
        const rawResponse =
            '# Hello Aria!\n\n'
            'Here is **bold** text and `inline code`.\n\n'
            '```dart\nvoid main() => print("hidden");\n```\n\n'
            'Check [documentation](https://docs.flutter.dev) for e.g. API details. 😊✨';

        final processed = TtsTextPreprocessor.preprocessForCompanion(
          rawResponse,
        );

        // Markdown formatting removed
        expect(processed, isNot(contains('#')));
        expect(processed, isNot(contains('**')));
        expect(processed, isNot(contains('`')));
        // Code block omitted completely in companion mode
        expect(processed, isNot(contains('void main()')));
        // Link anchor preserved, raw URL omitted
        expect(processed, contains('documentation'));
        expect(processed, isNot(contains('https://docs.flutter.dev')));
        // Emojis removed so symbol names are not read
        expect(processed, isNot(contains('😊')));
        expect(processed, isNot(contains('✨')));
        // Abbreviations expanded
        expect(processed, contains('for example'));
        expect(processed, contains('A P I'));
      },
    );

    test('AI Chat Mode summarizes code blocks and numbers steps naturally', () {
      const rawAiResponse =
          '### Installation Steps:\n\n'
          '1. Install dependencies\n'
          '2. Run unit tests\n\n'
          '```bash\nflutter test\n```\n\n'
          'Visit https://flutter.dev for i.e. SDK guides.';

      final processed = TtsTextPreprocessor.preprocessForAiChat(rawAiResponse);

      // Markdown headers removed
      expect(processed, isNot(contains('###')));
      // Numbered steps converted to spoken cues
      expect(processed, contains('Step 1: Install dependencies'));
      expect(processed, contains('Step 2: Run unit tests'));
      // Code block summarized rather than raw read
      expect(processed, contains('Here is the code snippet.'));
      expect(processed, isNot(contains('flutter test')));
      // Abbreviation expanded
      expect(processed, contains('that is'));
      expect(processed, contains('S D K'));
    });

    test(
      'Sentence splitter divides preprocessed text into natural streaming chunks',
      () {
        const text =
            'Hello there! How are you doing today? I am your friendly AI companion. '
            'We can explore Tamil, Hindi, and English together.';

        final sentences = TtsTextPreprocessor.splitIntoSentences(text);

        expect(sentences.length, 4);
        expect(sentences[0], 'Hello there!');
        expect(sentences[1], 'How are you doing today?');
        expect(sentences[2], 'I am your friendly AI companion.');
        expect(
          sentences[3],
          'We can explore Tamil, Hindi, and English together.',
        );
      },
    );
  });

  group('Phase 7 Prompt 4: TTS Model Catalog & Provider Tests', () {
    test(
      'Catalog contains verified MIT/Apache voices and native Android entries',
      () {
        expect(TtsVoiceCatalog.allVoices.length, greaterThanOrEqualTo(4));

        final aria = TtsVoiceCatalog.getById('aria_warm');
        expect(aria, isNotNull);
        expect(aria!.language, 'en');
        expect(aria.license, contains('MIT'));
        expect(aria.supportsStreaming, true);

        final priyamvada = TtsVoiceCatalog.getById('priyamvada_hi');
        expect(priyamvada, isNotNull);
        expect(priyamvada!.language, 'hi');
        expect(priyamvada.license, contains('Apache 2.0'));

        final tamilNative = TtsVoiceCatalog.getById('tamil_native');
        expect(tamilNative, isNotNull);
        expect(tamilNative!.language, 'ta');
        expect(tamilNative.providerType, TtsProviderType.androidNative);
      },
    );

    test(
      'MockTtsProvider synthesizes chunks and respects cancellation',
      () async {
        final mock = MockTtsProvider();
        await mock.initialize();
        expect(mock.isReady, true);

        const req = TtsSynthesisRequest(
          text: 'Hello test speech',
          emotion: VoiceEmotion.playful,
          speed: 1.1,
        );

        final chunks = <TtsAudioChunk>[];
        await for (final c in mock.synthesizeStream(req)) {
          chunks.add(c);
        }
        expect(chunks.length, 3);
        expect(chunks.last.isLastChunk, true);
        expect(mock.lastRequest?.emotion, VoiceEmotion.playful);

        await mock.stop();
        expect(mock.isSpeaking, false);
        await mock.dispose();
        expect(mock.isReady, false);
      },
    );

    test(
      'AndroidNativeTtsProvider initializes and handles platform speaking',
      () async {
        final nativeProvider = AndroidNativeTtsProvider(methodChannel: channel);
        await nativeProvider.initialize();
        expect(nativeProvider.isReady, true);

        const req = TtsSynthesisRequest(
          text: 'வணக்கம், இது தமிழ் பேச்சு.',
          language: 'ta',
        );

        final started = await nativeProvider.speak(req);
        expect(started, true);

        await nativeProvider.stop();
        await nativeProvider.dispose();
        expect(nativeProvider.isReady, false);
      },
    );
  });

  group('Phase 7 Prompt 4: TtsService & Pacing Coordination Tests', () {
    test(
      'TtsService processes sentences and coordinates sequential playback',
      () async {
        final mockTts = MockTtsProvider();
        final ttsService = TtsService(primaryProvider: mockTts);

        bool doneCalled = false;
        await ttsService.speakText(
          'First sentence. Second sentence. Third sentence!',
          modeName: 'Companion',
          onDone: () {
            doneCalled = true;
          },
        );

        expect(mockTts.synthesizeCallCount, 3);
        expect(doneCalled, true);
        expect(ttsService.isSpeaking, false);

        await ttsService.stop();
        await ttsService.unloadModel();
      },
    );

    test('TtsService routes Tamil to Android Native fallback', () async {
      final mockPrimary = MockTtsProvider();
      final mockNative = AndroidNativeTtsProvider(methodChannel: channel);
      final ttsService = TtsService(
        primaryProvider: mockPrimary,
        nativeFallbackProvider: mockNative,
      );

      await ttsService.speakText(
        'வணக்கம் Aria!',
        modeName: 'Companion',
        config: const TtsVoiceConfig(
          voiceId: 'tamil_native',
          voiceName: 'Tamil Native',
          language: 'ta',
        ),
      );

      // Tamil route goes through native fallback, primary mock is not called
      expect(mockPrimary.synthesizeCallCount, 0);
      expect(ttsService.isSpeaking, false);
    });

    test('TtsService pause, resume, and immediate stop controls', () async {
      final mockTts = MockTtsProvider();
      final ttsService = TtsService(primaryProvider: mockTts);

      await ttsService.pause();
      expect(ttsService.isPaused, true);

      await ttsService.resume();
      expect(ttsService.isPaused, false);

      await ttsService.stop();
      expect(ttsService.isSpeaking, false);
    });
  });

  group('Phase 7 Prompt 4: Mode Isolation & VoiceStateManager Tests', () {
    testWidgets(
      'Companion and AI Chat voice configs remain completely isolated',
      (tester) async {
        final mockTts = MockTtsProvider();
        final container = ProviderContainer(
          overrides: [
            ttsServiceProvider.overrideWithValue(
              TtsService(primaryProvider: mockTts),
            ),
          ],
        );
        addTearDown(container.dispose);

        final companionState = container.read(companionVoiceProvider);
        final aiChatState = container.read(aiChatVoiceProvider);

        // Default Companion voice is Aria Warm (playful)
        expect(companionState.ttsVoiceConfig?.voiceId, 'aria_warm');
        expect(
          companionState.ttsVoiceConfig?.defaultEmotion,
          VoiceEmotion.playful,
        );

        // Default AI Chat voice is Assistant Clear (neutral)
        expect(aiChatState.ttsVoiceConfig?.voiceId, 'assistant_clear');
        expect(
          aiChatState.ttsVoiceConfig?.defaultEmotion,
          VoiceEmotion.neutral,
        );

        // Updating Companion voice config does NOT affect AI Chat
        container
            .read(companionVoiceProvider.notifier)
            .setVoiceConfig(
              const TtsVoiceConfig(
                voiceId: 'priyamvada_hi',
                voiceName: 'Priyamvada',
                language: 'hi',
                speed: 1.2,
              ),
            );

        expect(
          container.read(companionVoiceProvider).ttsVoiceConfig?.voiceId,
          'priyamvada_hi',
        );
        expect(
          container.read(aiChatVoiceProvider).ttsVoiceConfig?.voiceId,
          'assistant_clear',
        );
      },
    );

    testWidgets('VoiceStateManager speakMessage and stopSpeaking lifecycle', (
      tester,
    ) async {
      final mockTts = MockTtsProvider()..blockCompleter = Completer<void>();
      final container = ProviderContainer(
        overrides: [
          ttsServiceProvider.overrideWithValue(
            TtsService(primaryProvider: mockTts),
          ),
        ],
      );
      addTearDown(container.dispose);

      final manager = container.read(companionVoiceProvider.notifier);

      // Trigger speech - synthesis is held until stopped
      final speakFuture = manager.speakMessage('Hey there! Welcome home.');
      await tester.pump();

      expect(container.read(companionVoiceProvider).isTtsSpeaking, true);
      expect(
        container.read(companionVoiceProvider).currentSpokenText,
        'Hey there! Welcome home.',
      );

      // Stop speech
      await manager.stopSpeaking();
      await tester.pump();

      expect(container.read(companionVoiceProvider).isTtsSpeaking, false);
      expect(container.read(companionVoiceProvider).currentSpokenText, isNull);

      await speakFuture;
    });

    testWidgets(
      'Starting microphone recording automatically stops active TTS',
      (tester) async {
        final mockTts = MockTtsProvider()..blockCompleter = Completer<void>();
        final container = ProviderContainer(
          overrides: [
            ttsServiceProvider.overrideWithValue(
              TtsService(primaryProvider: mockTts),
            ),
          ],
        );
        addTearDown(container.dispose);

        final manager = container.read(companionVoiceProvider.notifier);
        final speakFuture = manager.speakMessage(
          'I am currently talking aloud.',
        );
        await tester.pump();
        expect(container.read(companionVoiceProvider).isTtsSpeaking, true);

        // Start recording should cancel speech
        await manager.startVoiceRecording();
        await tester.pump();

        expect(container.read(companionVoiceProvider).isTtsSpeaking, false);
        expect(container.read(companionVoiceProvider).isRecording, true);

        await manager.cancelVoiceRecording();
        await speakFuture;
      },
    );
  });

  group('Phase 7 Prompt 4: UI Widget Tests', () {
    testWidgets('AppChatBubble renders listen button for assistant messages', (
      tester,
    ) async {
      bool speakTapped = false;
      final msg = ChatMessage(
        id: '1',
        text: 'Hello from Aria, your companion!',
        sender: ChatSender.companion,
        timestamp: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppChatBubble(
              message: msg,
              companionName: 'Aria',
              onSpeak: () {
                speakTapped = true;
              },
              isSpeaking: false,
            ),
          ),
        ),
      );

      expect(find.text('Listen'), findsOneWidget);
      expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);

      await tester.tap(find.text('Listen'));
      expect(speakTapped, true);
    });

    testWidgets(
      'AppVoicePanel renders active speaking indicator bar with stop button',
      (tester) async {
        bool stopTapped = false;
        const voiceState = VoiceState(
          isTtsSpeaking: true,
          currentSpokenText: 'Speaking this sentence...',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppVoicePanel(
                voiceState: voiceState,
                onStopRecording: () {},
                onCancelRecording: () {},
                onPlayRecordedAudio: () {},
                onPlaySpeakerTest: () {},
                onStopPlayback: () {},
                onStopSpeaking: () {
                  stopTapped = true;
                },
              ),
            ),
          ),
        );

        expect(find.text('Speaking response...'), findsOneWidget);
        expect(find.byIcon(Icons.volume_up), findsOneWidget);
        expect(find.byIcon(Icons.stop), findsOneWidget);

        await tester.tap(find.byIcon(Icons.stop));
        expect(stopTapped, true);
      },
    );

    testWidgets(
      'VoiceSettingsSheetContent renders voice catalog, speed, pitch, and emotion options',
      (tester) async {
        final mockTts = MockTtsProvider();
        final container = ProviderContainer(
          overrides: [
            ttsServiceProvider.overrideWithValue(
              TtsService(primaryProvider: mockTts),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: VoiceSettingsSheetContent(modeName: 'Companion'),
              ),
            ),
          ),
        );

        // Header & Mode title
        expect(find.text('Companion Voice Settings'), findsOneWidget);
        // Voice catalog items (scroll within ListView)
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Aria (Warm English - Dev Fallback)'),
          200,
          scrollable: scrollable,
        );
        expect(
          find.text('Aria (Warm English - Dev Fallback)'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Priyamvada (Natural Hindi)'),
          200,
          scrollable: scrollable,
        );
        expect(find.text('Priyamvada (Natural Hindi)'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Tamil Native Offline'),
          200,
          scrollable: scrollable,
        );
        expect(find.text('Tamil Native Offline'), findsOneWidget);
        // Pacing & pack controls
        await tester.scrollUntilVisible(
          find.text('Speaking Speed'),
          200,
          scrollable: scrollable,
        );
        expect(find.text('Speaking Speed'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Default Emotional Tone'),
          200,
          scrollable: scrollable,
        );
        expect(find.text('Default Emotional Tone'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Offline Speech Model Packs (STT & TTS)'),
          200,
          scrollable: scrollable,
        );
        expect(
          find.text('Offline Speech Model Packs (STT & TTS)'),
          findsOneWidget,
        );
      },
    );
  });
}
