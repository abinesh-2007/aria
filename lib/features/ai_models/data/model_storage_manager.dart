import 'dart:io';
import '../../../core/logging/app_logger.dart';
import '../../../core/services/ai_runtime_service.dart';

/// Manages local model files, disk storage verification, and cache cleanups.
class ModelStorageManager {
  final AIRuntimeService _runtimeService;

  ModelStorageManager(this._runtimeService);

  Future<String> getModelsDirectory() async {
    return _runtimeService.getModelDirectory();
  }

  Future<bool> modelFileExists(String fileName) async {
    final dirPath = await getModelsDirectory();
    final file = File('$dirPath/$fileName');
    return file.existsSync() && file.lengthSync() > 0;
  }

  Future<String?> getModelFilePath(String fileName) async {
    final dirPath = await getModelsDirectory();
    final file = File('$dirPath/$fileName');
    if (file.existsSync()) {
      return file.path;
    }
    return null;
  }

  Future<bool> deleteModelFile(String fileName) async {
    try {
      final dirPath = await getModelsDirectory();
      final file = File('$dirPath/$fileName');
      if (file.existsSync()) {
        file.deleteSync();
        AppLogger.i(
          'Model file deleted: $fileName',
          tag: 'ModelStorageManager',
        );
        return true;
      }
      return false;
    } catch (e) {
      AppLogger.e('Error deleting model file: $e', tag: 'ModelStorageManager');
      return false;
    }
  }

  Future<Map<String, dynamic>> getStorageBreakdown() async {
    return _runtimeService.getStorageInfo();
  }
}
