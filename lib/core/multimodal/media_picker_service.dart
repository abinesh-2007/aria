import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../logging/app_logger.dart';
import 'media_models.dart';
import 'video_processing_service.dart';

/// Service responsible for acquiring media from camera, system gallery, or document storage.
class MediaPickerService {
  static const String _tag = 'MediaPickerService';
  static const MethodChannel _documentChannel = MethodChannel(
    'com.aicompanion.app/document_engine',
  );
  static const MethodChannel _videoChannel = MethodChannel(
    'com.aicompanion.app/video_engine',
  );

  final ImagePicker _picker;

  MediaPickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  /// Pick an image from device gallery using system Photo Picker.
  Future<MediaInput?> pickImageFromGallery() async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false, // Prevents reading location EXIF
      );

      if (file == null) return null;

      final ioFile = File(file.path);
      final size = await ioFile.length();

      return MediaInput(
        sourcePath: file.path,
        type: MediaType.image,
        sourceType: MediaSourceType.gallery,
        mimeType: file.mimeType,
        rawFileSizeBytes: size,
        capturedAt: DateTime.now(),
      );
    } catch (e) {
      AppLogger.e('Failed to pick image from gallery: $e', tag: _tag);
      return null;
    }
  }

  /// Capture a new photo from the camera.
  Future<MediaInput?> captureImageWithCamera() async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.camera,
        requestFullMetadata: false,
      );

      if (file == null) return null;

      final ioFile = File(file.path);
      final size = await ioFile.length();

      return MediaInput(
        sourcePath: file.path,
        type: MediaType.image,
        sourceType: MediaSourceType.camera,
        mimeType: file.mimeType,
        rawFileSizeBytes: size,
        capturedAt: DateTime.now(),
      );
    } catch (e) {
      AppLogger.e('Failed to capture photo with camera: $e', tag: _tag);
      return null;
    }
  }

  /// Pick a PDF file using Android Storage Access Framework (SAF).
  Future<MediaInput?> pickPdfDocument() async {
    if (!Platform.isAndroid) {
      AppLogger.i(
        'PDF file picker via SAF is only supported on Android runtime.',
        tag: _tag,
      );
      return null;
    }

    try {
      final res = await _documentChannel.invokeMapMethod<String, dynamic>(
        'pickPdfDocument',
      );

      if (res == null) return null; // Cancelled by user

      final path = res['path'] as String? ?? '';
      final name = res['name'] as String? ?? 'document.pdf';
      final size = res['size'] as int? ?? 0;

      if (path.isEmpty) return null;

      return MediaInput(
        sourcePath: path,
        type: MediaType.documentPdf,
        sourceType: MediaSourceType.fileSystem,
        mimeType: 'application/pdf',
        rawFileSizeBytes: size,
        capturedAt: DateTime.now(),
        originalFileName: name,
      );
    } catch (e) {
      AppLogger.e('Failed to pick PDF document via SAF: $e', tag: _tag);
      return null;
    }
  }

  /// Pick a plain text file (.txt, .md, .csv, .json) using Android SAF.
  Future<MediaInput?> pickTextDocument() async {
    if (!Platform.isAndroid) {
      AppLogger.i(
        'Text file picker via SAF is only supported on Android runtime.',
        tag: _tag,
      );
      return null;
    }

    try {
      final res = await _documentChannel.invokeMapMethod<String, dynamic>(
        'pickTextDocument',
      );

      if (res == null) return null; // Cancelled by user

      final path = res['path'] as String? ?? '';
      final name = res['name'] as String? ?? 'notes.txt';
      final size = res['size'] as int? ?? 0;

      if (path.isEmpty) return null;

      return MediaInput(
        sourcePath: path,
        type: MediaType.documentText,
        sourceType: MediaSourceType.fileSystem,
        mimeType: 'text/plain',
        rawFileSizeBytes: size,
        capturedAt: DateTime.now(),
        originalFileName: name,
      );
    } catch (e) {
      AppLogger.e('Failed to pick text document via SAF: $e', tag: _tag);
      return null;
    }
  }

  /// Pick a video file (MP4 / MOV) using Android Storage Access Framework (SAF).
  Future<MediaInput?> pickVideoFile() async {
    if (!Platform.isAndroid) {
      AppLogger.i(
        'Video file picker via SAF is only supported on Android runtime.',
        tag: _tag,
      );
      return null;
    }

    try {
      final res = await _videoChannel.invokeMapMethod<String, dynamic>(
        'pickVideoFile',
      );

      if (res == null) return null; // Cancelled by user

      final path = res['path'] as String? ?? '';
      final name = res['name'] as String? ?? 'video.mp4';
      final size = res['size'] as int? ?? 0;
      final mime = res['mimeType'] as String? ?? 'video/mp4';

      if (path.isEmpty) return null;

      return MediaInput(
        sourcePath: path,
        type: MediaType.video,
        sourceType: MediaSourceType.fileSystem,
        mimeType: mime,
        rawFileSizeBytes: size,
        capturedAt: DateTime.now(),
        originalFileName: name,
      );
    } on PlatformException catch (e) {
      AppLogger.e(
        'Video picker platform error: ${e.code} - ${e.message}',
        tag: _tag,
      );
      if (e.code == 'EMPTY_FILE') {
        throw VideoProcessingException.emptyFile();
      } else if (e.code == 'INSUFFICIENT_STORAGE') {
        throw VideoProcessingException.insufficientStorage();
      } else if (e.code == 'INACCESSIBLE_FILE') {
        throw VideoProcessingException.inaccessibleFile();
      }
      throw VideoProcessingException.extractionFailed(e.message);
    } catch (e) {
      AppLogger.e('Failed to pick video via SAF: $e', tag: _tag);
      return null;
    }
  }
}

/// Riverpod provider for [MediaPickerService].
final mediaPickerServiceProvider = Provider<MediaPickerService>((ref) {
  return MediaPickerService();
});
