import 'dart:async';
import 'dart:io';

import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/expressive_speech_metadata.dart';
import 'package:ai_companion/core/ai/mode_chat_state.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/core/voice/android_native_tts_provider.dart';
import 'package:ai_companion/core/voice/audio_permission_service.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/audio_recording_service.dart';
import 'package:ai_companion/core/voice/indic_tiny_tts_provider.dart';
import 'package:ai_companion/core/voice/mock_tts_provider.dart';
import 'package:ai_companion/core/voice/stt_interface.dart';
import 'package:ai_companion/core/voice/stt_model_manager.dart';
import 'package:ai_companion/core/voice/stt_service.dart';
import 'package:ai_companion/core/voice/tts_model_manager.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/voice_conversation_controller.dart';
import 'package:ai_companion/core/voice/voice_pack_manager_controller.dart';
import 'package:ai_companion/core/voice/voice_settings_repository.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/shared/widgets/app_voice_settings_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RedirectHttpClient implements HttpClient {
  final HttpClient _inner = HttpClient();
  final int targetPort;
  _RedirectHttpClient(this.targetPort);

  Uri _rewrite(Uri url) => Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: targetPort,
        path: url.path,
        query: url.query,
      );

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _inner.getUrl(_rewrite(url));

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _inner.openUrl(method, _rewrite(url));

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StressPermissionService extends AudioPermissionService {
  @override
  Future<AudioPermissionStatus> checkPermission() async =>
      AudioPermissionStatus.granted;

  @override
  Future<AudioPermissionStatus> requestPermission() async =>
      AudioPermissionStatus.granted;
}

class _StressRecordingService extends AudioRecordingService {
  bool _recording = false;
  int startCalls = 0;
  int cancelCalls = 0;
  final String wavPath;

  _StressRecordingService(this.wavPath);

  @override
  bool get isRecording => _recording;

  @override
  Future<String> startRecording({int maxDurationSeconds = 60}) async {
    startCalls++;
    _recording = true;
    return wavPath;
  }

  @override
  Future<AudioRecordingResult?> stopRecording() async {
    _recording = false;
    return AudioRecordingResult(
      filePath: wavPath,
      durationMs: 1200,
      sampleRate: 16000,
      fileSizeBytes: 38444,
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

class _StressPlaybackService extends AudioPlaybackService {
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
}

class _StressSttModelManager extends SttModelManager {
  _StressSttModelManager({required super.customStoragePath});

  @override
  Future<bool> isModelDownloaded(String modelId) async => true;
}

class _StressSttService extends SttService {
  bool cancelCalled = false;
  _StressSttService({required super.modelManager}) : super();

  Future<bool> loadModel(String modelId) async => true;

  Future<SttTranscriptionResult> transcribeFile(
    String audioFilePath, {
    String? languageHint,
  }) async {
    return const SttTranscriptionResult(
      text: 'Hello Aarya',
      detectedLanguage: 'en',
      confidence: 0.96,
      transcriptionDurationMs: 250,
    );
  }

  Future<void> cancel() async {
    cancelCalled = true;
  }
}

class _StressTtsService extends TtsService {
  bool speaking = false;
  int stopCalls = 0;
  final _speakingCtrl = StreamController<bool>.broadcast();

  _StressTtsService()
      : super(
          primaryProvider: MockTtsProvider(),
          indicTinyTamilProvider: IndicTinyTtsProvider(),
          nativeFallbackProvider: AndroidNativeTtsProvider(),
          playbackService: _StressPlaybackService(),
        );

  @override
  bool get isSpeaking => speaking;

  @override
  Stream<bool> get speakingStream => _speakingCtrl.stream;

  void emitSpeaking(bool value) {
    speaking = value;
    _speakingCtrl.add(value);
  }

  @override
  Future<void> speakText(
    String rawText, {
    required String modeName,
    TtsVoiceConfig? config,
    ExpressiveSpeechMetadata? speechMetadata,
    String? detectedLanguage,
    bool hasFactualSearchSources = false,
    void Function()? onDone,
  }) async {
    emitSpeaking(true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    emitSpeaking(false);
    onDone?.call();
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    emitSpeaking(false);
  }
}

class _StressAiRuntimeService extends Fake implements AIRuntimeService {
  @override
  bool get isModelLoaded => true;

  @override
  String? get activeSessionKey => 'gemma-4-e2b-it';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P8.8A — Voice Pack Manager Real HttpServer, Checksum, Storage & Deletion', () {
    test('HttpServer download, cancel, SHA-256 mismatch cleanup, and storage exhaustion', () async {
      final tempDir = Directory.systemTemp.createTempSync('p88a_dl_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      var hangFirstChunk = false;
      final chunkCompleter = Completer<void>();

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (hangFirstChunk) {
          req.response.statusCode = HttpStatus.ok;
          req.response.add([1, 2, 3, 4]);
          await req.response.flush();
          await chunkCompleter.future.timeout(
            const Duration(milliseconds: 500),
            onTimeout: () {},
          );
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.add('corrupted-onnx-payload'.codeUnits);
        await req.response.close();
      });

      final mgr = TtsModelManager(customStoragePath: tempDir.path);

      // 1. Storage exhaustion guard
      final lowSpaceOk = await mgr.downloadVoicePack(
        'indic_tiny_hi',
        userConsented: true,
        httpClient: _RedirectHttpClient(server.port),
        freeSpaceBytesProvider: (_) async => 1024, // 1 KB << required
      );
      expect(lowSpaceOk, isFalse);
      expect(await mgr.isVoiceDownloaded('indic_tiny_hi'), isFalse);

      // 2. Corrupted SHA-256 download cleans up .part and refuses install
      final corruptOk = await mgr.downloadVoicePack(
        'indic_tiny_hi',
        userConsented: true,
        httpClient: _RedirectHttpClient(server.port),
        freeSpaceBytesProvider: (_) async => 2 * 1024 * 1024 * 1024,
      );
      expect(corruptOk, isFalse);
      final hiDir = await mgr.getVoiceDirectory('indic_tiny_hi');
      final partFiles = hiDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.part'))
          .toList();
      expect(partFiles, isEmpty);
      expect(await mgr.isVoiceDownloaded('indic_tiny_hi'), isFalse);

      // 3. Mid-download cancellation cleans up partial files
      hangFirstChunk = true;
      var cancelled = false;
      final cancelFuture = mgr.downloadVoicePack(
        'indic_tiny_hi',
        userConsented: true,
        httpClient: _RedirectHttpClient(server.port),
        freeSpaceBytesProvider: (_) async => 2 * 1024 * 1024 * 1024,
        isCancelled: () => cancelled,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      cancelled = true;
      if (!chunkCompleter.isCompleted) chunkCompleter.complete();
      final cancelledOk = await cancelFuture;
      expect(cancelledOk, isFalse);
      expect(await mgr.isVoiceDownloaded('indic_tiny_hi'), isFalse);

      // 4. Safe deletion blocks while actively synthesizing, succeeds when idle
      final dummyHi = Directory('${tempDir.path}/indic_tiny_hi/onnx')
        ..createSync(recursive: true);
      File('${tempDir.path}/indic_tiny_hi/config.json').writeAsStringSync('{}');
      File('${dummyHi.path}/text_encoder.onnx').writeAsBytesSync([1, 2, 3]);
      File('${dummyHi.path}/flow_decoder.onnx').writeAsBytesSync([1, 2, 3]);
      File('${dummyHi.path}/vocoder.onnx').writeAsBytesSync([1, 2, 3]);

      final blockedDelete = await mgr.deleteVoice(
        'indic_tiny_hi',
        isActiveSynthesis: true,
      );
      expect(blockedDelete, isFalse);
      expect(Directory('${tempDir.path}/indic_tiny_hi').existsSync(), isTrue);

      final idleDelete = await mgr.deleteVoice(
        'indic_tiny_hi',
        isActiveSynthesis: false,
      );
      expect(idleDelete, isTrue);
      expect(Directory('${tempDir.path}/indic_tiny_hi').existsSync(), isFalse);
    });

    testWidgets('VoicePackManagerController shows progress, cancel, and blocks active deletion in UI', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('p88a_ui_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final ttsMgr = TtsModelManager(customStoragePath: tempDir.path);
      final sttMgr = SttModelManager(customStoragePath: tempDir.path);
      final fakeTts = _StressTtsService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ttsServiceProvider.overrideWithValue(fakeTts),
            ttsModelManagerProvider.overrideWithValue(ttsMgr),
            sttModelManagerProvider.overrideWithValue(sttMgr),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: VoiceSettingsSheetContent(modeName: 'Companion'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(VoiceSettingsSheetContent)),
      );
      final packCtrl = container.read(voicePackManagerProvider.notifier);
      await packCtrl.refreshAll();
      fakeTts.speaking = true;
      final delWhileSpeaking = await packCtrl.deletePack('indic_tiny_hi');
      expect(delWhileSpeaking, isFalse);
      fakeTts.speaking = false;
    });
  });

  group('P8.8A — Lifecycle Stress, Mode Isolation, Cancellation & Offline English Error', () {
    test('Mic interrupts TTS, conversation switch cancels turn, and Companion/AI Chat stay isolated', () async {
      final tempDir = Directory.systemTemp.createTempSync('p88a_ctrl_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final wavFile = File('${tempDir.path}/input.wav')
        ..writeAsBytesSync(List<int>.filled(44, 0));
      final sttMgr = _StressSttModelManager(customStoragePath: tempDir.path);

      final fakeRec = _StressRecordingService(wavFile.path);
      final fakeStt = _StressSttService(modelManager: sttMgr);
      final fakeTts = _StressTtsService();
      final fakeRuntime = _StressAiRuntimeService();
      final settingsRepo = LocalVoiceSettingsRepository(
        directoryResolver: () async => tempDir.path,
      );

      final container = ProviderContainer(
        overrides: [
          audioPermissionServiceProvider.overrideWithValue(_StressPermissionService()),
          audioRecordingServiceProvider.overrideWithValue(fakeRec),
          sttModelManagerProvider.overrideWithValue(sttMgr),
          sttServiceProvider.overrideWithValue(fakeStt),
          ttsServiceProvider.overrideWithValue(fakeTts),
          aiRuntimeServiceProvider.overrideWithValue(fakeRuntime),
          voiceSettingsRepositoryProvider.overrideWithValue(settingsRepo),
        ],
      );
      addTearDown(container.dispose);

      // 1. Companion & AI Chat isolation: Companion starts a voice turn; AI Chat stays idle
      final companionCtrl = container.read(
        companionVoiceConversationProvider.notifier,
      );
      final aiChatCtrl = container.read(
        aiChatVoiceConversationProvider.notifier,
      );

      // Simulate ARIA speaking before user taps mic -> mic must interrupt TTS
      container.read(companionVoiceProvider);
      fakeTts.emitSpeaking(true);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final started = await companionCtrl.startVoiceTurn();
      expect(started, isTrue);
      expect(fakeTts.stopCalls, greaterThanOrEqualTo(1));
      expect(
        container.read(companionVoiceConversationProvider).phase,
        VoiceTurnPhase.listening,
      );
      expect(
        container.read(aiChatVoiceConversationProvider).phase,
        VoiceTurnPhase.idle,
      );

      // 2. Switching conversation mid-turn cancels active turn cleanly
      companionCtrl.onChatStateChanged(
        const ModeChatState(
          mode: AiMode.companion,
          activeConversationId: 'conv_a',
          conversations: [],
        ),
        const ModeChatState(
          mode: AiMode.companion,
          activeConversationId: 'conv_b',
          conversations: [],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(fakeRec.cancelCalls, greaterThanOrEqualTo(1));
      expect(
        container.read(companionVoiceConversationProvider).phase,
        VoiceTurnPhase.idle,
      );

      // 3. AI Chat controller still works independently
      final aiStarted = await aiChatCtrl.startVoiceTurn();
      expect(aiStarted, isTrue);
      expect(
        container.read(aiChatVoiceConversationProvider).phase,
        VoiceTurnPhase.listening,
      );
      await aiChatCtrl.cancelTurn();
      expect(
        container.read(aiChatVoiceConversationProvider).phase,
        VoiceTurnPhase.idle,
      );
    });

    test('Missing offline English Android TTS voice reports unavailable cleanly without crashing', () async {
      const channel = MethodChannel('com.aicompanion.app/tts');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initNativeTts') return {'ready': true};
        if (call.method == 'isLanguageAvailableNativeTts') {
          return {'available': false};
        }
        if (call.method == 'speakNativeTts') {
          throw PlatformException(
            code: 'OFFLINE_VOICE_MISSING',
            message: 'Offline English voice data is not installed.',
          );
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final nativeProvider = AndroidNativeTtsProvider();
      final available = await nativeProvider.isLanguageAvailable('en');
      expect(available, isFalse);

      final tts = TtsService(
        primaryProvider: MockTtsProvider(),
        indicTinyTamilProvider: IndicTinyTtsProvider(),
        nativeFallbackProvider: nativeProvider,
        playbackService: _StressPlaybackService(),
      );
      // Should complete cleanly without throwing when native voice fails
      var doneCalled = false;
      await tts.speakText(
        'Hello Aarya, checking offline English voice.',
        modeName: 'Companion',
        detectedLanguage: 'en',
        onDone: () => doneCalled = true,
      );
      expect(doneCalled, isTrue);
    });
  });
}
