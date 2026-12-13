import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'audio_recording_service.dart';
import 'voice_state_models.dart';

/// Service managing native Android audio playback via AudioTrack in streaming mode.
class AudioPlaybackService {
  static const MethodChannel _defaultMethodChannel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );

  final MethodChannel _methodChannel;
  final EventChannel? _customEventChannel;

  final StreamController<AudioPlaybackStatus> _statusController =
      StreamController<AudioPlaybackStatus>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  StreamSubscription? _eventSubscription;
  AudioPlaybackStatus _currentStatus = AudioPlaybackStatus.idle;

  AudioPlaybackService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel = methodChannel ?? _defaultMethodChannel,
       _customEventChannel = eventChannel {
    _initEventStream();
  }

  Stream<AudioPlaybackStatus> get statusStream => _statusController.stream;
  Stream<String> get errorStream => _errorController.stream;
  AudioPlaybackStatus get currentStatus => _currentStatus;
  bool get isPlaying => _currentStatus == AudioPlaybackStatus.playing;

  void _initEventStream() {
    try {
      final stream = _customEventChannel != null
          ? _customEventChannel.receiveBroadcastStream()
          : AudioRecordingService.sharedDefaultEventStream;
      _eventSubscription = stream.listen(
        (dynamic event) {
          if (event is Map) {
            final type = event['type'] as String?;
            if (type == 'playbackStateChanged') {
              final stateStr = event['state'] as String?;
              _currentStatus = AudioPlaybackStatus.fromString(stateStr);
              _statusController.add(_currentStatus);
            } else if (type == 'audioError' && event['source'] == 'player') {
              _currentStatus = AudioPlaybackStatus.error;
              _statusController.add(_currentStatus);
              final msg = event['message'] as String? ?? 'Playback error';
              _errorController.add(msg);
            }
          }
        },
        onError: (dynamic error) {
          _currentStatus = AudioPlaybackStatus.error;
          _statusController.add(_currentStatus);
          _errorController.add(error.toString());
        },
      );
    } catch (_) {
      // In test environments where event channel might not be mocked
    }
  }

  /// Plays a WAV or PCM audio file from disk through native AudioTrack.
  Future<String> playFile(String filePath) async {
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'playFile',
        {'filePath': filePath},
      );
      _currentStatus = AudioPlaybackStatus.playing;
      _statusController.add(_currentStatus);
      return res?['filePath'] as String? ?? filePath;
    } catch (e) {
      _currentStatus = AudioPlaybackStatus.error;
      _statusController.add(_currentStatus);
      _errorController.add(e.toString());
      rethrow;
    }
  }

  /// Generates and plays a 440 Hz test sine tone to verify speaker output offline.
  Future<String> playTestTone({
    int durationMs = 1000,
    int frequencyHz = 440,
  }) async {
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'playTestTone',
        {'durationMs': durationMs, 'frequencyHz': frequencyHz},
      );
      _currentStatus = AudioPlaybackStatus.playing;
      _statusController.add(_currentStatus);
      return res?['filePath'] as String? ?? '';
    } catch (e) {
      _currentStatus = AudioPlaybackStatus.error;
      _statusController.add(_currentStatus);
      _errorController.add(e.toString());
      rethrow;
    }
  }

  /// Prepares the native AudioTrack stream for chunked PCM playback.
  Future<bool> prepareStream({int sampleRate = 16000}) async {
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'preparePlaybackStream',
        {'sampleRate': sampleRate},
      );
      return res?['prepared'] as bool? ?? false;
    } catch (e) {
      _errorController.add(e.toString());
      return false;
    }
  }

  /// Writes a raw PCM byte chunk to the active AudioTrack.
  Future<int> writeChunk(Uint8List bytes) async {
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'writePlaybackChunk',
        {'bytes': bytes},
      );
      return (res?['bytesWritten'] as num?)?.toInt() ?? -1;
    } catch (e) {
      _errorController.add(e.toString());
      return -1;
    }
  }

  /// Gracefully drains and releases the active streaming AudioTrack and abandons audio focus.
  Future<void> finishStream() async {
    try {
      await _methodChannel.invokeMethod('finishPlaybackStream');
      _currentStatus = AudioPlaybackStatus.completed;
      if (!_statusController.isClosed) {
        _statusController.add(_currentStatus);
      }
    } catch (e) {
      if (!_errorController.isClosed) {
        _errorController.add(e.toString());
      }
    }
  }

  /// Pauses active playback.
  Future<void> pause() async {
    try {
      await _methodChannel.invokeMethod('pausePlayback');
      _currentStatus = AudioPlaybackStatus.paused;
      if (!_statusController.isClosed) {
        _statusController.add(_currentStatus);
      }
    } catch (e) {
      if (!_errorController.isClosed) {
        _errorController.add(e.toString());
      }
    }
  }

  /// Resumes paused playback.
  Future<void> resume() async {
    try {
      await _methodChannel.invokeMethod('resumePlayback');
      _currentStatus = AudioPlaybackStatus.playing;
      if (!_statusController.isClosed) {
        _statusController.add(_currentStatus);
      }
    } catch (e) {
      if (!_errorController.isClosed) {
        _errorController.add(e.toString());
      }
    }
  }

  /// Stops playback immediately and clears buffers.
  Future<void> stop() async {
    try {
      await _methodChannel.invokeMethod('stopPlayback');
      _currentStatus = AudioPlaybackStatus.stopped;
      if (!_statusController.isClosed) {
        _statusController.add(_currentStatus);
      }
    } catch (e) {
      if (!_errorController.isClosed) {
        _errorController.add(e.toString());
      }
    }
  }

  void dispose() {
    _eventSubscription?.cancel().catchError((_) {});
    _statusController.close();
    _errorController.close();
  }
}

final audioPlaybackServiceProvider = Provider<AudioPlaybackService>((ref) {
  final service = AudioPlaybackService();
  ref.onDispose(() => service.dispose());
  return service;
});
