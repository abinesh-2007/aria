import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'voice_state_models.dart';

/// Service managing native Android audio recording lifecycle via AudioRecord.
class AudioRecordingService {
  static const MethodChannel _defaultMethodChannel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );
  static const EventChannel _defaultEventChannel = EventChannel(
    'com.aicompanion.app/audio_events',
  );
  static final Stream<dynamic> sharedDefaultEventStream =
      _defaultEventChannel.receiveBroadcastStream();

  final MethodChannel _methodChannel;
  final EventChannel? _customEventChannel;

  final StreamController<AudioProgressEvent> _progressController =
      StreamController<AudioProgressEvent>.broadcast();
  final StreamController<AudioRecordingResult> _autoCompletedController =
      StreamController<AudioRecordingResult>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  StreamSubscription? _eventSubscription;
  bool _isRecording = false;

  AudioRecordingService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel = methodChannel ?? _defaultMethodChannel,
       _customEventChannel = eventChannel {
    _initEventStream();
  }

  Stream<AudioProgressEvent> get progressStream => _progressController.stream;
  Stream<AudioRecordingResult> get autoCompletedStream =>
      _autoCompletedController.stream;
  Stream<String> get errorStream => _errorController.stream;
  bool get isRecording => _isRecording;

  void _initEventStream() {
    try {
      final stream = _customEventChannel != null
          ? _customEventChannel.receiveBroadcastStream()
          : sharedDefaultEventStream;
      _eventSubscription = stream.listen(
        (dynamic event) {
          if (event is Map) {
            final type = event['type'] as String?;
            if (type == 'recordingProgress') {
              final progress = AudioProgressEvent.fromMap(event);
              _progressController.add(progress);
            } else if (type == 'recordingCompleted') {
              _isRecording = false;
              final result = AudioRecordingResult.fromMap(event);
              _autoCompletedController.add(result);
            } else if (type == 'audioError' && event['source'] == 'recorder') {
              _isRecording = false;
              final msg = event['message'] as String? ?? 'Recording error';
              _errorController.add(msg);
            }
          }
        },
        onError: (dynamic error) {
          _isRecording = false;
          _errorController.add(error.toString());
        },
      );
    } catch (_) {
      // In test environments where event channel might not be mocked
    }
  }

  /// Initiates audio capture to a new WAV file in the cache directory.
  Future<String> startRecording({int maxDurationSeconds = 60}) async {
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'startRecording',
        {'maxDurationSeconds': maxDurationSeconds},
      );
      _isRecording = true;
      return res?['filePath'] as String? ?? '';
    } catch (e) {
      _isRecording = false;
      _errorController.add(e.toString());
      rethrow;
    }
  }

  /// Stops the current recording and returns metadata and file path.
  Future<AudioRecordingResult?> stopRecording() async {
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'stopRecording',
      );
      _isRecording = false;
      if (res != null) {
        return AudioRecordingResult.fromMap(res);
      }
      return null;
    } catch (e) {
      _isRecording = false;
      _errorController.add(e.toString());
      rethrow;
    }
  }

  /// Aborts the current recording and deletes any written temporary audio file.
  Future<bool> cancelRecording() async {
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'cancelRecording',
      );
      _isRecording = false;
      return res?['deleted'] as bool? ?? false;
    } catch (e) {
      _isRecording = false;
      return false;
    }
  }

  /// Checks if native AudioRecord is actively recording.
  Future<bool> checkIsRecording() async {
    try {
      final res = await _methodChannel.invokeMethod<bool>('isRecording');
      _isRecording = res ?? false;
      return _isRecording;
    } catch (_) {
      return false;
    }
  }

  /// Deletes orphaned WAV recordings from the cache.
  Future<int> cleanTemporaryRecordings() async {
    try {
      final res = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'cleanTemporaryRecordings',
      );
      return (res?['deletedCount'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  void dispose() {
    _eventSubscription?.cancel().catchError((_) {});
    _progressController.close();
    _autoCompletedController.close();
    _errorController.close();
  }
}

final audioRecordingServiceProvider = Provider<AudioRecordingService>((ref) {
  final service = AudioRecordingService();
  ref.onDispose(() => service.dispose());
  return service;
});
