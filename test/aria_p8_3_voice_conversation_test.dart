import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/conversation_session.dart';
import 'package:ai_companion/core/ai/mode_chat_state.dart';
import 'package:ai_companion/core/voice/android_native_tts_provider.dart';
import 'package:ai_companion/core/voice/audio_permission_service.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/audio_recording_service.dart';
import 'package:ai_companion/core/voice/indic_tiny_tts_provider.dart';
import 'package:ai_companion/core/voice/stt_interface.dart';
import 'package:ai_companion/core/voice/stt_model_manager.dart';
import 'package:ai_companion/core/voice/stt_service.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_model_manager.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/tts_text_preprocessor.dart';
import 'package:ai_companion/core/voice/voice_conversation_controller.dart';
import 'package:ai_companion/core/voice/voice_settings_repository.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePermissionService extends AudioPermissionService {
  AudioPermissionStatus result = AudioPermissionStatus.granted;

  @override
  Future<AudioPermissionStatus> checkPermission() async => result;

  @override
  Future<AudioPermissionStatus> requestPermission() async => result;
}

class _FakeRecordingService extends AudioRecordingService {
  bool _recording = false;
  int startCalls = 0;
  int cancelCalls = 0;
  String nextPath = '';

  @override
  bool get isRecording => _recording;

  @override
  Future<String> startRecording({int maxDurationSeconds = 60}) async {
    startCalls++;
    _recording = true;
    return nextPath;
  }

  @override
  Future<AudioRecordingResult?> stopRecording() async {
    _recording = false;
    return AudioRecordingResult(
      filePath: nextPath,
      durationMs: 1400,
      sampleRate: 16000,
      fileSizeBytes: 44844,
    );
  }

  @override
  Future<bool> cancelRecording() async {
    cancelCalls++;
    _recording = false;
    return true;
  }

  @override
  void dispose() {}
}

class _FakePlaybackService extends AudioPlaybackService {
  int stopCalls = 0;
  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<bool> prepareStream({int sampleRate = 16000}) async => true;

  @override
  Future<int> writeChunk(Uint8List pcmBytes) async => pcmBytes.length;

  @override
  Future<void> finishStream() async {}

  @override
  void dispose() {}
}

class _FakeSttModelManager extends SttModelManager {
  final Map<String, bool> installed;
  _FakeSttModelManager(this.installed);

  @override
  Future<bool> isModelDownloaded(String modelId) async =>
      installed[modelId] ?? false;

  @override
  Future<SttModelConfig?> getModelConfig(String modelId) async {
    if (installed[modelId] != true) return null;
    return SttModelConfig(
      modelId: modelId,
      modelName: modelId,
      encoderPath: '/mock/$modelId.bin',
      decoderPath: '',
      tokensPath: '',
      modelType: 'whisper_ggml',
    );
  }
}

class _FakeSttProvider implements SttProvider {
  bool ready = true;
  bool unloaded = false;
  int cancelCalls = 0;
  SttTranscriptionResult nextResult = const SttTranscriptionResult(
    text: 'வணக்கம் ஆரியா',
    detectedLanguage: 'ta',
  );

  @override
  String get providerId => 'fake_whisper';

  @override
  String get providerName => 'Fake Whisper';

  @override
  SttEngineStatus get status =>
      ready ? SttEngineStatus.ready : SttEngineStatus.uninitialized;

  @override
  bool get isReady => ready;

  @override
  Future<bool> initialize(SttModelConfig config) async {
    ready = true;
    return true;
  }

  @override
  Future<SttTranscriptionResult> transcribeFile(
    String audioFilePath, {
    SttLanguage language = SttLanguage.auto,
  }) async => nextResult;

  @override
  Future<void> cancel() async {
    cancelCalls++;
  }

  @override
  Future<void> dispose() async {
    ready = false;
    unloaded = true;
  }
}

class _FakeCompanionChatNotifier extends CompanionChatNotifier {
  final List<String> sentMessages = [];
  int cancelCalls = 0;

  @override
  ModeChatState build() {
    return ModeChatState(
      mode: AiMode.companion,
      conversations: [
        ConversationSession(
          id: 'conv_comp_1',
          mode: AiMode.companion,
          title: 'Companion Chat',
          messages: const [],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
        ConversationSession(
          id: 'conv_comp_2',
          mode: AiMode.companion,
          title: 'Second Chat',
          messages: const [],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ],
      activeConversationId: 'conv_comp_1',
    );
  }

  @override
  Future<void> sendMessage(
    String text, {
    String? attachmentName,
    List<String>? explicitImagePaths,
    bool forceSearch = false,
  }) async {
    sentMessages.add(text);
    state = state.copyWith(isGenerating: true);
  }

  void completeAssistantReply(String text, {String id = 'msg_bot_1', String? lang}) {
    final msg = ChatMessage(
      id: id,
      text: text,
      speechText: text,
      detectedLanguage: lang,
      sender: ChatSender.companion,
      timestamp: DateTime(2026),
    );
    final updated = state.conversations.map((c) {
      if (c.id != state.activeConversationId) return c;
      return c.copyWith(messages: [...c.messages, msg]);
    }).toList();
    state = state.copyWith(conversations: updated, isGenerating: false);
  }

  @override
  void cancelGeneration() {
    cancelCalls++;
    state = state.copyWith(isGenerating: false);
  }

  void switchConversation(String conversationId) {
    state = state.copyWith(
      activeConversationId: conversationId,
      isGenerating: false,
    );
  }
}

class _FakeAIChatNotifier extends AIChatNotifier {
  final List<String> sentMessages = [];

  @override
  ModeChatState build() {
    return ModeChatState(
      mode: AiMode.aiChat,
      conversations: [
        ConversationSession(
          id: 'conv_ai_1',
          mode: AiMode.aiChat,
          title: 'AI Chat',
          messages: const [],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ],
      activeConversationId: 'conv_ai_1',
    );
  }

  @override
  Future<void> sendMessage(
    String text, {
    String? attachmentName,
    List<String>? explicitImagePaths,
    bool forceSearch = false,
  }) async {
    sentMessages.add(text);
    state = state.copyWith(isGenerating: true);
  }
}

class _FakeTtsModelManager extends TtsModelManager {
  final Map<String, bool> installed;
  _FakeTtsModelManager(this.installed);

  @override
  Future<bool> isVoiceDownloaded(String voiceId) async =>
      installed[voiceId] ?? false;
}

class _FakeIndicTinyTtsProvider extends IndicTinyTtsProvider {
  int speakCount = 0;
  String? lastSynthesizedText;

  @override
  bool get isReady => true;

  @override
  Future<bool> initialize() async => true;

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    speakCount++;
    lastSynthesizedText = request.text;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    yield TtsAudioChunk(
      pcmBytes: Uint8List.fromList([0, 1, 2, 3]),
      chunkIndex: 0,
      isLastChunk: true,
      sampleRate: 24000,
    );
  }
}

class _FakeAndroidNativeTtsProvider extends AndroidNativeTtsProvider {
  int speakCount = 0;
  String? lastLanguage;

  @override
  bool get isReady => true;

  @override
  Future<bool> initialize() async => true;

  @override
  Future<bool> speak(
    TtsSynthesisRequest request, {
    bool waitForCompletion = true,
  }) async {
    speakCount++;
    lastLanguage = request.language;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  late _FakePermissionService perm;
  late _FakeRecordingService rec;
  late _FakePlaybackService playback;
  late _FakeSttModelManager sttModels;
  late _FakeSttProvider sttProvider;
  late SttService sttService;
  late _FakeTtsModelManager ttsModels;
  late _FakeIndicTinyTtsProvider indicProvider;
  late _FakeAndroidNativeTtsProvider androidTts;
  late TtsService ttsService;
  late _FakeCompanionChatNotifier compChat;
  late _FakeAIChatNotifier aiChat;

  ProviderContainer makeContainer({bool Function()? lowMem}) {
    final container = ProviderContainer(
      overrides: [
        audioPermissionServiceProvider.overrideWithValue(perm),
        audioRecordingServiceProvider.overrideWithValue(rec),
        audioPlaybackServiceProvider.overrideWithValue(playback),
        sttModelManagerProvider.overrideWithValue(sttModels),
        sttServiceProvider.overrideWithValue(sttService),
        ttsServiceProvider.overrideWithValue(ttsService),
        companionChatProvider.overrideWith(() => compChat),
        aiChatProvider.overrideWith(() => aiChat),
        if (lowMem != null)
          companionVoiceConversationProvider.overrideWith(
            () => VoiceConversationController(
              AiMode.companion,
              lowMemoryPredicate: () async => lowMem(),
            ),
          ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('aria_p8_3_test_');
    final wav = File('${tmpDir.path}/turn.wav')..writeAsBytesSync(List<int>.filled(200, 1));
    perm = _FakePermissionService();
    rec = _FakeRecordingService()..nextPath = wav.path;
    playback = _FakePlaybackService();
    sttModels = _FakeSttModelManager({'whisper_small_q5_1': true});
    sttProvider = _FakeSttProvider();
    sttService = SttService(
      provider: sttProvider,
      modelManager: sttModels,
      initialModelId: 'whisper_small_q5_1',
    );
    ttsModels = _FakeTtsModelManager({'indic_tiny_ta': true});
    indicProvider = _FakeIndicTinyTtsProvider();
    androidTts = _FakeAndroidNativeTtsProvider();
    ttsService = TtsService(
      indicTinyTamilProvider: indicProvider,
      nativeFallbackProvider: androidTts,
      playbackService: playback,
      modelManager: ttsModels,
    );
    compChat = _FakeCompanionChatNotifier();
    aiChat = _FakeAIChatNotifier();
  });

  tearDown(() {
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });

  group('ARIA P8.3 — Offline Voice-to-Voice Conversation', () {
    test('1-3, 5-9. Full Tamil voice turn: Mic -> Whisper -> Gemma -> Indic Tiny TTS -> Speaker', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);

      final started = await ctrl.startVoiceTurn();
      expect(started, isTrue);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.listening);
      expect(c.read(companionVoiceConversationProvider).turnId, isNotNull);
      expect(c.read(companionVoiceConversationProvider).conversationId, 'conv_comp_1');

      await ctrl.stopAndTranscribeTurn();
      expect(compChat.sentMessages, ['வணக்கம் ஆரியா']);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.thinking);

      compChat.completeAssistantReply('வணக்கம்! நான் நல்லா இருக்கேன்.', lang: 'ta');
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (indicProvider.speakCount >= 2 &&
            c.read(companionVoiceConversationProvider).phase ==
                VoiceTurnPhase.idle) {
          break;
        }
      }

      expect(indicProvider.speakCount, 2);
      expect(indicProvider.lastSynthesizedText, contains('நல்லா இருக்கேன்'));
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.idle);
    });

    test('2. Microphone permission denied & permanently denied enter error cleanly', () async {
      perm.result = AudioPermissionStatus.denied;
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      expect(await ctrl.startVoiceTurn(), isFalse);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.error);

      perm.result = AudioPermissionStatus.permanentlyDenied;
      expect(await ctrl.startVoiceTurn(), isFalse);
      expect(c.read(companionVoiceConversationProvider).errorMessage, contains('permanently denied'));
    });

    test('4. Empty or silence transcript is rejected and never sent to Gemma', () async {
      sttProvider.nextResult = const SttTranscriptionResult(text: '   ', detectedLanguage: 'ta');
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      await ctrl.startVoiceTurn();
      await ctrl.stopAndTranscribeTurn();
      expect(compChat.sentMessages, isEmpty);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.idle);
    });

    test('5. AI Chat mode routes voice turn to aiChatProvider', () async {
      final c = makeContainer();
      final ctrl = c.read(aiChatVoiceConversationProvider.notifier);
      sttProvider.nextResult = const SttTranscriptionResult(text: 'Explain Ohm law', detectedLanguage: 'en');
      await ctrl.startVoiceTurn();
      await ctrl.stopAndTranscribeTurn();
      expect(aiChat.sentMessages, ['Explain Ohm law']);
      expect(compChat.sentMessages, isEmpty);
    });

    test('6. Duplicate transcript submission for same turn is blocked', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      await ctrl.startVoiceTurn();
      await ctrl.stopAndTranscribeTurn();
      await ctrl.submitPendingTranscript();
      expect(compChat.sentMessages.length, 1);
    });

    test('7. Error assistant message (_err_) is never spoken aloud', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      await ctrl.startVoiceTurn();
      await ctrl.stopAndTranscribeTurn();
      compChat.completeAssistantReply('Error occurred', id: 'companion_err_1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(indicProvider.speakCount, 0);
    });

    test('10-11. Cancellation in listening/thinking and stopSpeaking()', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);

      await ctrl.startVoiceTurn();
      await ctrl.cancelTurn();
      expect(rec.cancelCalls, 1);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.idle);

      await ctrl.startVoiceTurn();
      await ctrl.stopAndTranscribeTurn();
      await ctrl.cancelTurn();
      expect(compChat.cancelCalls, 1);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.idle);

      await ctrl.stopSpeaking();
      expect(playback.stopCalls, greaterThanOrEqualTo(1));
    });

    test('12. New voice turn during playback stops playback first then acquires mic', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      unawaited(c.read(companionVoiceProvider.notifier).speakMessage('வணக்கம்', detectedLanguage: 'ta'));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await ctrl.startVoiceTurn();
      expect(playback.stopCalls, greaterThanOrEqualTo(1));
      expect(rec.startCalls, 1);
    });

    test('13-14. Conversation switching and late async callbacks do not speak stale reply', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      await ctrl.startVoiceTurn();
      await ctrl.stopAndTranscribeTurn();

      compChat.switchConversation('conv_comp_2');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      compChat.completeAssistantReply('வணக்கம்! Late reply', lang: 'ta');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(indicProvider.speakCount, 0);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.idle);
    });

    test('15. Duplicate startVoiceTurn while listening is ignored', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      expect(await ctrl.startVoiceTurn(), isTrue);
      expect(await ctrl.startVoiceTurn(), isFalse);
      expect(rec.startCalls, 1);
    });

    test('16. Missing STT model enters missingModel state cleanly', () async {
      sttModels = _FakeSttModelManager({});
      sttService = SttService(provider: sttProvider, modelManager: sttModels, initialModelId: 'whisper_small_q5_1');
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      expect(await ctrl.startVoiceTurn(), isFalse);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.missingModel);
    });

    test('17. Missing Indic Tiny Tamil TTS & Hindi honesty: Hindi never routes to Tamil Indic Tiny', () async {
      await ttsService.speakText('नमस्ते आर्या', modeName: 'Companion', detectedLanguage: 'hi');
      expect(indicProvider.speakCount, 0);
      expect(androidTts.speakCount, 1);
      expect(androidTts.lastLanguage, 'hi');
      expect(ttsService.lastStatusDetail, contains('Hindi'));
      expect(ttsService.lastStatusDetail, contains('Android system TTS'));
    });

    test('18. Gemma not loaded / generation fails without crashing voice controller', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      await ctrl.startVoiceTurn();
      await ctrl.stopAndTranscribeTurn();
      compChat.cancelGeneration();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.error);
      expect(c.read(companionVoiceConversationProvider).errorMessage, contains('No response'));
    });

    test('19. P3 low-memory predicate blocks voice turn when critically constrained', () async {
      final c = makeContainer(lowMem: () => true);
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      expect(await ctrl.startVoiceTurn(), isFalse);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.error);
      expect(c.read(companionVoiceConversationProvider).errorMessage, contains('memory'));
    });

    test('20-21. Background lifecycle and audio focus loss stop active mic and playback', () async {
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      await ctrl.startVoiceTurn();
      await ctrl.handleAppBackgrounded();
      expect(rec.cancelCalls, 1);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.idle);

      await ctrl.startVoiceTurn();
      await ctrl.handleAudioFocusLost();
      expect(rec.cancelCalls, 2);
      expect(c.read(companionVoiceConversationProvider).phase, VoiceTurnPhase.idle);
    });

    test('22, 24. Offline operation deletes temporary WAV after turn', () async {
      final wavFile = File(rec.nextPath);
      expect(wavFile.existsSync(), isTrue);
      final c = makeContainer();
      final ctrl = c.read(companionVoiceConversationProvider.notifier);
      await ctrl.startVoiceTurn();
      await ctrl.stopAndTranscribeTurn();
      expect(wavFile.existsSync(), isFalse);
    });

    test('23. Voice settings persist cleanly via LocalVoiceSettingsRepository', () async {
      final repo = LocalVoiceSettingsRepository(directoryResolver: () async => tmpDir.path);
      const cfg = TtsVoiceConfig(
        voiceId: 'indic_tiny_ta',
        voiceName: 'Indic Tiny Tamil',
        language: 'ta',
        autoSpeakResponses: true,
      );
      await repo.saveConfig('companion', cfg);
      final loaded = await repo.loadConfig('companion');
      expect(loaded?.voiceId, 'indic_tiny_ta');
      expect(loaded?.autoSpeakResponses, isTrue);
      expect(loaded?.language, 'ta');
    });

    test('25. Tanglish spoken normalization maps Tamil words without altering chat text', () {
      const display = 'Seri, naan nalla irukken. Nee epdi irukka?';
      final spoken = TtsTextPreprocessor.normalizeTanglishForSpeech(display);
      expect(spoken, 'சரி, நான் நல்லா இருக்கேன். நீ எப்படி இருக்க?');
      expect(display, 'Seri, naan nalla irukken. Nee epdi irukka?');
    });
  });
}
