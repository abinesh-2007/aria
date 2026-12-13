/// Android Native Text-to-Speech Provider.
///
/// Wraps Android's native TextToSpeech engine via platform channels.
/// Provides offline Tamil (ta-IN), Hindi (hi-IN), and English synthesis with
/// 0 MB external model downloads and 100% commercial compliance.
library;

import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import '../logging/app_logger.dart';
import 'audio_recording_service.dart';
import 'tts_interface.dart';
import 'voice_state_models.dart';

class AndroidNativeTtsProvider implements ExpressiveTtsProvider {
  static const String _tag = 'AndroidNativeTtsProvider';
  static const MethodChannel _defaultMethodChannel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );

  final MethodChannel _methodChannel;
  final EventChannel? _customEventChannel;

  bool _isReady = false;
  bool _isSpeaking = false;
  String? _activeUtteranceId;
  StreamSubscription? _eventSub;
  Completer<void>? _activeUtteranceCompleter;

  AndroidNativeTtsProvider({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel = methodChannel ?? _defaultMethodChannel,
       _customEventChannel = eventChannel;

  @override
  String get providerId => 'android_native_tts';

  @override
  String get providerName => 'Android System TTS (Offline)';

  @override
  bool get isReady => _isReady;

  bool get isSpeaking => _isSpeaking;

  @override
  Future<void> initialize() async {
    try {
      _initEventStream();
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'initNativeTts',
      );
      _isReady = res?['initialized'] as bool? ?? false;
      AppLogger.i(
        'Android Native TTS initialized (ready=$_isReady)',
        tag: _tag,
      );
    } catch (e) {
      _isReady = false;
      AppLogger.w('Android Native TTS failed to initialize: $e', tag: _tag);
    }
  }

  void _initEventStream() {
    if (_eventSub != null) return;
    try {
      final stream = _customEventChannel != null
          ? _customEventChannel.receiveBroadcastStream()
          : AudioRecordingService.sharedDefaultEventStream;
      _eventSub = stream.listen(
        (dynamic event) {
          if (event is Map) {
            final type = event['type'] as String?;
            final eventUtteranceId = event['utteranceId'] as String?;
            if (eventUtteranceId != null &&
                _activeUtteranceId != null &&
                eventUtteranceId != _activeUtteranceId) {
              return; // Ignore stale callbacks from previous utterances
            }
            if (type == 'ttsStart') {
              _isSpeaking = true;
            } else if (type == 'ttsDone') {
              _isSpeaking = false;
              _activeUtteranceId = null;
              if (_activeUtteranceCompleter != null &&
                  !_activeUtteranceCompleter!.isCompleted) {
                _activeUtteranceCompleter!.complete();
              }
              _activeUtteranceCompleter = null;
            } else if (type == 'ttsError') {
              _isSpeaking = false;
              _activeUtteranceId = null;
              if (_activeUtteranceCompleter != null &&
                  !_activeUtteranceCompleter!.isCompleted) {
                _activeUtteranceCompleter!.completeError(
                  event['message'] as String? ?? 'TTS Error',
                );
              }
              _activeUtteranceCompleter = null;
            }
          }
        },
        onError: (_) {
          _isSpeaking = false;
          _activeUtteranceId = null;
          if (_activeUtteranceCompleter != null &&
              !_activeUtteranceCompleter!.isCompleted) {
            _activeUtteranceCompleter!.complete();
          }
          _activeUtteranceCompleter = null;
        },
      );
    } catch (_) {
      // Non-Android or test environment
    }
  }

  /// Checks whether an offline voice for [language] is installed on Android.
  Future<bool> isLanguageAvailable(String language) async {
    if (!_isReady) {
      await initialize();
    }
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'isLanguageAvailableNativeTts',
        {'language': language},
      );
      return res?['available'] as bool? ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Enumerates offline-capable Android system voices.
  Future<List<Map<String, dynamic>>> getAvailableVoices() async {
    if (!_isReady) {
      await initialize();
    }
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'getAvailableNativeTtsVoices',
      );
      final raw = res?['voices'];
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  /// Speaks text directly through the Android audio system with emotion and speed parameters.
  ///
  /// Awaits native `ttsDone` completion on Android so multi-sentence playback
  /// never flushes or cuts off an active sentence prematurely.
  Future<bool> speak(
    TtsSynthesisRequest request, {
    bool waitForCompletion = true,
  }) async {
    if (!_isReady) {
      await initialize();
    }

    try {
      final utteranceId = 'utt_${DateTime.now().microsecondsSinceEpoch}';
      _activeUtteranceId = utteranceId;
      _isSpeaking = true;
      final completer = Completer<void>();
      _activeUtteranceCompleter = completer;

      final res = await _methodChannel
          .invokeMethod<Map<dynamic, dynamic>>('speakNativeTts', {
            'text': request.text,
            'utteranceId': utteranceId,
            'speed': request.speed,
            'pitch': request.pitch,
            'language': request.language,
          });
      final started = res?['started'] as bool? ?? false;
      if (!started) {
        _isSpeaking = false;
        _activeUtteranceId = null;
        if (!completer.isCompleted) completer.complete();
        _activeUtteranceCompleter = null;
        return false;
      }

      if (waitForCompletion &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        await completer.future.timeout(
          const Duration(seconds: 30),
          onTimeout: () {
            _isSpeaking = false;
            _activeUtteranceId = null;
          },
        );
      }

      return true;
    } catch (e) {
      _isSpeaking = false;
      _activeUtteranceId = null;
      if (_activeUtteranceCompleter != null &&
          !_activeUtteranceCompleter!.isCompleted) {
        _activeUtteranceCompleter!.complete();
      }
      _activeUtteranceCompleter = null;
      AppLogger.e('speakNativeTts error: $e', tag: _tag);
      return false;
    }
  }

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    if (!_isReady) {
      await initialize();
    }

    // Synthesize to a temporary WAV file, then yield audio chunks
    final tempDir = Directory.systemTemp;
    final tempWavPath =
        '${tempDir.path}/native_tts_${DateTime.now().millisecondsSinceEpoch}.wav';

    try {
      final fileResult = await synthesizeToFile(request, tempWavPath);
      final file = File(fileResult.filePath);
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        // Skip 44-byte WAV header to yield raw PCM bytes
        final pcmBytes = bytes.length > 44
            ? Uint8List.sublistView(bytes, 44)
            : Uint8List.fromList(bytes);

        yield TtsAudioChunk(
          pcmBytes: pcmBytes,
          chunkIndex: 0,
          isLastChunk: true,
          sampleRate: fileResult.sampleRate,
        );

        try {
          file.deleteSync();
        } catch (_) {}
      }
    } catch (e) {
      AppLogger.w('Failed to stream from native TTS file: $e', tag: _tag);
    }
  }

  @override
  Future<AudioRecordingResult> synthesizeToFile(
    TtsSynthesisRequest request,
    String outputPath,
  ) async {
    if (!_isReady) {
      await initialize();
    }

    final utteranceId = 'file_utt_${DateTime.now().millisecondsSinceEpoch}';
    final res = await _methodChannel
        .invokeMethod<Map<dynamic, dynamic>>('synthesizeNativeTtsToFile', {
          'text': request.text,
          'outputPath': outputPath,
          'utteranceId': utteranceId,
          'speed': request.speed,
          'pitch': request.pitch,
          'language': request.language,
        });

    final success = res?['success'] as bool? ?? false;
    final outputFile = File(outputPath);
    final size = outputFile.existsSync() ? outputFile.lengthSync() : 0;

    return AudioRecordingResult(
      filePath: outputPath,
      durationMs: (request.text.length * 60).clamp(500, 30000),
      fileSizeBytes: size,
      sampleRate: 16000,
      channels: 1,
      format: success ? 'wav' : 'error',
    );
  }

  @override
  Future<void> stop() async {
    _activeUtteranceId = null;
    try {
      await _methodChannel.invokeMethod('stopNativeTts');
      _isSpeaking = false;
      if (_activeUtteranceCompleter != null &&
          !_activeUtteranceCompleter!.isCompleted) {
        _activeUtteranceCompleter!.complete();
      }
      _activeUtteranceCompleter = null;
    } catch (e) {
      AppLogger.w('stopNativeTts error: $e', tag: _tag);
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _eventSub?.cancel().catchError((_) {});
    _eventSub = null;
    _isReady = false;
  }
}
