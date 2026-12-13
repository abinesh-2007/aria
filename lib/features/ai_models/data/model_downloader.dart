import 'dart:async';
import 'dart:io';
import '../../../core/logging/app_logger.dart';

typedef DownloadProgressCallback =
    void Function(
      int receivedBytes,
      int totalBytes,
      double progress,
      int speedBytesPerSec,
      int etaSeconds,
    );

/// Handles streaming, HTTP Range resumable downloads of model files into private app storage.
class ModelDownloader {
  HttpClient? _client;
  bool _isCancelled = false;
  bool _isPaused = false;

  void cancel() {
    _isCancelled = true;
    _client?.close(force: true);
    AppLogger.i('Model download cancelled by user.', tag: 'ModelDownloader');
  }

  void pause() {
    _isPaused = true;
    _client?.close(force: true);
    AppLogger.i('Model download paused by user.', tag: 'ModelDownloader');
  }

  Future<bool> download({
    required String url,
    required String destinationPath,
    required DownloadProgressCallback onProgress,
    bool supportResume = true,
  }) async {
    _isCancelled = false;
    _isPaused = false;
    final tempFilePath = '$destinationPath.part';
    final tempFile = File(tempFilePath);

    try {
      int existingBytes = 0;
      if (supportResume && tempFile.existsSync()) {
        existingBytes = tempFile.lengthSync();
      } else if (tempFile.existsSync()) {
        tempFile.deleteSync();
      }

      _client = HttpClient();
      final request = await _client!.getUrl(Uri.parse(url));
      request.headers.set('User-Agent', 'AICompanion-Flutter/1.0');

      if (existingBytes > 0) {
        request.headers.set('Range', 'bytes=$existingBytes-');
        AppLogger.i(
          'Requesting HTTP Range: bytes=$existingBytes-',
          tag: 'ModelDownloader',
        );
      }

      final response = await request.close();

      int totalBytes = response.contentLength;
      var fileMode = FileMode.write;

      if (response.statusCode == HttpStatus.partialContent) {
        // HTTP 206: Server supports range, append to .part file
        fileMode = FileMode.append;
        totalBytes =
            existingBytes +
            (response.contentLength > 0 ? response.contentLength : 0);
      } else if (response.statusCode == HttpStatus.ok) {
        // HTTP 200: Server does not support range, start from beginning
        existingBytes = 0;
        fileMode = FileMode.write;
      } else if (response.statusCode == 416) {
        // Range not satisfiable (file already finished or invalid offset)
        if (existingBytes > 1000000000) {
          // Already downloaded
          final destFile = File(destinationPath);
          if (destFile.existsSync()) destFile.deleteSync();
          tempFile.renameSync(destinationPath);
          return true;
        }
        tempFile.deleteSync();
        existingBytes = 0;
        fileMode = FileMode.write;
      } else {
        AppLogger.e(
          'Download server returned status: ${response.statusCode}',
          tag: 'ModelDownloader',
        );
        return false;
      }

      int receivedBytes = existingBytes;
      final sink = tempFile.openSync(mode: fileMode);

      final stopwatch = Stopwatch()..start();
      int lastBytes = existingBytes;
      int speed = 0;
      int eta = 0;

      await for (final chunk in response) {
        if (_isCancelled) {
          sink.closeSync();
          if (tempFile.existsSync()) tempFile.deleteSync();
          return false;
        }

        if (_isPaused) {
          sink.flushSync();
          sink.closeSync();
          return false;
        }

        sink.writeFromSync(chunk);
        receivedBytes += chunk.length;

        if (stopwatch.elapsedMilliseconds >= 800) {
          final elapsedSec = stopwatch.elapsedMilliseconds / 1000.0;
          speed = ((receivedBytes - lastBytes) / elapsedSec).round();
          lastBytes = receivedBytes;
          stopwatch.reset();

          if (speed > 0 && totalBytes > receivedBytes) {
            eta = (totalBytes - receivedBytes) ~/ speed;
          }
        }

        final progress = totalBytes > 0
            ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
            : 0.0;
        onProgress(receivedBytes, totalBytes, progress, speed, eta);
      }

      sink.flushSync();
      sink.closeSync();

      if (_isCancelled || _isPaused) return false;

      // Atomic rename once fully downloaded
      final destFile = File(destinationPath);
      if (destFile.existsSync()) destFile.deleteSync();
      tempFile.renameSync(destinationPath);

      AppLogger.i(
        'Model download completed successfully: $destinationPath',
        tag: 'ModelDownloader',
      );
      return true;
    } catch (e) {
      if (_isCancelled || _isPaused) {
        AppLogger.i(
          'Download cancellation/pause handled.',
          tag: 'ModelDownloader',
        );
      } else {
        AppLogger.e('Model download failed: $e', tag: 'ModelDownloader');
      }
      return false;
    } finally {
      _client?.close();
      _client = null;
    }
  }
}
