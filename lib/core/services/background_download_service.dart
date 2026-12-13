import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import '../../features/ai_models/domain/download_state.dart';
import '../logging/app_logger.dart';

/// Contract for persistent, background-capable on-device model downloads.
abstract class BackgroundDownloadService {
  Stream<ModelDownloadState> get downloadStateStream;
  Future<ModelDownloadState> getDownloadStatus();
  Future<bool> startDownload({
    required String modelId,
    required String downloadUrl,
    required String destinationFile,
    bool wifiOnly = true,
  });
  Future<bool> pauseDownload();
  Future<bool> resumeDownload();
  Future<bool> cancelDownload();
  Future<bool> setWifiOnly(bool wifiOnly);
}

/// Android-native implementation communicating via Platform Channels with
/// ModelDownloadService (ForegroundService).
class AndroidBackgroundDownloadService implements BackgroundDownloadService {
  static const MethodChannel _methodChannel = MethodChannel(
    'com.aicompanion.app/model_download',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.aicompanion.app/model_download_stream',
  );

  Stream<ModelDownloadState>? _cachedStream;

  // In-memory fallback for desktop, CI, or test environments
  ModelDownloadState _mockState = const ModelDownloadState();
  final StreamController<ModelDownloadState> _mockStreamController =
      StreamController<ModelDownloadState>.broadcast();

  @override
  Stream<ModelDownloadState> get downloadStateStream {
    if (!Platform.isAndroid) {
      return _mockStreamController.stream;
    }

    _cachedStream ??= _eventChannel
        .receiveBroadcastStream()
        .map((event) {
          if (event is Map) {
            return ModelDownloadState.fromMap(event);
          }
          return const ModelDownloadState();
        })
        .handleError((error) {
          AppLogger.e(
            'Error on download state stream: $error',
            tag: 'DownloadService',
          );
          return const ModelDownloadState(status: DownloadStatus.failed);
        });

    return _cachedStream!;
  }

  @override
  Future<ModelDownloadState> getDownloadStatus() async {
    if (!Platform.isAndroid) {
      return _mockState;
    }
    try {
      final res = await _methodChannel.invokeMapMethod<dynamic, dynamic>(
        'getDownloadStatus',
      );
      if (res != null) {
        return ModelDownloadState.fromMap(res);
      }
      return const ModelDownloadState();
    } catch (e) {
      AppLogger.e('Error getting download status: $e', tag: 'DownloadService');
      return const ModelDownloadState();
    }
  }

  @override
  Future<bool> startDownload({
    required String modelId,
    required String downloadUrl,
    required String destinationFile,
    bool wifiOnly = true,
  }) async {
    AppLogger.i(
      'Starting native background download: $modelId -> $destinationFile (wifiOnly=$wifiOnly)',
      tag: 'DownloadService',
    );

    if (!Platform.isAndroid) {
      _mockState = ModelDownloadState(
        modelId: modelId,
        downloadUrl: downloadUrl,
        destinationFile: destinationFile,
        downloadedBytes: 0,
        totalBytes: 2576980377,
        status: DownloadStatus.downloading,
        wifiOnly: wifiOnly,
        speedBytesPerSec: 4500000,
        etaSeconds: 570,
        lastUpdateTimestamp: DateTime.now().millisecondsSinceEpoch,
      );
      _mockStreamController.add(_mockState);
      return true;
    }

    try {
      final success = await _methodChannel.invokeMethod<bool>('startDownload', {
        'modelId': modelId,
        'downloadUrl': downloadUrl,
        'destinationFile': destinationFile,
        'wifiOnly': wifiOnly,
      });
      return success ?? false;
    } catch (e) {
      AppLogger.e('Error starting download: $e', tag: 'DownloadService');
      return false;
    }
  }

  @override
  Future<bool> pauseDownload() async {
    if (!Platform.isAndroid) {
      _mockState = _mockState.copyWith(
        status: DownloadStatus.paused,
        speedBytesPerSec: 0,
        etaSeconds: 0,
      );
      _mockStreamController.add(_mockState);
      return true;
    }
    try {
      final success = await _methodChannel.invokeMethod<bool>('pauseDownload');
      return success ?? false;
    } catch (e) {
      AppLogger.e('Error pausing download: $e', tag: 'DownloadService');
      return false;
    }
  }

  @override
  Future<bool> resumeDownload() async {
    if (!Platform.isAndroid) {
      _mockState = _mockState.copyWith(
        status: DownloadStatus.downloading,
        speedBytesPerSec: 4200000,
        etaSeconds: 400,
      );
      _mockStreamController.add(_mockState);
      return true;
    }
    try {
      final success = await _methodChannel.invokeMethod<bool>('resumeDownload');
      return success ?? false;
    } catch (e) {
      AppLogger.e('Error resuming download: $e', tag: 'DownloadService');
      return false;
    }
  }

  @override
  Future<bool> cancelDownload() async {
    if (!Platform.isAndroid) {
      _mockState = _mockState.copyWith(
        status: DownloadStatus.cancelled,
        downloadedBytes: 0,
        speedBytesPerSec: 0,
        etaSeconds: 0,
      );
      _mockStreamController.add(_mockState);
      return true;
    }
    try {
      final success = await _methodChannel.invokeMethod<bool>('cancelDownload');
      return success ?? false;
    } catch (e) {
      AppLogger.e('Error cancelling download: $e', tag: 'DownloadService');
      return false;
    }
  }

  @override
  Future<bool> setWifiOnly(bool wifiOnly) async {
    if (!Platform.isAndroid) {
      _mockState = _mockState.copyWith(wifiOnly: wifiOnly);
      _mockStreamController.add(_mockState);
      return true;
    }
    try {
      final success = await _methodChannel.invokeMethod<bool>('setWifiOnly', {
        'wifiOnly': wifiOnly,
      });
      return success ?? false;
    } catch (e) {
      AppLogger.e('Error setting wifiOnly: $e', tag: 'DownloadService');
      return false;
    }
  }
}
