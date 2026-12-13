import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/core/services/background_download_service.dart';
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
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/features/ai_chat/presentation/screens/ai_chat_screen.dart';
import 'package:ai_companion/features/ai_models/data/model_settings_repository.dart';
import 'package:ai_companion/features/ai_models/data/model_storage_manager.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/domain/download_state.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:ai_companion/shared/widgets/app_voice_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePermissionService extends AudioPermissionService {
  @override
  Future<AudioPermissionStatus> checkPermission() async =>
      AudioPermissionStatus.granted;

  @override
  Future<AudioPermissionStatus> requestPermission() async =>
      AudioPermissionStatus.granted;
}

class _FakeRecordingService extends AudioRecordingService {
  bool _recording = false;
  final String wavPath;
  _FakeRecordingService(this.wavPath);

  @override
  bool get isRecording => _recording;

  @override
  Future<String> startRecording({int maxDurationSeconds = 60}) async {
    _recording = true;
    return wavPath;
  }

  @override
  Future<AudioRecordingResult?> stopRecording() async {
    _recording = false;
    return AudioRecordingResult(
      filePath: wavPath,
      durationMs: 1500,
      sampleRate: 16000,
      fileSizeBytes: 48044,
    );
  }

  @override
  Future<bool> cancelRecording() async {
    _recording = false;
    return true;
  }

  @override
  void dispose() {}
}

class _FakePlaybackService extends AudioPlaybackService {
  int chunksWritten = 0;

  @override
  Future<void> stop() async {}

  @override
  Future<bool> prepareStream({int sampleRate = 16000}) async => true;

  @override
  Future<int> writeChunk(Uint8List pcmBytes) async {
    chunksWritten++;
    return pcmBytes.length;
  }

  @override
  Future<void> finishStream() async {}

  @override
  void dispose() {}
}

class _FakeSttModelManager extends SttModelManager {
  final bool installed;
  _FakeSttModelManager({this.installed = true});

  @override
  Future<bool> isModelDownloaded(String modelId) async =>
      installed && modelId == 'whisper_small_q5_1';

  @override
  Future<SttModelConfig?> getModelConfig(String modelId) async => installed
      ? SttModelConfig(
          modelId: modelId,
          modelName: 'Whisper Small Q5',
          encoderPath: '/mock/ggml-small-q5_1.bin',
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        )
      : null;
}

class _FakeSttProvider implements SttProvider {
  bool ready = true;
  String nextTranscript = 'வணக்கம் ஆரியா, எப்படி இருக்க?';
  String nextLang = 'ta';

  @override
  String get providerId => 'whisper_cpp_ggml';

  @override
  String get providerName => 'Whisper.cpp Offline GGML';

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
  }) async =>
      SttTranscriptionResult(text: nextTranscript, detectedLanguage: nextLang);

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {
    ready = false;
  }
}

class _FakeTtsModelManager extends TtsModelManager {
  @override
  Future<bool> isVoiceDownloaded(String voiceId) async =>
      voiceId == 'indic_tiny_ta';
}

class _FakeIndicTinyTtsProvider extends IndicTinyTtsProvider {
  final List<String> synthesizedTexts = [];

  @override
  bool get isReady => true;

  @override
  Future<bool> initialize() async => true;

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    synthesizedTexts.add(request.text);
    yield TtsAudioChunk(
      pcmBytes: Uint8List.fromList([0, 1, 2, 3]),
      chunkIndex: 0,
      isLastChunk: true,
      sampleRate: 24000,
    );
  }
}

class _FakeAndroidNativeTtsProvider extends AndroidNativeTtsProvider {
  @override
  bool get isReady => true;

  @override
  Future<bool> initialize() async => true;

  @override
  Future<bool> speak(
    TtsSynthesisRequest request, {
    bool waitForCompletion = true,
  }) async => true;
}

class _FakeRuntime extends Fake implements AIRuntimeService {
  bool loaded = true;
  final List<String> prompts = [];
  String nextReply = 'வணக்கம்! நான் நல்லா இருக்கேன்.';

  @override
  String? get activeSessionKey => loaded ? 'session_1' : null;

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => false;

  @override
  String get visionState => 'uninitialized';

  @override
  String? get visionFailureReason => null;

  @override
  Future<String> getModelDirectory() async => '/mock/models';

  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {
        'availableBytes': 8000000000,
        'totalBytes': 16000000000,
        'modelsDirBytes': 2588147712,
        'modelsDirPath': '/mock/models',
      };

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
        'isValid': true,
        'fileSize': 2588147712,
      };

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
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) async* {
    prompts.add(prompt);
    yield nextReply;
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async => AiResponse(text: nextReply, isSuccess: true, latencyMs: 10);
}

class _FakeStorageManager extends ModelStorageManager {
  _FakeStorageManager(super.runtime);

  @override
  Future<bool> modelFileExists(String fileName) async => true;
}

class _FakeDownloadService extends Fake implements BackgroundDownloadService {
  @override
  Stream<ModelDownloadState> get downloadStateStream => const Stream.empty();

  @override
  Future<ModelDownloadState> getDownloadStatus() async =>
      const ModelDownloadState();
}

class _FakeSettingsRepo extends Fake implements ModelSettingsRepository {
  @override
  Future<ModelSettings> loadSettings() async =>
      const ModelSettings(autoLoadOnStartup: true);

  @override
  Future<void> saveSettings(ModelSettings settings) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  late File wavFile;
  late _FakeRecordingService rec;
  late _FakePlaybackService playback;
  late _FakeSttProvider sttProvider;
  late SttService sttService;
  late _FakeIndicTinyTtsProvider indicTts;
  late TtsService ttsService;
  late _FakeRuntime runtime;

  Widget buildApp(Widget home, {bool sttInstalled = true}) {
    return ProviderScope(
      overrides: [
        audioPermissionServiceProvider.overrideWithValue(
          _FakePermissionService(),
        ),
        audioRecordingServiceProvider.overrideWithValue(rec),
        audioPlaybackServiceProvider.overrideWithValue(playback),
        sttModelManagerProvider.overrideWithValue(
          _FakeSttModelManager(installed: sttInstalled),
        ),
        sttServiceProvider.overrideWithValue(sttService),
        ttsServiceProvider.overrideWithValue(ttsService),
        aiRuntimeServiceProvider.overrideWithValue(runtime),
        modelStorageManagerProvider.overrideWithValue(
          _FakeStorageManager(runtime),
        ),
        backgroundDownloadServiceProvider.overrideWithValue(
          _FakeDownloadService(),
        ),
        modelSettingsRepositoryProvider.overrideWithValue(_FakeSettingsRepo()),
      ],
      child: MaterialApp(home: home),
    );
  }

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('aria_p8_3_1_ui_');
    wavFile = File('${tmpDir.path}/sample_ta.wav')
      ..writeAsBytesSync(List<int>.filled(256, 1));
    rec = _FakeRecordingService(wavFile.path);
    playback = _FakePlaybackService();
    sttProvider = _FakeSttProvider();
    sttService = SttService(
      provider: sttProvider,
      modelManager: _FakeSttModelManager(installed: true),
      initialModelId: 'whisper_small_q5_1',
    );
    indicTts = _FakeIndicTinyTtsProvider();
    ttsService = TtsService(
      indicTinyTamilProvider: indicTts,
      nativeFallbackProvider: _FakeAndroidNativeTtsProvider(),
      playbackService: playback,
      modelManager: _FakeTtsModelManager(),
    );
    runtime = _FakeRuntime();
  });

  tearDown(() {
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });

  group('ARIA P8.3.1 — Real Flutter UI Voice Workflow', () {
    testWidgets(
      'CompanionScreen completes full Mic -> Whisper -> Gemma -> Indic Tiny TTS -> Speaker turn',
      (tester) async {
        await tester.pumpWidget(buildApp(const CompanionScreen()));
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byType(AppVoiceMicButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 30));
        expect(find.textContaining('Listening'), findsOneWidget);

        await tester.tap(find.byType(AppVoiceMicButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();

        expect(runtime.prompts.length, 1);
        expect(runtime.prompts.single, contains('வணக்கம் ஆரியா, எப்படி இருக்க?'));
        expect(runtime.prompts.single, contains('Tamil script'));
        expect(find.text('வணக்கம் ஆரியா, எப்படி இருக்க?'), findsOneWidget);
        expect(find.text('வணக்கம்! நான் நல்லா இருக்கேன்.'), findsOneWidget);

        expect(indicTts.synthesizedTexts, [
          'வணக்கம்!',
          'நான் நல்லா இருக்கேன்.',
        ]);
        expect(playback.chunksWritten, 2);
      },
    );

    testWidgets(
      'AIChatScreen executes VoiceConversationController lifecycle cleanly',
      (tester) async {
        sttProvider.nextTranscript = 'Explain Ohm law in Tamil';
        sttProvider.nextLang = 'en';
        runtime.nextReply =
            'ஓம் விதி மின்னழுத்தம் மற்றும் மின்னோட்டத்தை இணைக்கிறது.';

        await tester.pumpWidget(buildApp(const AIChatScreen()));
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byType(AppVoiceMicButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 30));
        expect(find.textContaining('Listening'), findsOneWidget);

        await tester.tap(find.byType(AppVoiceMicButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();

        expect(runtime.prompts.length, 1);
        expect(find.text('Explain Ohm law in Tamil'), findsOneWidget);
        expect(indicTts.synthesizedTexts, [
          'ஓம் விதி மின்னழுத்தம் மற்றும் மின்னோட்டத்தை இணைக்கிறது.',
        ]);
      },
    );

    testWidgets(
      'Missing Whisper model displays missingModel banner with Models button',
      (tester) async {
        sttService = SttService(
          provider: sttProvider,
          modelManager: _FakeSttModelManager(installed: false),
          initialModelId: 'whisper_small_q5_1',
        );
        await tester.pumpWidget(
          buildApp(const CompanionScreen(), sttInstalled: false),
        );
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byType(AppVoiceMicButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Models'), findsOneWidget);
        expect(runtime.prompts, isEmpty);
      },
    );
  });
}
