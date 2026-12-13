import 'dart:async';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../logging/app_logger.dart';
import 'stt_interface.dart';

/// Descriptor for a downloadable or installed offline STT model pack.
class SttModelInfo {
  final String id;
  final String name;
  final String version;
  final String encoderFileName;
  final String decoderFileName;
  final String tokensFileName;
  final String baseUrl;
  final int totalSizeBytes;
  final int requiredRamMb;
  final String license;
  final String description;
  final List<String> supportedLanguages;
  final String? expectedSha256;
  final String pinnedRevision;

  const SttModelInfo({
    required this.id,
    required this.name,
    required this.version,
    required this.encoderFileName,
    required this.decoderFileName,
    required this.tokensFileName,
    required this.baseUrl,
    required this.totalSizeBytes,
    required this.requiredRamMb,
    required this.license,
    required this.description,
    required this.supportedLanguages,
    this.expectedSha256,
    this.pinnedRevision = 'main',
  });

  bool get isGgml => decoderFileName.isEmpty && tokensFileName.isEmpty;

  String get formattedSize {
    final mb = totalSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

/// Catalog of verified offline Whisper model packages compatible with Sherpa-ONNX.
class SttModelCatalog {
  static const String defaultModelId = 'whisper_tiny';

  /// Whisper Tiny Multilingual Int8 (~98 MB): Fast, low RAM, ideal for 8 GB mobile devices.
  static const SttModelInfo whisperTiny = SttModelInfo(
    id: 'whisper_tiny',
    name: 'Whisper Tiny Multilingual (Int8)',
    version: '1.0.0',
    encoderFileName: 'tiny-encoder.int8.onnx',
    decoderFileName: 'tiny-decoder.int8.onnx',
    tokensFileName: 'tiny-tokens.txt',
    baseUrl:
        'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-tiny/resolve/main/',
    totalSizeBytes: 103500000, // ~98.7 MB
    requiredRamMb: 180,
    license: 'MIT (OpenAI Whisper) / Apache 2.0 (Sherpa-ONNX)',
    description:
        'Lightweight, fast edge speech recognition supporting English, Tamil, Hindi, and 90+ languages with low RAM consumption.',
    supportedLanguages: ['en', 'ta', 'hi', 'tanglish'],
  );

  /// Whisper Base Multilingual Int8 (~151 MB): Balanced accuracy and speed.
  static const SttModelInfo whisperBase = SttModelInfo(
    id: 'whisper_base',
    name: 'Whisper Base Multilingual (Int8)',
    version: '1.0.0',
    encoderFileName: 'base-encoder.int8.onnx',
    decoderFileName: 'base-decoder.int8.onnx',
    tokensFileName: 'base-tokens.txt',
    baseUrl:
        'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base/resolve/main/',
    totalSizeBytes: 158300000, // ~151 MB
    requiredRamMb: 350,
    license: 'MIT (OpenAI Whisper) / Apache 2.0 (Sherpa-ONNX)',
    description:
        'High-accuracy multilingual speech recognition with superior handling of regional accents and noisy environments.',
    supportedLanguages: ['en', 'ta', 'hi', 'tanglish'],
  );

  /// Primary GGML Multilingual Model: Whisper Small Q5_1 (~181.3 MB, MIT).
  /// Pinned HuggingFace revision: 5359861c739e955e79d9a303bcbc70fb988958b1
  static const SttModelInfo whisperSmallQ5 = SttModelInfo(
    id: 'whisper_small_q5_1',
    name: 'Whisper Small Multilingual (Q5_1)',
    version: '1.9.6',
    encoderFileName: 'ggml-small-q5_1.bin',
    decoderFileName: '',
    tokensFileName: '',
    baseUrl:
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/',
    totalSizeBytes: 190085487,
    requiredRamMb: 420,
    license: 'MIT (OpenAI Whisper / whisper.cpp v1.9.6)',
    description:
        'Primary offline multilingual GGML speech model supporting English, Tamil, Hindi, Tanglish, and Hinglish.',
    supportedLanguages: ['en', 'ta', 'hi', 'tanglish', 'hinglish'],
    expectedSha256:
        'ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb',
    pinnedRevision: '5359861c739e955e79d9a303bcbc70fb988958b1',
  );

  /// Fallback GGML Multilingual Model: Whisper Base Q5_1 (~56.9 MB, MIT).
  /// Pinned HuggingFace revision: 5359861c739e955e79d9a303bcbc70fb988958b1
  static const SttModelInfo whisperBaseQ5 = SttModelInfo(
    id: 'whisper_base_q5_1',
    name: 'Whisper Base Multilingual (Q5_1)',
    version: '1.9.6',
    encoderFileName: 'ggml-base-q5_1.bin',
    decoderFileName: '',
    tokensFileName: '',
    baseUrl:
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/',
    totalSizeBytes: 59707625,
    requiredRamMb: 220,
    license: 'MIT (OpenAI Whisper / whisper.cpp v1.9.6)',
    description:
        'Lightweight fallback multilingual GGML speech model for low-RAM devices.',
    supportedLanguages: ['en', 'ta', 'hi', 'tanglish', 'hinglish'],
    expectedSha256:
        '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898',
    pinnedRevision: '5359861c739e955e79d9a303bcbc70fb988958b1',
  );

  static const List<SttModelInfo> allModels = [
    whisperSmallQ5,
    whisperBaseQ5,
    whisperTiny,
    whisperBase,
  ];

  static SttModelInfo? getById(String id) {
    for (final m in allModels) {
      if (m.id == id) return m;
    }
    return null;
  }
}

/// Service managing offline STT model directory, installation status, and file verification.
class SttModelManager {
  static const String _tag = 'SttModelManager';
  final String? _customStoragePath;

  SttModelManager({String? customStoragePath})
    : _customStoragePath = customStoragePath;

  /// Returns the base directory where STT models are stored.
  Future<Directory> getModelsDirectory() async {
    if (_customStoragePath != null) {
      final dir = Directory(_customStoragePath);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir;
    }
    // In test environment, bypass path_provider platform channel
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      final testDir = Directory('${Directory.systemTemp.path}/stt_models');
      if (!testDir.existsSync()) {
        testDir.createSync(recursive: true);
      }
      return testDir;
    }
    try {
      final appDir = await getApplicationDocumentsDirectory().timeout(
        const Duration(milliseconds: 500),
      );
      final sttDir = Directory('${appDir.path}/stt_models');
      if (!sttDir.existsSync()) {
        sttDir.createSync(recursive: true);
      }
      return sttDir;
    } catch (_) {
      final fallbackDir = Directory('${Directory.systemTemp.path}/stt_models');
      if (!fallbackDir.existsSync()) {
        fallbackDir.createSync(recursive: true);
      }
      return fallbackDir;
    }
  }

  /// Returns the specific directory for a given model ID, checking both
  /// `app_flutter/stt_models` and Android's native `files/stt_models`.
  Future<Directory> getModelDirectory(String modelId) async {
    final baseDir = await getModelsDirectory();
    final modelDir = Directory('${baseDir.path}/$modelId');
    final info = SttModelCatalog.getById(modelId);
    if (info != null &&
        File('${modelDir.path}/${info.encoderFileName}').existsSync()) {
      return modelDir;
    }

    if (_customStoragePath == null &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        final supportDir = await getApplicationSupportDirectory().timeout(
          const Duration(milliseconds: 500),
        );
        final nativeDir = Directory('${supportDir.path}/stt_models/$modelId');
        if (info != null &&
            File('${nativeDir.path}/${info.encoderFileName}').existsSync()) {
          return nativeDir;
        }
      } catch (_) {}
    }

    if (!modelDir.existsSync()) {
      modelDir.createSync(recursive: true);
    }
    return modelDir;
  }

  /// Checks if all required files (encoder, decoder, tokens) for a model exist and are non-empty.
  Future<bool> isModelDownloaded(String modelId) async {
    final info = SttModelCatalog.getById(modelId);
    if (info == null) return false;

    try {
      final dir = await getModelDirectory(modelId);
      final encoder = File('${dir.path}/${info.encoderFileName}');
      final partial = File('${dir.path}/${info.encoderFileName}.part');
      if (partial.existsSync()) return false;

      if (info.isGgml) {
        if (!encoder.existsSync() || encoder.lengthSync() < 10000000) {
          return false;
        }
        // Verify exact size if pinned and check GGML/GGUF magic header
        if (info.totalSizeBytes > 0 &&
            encoder.lengthSync() != info.totalSizeBytes) {
          return false;
        }
        final raf = encoder.openSync();
        try {
          final magic = raf.readSync(4);
          if (magic.length < 4) return false;
          final header = String.fromCharCodes(magic);
          const validMagics = {'lmgg', 'tjgg', 'fmgg', 'GGUF'};
          if (!validMagics.contains(header)) return false;
        } finally {
          raf.closeSync();
        }
        return true;
      }

      final decoder = File('${dir.path}/${info.decoderFileName}');
      final tokens = File('${dir.path}/${info.tokensFileName}');

      return encoder.existsSync() &&
          encoder.lengthSync() > 1000 &&
          decoder.existsSync() &&
          decoder.lengthSync() > 1000 &&
          tokens.existsSync() &&
          tokens.lengthSync() > 100;
    } catch (e) {
      AppLogger.w(
        'Failed to check STT model status for $modelId: $e',
        tag: _tag,
      );
      return false;
    }
  }

  /// Builds a ready [SttModelConfig] if the model files are present on disk.
  Future<SttModelConfig?> getModelConfig(String modelId) async {
    final info = SttModelCatalog.getById(modelId);
    if (info == null) return null;

    final isReady = await isModelDownloaded(modelId);
    if (!isReady) return null;

    final dir = await getModelDirectory(modelId);
    return SttModelConfig(
      modelId: info.id,
      modelName: info.name,
      encoderPath: '${dir.path}/${info.encoderFileName}',
      decoderPath: info.isGgml ? '' : '${dir.path}/${info.decoderFileName}',
      tokensPath: info.isGgml ? '' : '${dir.path}/${info.tokensFileName}',
      modelType: info.isGgml ? 'whisper_ggml' : 'whisper',
      numThreads: info.isGgml ? 4 : 2,
    );
  }

  /// Deletes all files for a downloaded model to free storage space.
  Future<bool> deleteModel(String modelId) async {
    try {
      final dir = await getModelDirectory(modelId);
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
        AppLogger.i('Deleted STT model directory: ${dir.path}', tag: _tag);
        return true;
      }
      return false;
    } catch (e) {
      AppLogger.e('Failed to delete STT model $modelId: $e', tag: _tag);
      return false;
    }
  }

  /// Downloads the 3 model files sequentially with progress reporting.
  Future<bool> downloadModel(
    String modelId, {
    void Function(double progress, String statusMessage)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final info = SttModelCatalog.getById(modelId);
    if (info == null) {
      throw ArgumentError('Unknown STT model ID: $modelId');
    }

    final dir = await getModelDirectory(modelId);
    final filesToDownload = info.isGgml
        ? [info.encoderFileName]
        : [
            info.tokensFileName,
            info.encoderFileName,
            info.decoderFileName,
          ];

    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);

    try {
      int completedFiles = 0;
      for (final fileName in filesToDownload) {
        if (isCancelled?.call() == true) {
          return false;
        }
        final fileUrl = '${info.baseUrl}$fileName';
        final targetFile = File('${dir.path}/$fileName');
        final tempFile = File('${dir.path}/$fileName.part');

        onProgress?.call(
          completedFiles / filesToDownload.length,
          'Downloading $fileName...',
        );

        final request = await client.getUrl(Uri.parse(fileUrl));
        request.headers.set('User-Agent', 'AICompanion-Flutter/1.0');
        final response = await request.close();

        if (response.statusCode != HttpStatus.ok) {
          throw HttpException(
            'HTTP ${response.statusCode} downloading $fileUrl',
          );
        }

        final sink = tempFile.openWrite();
        await for (final chunk in response) {
          if (isCancelled?.call() == true) {
            await sink.close();
            if (tempFile.existsSync()) tempFile.deleteSync();
            return false;
          }
          sink.add(chunk);
        }
        await sink.flush();
        await sink.close();

        // Atomic move
        if (targetFile.existsSync()) targetFile.deleteSync();
        tempFile.renameSync(targetFile.path);

        completedFiles++;
        onProgress?.call(
          completedFiles / filesToDownload.length,
          'Downloaded $fileName',
        );
      }

      onProgress?.call(1.0, 'Model ${info.name} ready.');
      return true;
    } catch (e) {
      AppLogger.e('Failed to download STT model $modelId: $e', tag: _tag);
      rethrow;
    } finally {
      client.close();
    }
  }
}
