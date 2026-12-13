import 'dart:async';
import 'dart:io';

import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/conversation_session.dart';
import 'package:ai_companion/core/ai/expressive_speech_metadata.dart';
import 'package:ai_companion/core/ai/native_session_tracker.dart';
import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_cancellation.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/core/voice/android_native_tts_provider.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/sherpa_tts_provider.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_model_manager.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/voice_settings_repository.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _E2ERuntime implements AIRuntimeService {
  List<String> nextTokens = const ['Hey! Glad to hear from you!'];
  bool manualControl = false;
  StreamController<String>? controller;
  int generateCount = 0;

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? activeSessionKey;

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
      text: nextTokens.join(),
      latencyMs: 10,
      tokensGenerated: nextTokens.length,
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
  }) {
    generateCount++;
    activeSessionKey = sessionKey;
    if (manualControl) {
      controller = StreamController<String>();
      return controller!.stream;
    }
    return Stream.fromIterable(nextTokens);
  }
}

class _E2ESearchClient extends SearchMobClient {
  SearchMobResult Function(String query)? handler;
  int callCount = 0;

  @override
  Future<SearchMobResult> search(
    String rawQuery, {
    int port = SearchSettings.defaultPort,
    int maxResults = SearchSettings.defaultMaxResults,
    SearchCancellation? cancellation,
  }) async {
    callCount++;
    if (handler != null) {
      return handler!(rawQuery);
    }
    return SearchMobResult.empty();
  }
}

class _E2ETtsModelManager extends TtsModelManager {
  final Set<String> downloaded;

  _E2ETtsModelManager(this.downloaded);

  @override
  Future<bool> isVoiceDownloaded(String voiceId) async =>
      downloaded.contains(voiceId);
}

class _E2ESherpaProvider extends SherpaTtsProvider {
  bool ready;
  final int sampleRate = 22050;
  bool throwOnSynthesize;
  final List<TtsSynthesisRequest> requests = [];
  int disposeCount = 0;
  int stopCount = 0;

  _E2ESherpaProvider({
    required super.modelManager,
    this.ready = true,
    this.throwOnSynthesize = false,
  });

  @override
  bool get isReady => ready;

  @override
  Future<bool> loadVoice(String voiceId) async {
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
    disposeCount++;
    ready = false;
  }

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    requests.add(request);
    if (throwOnSynthesize) {
      throw StateError('Simulated Piper failure');
    }
    yield TtsAudioChunk(
      pcmBytes: Uint8List.fromList([1, 2, 3, 4]),
      chunkIndex: 0,
      isLastChunk: true,
      sampleRate: sampleRate,
    );
  }
}

class _E2ENativeTtsProvider extends AndroidNativeTtsProvider {
  final List<TtsSynthesisRequest> requests = [];
  Duration speakDelay;
  int stopCount = 0;
  int disposeCount = 0;

  _E2ENativeTtsProvider({this.speakDelay = Duration.zero});

  @override
  bool get isReady => true;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> speak(
    TtsSynthesisRequest request, {
    bool waitForCompletion = true,
  }) async {
    requests.add(request);
    if (speakDelay > Duration.zero) {
      await Future<void>.delayed(speakDelay);
    }
    return true;
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
  }
}

class _E2EAudioPlaybackService extends AudioPlaybackService {
  final List<int> preparedRates = [];
  final List<int> writtenChunkSizes = [];
  int finishStreamCount = 0;
  int stopCount = 0;

  @override
  Future<bool> prepareStream({int sampleRate = 16000}) async {
    preparedRates.add(sampleRate);
    return true;
  }

  @override
  Future<int> writeChunk(Uint8List bytes) async {
    writtenChunkSizes.add(bytes.length);
    return bytes.length;
  }

  @override
  Future<void> finishStream() async {
    finishStreamCount++;
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }
}

Future<void> _settle() async {
  await Future<void>.delayed(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 4 — End-to-End Integration Suite', () {
    test(
      '1. Normal Companion message flows end-to-end to expressive Piper TTS and releases AudioTrack/focus',
      () async {
        final runtime = _E2ERuntime()
          ..nextTokens = [
            'Aria: Hey!! That is awesome news, so happy for you!',
          ];
        final models = _E2ETtsModelManager({'aria_warm'});
        final sherpa = _E2ESherpaProvider(modelManager: models);
        final native = _E2ENativeTtsProvider();
        final playback = _E2EAudioPlaybackService();
        final tts = TtsService(
          primaryProvider: sherpa,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            ttsServiceProvider.overrideWithValue(tts),
          ],
        );
        addTearDown(() {
          container.dispose();
          tts.dispose();
        });

        await container
            .read(companionChatProvider.notifier)
            .sendMessage('I passed my exam today!');
        await _settle();

        final messages = container.read(companionChatProvider).messages;
        expect(messages.length, greaterThanOrEqualTo(2));
        final reply = messages.last;
        expect(reply.sender, ChatSender.companion);
        expect(reply.text, isNot(startsWith('Aria:')));
        expect(reply.effectiveSpeechText, isNotEmpty);

        await container
            .read(companionVoiceProvider.notifier)
            .speakMessage(
              reply.effectiveSpeechText,
              speechMetadata: reply.speechMetadata,
              messageId: reply.id,
              detectedLanguage: reply.detectedLanguage,
              hasFactualSearchSources:
                  reply.searchSources != null &&
                  reply.searchSources!.isNotEmpty,
            );

        expect(sherpa.requests, isNotEmpty);
        expect(playback.preparedRates, [22050]);
        expect(playback.finishStreamCount, 1);
        expect(container.read(companionVoiceProvider).isTtsSpeaking, isFalse);
      },
    );

    test(
      '2. SearchMob grounded answer validates citations, strips [1] for speech, and preserves warm informative tone',
      () async {
        final runtime = _E2ERuntime()
          ..nextTokens = [
            'M. K. Stalin is the Chief Minister of Tamil Nadu [1].',
          ];
        final searchClient = _E2ESearchClient()
          ..handler = (_) => SearchMobResult.success([
            const SearchResult(
              index: 1,
              title: 'Tamil Nadu CM',
              snippet: 'M. K. Stalin is the Chief Minister of Tamil Nadu.',
              url: 'https://tn.gov.in/cm',
            ),
          ]);
        final models = _E2ETtsModelManager({'aria_warm'});
        final sherpa = _E2ESherpaProvider(modelManager: models);
        final native = _E2ENativeTtsProvider();
        final playback = _E2EAudioPlaybackService();
        final tts = TtsService(
          primaryProvider: sherpa,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(searchClient),
            ttsServiceProvider.overrideWithValue(tts),
          ],
        );
        addTearDown(() {
          container.dispose();
          tts.dispose();
        });

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Who is the current CM of Tamil Nadu?');
        await _settle();

        final reply = container.read(companionChatProvider).messages.last;
        expect(searchClient.callCount, 1);
        expect(reply.searchSources, isNotEmpty);
        expect(reply.text, contains('[1]'));
        expect(reply.effectiveSpeechText, isNot(contains('[1]')));

        await container
            .read(companionVoiceProvider.notifier)
            .speakMessage(
              reply.effectiveSpeechText,
              speechMetadata: reply.speechMetadata,
              messageId: reply.id,
              detectedLanguage: reply.detectedLanguage,
              hasFactualSearchSources: true,
            );

        expect(tts.lastExpressionProfile?.expression, VoiceEmotion.friendly);
        expect(tts.lastExpressionProfile?.style, SpeakingStyle.informative);
        final spokenRequests = [...sherpa.requests, ...native.requests];
        expect(spokenRequests, isNotEmpty);
        expect(spokenRequests.first.text, isNot(contains('[1]')));
      },
    );

    test(
      '3. Search failure resets native session cleanly and subsequent turn recovers',
      () async {
        var attempt = 0;
        final searchClient = _E2ESearchClient()
          ..handler = (_) {
            attempt++;
            if (attempt == 1) {
              return const SearchMobResult(
                status: SearchMobStatus.unavailable,
                errorMessage: 'Connection refused',
              );
            }
            return SearchMobResult.success([
              const SearchResult(
                index: 1,
                title: 'Weather Chennai',
                snippet: 'Chennai is 31C today.',
                url: 'https://weather.example/chennai',
              ),
            ]);
          };
        final runtime = _E2ERuntime()
          ..nextTokens = [
            'I could not reach live search right now, so I cannot verify current weather.',
          ];

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(searchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        await container
            .read(companionChatProvider.notifier)
            .sendMessage('What is the latest weather in Chennai today?');
        await _settle();

        final convId = container
            .read(companionChatProvider)
            .activeConversationId;
        final sessionKey = '${AiMode.companion.id}:$convId';
        // After search failure, native session must NOT remain marked warm
        expect(
          container.read(nativeSessionTrackerProvider).activeSessionKey,
          isNot(sessionKey),
        );

        runtime.nextTokens = ['Chennai is 31C today [1].'];
        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Check latest weather in Chennai today');
        await _settle();

        final recovered = container.read(companionChatProvider).messages.last;
        expect(searchClient.callCount, 2);
        expect(recovered.searchSources, isNotEmpty);
        expect(recovered.text, contains('31C'));
      },
    );

    test(
      '4. Cancelled generation stops stream cleanly and does not leave stale generating state',
      () async {
        final runtime = _E2ERuntime()..manualControl = true;
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final sendFuture = container
            .read(companionChatProvider.notifier)
            .sendMessage('Tell me a long story');
        await _settle();

        expect(container.read(companionChatProvider).isGenerating, isTrue);

        container.read(companionChatProvider.notifier).cancelGeneration();
        runtime.controller?.add('late token after cancel');
        await runtime.controller?.close();
        await sendFuture;
        await _settle();

        final state = container.read(companionChatProvider);
        expect(state.isGenerating, isFalse);
        expect(state.messages.last.text, isNot(contains('late token')));
      },
    );

    test(
      '5. Invalid search citation is rejected by SearchAnswerGuard before speechText is produced',
      () async {
        final runtime = _E2ERuntime()
          ..nextTokens = ['Fabricated fact citing nonexistent source [9].'];
        final searchClient = _E2ESearchClient()
          ..handler = (_) => SearchMobResult.success([
            const SearchResult(
              index: 1,
              title: 'Real Source',
              snippet: 'Verified fact.',
              url: 'https://example.org/verified',
            ),
          ]);

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(searchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        await container
            .read(companionChatProvider.notifier)
            .sendMessage('Latest SpaceX launch news today?');
        await _settle();

        final reply = container.read(companionChatProvider).messages.last;
        expect(reply.text, SearchAnswerGuard.unverified);
        expect(reply.effectiveSpeechText, isNot(contains('Fabricated fact')));
        expect(reply.effectiveSpeechText, isNot(contains('[9]')));
      },
    );

    test(
      '6. Mode switching isolates Companion expressive voice from AI Chat neutral voice',
      () async {
        final models = _E2ETtsModelManager({'aria_warm', 'assistant_clear'});
        final sherpa = _E2ESherpaProvider(modelManager: models);
        final native = _E2ENativeTtsProvider();
        final playback = _E2EAudioPlaybackService();
        final tts = TtsService(
          primaryProvider: sherpa,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        final container = ProviderContainer(
          overrides: [ttsServiceProvider.overrideWithValue(tts)],
        );
        addTearDown(() {
          container.dispose();
          tts.dispose();
        });

        await container
            .read(companionVoiceProvider.notifier)
            .speakMessage(
              'Whoa! No way, that is incredible!',
              messageId: 'comp_1',
            );
        expect(tts.lastExpressionProfile?.expression, VoiceEmotion.surprised);

        await container
            .read(aiChatVoiceProvider.notifier)
            .speakMessage(
              'Whoa! No way, that is incredible!',
              messageId: 'ai_1',
            );
        expect(tts.lastExpressionProfile?.expression, VoiceEmotion.neutral);
        expect(
          container
              .read(aiChatProvider)
              .messages
              .where((m) => m.sender == ChatSender.user),
          isEmpty,
        );
      },
    );

    test(
      '7 & 8. Missing espeak-ng-data or .part download fails integrity check, cleans up, and falls back to Android Native TTS',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('aria_tts_p4_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final manager = TtsModelManager(customStoragePath: tempDir.path);
        final voiceDir = await manager.getVoiceDirectory('aria_warm');
        File(
          '${voiceDir.path}/en_US-amy-medium.onnx',
        ).writeAsBytesSync(List<int>.filled(2048, 7));
        File('${voiceDir.path}/tokens.txt').writeAsStringSync('a 1\nb 2\n');
        // Missing espeak-ng-data -> must NOT report as downloaded
        expect(await manager.isVoiceDownloaded('aria_warm'), isFalse);

        // Create espeak-ng-data + .part marker -> incomplete download must fail
        final espeakDir = Directory('${voiceDir.path}/espeak-ng-data')
          ..createSync(recursive: true);
        File('${espeakDir.path}/phontab').writeAsBytesSync([1, 2, 3]);
        File(
          '${voiceDir.path}/en_US-amy-medium.onnx.part',
        ).writeAsBytesSync([9, 9]);
        expect(await manager.isVoiceDownloaded('aria_warm'), isFalse);

        final removed = await manager.cleanupIncompleteDownloads('aria_warm');
        expect(removed, 1);
        expect(await manager.isVoiceDownloaded('aria_warm'), isTrue);

        // When Piper throws at runtime, TtsService seamlessly falls back to Android Native
        final sherpa = _E2ESherpaProvider(
          modelManager: manager,
          throwOnSynthesize: true,
        );
        final native = _E2ENativeTtsProvider();
        final playback = _E2EAudioPlaybackService();
        final tts = TtsService(
          primaryProvider: sherpa,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: manager,
        );
        addTearDown(tts.dispose);

        await tts.speakText('Fallback check.', modeName: 'Companion');
        expect(native.requests.map((r) => r.text), ['Fallback check.']);
      },
    );

    test(
      '9 & 11. Speech interruption, duplicate messageId guard, and stale callback rejection',
      () async {
        final models = _E2ETtsModelManager({});
        final sherpa = _E2ESherpaProvider(modelManager: models, ready: false);
        final native = _E2ENativeTtsProvider(
          speakDelay: const Duration(milliseconds: 50),
        );
        final playback = _E2EAudioPlaybackService();
        final tts = TtsService(
          primaryProvider: sherpa,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        final container = ProviderContainer(
          overrides: [ttsServiceProvider.overrideWithValue(tts)],
        );
        addTearDown(() {
          container.dispose();
          tts.dispose();
        });

        final voiceNotifier = container.read(companionVoiceProvider.notifier);
        final first = voiceNotifier.speakMessage(
          'First sentence. Second sentence.',
          messageId: 'dup_1',
        );
        // Duplicate messageId while already speaking must be ignored
        await voiceNotifier.speakMessage(
          'First sentence. Second sentence.',
          messageId: 'dup_1',
        );
        expect(native.requests.length, 1);

        // Interrupt immediately with a new message
        final second = voiceNotifier.speakMessage(
          'Interrupting message.',
          messageId: 'msg_2',
        );
        await Future.wait([first, second]);

        expect(native.stopCount, greaterThanOrEqualTo(1));
        expect(container.read(companionVoiceProvider).isTtsSpeaking, isFalse);
        expect(
          container.read(companionVoiceProvider).currentSpokenMessageId,
          isNull,
        );
      },
    );

    test(
      '10. Multilingual routing covers English, Tamil, Tanglish, Hindi, and Hinglish without cloud synthesis',
      () {
        expect(TtsService.resolveEffectiveLanguage('Hello Aria!'), 'en');
        expect(TtsService.resolveEffectiveLanguage('வணக்கம் அரியா!'), 'ta');
        expect(
          TtsService.resolveEffectiveLanguage(
            'Enna panra macha?',
            detectedLanguage: 'Tanglish',
          ),
          'ta',
        );
        expect(TtsService.resolveEffectiveLanguage('नमस्ते अरिया!'), 'hi');
        expect(
          TtsService.resolveEffectiveLanguage(
            'Aaj mausam mast hai!',
            detectedLanguage: 'Hinglish',
          ),
          'hi',
        );
      },
    );

    test(
      '12. Strict On-Device Privacy Mode blocks all SearchMob HTTP calls',
      () async {
        final runtime = _E2ERuntime()
          ..nextTokens = [
            'Live web search is blocked by Strict On-Device Only Mode.',
          ];
        final searchClient = _E2ESearchClient();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(searchClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        await container
            .read(searchSettingsProvider.notifier)
            .setStrictOnDeviceOnly(true);

        await container
            .read(companionChatProvider.notifier)
            .sendMessage(
              'What is the latest Bitcoin price today?',
              forceSearch: true,
            );
        await _settle();

        expect(searchClient.callCount, 0);
        expect(
          container.read(companionChatProvider).searchState,
          SearchExecutionState.blockedByStrictPrivacy,
        );
      },
    );

    test(
      '13. Conversation persistence and Voice Settings persistence round-trip across app restart',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('aria_persist_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        // Conversation JSON round-trip with speech + search metadata
        final originalSession = ConversationSession(
          id: 'conv_persist_1',
          mode: AiMode.companion,
          title: 'Persist Test',
          createdAt: DateTime(2026, 11, 19, 10, 0),
          updatedAt: DateTime(2026, 11, 19, 10, 5),
          messages: [
            ChatMessage(
              id: 'm_1',
              text: 'Hello! Source [1]',
              speechText: 'Hello! Source',
              detectedLanguage: 'Tamil',
              speechMetadata: const ExpressiveSpeechMetadata(
                emotion: VoiceEmotion.happy,
                style: SpeakingStyle.conversational,
              ),
              sender: ChatSender.companion,
              timestamp: DateTime(2026, 11, 19, 10, 1),
              searchSources: const [
                SearchResult(
                  index: 1,
                  title: 'Test',
                  snippet: 'Snippet',
                  url: 'https://example.com',
                ),
              ],
            ),
          ],
        );

        final restoredSession = ConversationSession.fromJson(
          originalSession.toJson(),
        );
        expect(restoredSession.messages.length, 1);
        expect(restoredSession.messages.first.speechText, 'Hello! Source');
        expect(restoredSession.messages.first.detectedLanguage, 'Tamil');
        expect(
          restoredSession.messages.first.speechMetadata?.emotion,
          VoiceEmotion.happy,
        );
        expect(restoredSession.messages.first.searchSources?.length, 1);

        // Voice settings persistence across ProviderContainer restart
        final repo = LocalVoiceSettingsRepository(
          directoryResolver: () async => tempDir.path,
        );

        final container1 = ProviderContainer(
          overrides: [voiceSettingsRepositoryProvider.overrideWithValue(repo)],
        );
        container1
            .read(companionVoiceConfigProvider.notifier)
            .updateConfig(
              const TtsVoiceConfig(
                voiceId: 'tamil_native',
                voiceName: 'Tamil Native Offline',
                language: 'ta',
                speed: 1.06,
                pitch: 1.02,
                defaultEmotion: VoiceEmotion.friendly,
                autoSpeakResponses: true,
              ),
            );
        await _settle();
        container1.dispose();

        // Simulate fresh app restart with new ProviderContainer
        final container2 = ProviderContainer(
          overrides: [
            voiceSettingsRepositoryProvider.overrideWithValue(
              LocalVoiceSettingsRepository(
                directoryResolver: () async => tempDir.path,
              ),
            ),
          ],
        );
        addTearDown(container2.dispose);

        // Trigger build and allow async load from disk
        container2.read(companionVoiceProvider);
        await _settle();

        final restoredVoiceState = container2.read(companionVoiceProvider);
        expect(restoredVoiceState.ttsVoiceConfig?.voiceId, 'tamil_native');
        expect(restoredVoiceState.ttsVoiceConfig?.autoSpeakResponses, isTrue);
        expect(restoredVoiceState.ttsVoiceConfig?.speed, closeTo(1.06, 0.001));
      },
    );

    test(
      '14. Resource cleanup unloads both Piper and Native providers cleanly',
      () async {
        final models = _E2ETtsModelManager({'aria_warm'});
        final sherpa = _E2ESherpaProvider(modelManager: models);
        final native = _E2ENativeTtsProvider();
        final playback = _E2EAudioPlaybackService();
        final tts = TtsService(
          primaryProvider: sherpa,
          nativeFallbackProvider: native,
          playbackService: playback,
          modelManager: models,
        );

        await tts.speakText('Cleanup test.', modeName: 'Companion');
        expect(playback.finishStreamCount, 1);

        await tts.unloadModel();
        expect(sherpa.disposeCount, 1);
        expect(native.disposeCount, 1);
        expect(playback.stopCount, greaterThanOrEqualTo(1));

        tts.dispose();
      },
    );
  });
}
