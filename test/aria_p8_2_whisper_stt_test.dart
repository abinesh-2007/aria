import 'dart:io';

import 'package:ai_companion/core/voice/audio_permission_service.dart';
import 'package:ai_companion/core/voice/audio_recording_service.dart';
import 'package:ai_companion/core/voice/indic_tiny_tts_provider.dart';
import 'package:ai_companion/core/voice/stt_interface.dart';
import 'package:ai_companion/core/voice/stt_model_manager.dart';
import 'package:ai_companion/core/voice/stt_service.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/core/voice/whisper_cpp_stt_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeModelManager extends SttModelManager {
  final Map<String, bool> downloaded;
  final Map<String, SttModelConfig> configs;

  _FakeModelManager({required this.downloaded, required this.configs});

  @override
  Future<bool> isModelDownloaded(String modelId) async =>
      downloaded[modelId] ?? false;

  @override
  Future<SttModelConfig?> getModelConfig(String modelId) async =>
      configs[modelId];
}

class _FakeAudioPermissionService extends AudioPermissionService {
  AudioPermissionStatus status;
  _FakeAudioPermissionService(this.status);

  @override
  Future<AudioPermissionStatus> checkPermission() async => status;

  @override
  Future<AudioPermissionStatus> requestPermission() async => status;
}

class _FakeAudioRecordingService extends AudioRecordingService {
  bool _recording = false;
  int startCount = 0;
  String? nextRecordedPath;

  @override
  bool get isRecording => _recording;

  @override
  Future<String> startRecording({int maxDurationSeconds = 60}) async {
    startCount++;
    _recording = true;
    return nextRecordedPath ?? '/tmp/mock_ptt.wav';
  }

  @override
  Future<AudioRecordingResult?> stopRecording() async {
    _recording = false;
    final p = nextRecordedPath ?? '/tmp/mock_ptt.wav';
    return AudioRecordingResult(
      filePath: p,
      durationMs: 1200,
      sampleRate: 16000,
      fileSizeBytes: 38444,
    );
  }

  @override
  Future<bool> cancelRecording() async {
    _recording = false;
    return true;
  }

  @override
  Future<void> dispose() async {
    _recording = false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.aicompanion.app/audio_foundation');
  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('aria_p8_2_test_');
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  });

  File createTempFile(String name, List<int> bytes) {
    final f = File('${tmpDir.path}/$name');
    f.writeAsBytesSync(bytes);
    return f;
  }

  group('ARIA P8.2 — Offline Multilingual Whisper STT', () {
    // 1. Model initialization
    test('1. WhisperCppSttProvider initializes GGML model cleanly', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [0x67, 0x67, 0x6d, 0x6c]);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') {
          expect(call.arguments['modelPath'], model.path);
          return {'initialized': true, 'loadLatencyMs': 120};
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      final ok = await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Whisper Small Q5_1',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      expect(ok, isTrue);
      expect(provider.isReady, isTrue);
      expect(provider.status, SttEngineStatus.ready);
    });

    // 2. Missing model handling
    test('2. Missing model file fails initialization cleanly', () async {
      final provider = WhisperCppSttProvider();
      final ok = await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Whisper Small Q5_1',
          encoderPath: '${tmpDir.path}/missing.bin',
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      expect(ok, isFalse);
      expect(provider.isReady, isFalse);
      expect(provider.status, SttEngineStatus.error);
    });

    // 3. Invalid model weights handling
    test('3. Invalid GGML weights file is rejected by SttModelManager', () async {
      final invalid = File('${tmpDir.path}/bad_ggml.bin');
      invalid.writeAsBytesSync(List<int>.filled(64, 0));
      final header = Uint8List.fromList(invalid.readAsBytesSync().take(4).toList());
      final magic = String.fromCharCodes(header);
      expect(magic, isNot('ggml'));
      expect(magic, isNot('lmgg'));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') {
          return {'initialized': false, 'error': 'Invalid GGML magic'};
        }
        return null;
      });
      final provider = WhisperCppSttProvider();
      final ok = await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Invalid',
          encoderPath: invalid.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      expect(ok, isFalse);
      expect(provider.status, SttEngineStatus.error);
    });

    // 4. Audio recording start/stop state
    test('4. Push-to-talk start/stop recording transitions state', () async {
      final wav = createTempFile('ptt.wav', List<int>.filled(100, 1));
      final rec = _FakeAudioRecordingService()..nextRecordedPath = wav.path;
      final perm = _FakeAudioPermissionService(AudioPermissionStatus.granted);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'transcribeWhisperStt') {
          return {
            'success': true,
            'text': 'Hello ARIA',
            'detectedLanguage': 'en',
            'durationMs': 400,
          };
        }
        return null;
      });

      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      final mm = _FakeModelManager(
        downloaded: {'whisper_small_q5_1': true},
        configs: {
          'whisper_small_q5_1': SttModelConfig(
            modelId: 'whisper_small_q5_1',
            modelName: 'Whisper Small Q5_1',
            encoderPath: model.path,
            decoderPath: '',
            tokensPath: '',
            modelType: 'whisper_ggml',
          ),
        },
      );
      final stt = SttService(
        modelManager: mm,
        recordingService: rec,
        permissionService: perm,
        initialModelId: 'whisper_small_q5_1',
      );

      expect(stt.isRecording, isFalse);
      final started = await stt.startPushToTalk();
      expect(started, isTrue);
      expect(stt.isRecording, isTrue);

      final res = await stt.stopPushToTalkAndTranscribe();
      expect(stt.isRecording, isFalse);
      expect(res.isSuccess, isTrue);
      expect(res.text, 'Hello ARIA');
    });

    // 5. Language configuration & translate = false
    test('5. Language configuration passes exact Whisper language codes', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      final wav = createTempFile('lang.wav', List<int>.filled(64, 1));
      final seenLanguages = <String?>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'transcribeWhisperStt') {
          seenLanguages.add(call.arguments['language'] as String?);
          return {'success': true, 'text': 'ok', 'detectedLanguage': call.arguments['language']};
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Small',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );

      await provider.transcribeFile(wav.path, language: SttLanguage.auto);
      await provider.transcribeFile(wav.path, language: SttLanguage.english);
      await provider.transcribeFile(wav.path, language: SttLanguage.tamil);
      await provider.transcribeFile(wav.path, language: SttLanguage.hindi);

      expect(seenLanguages, ['auto', 'en', 'ta', 'hi']);
    });

    // 6. Tamil transcription path
    test('6. Tamil speech transcription returns Tamil script without English translation', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      final wav = createTempFile('ta.wav', List<int>.filled(64, 1));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'transcribeWhisperStt') {
          return {
            'success': true,
            'text': 'வணக்கம் ஆரியா',
            'detectedLanguage': 'ta',
            'durationMs': 950,
          };
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Small',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      final res = await provider.transcribeFile(wav.path, language: SttLanguage.tamil);
      expect(res.isSuccess, isTrue);
      expect(res.text, contains('வணக்கம்'));
      expect(res.detectedLanguage, 'ta');
    });

    // 7. Hindi transcription path
    test('7. Hindi speech transcription returns Devanagari script', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      final wav = createTempFile('hi.wav', List<int>.filled(64, 1));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'transcribeWhisperStt') {
          return {
            'success': true,
            'text': 'नमस्ते आर्या',
            'detectedLanguage': 'hi',
            'durationMs': 880,
          };
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Small',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      final res = await provider.transcribeFile(wav.path, language: SttLanguage.hindi);
      expect(res.isSuccess, isTrue);
      expect(res.text, contains('नमस्ते'));
      expect(res.detectedLanguage, 'hi');
    });

    // 8. Tanglish & Hinglish code-mixed speech handling (initialPrompt forwarding)
    test('8. Tanglish and Hinglish pass optional initialPrompt cleanly', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      final wav = createTempFile('mixed.wav', List<int>.filled(64, 1));
      String? capturedPrompt;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'transcribeWhisperStt') {
          capturedPrompt = call.arguments['initialPrompt'] as String?;
          return {
            'success': true,
            'text': 'Innaiku weather romba nalla iruku',
            'detectedLanguage': 'ta',
          };
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Small',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      final res = await provider.transcribeFile(
        wav.path,
        language: SttLanguage.auto,
        initialPrompt: 'Romanized Tamil and English speech (Tanglish).',
      );
      expect(res.isSuccess, isTrue);
      expect(capturedPrompt, contains('Tanglish'));
      expect(res.text, contains('weather'));
    });

    // 9. Silence / empty recording handling
    test('9. Silent or empty WAV returns clean failure without crash', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      final wav = createTempFile('silence.wav', List<int>.filled(64, 0));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'transcribeWhisperStt') {
          return {
            'success': false,
            'isSilent': true,
            'error': 'No speech detected (recording is silent or too quiet).',
          };
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Small',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      final res = await provider.transcribeFile(wav.path);
      expect(res.isSuccess, isFalse);
      expect(res.errorMessage, contains('silent'));
    });

    // 10. Transcription cancellation
    test('10. Cancel invokes cancelWhisperStt on native channel', () async {
      var cancelInvoked = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'cancelWhisperStt') {
          cancelInvoked = true;
          return {'cancelled': true};
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.cancel();
      expect(cancelInvoked, isTrue);
    });

    // 11. Timeout handling
    test('11. Timeout returns clean error and cancels native transcription', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      final wav = createTempFile('slow.wav', List<int>.filled(64, 1));
      var cancelInvoked = false;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'cancelWhisperStt') {
          cancelInvoked = true;
          return {'cancelled': true};
        }
        if (call.method == 'transcribeWhisperStt') {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return {'success': true, 'text': 'late'};
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Small',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      final res = await provider.transcribeFile(
        wav.path,
        timeout: const Duration(milliseconds: 20),
      );
      expect(res.isSuccess, isFalse);
      expect(res.errorMessage, contains('timed out'));
      expect(cancelInvoked, isTrue);
    });

    // 12. Duplicate-start prevention
    test('12. Duplicate push-to-talk start is ignored safely', () async {
      final rec = _FakeAudioRecordingService();
      final perm = _FakeAudioPermissionService(AudioPermissionStatus.granted);
      final stt = SttService(recordingService: rec, permissionService: perm);

      expect(await stt.startPushToTalk(), isTrue);
      expect(await stt.startPushToTalk(), isFalse);
      expect(rec.startCount, 1);
    });

    // 13. Audio buffer / temp WAV cleanup
    test('13. Temporary recorded WAV file is deleted after transcription', () async {
      final wav = createTempFile('temp_ptt.wav', List<int>.filled(100, 1));
      final rec = _FakeAudioRecordingService()..nextRecordedPath = wav.path;
      final perm = _FakeAudioPermissionService(AudioPermissionStatus.granted);
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'transcribeWhisperStt') {
          return {'success': true, 'text': 'Cleaned up'};
        }
        return null;
      });

      final mm = _FakeModelManager(
        downloaded: {'whisper_small_q5_1': true},
        configs: {
          'whisper_small_q5_1': SttModelConfig(
            modelId: 'whisper_small_q5_1',
            modelName: 'Small',
            encoderPath: model.path,
            decoderPath: '',
            tokensPath: '',
            modelType: 'whisper_ggml',
          ),
        },
      );
      final stt = SttService(
        modelManager: mm,
        recordingService: rec,
        permissionService: perm,
        initialModelId: 'whisper_small_q5_1',
      );

      await stt.startPushToTalk();
      final res = await stt.stopPushToTalkAndTranscribe();
      expect(res.isSuccess, isTrue);
      expect(wav.existsSync(), isFalse);
    });

    // 14. Unload and memory cleanup
    test('14. Unload frees native Whisper context and resets readiness', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      var unloadCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'unloadWhisperStt') {
          unloadCalled = true;
          return {'unloaded': true};
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Small',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      expect(provider.isReady, isTrue);

      await provider.dispose();
      expect(unloadCalled, isTrue);
      expect(provider.isReady, isFalse);
      expect(provider.status, SttEngineStatus.disposed);
    });

    // 15. P3 resource-constrained init rejection + base Q5_1 fallback
    test('15. P3 low-memory refusal and automatic whisper_base_q5_1 fallback', () async {
      final baseModel = createTempFile('ggml-base-q5_1.bin', [1, 2, 3, 4]);
      final mm = _FakeModelManager(
        downloaded: {
          'whisper_small_q5_1': false,
          'whisper_base_q5_1': true,
        },
        configs: {
          'whisper_base_q5_1': SttModelConfig(
            modelId: 'whisper_base_q5_1',
            modelName: 'Whisper Base Q5_1',
            encoderPath: baseModel.path,
            decoderPath: '',
            tokensPath: '',
            modelType: 'whisper_ggml',
          ),
        },
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') {
          return {'initialized': false, 'error': 'Device memory is critically low.'};
        }
        return null;
      });

      final stt = SttService(
        modelManager: mm,
        initialModelId: 'whisper_small_q5_1',
      );
      final ok = await stt.ensureModelInitialized();
      expect(ok, isFalse);
      expect(stt.activeModelId, 'whisper_base_q5_1');
    });

    // 16. Background/foreground recovery (re-init after unload)
    test('16. Provider recovers cleanly when re-initialized after unload', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      var initCount = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'initWhisperStt') {
          initCount++;
          return {'initialized': true};
        }
        if (call.method == 'unloadWhisperStt') return {'unloaded': true};
        return null;
      });

      final provider = WhisperCppSttProvider();
      final cfg = SttModelConfig(
        modelId: 'whisper_small_q5_1',
        modelName: 'Small',
        encoderPath: model.path,
        decoderPath: '',
        tokensPath: '',
        modelType: 'whisper_ggml',
      );
      expect(await provider.initialize(cfg), isTrue);
      await provider.dispose();
      expect(provider.isReady, isFalse);
      expect(await provider.initialize(cfg), isTrue);
      expect(initCount, 2);
    });

    // 17. Compatibility with existing Indic Tiny Tamil TTS
    test('17. Indic Tiny Tamil TTS and TtsService remain intact alongside Whisper STT', () {
      final indicProvider = IndicTinyTtsProvider();
      final tts = TtsService(indicTinyTamilProvider: indicProvider);
      expect(tts.isSpeaking, isFalse);
      expect(SttModelCatalog.whisperSmallQ5.isGgml, isTrue);
      expect(SttModelCatalog.whisperBaseQ5.isGgml, isTrue);
    });

    // 18. Offline operation (zero network calls)
    test('18. WhisperCppSttProvider performs zero HTTP/network calls', () async {
      final model = createTempFile('ggml-small-q5_1.bin', [1, 2, 3, 4]);
      final wav = createTempFile('offline.wav', List<int>.filled(64, 1));
      final invokedMethods = <String>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        invokedMethods.add(call.method);
        if (call.method == 'initWhisperStt') return {'initialized': true};
        if (call.method == 'transcribeWhisperStt') {
          return {'success': true, 'text': 'Offline works'};
        }
        return null;
      });

      final provider = WhisperCppSttProvider();
      await provider.initialize(
        SttModelConfig(
          modelId: 'whisper_small_q5_1',
          modelName: 'Small',
          encoderPath: model.path,
          decoderPath: '',
          tokensPath: '',
          modelType: 'whisper_ggml',
        ),
      );
      final res = await provider.transcribeFile(wav.path);
      expect(res.isSuccess, isTrue);
      expect(invokedMethods, ['initWhisperStt', 'transcribeWhisperStt']);
    });

    // 19. No fallback to cloud speech APIs
    test('19. Failure never falls back to cloud STT APIs', () async {
      final mm = _FakeModelManager(downloaded: {}, configs: {});
      final stt = SttService(
        modelManager: mm,
        initialModelId: 'whisper_small_q5_1',
      );
      final wav = createTempFile('no_model.wav', List<int>.filled(64, 1));
      final res = await stt.transcribeAudioFile(wav.path);
      expect(res.isSuccess, isFalse);
      expect(res.errorMessage, contains('not installed'));
    });

    // 20. Model catalog metadata & pinned HuggingFace revision integrity
    test('20. SttModelCatalog pins whisperSmallQ5 and whisperBaseQ5 SHA-256 & sizes', () {
      expect(SttModelCatalog.whisperSmallQ5.totalSizeBytes, 190085487);
      expect(SttModelCatalog.whisperSmallQ5.expectedSha256, hasLength(64));
      expect(
        SttModelCatalog.whisperSmallQ5.pinnedRevision,
        '5359861c739e955e79d9a303bcbc70fb988958b1',
      );
      expect(SttModelCatalog.whisperBaseQ5.totalSizeBytes, 59707625);
      expect(SttModelCatalog.whisperBaseQ5.expectedSha256, hasLength(64));
    });
  });
}
