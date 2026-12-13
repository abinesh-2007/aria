import 'dart:async';

import 'package:ai_companion/core/ai/expressive_speech_metadata.dart';
import 'package:ai_companion/core/ai/speech_formatter.dart';
import 'package:ai_companion/core/voice/android_native_tts_provider.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/sherpa_tts_provider.dart';
import 'package:ai_companion/core/voice/speech_expression_controller.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_model_manager.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/tts_text_preprocessor.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake model manager with configurable downloaded voices.
class _FakeTtsModelManager extends TtsModelManager {
  final Set<String> downloadedVoiceIds;

  _FakeTtsModelManager(this.downloadedVoiceIds);

  @override
  Future<bool> isVoiceDownloaded(String voiceId) async {
    return downloadedVoiceIds.contains(voiceId);
  }
}

/// Fake Sherpa-ONNX Piper VITS provider that emits controllable PCM chunks
/// with custom sample rates without loading native ONNX weights.
class _FakeSherpaTtsProvider extends SherpaTtsProvider {
  bool ready;
  int sampleRate;
  bool shouldThrowOnSynthesize;
  final List<String> loadedVoiceIds = [];
  final List<TtsSynthesisRequest> synthesizedRequests = [];
  int stopCount = 0;

  _FakeSherpaTtsProvider({
    required super.modelManager,
    this.ready = true,
    this.sampleRate = 22050,
    this.shouldThrowOnSynthesize = false,
  });

  @override
  bool get isReady => ready;

  @override
  Future<bool> loadVoice(String voiceId) async {
    loadedVoiceIds.add(voiceId);
    ready = true;
    return true;
  }

  @override
  Future<void> initialize() async {
    ready = true;
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  Future<void> dispose() async {
    ready = false;
  }

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    synthesizedRequests.add(request);
    if (shouldThrowOnSynthesize) {
      throw StateError('Simulated Piper synthesis error');
    }
    yield TtsAudioChunk(
      pcmBytes: Uint8List.fromList([0, 1, 2, 3]),
      chunkIndex: 0,
      isLastChunk: true,
      sampleRate: sampleRate,
    );
  }
}

/// Fake native fallback provider that records calls without touching MethodChannel.
class _FakeNativeFallbackProvider extends AndroidNativeTtsProvider {
  final List<TtsSynthesisRequest> spokenRequests = [];
  Duration speakDelay;
  int stopCount = 0;

  _FakeNativeFallbackProvider({this.speakDelay = Duration.zero});

  @override
  bool get isReady => true;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> speak(
    TtsSynthesisRequest request, {
    bool waitForCompletion = true,
  }) async {
    spokenRequests.add(request);
    if (speakDelay > Duration.zero) {
      await Future<void>.delayed(speakDelay);
    }
    return true;
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }
}

/// Fake audio playback service that records prepared sample rates and written chunks.
class _FakeAudioPlaybackService extends AudioPlaybackService {
  final List<int> preparedSampleRates = [];
  final List<int> writtenByteLengths = [];
  int stopCount = 0;

  @override
  Future<bool> prepareStream({int sampleRate = 16000}) async {
    preparedSampleRates.add(sampleRate);
    return true;
  }

  @override
  Future<int> writeChunk(Uint8List pcmBytes) async {
    writtenByteLengths.add(pcmBytes.length);
    return pcmBytes.length;
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3 — SpeechExpressionController', () {
    const controller = SpeechExpressionController();

    test('Companion default resolves to warm friendly expression', () {
      final profile = controller.resolve(
        spokenText: 'Hey there! Ready to chat whenever you are.',
        isCompanionMode: true,
      );

      expect(profile.expression, VoiceEmotion.friendly);
      expect(profile.speed, inInclusiveRange(0.85, 1.15));
      expect(profile.pitch, inInclusiveRange(0.92, 1.08));
      expect(profile.usesProsodyApproximationOnly, isTrue);
    });

    test('AI Chat mode always resolves to clean neutral expression', () {
      final profile = controller.resolve(
        spokenText: 'Whoa! No way, that is amazing!!',
        isCompanionMode: false,
        metadata: const ExpressiveSpeechMetadata(
          emotion: VoiceEmotion.excited,
          style: SpeakingStyle.conversational,
        ),
      );

      expect(profile.expression, VoiceEmotion.neutral);
      expect(profile.pitch, closeTo(1.0, 0.001));
    });

    test(
      'Factual SearchMob sources keep Companion warm but clear and undistorted',
      () {
        final profile = controller.resolve(
          spokenText:
              'The current temperature in Chennai is 32 degrees Celsius.',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(
            emotion: VoiceEmotion.excited,
            style: SpeakingStyle.conversational,
          ),
          hasFactualSearchSources: true,
        );

        expect(profile.expression, VoiceEmotion.friendly);
        expect(profile.style, SpeakingStyle.informative);
        expect(profile.speed, inInclusiveRange(0.95, 1.05));
      },
    );

    test('Formal speaking style overrides emotional modulation to neutral', () {
      final profile = controller.resolve(
        spokenText: 'Please review the attached medical report carefully.',
        isCompanionMode: true,
        metadata: const ExpressiveSpeechMetadata(
          emotion: VoiceEmotion.playful,
          style: SpeakingStyle.formal,
        ),
      );

      expect(profile.expression, VoiceEmotion.neutral);
      expect(profile.style, SpeakingStyle.formal);
    });

    test(
      'Maps happy, excited, playful, sad, empathetic, and calm metadata accurately',
      () {
        final happy = controller.resolve(
          spokenText: 'That is awesome news, congratulations!',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(emotion: VoiceEmotion.happy),
        );
        final excited = controller.resolve(
          spokenText: 'We actually pulled it off!',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(
            emotion: VoiceEmotion.excited,
          ),
        );
        final playful = controller.resolve(
          spokenText: 'Haha, nice try!',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(
            emotion: VoiceEmotion.playful,
          ),
        );
        final sad = controller.resolve(
          spokenText: 'I am really sorry to hear that happened.',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(emotion: VoiceEmotion.sad),
        );
        final empathetic = controller.resolve(
          spokenText: 'I hear you, that sounds really tough.',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(
            emotion: VoiceEmotion.empathetic,
          ),
        );
        final calm = controller.resolve(
          spokenText: 'Let us walk through it slowly.',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(emotion: VoiceEmotion.calm),
        );

        expect(happy.expression, VoiceEmotion.happy);
        expect(excited.expression, VoiceEmotion.excited);
        expect(playful.expression, VoiceEmotion.playful);
        expect(sad.expression, VoiceEmotion.sad);
        expect(empathetic.expression, VoiceEmotion.empathetic);
        expect(calm.expression, VoiceEmotion.calm);

        // Gentle/sad must be slower and softer than excited
        expect(sad.speed, lessThan(excited.speed));
        expect(sad.pitch, lessThan(excited.pitch));
        expect(
          sad.interSentencePauseMs,
          greaterThan(excited.interSentencePauseMs),
        );
      },
    );

    test(
      'Detects surprised, curious, and reassuring expressions from lexical cues',
      () {
        final surprised = controller.resolve(
          spokenText: 'Wait... what?! No way that actually happened!',
          isCompanionMode: true,
        );
        final curious = controller.resolve(
          spokenText:
              'Hmm, that is an interesting question. Let us think about it.',
          isCompanionMode: true,
        );
        final reassuring = controller.resolve(
          spokenText: 'Take your time, one step at a time. You have got this.',
          isCompanionMode: true,
        );

        expect(surprised.expression, VoiceEmotion.surprised);
        expect(curious.expression, VoiceEmotion.curious);
        expect(reassuring.expression, VoiceEmotion.reassuring);
      },
    );

    test('Does not trigger surprised expression from punctuation alone', () {
      final profile = controller.resolve(
        spokenText: 'Hello there!! Welcome back!',
        isCompanionMode: true,
      );

      expect(profile.expression, VoiceEmotion.friendly);
    });

    test(
      'Clamps extreme user speed and pitch safely within natural bounds',
      () {
        final extremeHigh = controller.resolve(
          spokenText: 'Testing high config bounds.',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(
            emotion: VoiceEmotion.excited,
          ),
          voiceConfig: const TtsVoiceConfig(
            voiceId: 'aria_warm',
            voiceName: 'Aria',
            speed: 2.0,
            pitch: 1.8,
          ),
        );
        final extremeLow = controller.resolve(
          spokenText: 'Testing low config bounds.',
          isCompanionMode: true,
          metadata: const ExpressiveSpeechMetadata(emotion: VoiceEmotion.sad),
          voiceConfig: const TtsVoiceConfig(
            voiceId: 'aria_warm',
            voiceName: 'Aria',
            speed: 0.4,
            pitch: 0.5,
          ),
        );

        expect(extremeHigh.speed, lessThanOrEqualTo(1.15));
        expect(extremeHigh.pitch, lessThanOrEqualTo(1.08));
        expect(extremeLow.speed, greaterThanOrEqualTo(0.85));
        expect(extremeLow.pitch, greaterThanOrEqualTo(0.92));
      },
    );
  });

  group('Phase 3 — Multilingual Language Resolution & Routing', () {
    test(
      'resolveEffectiveLanguage detects Tamil, Hindi, Tanglish, and English',
      () {
        expect(
          TtsService.resolveEffectiveLanguage('வணக்கம்! எப்படி இருக்கீங்க?'),
          'ta',
        );
        expect(
          TtsService.resolveEffectiveLanguage('नमस्ते! आप कैसे हैं?'),
          'hi',
        );
        expect(
          TtsService.resolveEffectiveLanguage(
            'Super da, nalla irukku!',
            detectedLanguage: 'Tanglish',
          ),
          'ta',
        );
        expect(
          TtsService.resolveEffectiveLanguage(
            'Hello, how can I help you today?',
            detectedLanguage: 'English',
          ),
          'en',
        );
        expect(
          TtsService.resolveEffectiveLanguage(
            'Plain text without hint',
            fallbackLanguage: 'hi-IN',
          ),
          'hi',
        );
      },
    );

    test(
      'Tamil script automatically routes to offline Android Native TTS (ta)',
      () async {
        final models = _FakeTtsModelManager({'aria_warm'});
        final neural = _FakeSherpaTtsProvider(
          modelManager: models,
          ready: true,
        );
        final native = _FakeNativeFallbackProvider();
        final playback = _FakeAudioPlaybackService();

        final tts = TtsService(
          primaryProvider: neural,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        await tts.speakText(
          'வணக்கம்! நான் உங்கள் அரியா.',
          modeName: 'Companion',
        );

        expect(tts.lastEffectiveLanguage, 'ta');
        expect(neural.synthesizedRequests, isEmpty);
        expect(native.spokenRequests, isNotEmpty);
        expect(native.spokenRequests.first.language, 'ta');
        tts.dispose();
      },
    );

    test(
      'Hindi Devanagari routes to Priyamvada Piper voice when downloaded',
      () async {
        final models = _FakeTtsModelManager({'aria_warm', 'priyamvada_hi'});
        final neural = _FakeSherpaTtsProvider(
          modelManager: models,
          ready: true,
          sampleRate: 22050,
        );
        final native = _FakeNativeFallbackProvider();
        final playback = _FakeAudioPlaybackService();

        final tts = TtsService(
          primaryProvider: neural,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        await tts.speakText(
          'नमस्ते! आज मौसम बहुत अच्छा है।',
          modeName: 'Companion',
        );

        expect(tts.lastEffectiveLanguage, 'hi');
        expect(neural.loadedVoiceIds, contains('priyamvada_hi'));
        expect(neural.synthesizedRequests, isNotEmpty);
        expect(native.spokenRequests, isEmpty);
        expect(playback.preparedSampleRates, [22050]);
        tts.dispose();
      },
    );

    test(
      'Hindi Devanagari falls back to offline Android Native (hi) when Priyamvada is not downloaded',
      () async {
        final models = _FakeTtsModelManager({'aria_warm'});
        final neural = _FakeSherpaTtsProvider(
          modelManager: models,
          ready: false,
        );
        final native = _FakeNativeFallbackProvider();
        final playback = _FakeAudioPlaybackService();

        final tts = TtsService(
          primaryProvider: neural,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        await tts.speakText('नमस्ते! मैं अरिया हूँ।', modeName: 'Companion');

        expect(tts.lastEffectiveLanguage, 'hi');
        expect(neural.synthesizedRequests, isEmpty);
        expect(native.spokenRequests, isNotEmpty);
        expect(native.spokenRequests.first.language, 'hi');
        tts.dispose();
      },
    );
  });

  group('Phase 3 — Dynamic Sample Rate & Playback Lifecycle', () {
    test(
      'Prepares AudioTrack using actual Piper 22050 Hz sample rate instead of hardcoded 16000 Hz',
      () async {
        final models = _FakeTtsModelManager({'aria_warm'});
        final neural = _FakeSherpaTtsProvider(
          modelManager: models,
          ready: true,
          sampleRate: 22050,
        );
        final native = _FakeNativeFallbackProvider();
        final playback = _FakeAudioPlaybackService();

        final tts = TtsService(
          primaryProvider: neural,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        await tts.speakText(
          'Hello! First sentence. Second sentence.',
          modeName: 'Companion',
        );

        expect(playback.preparedSampleRates, [22050]);
        expect(playback.writtenByteLengths.length, greaterThanOrEqualTo(2));
        expect(tts.isSpeaking, isFalse);
        tts.dispose();
      },
    );

    test(
      'Falls back cleanly to Android Native TTS if Piper throws during synthesis',
      () async {
        final models = _FakeTtsModelManager({'aria_warm'});
        final neural = _FakeSherpaTtsProvider(
          modelManager: models,
          ready: true,
          shouldThrowOnSynthesize: true,
        );
        final native = _FakeNativeFallbackProvider();
        final playback = _FakeAudioPlaybackService();

        final tts = TtsService(
          primaryProvider: neural,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        bool completed = false;
        await tts.speakText(
          'Fallback recovery works smoothly.',
          modeName: 'Companion',
          onDone: () => completed = true,
        );

        expect(native.spokenRequests.map((r) => r.text), [
          'Fallback recovery works smoothly.',
        ]);
        expect(completed, isTrue);
        expect(tts.isSpeaking, isFalse);
        tts.dispose();
      },
    );

    test(
      'Rapid stop/replace cancels old session cleanly without stale onDone callback',
      () async {
        final models = _FakeTtsModelManager({});
        final neural = _FakeSherpaTtsProvider(
          modelManager: models,
          ready: false,
        );
        final native = _FakeNativeFallbackProvider(
          speakDelay: const Duration(milliseconds: 60),
        );
        final playback = _FakeAudioPlaybackService();

        final tts = TtsService(
          primaryProvider: neural,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        int firstDoneCount = 0;
        int secondDoneCount = 0;

        final first = tts.speakText(
          'First message sentence one. First message sentence two.',
          modeName: 'Companion',
          onDone: () => firstDoneCount++,
        );

        await Future<void>.delayed(const Duration(milliseconds: 20));

        final second = tts.speakText(
          'Second message takes over immediately.',
          modeName: 'Companion',
          onDone: () => secondDoneCount++,
        );

        await Future.wait([first, second]);

        expect(firstDoneCount, 0);
        expect(secondDoneCount, 1);
        expect(tts.isSpeaking, isFalse);
        expect(native.stopCount, greaterThanOrEqualTo(1));
        tts.dispose();
      },
    );

    test(
      'Empty or emoji-only text does not crash and calls onDone cleanly',
      () async {
        final models = _FakeTtsModelManager({'aria_warm'});
        final neural = _FakeSherpaTtsProvider(
          modelManager: models,
          ready: true,
        );
        final native = _FakeNativeFallbackProvider();
        final playback = _FakeAudioPlaybackService();

        final tts = TtsService(
          primaryProvider: neural,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        bool done = false;
        await tts.speakText(
          '   😊🔥   ',
          modeName: 'Companion',
          onDone: () => done = true,
        );

        expect(done, isTrue);
        expect(neural.synthesizedRequests, isEmpty);
        expect(native.spokenRequests, isEmpty);
        expect(tts.isSpeaking, isFalse);
        tts.dispose();
      },
    );

    test(
      'VoiceStateManager tracks currentSpokenMessageId and resets cleanly on completion',
      () async {
        final models = _FakeTtsModelManager({});
        final neural = _FakeSherpaTtsProvider(
          modelManager: models,
          ready: false,
        );
        final native = _FakeNativeFallbackProvider(
          speakDelay: const Duration(milliseconds: 25),
        );
        final playback = _FakeAudioPlaybackService();

        final tts = TtsService(
          primaryProvider: neural,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        final container = ProviderContainer(
          overrides: [ttsServiceProvider.overrideWithValue(tts)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionVoiceProvider.notifier);
        final speakFuture = notifier.speakMessage(
          'Hey! That sounds awesome.',
          messageId: 'msg_101',
          detectedLanguage: 'English',
        );

        expect(container.read(companionVoiceProvider).isTtsSpeaking, isTrue);
        expect(
          container.read(companionVoiceProvider).currentSpokenMessageId,
          'msg_101',
        );

        await speakFuture;

        expect(container.read(companionVoiceProvider).isTtsSpeaking, isFalse);
        expect(
          container.read(companionVoiceProvider).currentSpokenMessageId,
          isNull,
        );
        expect(
          container.read(companionVoiceProvider).currentSpokenText,
          isNull,
        );

        tts.dispose();
      },
    );
  });

  group('Phase 3 — AndroidNativeTtsProvider Platform Channel Contract', () {
    const channel = MethodChannel('com.aicompanion.app/audio_foundation');
    final recordedCalls = <MethodCall>[];

    setUp(() {
      recordedCalls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            recordedCalls.add(call);
            switch (call.method) {
              case 'initNativeTts':
                return {'initialized': true};
              case 'speakNativeTts':
                return {'started': true, 'utteranceId': 'utt_42'};
              case 'stopNativeTts':
                return {'success': true};
              case 'isLanguageAvailableNativeTts':
                final lang = call.arguments['language'] as String?;
                return {'available': lang == 'en' || lang == 'ta'};
              case 'getAvailableNativeTtsVoices':
                return {
                  'voices': [
                    {
                      'name': 'en-us-x-sfg-local',
                      'locale': 'en-US',
                      'quality': 400,
                      'latency': 200,
                    },
                  ],
                };
              default:
                return null;
            }
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'Forwards language, speed, and pitch to native offline TTS and queries voices',
      () async {
        final provider = AndroidNativeTtsProvider();
        await provider.initialize();
        expect(provider.isReady, isTrue);

        final spoke = await provider.speak(
          const TtsSynthesisRequest(
            text: 'Hello from offline Android TTS!',
            language: 'ta',
            emotion: VoiceEmotion.friendly,
            speed: 1.04,
            pitch: 1.03,
          ),
        );
        expect(spoke, isTrue);

        final speakCall = recordedCalls.firstWhere(
          (c) => c.method == 'speakNativeTts',
        );
        expect(speakCall.arguments['text'], 'Hello from offline Android TTS!');
        expect(speakCall.arguments['language'], 'ta');
        expect(speakCall.arguments['speed'], closeTo(1.04, 0.001));
        expect(speakCall.arguments['pitch'], closeTo(1.03, 0.001));

        expect(await provider.isLanguageAvailable('ta'), isTrue);
        expect(await provider.isLanguageAvailable('fr'), isFalse);

        final voices = await provider.getAvailableVoices();
        expect(voices.length, 1);
        expect(voices.first['name'], 'en-us-x-sfg-local');

        await provider.stop();
        expect(recordedCalls.any((c) => c.method == 'stopNativeTts'), isTrue);
      },
    );
  });

  group('Phase 3 — Spoken Text Cleanup & SearchMob Citation Stripping', () {
    test(
      'Strips markdown, citations, emojis, and URLs while preserving factual numbers and dates',
      () {
        const raw =
            '**Breaking Update** 😊: On 19 November 2026, Petrol is Rs. 102.50 [1] [2]. '
            'Read more at https://example.com/news.';

        final cleaned = TtsTextPreprocessor.preprocessForCompanion(raw);

        expect(cleaned, isNot(contains('**')));
        expect(cleaned, isNot(contains('😊')));
        expect(cleaned, isNot(contains('[1]')));
        expect(cleaned, isNot(contains('[2]')));
        expect(cleaned, isNot(contains('https://')));
        expect(cleaned, contains('19 November 2026'));
        expect(cleaned, contains('102.50'));
      },
    );

    test(
      'MultilingualSpeechFormatter strips SearchMob citations and preserves display text intact',
      () {
        const formatter = MultilingualSpeechFormatter();
        const response =
            'M. K. Stalin became Chief Minister on May 7, 2021 [1]. Check https://tn.gov.in for details.';

        final formatted = formatter.formatResponse(response);

        // Display text stays unchanged for chat UI
        expect(formatted.displayText, response);
        // Speech text strips citations and URLs while keeping factual date
        expect(formatted.speechText, isNot(contains('[1]')));
        expect(formatted.speechText, isNot(contains('https://')));
        expect(formatted.speechText, contains('May 7, 2021'));
      },
    );
  });

  group('Phase 3 — Voice Config Auto-Speak Defaults', () {
    test(
      'TtsVoiceConfig preserves autoSpeakResponses setting across copyWith',
      () {
        const initial = TtsVoiceConfig(
          voiceId: 'aria_warm',
          voiceName: 'Aria',
          autoSpeakResponses: false,
        );
        final enabled = initial.copyWith(autoSpeakResponses: true);
        final map = enabled.toMap();
        final restored = TtsVoiceConfig.fromMap(map);

        expect(initial.autoSpeakResponses, isFalse);
        expect(enabled.autoSpeakResponses, isTrue);
        expect(restored.autoSpeakResponses, isTrue);
      },
    );
  });
}
