/// Native `whisper.cpp` (v1.9.6, MIT) offline multilingual STT Provider.
///
/// Executes on-device Whisper GGML (`ggml-small-q5_1.bin` / `ggml-base-q5_1.bin`)
/// speech recognition via `com.aicompanion.app/audio_foundation` (`libaria_whisper.so`)
/// with `translate = false`, native abort cancellation, and P3 resource checks.
library;

import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import '../logging/app_logger.dart';
import 'stt_interface.dart';

class WhisperCppSttProvider implements SttProvider {
  static const String _tag = 'WhisperCppSttProvider';
  static const MethodChannel _defaultChannel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );

  final MethodChannel _channel;
  SttModelConfig? _activeConfig;
  SttEngineStatus _status = SttEngineStatus.uninitialized;
  bool _isCancelled = false;

  WhisperCppSttProvider({MethodChannel? channel})
    : _channel = channel ?? _defaultChannel;

  @override
  String get providerId => 'whisper_cpp_ggml';

  String get recognizerId => providerId;

  @override
  String get providerName => 'Whisper.cpp Offline GGML';

  @override
  SttEngineStatus get status => _status;

  @override
  bool get isReady => _status == SttEngineStatus.ready && _activeConfig != null;

  @override
  Future<bool> initialize(SttModelConfig config) async {
    _status = SttEngineStatus.initializing;
    _activeConfig = config;

    final modelFile = File(config.encoderPath);
    if (!modelFile.existsSync()) {
      _status = SttEngineStatus.error;
      AppLogger.e(
        'Whisper GGML model missing: ${config.encoderPath}',
        tag: _tag,
      );
      return false;
    }

    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'initWhisperStt',
        {'modelPath': config.encoderPath},
      );
      final ok = res?['initialized'] == true;
      _status = ok ? SttEngineStatus.ready : SttEngineStatus.error;
      if (!ok) {
        AppLogger.w(
          'Whisper.cpp init failed: ${res?['error'] ?? 'unknown'}',
          tag: _tag,
        );
      }
      return ok;
    } catch (e) {
      _status = SttEngineStatus.error;
      AppLogger.e('Whisper.cpp init error: $e', tag: _tag);
      return false;
    }
  }

  Future<bool> initializeModel({
    required String modelDirPath,
    String language = 'auto',
  }) async {
    final small = File('$modelDirPath/ggml-small-q5_1.bin');
    final base = File('$modelDirPath/ggml-base-q5_1.bin');
    final target = small.existsSync() ? small : base;
    return initialize(
      SttModelConfig(
        modelId: small.existsSync() ? 'whisper_small_q5_1' : 'whisper_base_q5_1',
        modelName: 'Whisper GGML',
        encoderPath: target.path,
        decoderPath: '',
        tokensPath: '',
        modelType: 'whisper_ggml',
      ),
    );
  }

  @override
  Future<SttTranscriptionResult> transcribeFile(
    String audioFilePath, {
    SttLanguage language = SttLanguage.auto,
    String? initialPrompt,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (!isReady) {
      return SttTranscriptionResult.failure(
        'Whisper STT engine is not initialized or ready.',
      );
    }

    final audioFile = File(audioFilePath);
    if (!audioFile.existsSync() || audioFile.lengthSync() <= 44) {
      return SttTranscriptionResult.failure(
        'Audio recording file is empty or does not exist ($audioFilePath).',
      );
    }

    _status = SttEngineStatus.transcribing;
    _isCancelled = false;

    try {
      final res = await _channel
          .invokeMapMethod<String, dynamic>('transcribeWhisperStt', {
            'wavPath': audioFilePath,
            'language': language.code.isEmpty ? 'auto' : language.code,
            'initialPrompt': ?initialPrompt,
            'threads': _activeConfig?.numThreads ?? 4,
            'timeoutMs': timeout.inMilliseconds,
          })
          .timeout(timeout);

      if (_isCancelled) {
        _status = SttEngineStatus.ready;
        return SttTranscriptionResult.failure('Transcription cancelled by user.');
      }

      _status = SttEngineStatus.ready;
      if (res == null || res['success'] != true) {
        return SttTranscriptionResult.failure(
          res?['errorMessage'] as String? ??
              res?['error'] as String? ??
              'Whisper transcription failed.',
          audioDurationMs: (res?['audioDurationMs'] as num?)?.toInt() ?? 0,
          transcriptionDurationMs:
              (res?['transcriptionDurationMs'] as num?)?.toInt() ?? 0,
        );
      }

      return SttTranscriptionResult(
        text: (res['text'] as String? ?? '').trim(),
        detectedLanguage: res['detectedLanguage'] as String? ?? language.code,
        confidence: 1.0,
        audioDurationMs: (res['audioDurationMs'] as num?)?.toInt() ?? 0,
        transcriptionDurationMs:
            (res['transcriptionDurationMs'] as num?)?.toInt() ?? 0,
        isSuccess: true,
        errorMessage: res['errorMessage'] as String?,
      );
    } on TimeoutException {
      await cancel();
      _status = SttEngineStatus.ready;
      return SttTranscriptionResult.failure(
        'Whisper transcription timed out after ${timeout.inMilliseconds}ms.',
      );
    } catch (e) {
      _status = SttEngineStatus.ready;
      return SttTranscriptionResult.failure('Speech recognition failed: $e');
    }
  }

  @override
  Future<void> cancel() async {
    _isCancelled = true;
    try {
      await _channel.invokeMethod<void>('cancelWhisperStt');
    } catch (_) {}
    if (_status == SttEngineStatus.transcribing) {
      _status = SttEngineStatus.ready;
    }
  }

  @override
  Future<void> dispose() async {
    _status = SttEngineStatus.disposed;
    _activeConfig = null;
    try {
      await _channel.invokeMethod<void>('unloadWhisperStt');
    } catch (_) {}
  }
}
