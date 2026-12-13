/// Native ONNX Runtime Mobile Tamil TTS Provider (`sulabhkatiyar/indic-tiny-tts-tamil`).
///
/// Executes offline Matcha-TTS + Vocos 24 kHz Tamil speech synthesis on Android
/// via `com.aicompanion.app/audio_foundation` without cloud APIs or fake audio.
library;

import 'dart:io';
import 'package:flutter/services.dart';
import '../logging/app_logger.dart';
import 'tts_interface.dart';
import 'tts_model_manager.dart';
import 'voice_pipeline_interfaces.dart';
import 'voice_state_models.dart';

class IndicTinyTtsProvider implements ExpressiveTtsProvider, SpeechSynthesizer {
  static const String _tag = 'IndicTinyTtsProvider';
  static const MethodChannel _defaultChannel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );

  final MethodChannel _channel;
  final TtsModelManager _modelManager;

  bool _isReady = false;
  String? _loadedModelDir;
  String _selectedVoice = 'female';
  String _selectedLanguage = 'ta';

  IndicTinyTtsProvider({
    MethodChannel? channel,
    TtsModelManager? modelManager,
  }) : _channel = channel ?? _defaultChannel,
       _modelManager = modelManager ?? TtsModelManager();

  @override
  String get providerId => 'indic_tiny_${_selectedLanguage}_onnx';

  @override
  String get synthesizerId => providerId;

  @override
  String get providerName => _selectedLanguage == 'hi'
      ? 'Indic Tiny Hindi (ONNX Runtime)'
      : _selectedLanguage == 'en'
      ? 'Indic Tiny Indian English (Private ONNX)'
      : 'Indic Tiny Tamil (ONNX Runtime)';

  @override
  bool get isReady => _isReady;

  @override
  int get sampleRate => 24000;

  @override
  List<String> get supportedVoices => const ['female', 'male'];

  String get selectedVoice => _selectedVoice;
  String get selectedLanguage => _selectedLanguage;

  void setVoice(String voice) {
    if (voice == 'male' ||
        voice == 'ta_M' ||
        voice == 'hi_M' ||
        voice == 'en_lim_M') {
      _selectedVoice = 'male';
    } else {
      _selectedVoice = 'female';
    }
  }

  /// Switches target Indic Tiny language pack ('ta', 'hi', or private 'en').
  /// Forces re-initialization on next synthesis so only one model is resident.
  void setLanguage(String languageCode) {
    final norm = languageCode.trim().toLowerCase();
    final target = (norm == 'hi' || norm == 'en') ? norm : 'ta';
    if (target != _selectedLanguage) {
      _selectedLanguage = target;
      _isReady = false;
      _loadedModelDir = null;
    }
  }

  String _voiceIdForLanguage(String lang) {
    switch (lang) {
      case 'hi':
        return TtsVoiceCatalog.indicTinyHindi.id;
      case 'en':
        return TtsVoiceCatalog.indicTinyEnglishPrivate.id;
      default:
        return TtsVoiceCatalog.indicTinyTamil.id;
    }
  }

  @override
  Future<void> initialize() async {
    final voiceId = _voiceIdForLanguage(_selectedLanguage);
    await initializeModel(
      modelDirPath: (await _modelManager.getVoiceDirectory(voiceId)).path,
      language: _selectedLanguage,
    );
  }

  @override
  Future<bool> initializeModel({
    required String modelDirPath,
    int threads = 2,
    String? language,
  }) async {
    final targetLang = language ?? _selectedLanguage;
    try {
      if (_isReady &&
          _loadedModelDir == modelDirPath &&
          _selectedLanguage == targetLang) {
        return true;
      }

      final res = await _channel.invokeMapMethod<String, dynamic>(
        'initIndicTinyTts',
        {
          'modelDirPath': modelDirPath,
          'threads': threads,
          'language': targetLang,
        },
      );
      final ok = res?['initialized'] == true;
      _isReady = ok;
      _loadedModelDir = ok ? modelDirPath : null;
      if (ok) {
        _selectedLanguage = targetLang;
      } else {
        AppLogger.w(
          'Indic Tiny ($targetLang) TTS init failed: ${res?['error'] ?? 'unknown'}',
          tag: _tag,
        );
      }
      return ok;
    } catch (e) {
      AppLogger.e('Indic Tiny ($targetLang) TTS init error: $e', tag: _tag);
      _isReady = false;
      return false;
    }
  }

  @override
  Future<TtsSynthesisResult> synthesize(
    TtsSynthesisRequest request, {
    String? voice,
    String? outputPath,
    int? seed,
  }) async {
    if (!_isReady) {
      await initialize();
      if (!_isReady) {
        return TtsSynthesisResult(
          isSuccess: false,
          errorMessage: 'Indic Tiny Tamil TTS model is not loaded.',
        );
      }
    }

    final effectiveVoice = voice ?? _selectedVoice;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'synthesizeIndicTinyTts',
        {
          'text': request.text,
          'voice': effectiveVoice,
          'speed': request.speed,
          'outputPath': ?outputPath,
          'seed': ?seed,
        },
      );
      if (res == null || res['success'] != true) {
        return TtsSynthesisResult(
          isSuccess: false,
          errorMessage: res?['errorMessage'] as String? ?? 'Synthesis failed',
        );
      }

      final wavPath = res['wavPath'] as String?;
      Uint8List pcmBytes = Uint8List(0);
      if (wavPath != null && wavPath.isNotEmpty) {
        final file = File(wavPath);
        if (await file.exists()) {
          final allBytes = await file.readAsBytes();
          // Strip 44-byte RIFF/WAV header so callers receive raw 16-bit PCM
          pcmBytes = allBytes.length > 44
              ? Uint8List.sublistView(allBytes, 44)
              : allBytes;
        }
      }

      return TtsSynthesisResult(
        pcmBytes: pcmBytes,
        wavPath: wavPath,
        sampleRate: (res['sampleRate'] as num?)?.toInt() ?? 24000,
        sampleCount: (res['sampleCount'] as num?)?.toInt() ?? 0,
        durationMs: (res['durationMs'] as num?)?.toInt() ?? 0,
        latencyMs: (res['latencyMs'] as num?)?.toInt() ?? 0,
        peakAmplitude: (res['peakAmplitude'] as num?)?.toDouble() ?? 0.0,
        rmsAmplitude: (res['rmsAmplitude'] as num?)?.toDouble() ?? 0.0,
        hasNaN: res['hasNaN'] as bool? ?? false,
        clippedSamples: (res['clippedSamples'] as num?)?.toInt() ?? 0,
        silenceRatio: (res['silenceRatio'] as num?)?.toDouble() ?? 0.0,
        isSuccess: true,
      );
    } catch (e) {
      return TtsSynthesisResult(
        isSuccess: false,
        errorMessage: e.toString(),
      );
    }
  }

  /// Synthesizes and plays Tamil speech directly through NativeAudioPlayer.
  Future<Map<String, dynamic>> speakAndPlay(
    String text, {
    String? voice,
    double speed = 1.0,
    String? outputPath,
  }) async {
    if (!_isReady) {
      await initialize();
      if (!_isReady) {
        return {
          'success': false,
          'errorMessage': 'Indic Tiny Tamil TTS model is not loaded.',
        };
      }
    }

    final res = await _channel.invokeMapMethod<String, dynamic>(
      'speakIndicTinyTts',
      {
        'text': text,
        'voice': voice ?? _selectedVoice,
        'speed': speed,
        'outputPath': ?outputPath,
      },
    );
    return res ?? {'success': false, 'errorMessage': 'Null channel response'};
  }

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    final result = await synthesize(request);
    if (!result.isSuccess) {
      throw StateError(result.errorMessage ?? 'Indic Tiny Tamil TTS failed');
    }
    if (result.pcmBytes.isNotEmpty) {
      yield TtsAudioChunk(
        pcmBytes: result.pcmBytes,
        chunkIndex: 0,
        isLastChunk: true,
        sampleRate: result.sampleRate,
      );
    }
  }

  @override
  Future<AudioRecordingResult> synthesizeToFile(
    TtsSynthesisRequest request,
    String outputPath,
  ) async {
    final result = await synthesize(request, outputPath: outputPath);
    if (!result.isSuccess) {
      throw StateError(result.errorMessage ?? 'Indic Tiny Tamil TTS failed');
    }
    final wavFile = File(result.wavPath ?? outputPath);
    return AudioRecordingResult(
      filePath: wavFile.path,
      durationMs: result.durationMs,
      fileSizeBytes: wavFile.existsSync() ? wavFile.lengthSync() : 0,
    );
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stopIndicTinyTts');
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _isReady = false;
    _loadedModelDir = null;
    try {
      await _channel.invokeMethod<void>('unloadIndicTinyTts');
    } catch (_) {}
  }
}
