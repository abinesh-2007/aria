import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ai/ai_mode.dart';
import '../logging/app_logger.dart';
import 'media_models.dart';

/// Error categories for local video validation and keyframe extraction.
enum VideoErrorCode {
  unsupportedFormat,
  corruptedVideo,
  emptyFile,
  inaccessibleFile,
  durationExceeded,
  oversizedFile,
  insufficientStorage,
  extractionFailed,
  cancelled,
}

/// Typed, user-friendly exception thrown during local video processing.
class VideoProcessingException implements Exception {
  final VideoErrorCode code;
  final String userMessage;

  const VideoProcessingException({
    required this.code,
    required this.userMessage,
  });

  factory VideoProcessingException.unsupportedFormat([
    String? ext,
  ]) => VideoProcessingException(
    code: VideoErrorCode.unsupportedFormat,
    userMessage: ext != null && ext.isNotEmpty
        ? 'Unsupported video format (.$ext). Please select an MP4 or MOV video.'
        : 'Unsupported video format. Please select an MP4 or MOV video.',
  );

  factory VideoProcessingException.emptyFile() => const VideoProcessingException(
    code: VideoErrorCode.emptyFile,
    userMessage:
        'The selected video file is empty (0 bytes) and cannot be analyzed.',
  );

  factory VideoProcessingException.inaccessibleFile() =>
      const VideoProcessingException(
        code: VideoErrorCode.inaccessibleFile,
        userMessage:
            'The selected video file could not be accessed. Please select it again.',
      );

  factory VideoProcessingException.corruptedVideo() =>
      const VideoProcessingException(
        code: VideoErrorCode.corruptedVideo,
        userMessage:
            'This video file appears corrupted or cannot be decoded on this device.',
      );

  factory VideoProcessingException.durationExceeded(
    int actualSeconds,
    int maxSeconds,
  ) {
    final mins = actualSeconds ~/ 60;
    final secs = (actualSeconds % 60).toString().padLeft(2, '0');
    return VideoProcessingException(
      code: VideoErrorCode.durationExceeded,
      userMessage:
          'Video is $mins:$secs long, which exceeds the $maxSeconds-second (2-minute) limit. Please trim or select a shorter video.',
    );
  }

  factory VideoProcessingException.oversizedFile(int maxMb) =>
      VideoProcessingException(
        code: VideoErrorCode.oversizedFile,
        userMessage:
            'Video file is too large. Please select a video under $maxMb MB.',
      );

  factory VideoProcessingException.insufficientStorage() =>
      const VideoProcessingException(
        code: VideoErrorCode.insufficientStorage,
        userMessage:
            'Not enough free device storage to extract keyframes from this video.',
      );

  factory VideoProcessingException.cancelled() =>
      const VideoProcessingException(
        code: VideoErrorCode.cancelled,
        userMessage: 'Video processing was cancelled.',
      );

  factory VideoProcessingException.extractionFailed([
    String? detail,
  ]) => VideoProcessingException(
    code: VideoErrorCode.extractionFailed,
    userMessage:
        detail ??
        'Could not extract keyframes from this video. Please try another MP4 or MOV file.',
  );

  @override
  String toString() => 'VideoProcessingException(${code.name}): $userMessage';
}

/// Abstract bridge to native Android video extraction so tests can inject a mock.
abstract class VideoPlatformBridge {
  Future<Map<String, dynamic>?> pickVideoFile();

  Future<Map<String, dynamic>> extractVideoMetadataAndKeyframes({
    required String videoPath,
    required int maxDurationSeconds,
    required int maxFrames,
    required int maxDimensionPx,
  });

  Future<void> cancelVideoProcessing();

  Future<void> cleanupVideoFrames({
    required List<String> framePaths,
    String? videoCachePath,
  });
}

/// Default MethodChannel bridge to [VideoPlatformChannel.kt].
class MethodChannelVideoPlatformBridge implements VideoPlatformBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.aicompanion.app/video_engine',
  );

  @override
  Future<Map<String, dynamic>?> pickVideoFile() async {
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'pickVideoFile',
    );
    return res;
  }

  @override
  Future<Map<String, dynamic>> extractVideoMetadataAndKeyframes({
    required String videoPath,
    required int maxDurationSeconds,
    required int maxFrames,
    required int maxDimensionPx,
  }) async {
    final res = await _channel
        .invokeMapMethod<String, dynamic>('extractVideoMetadataAndKeyframes', {
          'videoPath': videoPath,
          'maxDurationSeconds': maxDurationSeconds,
          'maxFrames': maxFrames,
          'maxDimensionPx': maxDimensionPx,
        });
    return res ?? <String, dynamic>{};
  }

  @override
  Future<void> cancelVideoProcessing() async {
    await _channel.invokeMethod<void>('cancelVideoProcessing');
  }

  @override
  Future<void> cleanupVideoFrames({
    required List<String> framePaths,
    String? videoCachePath,
  }) async {
    await _channel.invokeMethod<void>('cleanupVideoFrames', {
      'framePaths': framePaths,
      'videoCachePath': videoCachePath,
    });
  }
}

/// Service interface for validating, sampling keyframes from, and cleaning up local videos.
abstract class VideoProcessingService {
  Future<MediaAttachment> processVideo(
    MediaInput input, {
    void Function(VideoProcessingStage stage, String message)? onProgress,
  });

  Future<void> cancelProcessing();

  Future<void> disposeVideo(MediaAttachment attachment);

  Future<void> disposeSourceVideoCopy(MediaAttachment attachment);

  String buildVideoPromptContext({
    required MediaAttachment video,
    required AiMode mode,
  });
}

/// Local video processing implementation enforcing duration/size/format guards,
/// chronological keyframe sampling (1–4 frames), and deterministic resource cleanup.
class DefaultVideoProcessingService implements VideoProcessingService {
  static const String _tag = 'VideoProcessingService';

  /// Enforce the architecture's 120-second video duration limit.
  static const int maxVideoDurationSeconds = 120;

  /// Maximum file size (150 MB) to prevent exhausting local cache or blocking I/O.
  static const int maxVideoFileSizeBytes = 150 * 1024 * 1024;

  /// Maximum number of keyframes sent to Gemma 4 E2B vision executor.
  static const int maxKeyframes = 4;

  /// Maximum longest edge for extracted keyframe images.
  static const int maxFrameDimensionPx = 768;

  /// Approximate vision tokens consumed by each frame in Gemma 4 E2B.
  static const int visionTokensPerFrame = 256;

  static const Set<String> supportedExtensions = {'mp4', 'mov'};
  static const Set<String> supportedMimeTypes = {
    'video/mp4',
    'video/quicktime',
  };

  final VideoPlatformBridge _bridge;

  DefaultVideoProcessingService({VideoPlatformBridge? bridge})
    : _bridge = bridge ?? MethodChannelVideoPlatformBridge();

  /// Validate video input metadata and file constraints before native extraction.
  void validateInput(MediaInput input) {
    final fileName =
        input.originalFileName ?? input.sourcePath.split(RegExp(r'[/\\]')).last;
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    final mime = (input.mimeType ?? '').toLowerCase();

    final hasSupportedExt = supportedExtensions.contains(ext);
    final hasSupportedMime = supportedMimeTypes.contains(mime);

    if (!hasSupportedExt && !hasSupportedMime) {
      throw VideoProcessingException.unsupportedFormat(ext);
    }

    if (input.rawFileSizeBytes <= 0) {
      throw VideoProcessingException.emptyFile();
    }

    if (input.rawFileSizeBytes > maxVideoFileSizeBytes) {
      throw VideoProcessingException.oversizedFile(
        maxVideoFileSizeBytes ~/ (1024 * 1024),
      );
    }

    final file = File(input.sourcePath);
    if (!file.existsSync()) {
      throw VideoProcessingException.inaccessibleFile();
    }
    if (file.lengthSync() <= 0) {
      throw VideoProcessingException.emptyFile();
    }
  }

  @override
  Future<MediaAttachment> processVideo(
    MediaInput input, {
    void Function(VideoProcessingStage stage, String message)? onProgress,
  }) async {
    onProgress?.call(
      VideoProcessingStage.validating,
      'Validating video format and size...',
    );

    validateInput(input);

    onProgress?.call(
      VideoProcessingStage.extractingMetadata,
      'Reading video duration and metadata...',
    );

    onProgress?.call(
      VideoProcessingStage.samplingKeyframes,
      'Extracting representative keyframes...',
    );

    try {
      final rawResult = await _bridge.extractVideoMetadataAndKeyframes(
        videoPath: input.sourcePath,
        maxDurationSeconds: maxVideoDurationSeconds,
        maxFrames: maxKeyframes,
        maxDimensionPx: maxFrameDimensionPx,
      );

      final durationMs = rawResult['durationMs'] as int? ?? 0;
      if (durationMs <= 0) {
        throw VideoProcessingException.corruptedVideo();
      }
      if (durationMs > maxVideoDurationSeconds * 1000) {
        throw VideoProcessingException.durationExceeded(
          (durationMs / 1000).ceil(),
          maxVideoDurationSeconds,
        );
      }

      final rawFrames = rawResult['frames'] as List<dynamic>? ?? const [];
      if (rawFrames.isEmpty) {
        throw VideoProcessingException.extractionFailed();
      }

      final keyframes =
          rawFrames
              .map(
                (item) => VideoKeyframe.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ),
              )
              .where((k) => k.framePath.isNotEmpty)
              .toList()
            ..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));

      if (keyframes.isEmpty) {
        throw VideoProcessingException.extractionFailed();
      }

      final fileName =
          input.originalFileName ??
          input.sourcePath.split(RegExp(r'[/\\]')).last;

      onProgress?.call(
        VideoProcessingStage.completed,
        'Extracted ${keyframes.length} keyframes.',
      );

      return MediaAttachment(
        id: 'vid_${DateTime.now().microsecondsSinceEpoch}',
        type: MediaType.video,
        normalizedPath: keyframes.first.framePath,
        sourceVideoPath: input.sourcePath,
        fileSizeBytes: input.rawFileSizeBytes,
        width: rawResult['width'] as int? ?? keyframes.first.width,
        height: rawResult['height'] as int? ?? keyframes.first.height,
        duration: Duration(milliseconds: durationMs),
        estimatedVisionTokens: keyframes.length * visionTokensPerFrame,
        fileName: fileName,
        videoKeyframes: keyframes,
      );
    } on VideoProcessingException {
      rethrow;
    } on PlatformException catch (e) {
      throw _mapPlatformException(e);
    } catch (e) {
      AppLogger.e('Unexpected video processing error: $e', tag: _tag);
      throw VideoProcessingException.extractionFailed();
    }
  }

  VideoProcessingException _mapPlatformException(PlatformException e) {
    final code = e.code.toUpperCase();
    final msg = e.message ?? '';
    switch (code) {
      case 'EMPTY_FILE':
        return VideoProcessingException.emptyFile();
      case 'INACCESSIBLE_FILE':
        return VideoProcessingException.inaccessibleFile();
      case 'UNSUPPORTED_FORMAT':
        return VideoProcessingException.unsupportedFormat();
      case 'CORRUPTED_VIDEO':
        return VideoProcessingException.corruptedVideo();
      case 'DURATION_EXCEEDED':
        return VideoProcessingException(
          code: VideoErrorCode.durationExceeded,
          userMessage: msg.isNotEmpty
              ? msg
              : 'Video exceeds the $maxVideoDurationSeconds-second duration limit.',
        );
      case 'INSUFFICIENT_STORAGE':
        return VideoProcessingException.insufficientStorage();
      case 'CANCELLED':
        return VideoProcessingException.cancelled();
      default:
        return VideoProcessingException.extractionFailed(
          msg.isNotEmpty ? msg : null,
        );
    }
  }

  @override
  Future<void> cancelProcessing() async {
    try {
      await _bridge.cancelVideoProcessing();
    } catch (e) {
      AppLogger.e('Failed to cancel video processing: $e', tag: _tag);
    }
  }

  @override
  Future<void> disposeVideo(MediaAttachment attachment) async {
    if (attachment.type != MediaType.video) return;

    final framePaths =
        attachment.videoKeyframes?.map((k) => k.framePath).toList() ?? [];
    if (attachment.normalizedPath.isNotEmpty &&
        !framePaths.contains(attachment.normalizedPath)) {
      framePaths.add(attachment.normalizedPath);
    }

    // Delete on Dart side if running in unit tests or non-Android environments,
    // and invoke native cleanup for cache dirs.
    for (final path in framePaths) {
      try {
        final f = File(path);
        if (f.existsSync()) {
          f.deleteSync();
        }
      } catch (_) {}
    }

    try {
      await _bridge.cleanupVideoFrames(
        framePaths: framePaths,
        videoCachePath: attachment.sourceVideoPath,
      );
    } catch (e) {
      AppLogger.i('Native video frame cleanup skipped/failed: $e', tag: _tag);
    }
  }

  @override
  Future<void> disposeSourceVideoCopy(MediaAttachment attachment) async {
    if (attachment.type != MediaType.video ||
        attachment.sourceVideoPath == null) {
      return;
    }
    try {
      await _bridge.cleanupVideoFrames(
        framePaths: const [],
        videoCachePath: attachment.sourceVideoPath,
      );
    } catch (e) {
      AppLogger.i('Native source video cleanup skipped/failed: $e', tag: _tag);
    }
  }

  /// Format duration as MM:SS.
  static String formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 86400);
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  String buildVideoPromptContext({
    required MediaAttachment video,
    required AiMode mode,
  }) {
    final durationStr = formatDuration(video.duration ?? Duration.zero);
    final keyframes = video.videoKeyframes ?? const [];

    final buffer = StringBuffer();
    buffer.writeln('Video duration: $durationStr');
    buffer.writeln();

    for (final frame in keyframes) {
      buffer.writeln('Frame ${frame.index} — ${frame.formattedTimestamp}');
    }
    buffer.writeln();
    buffer.writeln(
      "Analyze these frames in chronological order and answer the user's question. Clearly distinguish visible evidence from assumptions.",
    );
    buffer.writeln('Do not invent events between sampled frames.');

    return buffer.toString().trim();
  }
}

/// Riverpod provider for [VideoProcessingService].
final videoProcessingServiceProvider = Provider<VideoProcessingService>((ref) {
  return DefaultVideoProcessingService();
});
