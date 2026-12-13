import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import '../logging/app_logger.dart';
import 'media_models.dart';

/// Contract for image validation, downscaling, compression, and lifecycle management.
abstract class ImageProcessor {
  /// Validate that the file is an accessible, supported image.
  Future<bool> validateImage(String filePath);

  /// Process, orientation-correct, downscale, and compress an image into app cache.
  Future<MediaAttachment> processImage(
    MediaInput input, {
    int maxDimension = 768,
    int quality = 85,
  });

  /// Dispose and safely remove a cached image attachment file.
  Future<void> disposeAttachment(MediaAttachment attachment);

  /// Clear all cached multimodal temporary image files.
  Future<void> clearCache();
}

/// Production implementation of [ImageProcessor] with EXIF normalization and OOM defense.
class DefaultImageProcessor implements ImageProcessor {
  static const String _tag = 'DefaultImageProcessor';
  static const int maxAllowedRawBytes = 25 * 1024 * 1024; // 25 MB max raw input

  final Directory? overrideCacheDir;

  DefaultImageProcessor({this.overrideCacheDir});

  Future<Directory> _getCacheDirectory() async {
    if (overrideCacheDir != null) return overrideCacheDir!;
    final baseCache = await getTemporaryDirectory();
    final mediaCache = Directory('${baseCache.path}/multimodal_images');
    if (!await mediaCache.exists()) {
      await mediaCache.create(recursive: true);
    }
    return mediaCache;
  }

  @override
  Future<bool> validateImage(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return false;
      final size = await file.length();
      if (size == 0 || size > maxAllowedRawBytes) return false;

      final lower = filePath.toLowerCase();
      final hasSupportedExt =
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png') ||
          lower.endsWith('.webp');

      return hasSupportedExt;
    } catch (e) {
      AppLogger.e('Validation error for image $filePath: $e', tag: _tag);
      return false;
    }
  }

  @override
  Future<MediaAttachment> processImage(
    MediaInput input, {
    int maxDimension = 768,
    int quality = 85,
  }) async {
    final file = File(input.sourcePath);
    if (!await file.exists()) {
      throw FileNotFoundException('Image file not found: ${input.sourcePath}');
    }

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException('Image file is empty (0 bytes)');
    }

    // Decode image
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException('Failed to decode image data');
    }

    // 1. Correct EXIF orientation so portrait/landscape is physically upright
    final oriented = img.bakeOrientation(decoded);

    // 2. Downscale if dimensions exceed maxDimension (preserving aspect ratio)
    img.Image processed = oriented;
    final origW = oriented.width;
    final origH = oriented.height;

    if (origW > maxDimension || origH > maxDimension) {
      if (origW >= origH) {
        final targetW = maxDimension;
        final targetH = (origH * (maxDimension / origW)).round();
        processed = img.copyResize(
          oriented,
          width: targetW,
          height: targetH,
          interpolation: img.Interpolation.linear,
        );
      } else {
        final targetH = maxDimension;
        final targetW = (origW * (maxDimension / origH)).round();
        processed = img.copyResize(
          oriented,
          width: targetW,
          height: targetH,
          interpolation: img.Interpolation.linear,
        );
      }
    }

    // 3. Compress to JPEG (quality 85) - also strips sensitive GPS/device EXIF
    final encodedJpg = img.encodeJpg(processed, quality: quality);

    // 4. Save into private cache folder
    final cacheDir = await _getCacheDirectory();
    final attachmentId =
        'img_${DateTime.now().microsecondsSinceEpoch}_${processed.width}x${processed.height}';
    final destinationFile = File('${cacheDir.path}/$attachmentId.jpg');
    await destinationFile.writeAsBytes(encodedJpg, flush: true);

    // 5. Compute estimated vision token budget
    // Standard Gemma 4 E2B PLE token allocation: 256 base + ~32 tokens per 256x256 tile
    final tilesW = (processed.width / 256).ceil();
    final tilesH = (processed.height / 256).ceil();
    final estimatedTokens = 256 + (tilesW * tilesH * 32).clamp(0, 320);

    AppLogger.i(
      'Processed image: ${origW}x$origH -> ${processed.width}x${processed.height}, '
      'bytes: ${bytes.length} -> ${encodedJpg.length}, tokens: $estimatedTokens',
      tag: _tag,
    );

    return MediaAttachment(
      id: attachmentId,
      type: MediaType.image,
      normalizedPath: destinationFile.absolute.path,
      fileSizeBytes: encodedJpg.length,
      width: processed.width,
      height: processed.height,
      estimatedVisionTokens: estimatedTokens,
    );
  }

  @override
  Future<void> disposeAttachment(MediaAttachment attachment) async {
    try {
      final file = File(attachment.normalizedPath);
      if (await file.exists()) {
        await file.delete();
        AppLogger.d('Disposed attachment: ${attachment.id}', tag: _tag);
      }
    } catch (e) {
      AppLogger.w(
        'Failed to delete attachment ${attachment.id}: $e',
        tag: _tag,
      );
    }
  }

  @override
  Future<void> clearCache() async {
    try {
      final cacheDir = await _getCacheDirectory();
      if (await cacheDir.exists()) {
        final entities = cacheDir.listSync();
        for (final entity in entities) {
          if (entity is File) {
            try {
              entity.deleteSync();
            } catch (_) {}
          }
        }
        AppLogger.i('Multimodal image cache cleared', tag: _tag);
      }
    } catch (e) {
      AppLogger.w('Error clearing multimodal image cache: $e', tag: _tag);
    }
  }
}

class FileNotFoundException implements Exception {
  final String message;
  const FileNotFoundException(this.message);
  @override
  String toString() => 'FileNotFoundException: $message';
}

/// Riverpod provider for image processing.
final imageProcessorProvider = Provider<ImageProcessor>((ref) {
  return DefaultImageProcessor();
});
