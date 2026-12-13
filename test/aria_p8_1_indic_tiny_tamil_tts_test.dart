import 'dart:io';

import 'package:ai_companion/core/voice/android_native_tts_provider.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/indic_tiny_tts_provider.dart';
import 'package:ai_companion/core/voice/mock_tts_provider.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_model_manager.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/voice_pipeline_interfaces.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMethodChannel extends MethodChannel {
  final List<MethodCall> calls = [];
  bool initResult = true;
  bool synthSuccess = true;
  String? wavPathToReturn;

  _FakeMethodChannel() : super('com.aicompanion.app/audio_foundation');

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    calls.add(MethodCall(method, arguments));
    if (method == 'initIndicTinyTts') {
      return {'initialized': initResult, 'sampleRate': 24000} as T;
    }
    if (method == 'synthesizeIndicTinyTts' || method == 'speakIndicTinyTts') {
      return {
        'success': synthSuccess,
        'wavPath': wavPathToReturn ?? '',
        'sampleRate': 24000,
        'sampleCount': 24000,
        'durationMs': 1000,
        'latencyMs': 250,
        'peakAmplitude': 0.82,
        'rmsAmplitude': 0.21,
        'hasNaN': false,
        'clippedSamples': 0,
        'silenceRatio': 0.12,
      } as T;
    }
    if (method == 'stopIndicTinyTts') {
      return {'stopped': true} as T;
    }
    if (method == 'unloadIndicTinyTts') {
      return {'unloaded': true} as T;
    }
    return null;
  }

  @override
  Future<Map<K, V>?> invokeMapMethod<K, V>(
    String method, [
    dynamic arguments,
  ]) async {
    final res = await invokeMethod<dynamic>(method, arguments);
    if (res is Map) {
      return Map<K, V>.from(res);
    }
    return null;
  }
}

class _FakeAndroidNativeTtsProvider extends AndroidNativeTtsProvider {
  int speakCalls = 0;

  @override
  bool get isReady => true;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> speak(
    TtsSynthesisRequest request, {
    bool waitForCompletion = true,
  }) async {
    speakCalls++;
    return true;
  }

  @override
  Future<void> stop() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ARIA P8.1 — Indic Tiny Tamil TTS', () {
    test('1. Catalog pins exact revision, license, and 24 kHz metadata', () {
      const info = TtsVoiceCatalog.indicTinyTamil;
      expect(info.id, 'indic_tiny_ta');
      expect(info.providerType, TtsProviderType.indicTinyOnnx);
      expect(info.language, 'ta');
      expect(
        info.downloadUrl,
        contains('a78efe12310c05fdf5639be7b6896fce89fd96c8'),
      );
      expect(info.license, contains('CC-BY-4.0'));
      expect(info.license, contains('MIT'));
      expect(TtsVoiceCatalog.getById('indic_tiny_ta'), isNotNull);
    });

    test('2. TtsModelManager verifies all 4 required Indic Tiny artifacts', () async {
      final tempDir = await Directory.systemTemp.createTemp('aria_p8_1_tts_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final mgr = TtsModelManager(customStoragePath: tempDir.path);
      expect(await mgr.isVoiceDownloaded('indic_tiny_ta'), isFalse);

      final voiceDir = await mgr.getVoiceDirectory('indic_tiny_ta');
      File('${voiceDir.path}/config.json').writeAsStringSync(
        '{"format": "indic-tiny-tts/1", "language": "ta", "sample_rate": 24000, "vocab": {"symbols": ["<blank>", "<unk>"]}}',
      );
      final onnxDir = Directory('${voiceDir.path}/onnx')..createSync();
      // Create >1MB dummy files to pass artifact size validation in unit test
      final dummy = List<int>.filled(1000005, 1);
      File('${onnxDir.path}/text_encoder.onnx').writeAsBytesSync(dummy);
      File('${onnxDir.path}/flow_decoder.onnx').writeAsBytesSync(dummy);
      File('${onnxDir.path}/vocoder.onnx').writeAsBytesSync(dummy);

      expect(await mgr.isVoiceDownloaded('indic_tiny_ta'), isTrue);
    });

    test('3. IndicTinyTtsProvider synthesizes, supports female/male, stops, and disposes', () async {
      final tempDir = await Directory.systemTemp.createTemp('aria_p8_1_wav_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final wavFile = File('${tempDir.path}/sample.wav');
      // 44-byte RIFF header + 8 bytes PCM
      wavFile.writeAsBytesSync(List<int>.filled(52, 1));

      final ch = _FakeMethodChannel()..wavPathToReturn = wavFile.path;
      final provider = IndicTinyTtsProvider(channel: ch);

      expect(provider, isA<SpeechSynthesizer>());
      expect(provider.sampleRate, 24000);
      expect(provider.supportedVoices, containsAll(['female', 'male']));

      final ok = await provider.initializeModel(modelDirPath: tempDir.path);
      expect(ok, isTrue);
      expect(provider.isReady, isTrue);

      provider.setVoice('male');
      final res = await provider.synthesize(
        const TtsSynthesisRequest(text: 'வணக்கம்! நான் ஆரியா.', language: 'ta'),
      );
      expect(res.isSuccess, isTrue);
      expect(res.sampleRate, 24000);
      expect(res.pcmBytes.length, 8); // 44-byte header stripped
      expect(res.hasNaN, isFalse);

      final synthCall = ch.calls.last;
      expect(synthCall.method, 'synthesizeIndicTinyTts');
      expect((synthCall.arguments as Map)['voice'], 'male');

      await provider.stop();
      expect(ch.calls.last.method, 'stopIndicTinyTts');

      await provider.dispose();
      expect(provider.isReady, isFalse);
      expect(ch.calls.last.method, 'unloadIndicTinyTts');
    });

    test('4. TtsService routes Tamil to IndicTinyTtsProvider when installed and falls back otherwise', () async {
      final tempDir = await Directory.systemTemp.createTemp('aria_p8_1_route_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final wavFile = File('${tempDir.path}/out.wav')
        ..writeAsBytesSync(List<int>.filled(52, 2));

      final ch = _FakeMethodChannel()..wavPathToReturn = wavFile.path;
      final mgr = TtsModelManager(customStoragePath: tempDir.path);
      final indicProvider = IndicTinyTtsProvider(
        channel: ch,
        modelManager: mgr,
      );
      final fallback = _FakeAndroidNativeTtsProvider();
      final playback = AudioPlaybackService(methodChannel: ch);

      final tts = TtsService(
        primaryProvider: MockTtsProvider(),
        indicTinyTamilProvider: indicProvider,
        nativeFallbackProvider: fallback,
        playbackService: playback,
        modelManager: mgr,
      );

      // Without weights -> falls back to AndroidNativeTtsProvider
      await tts.speakText(
        'வணக்கம்! நான் ஆரியா.',
        modeName: 'Companion',
        detectedLanguage: 'ta',
      );
      expect(fallback.speakCalls, 2);

      // With weights installed -> routes to IndicTinyTtsProvider
      final voiceDir = await mgr.getVoiceDirectory('indic_tiny_ta');
      File('${voiceDir.path}/config.json').writeAsStringSync(
        '{"format": "indic-tiny-tts/1", "language": "ta", "sample_rate": 24000, "vocab": {"symbols": ["<blank>", "<unk>"]}}',
      );
      final onnxDir = Directory('${voiceDir.path}/onnx')..createSync();
      final dummy = List<int>.filled(1000005, 1);
      File('${onnxDir.path}/text_encoder.onnx').writeAsBytesSync(dummy);
      File('${onnxDir.path}/flow_decoder.onnx').writeAsBytesSync(dummy);
      File('${onnxDir.path}/vocoder.onnx').writeAsBytesSync(dummy);

      await tts.speakText(
        'நீ எப்படி இருக்க?',
        modeName: 'Companion',
        detectedLanguage: 'ta',
      );
      expect(
        ch.calls.any((c) => c.method == 'synthesizeIndicTinyTts'),
        isTrue,
      );
      expect(fallback.speakCalls, 2); // unchanged
    });
  });
}
