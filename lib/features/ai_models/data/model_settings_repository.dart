import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/logging/app_logger.dart';

/// User-configurable settings for on-device AI model lifecycle.
class ModelSettings {
  /// Whether ARIA should automatically load the installed model into RAM on startup/resume.
  final bool autoLoadOnStartup;

  const ModelSettings({this.autoLoadOnStartup = true});

  ModelSettings copyWith({bool? autoLoadOnStartup}) {
    return ModelSettings(
      autoLoadOnStartup: autoLoadOnStartup ?? this.autoLoadOnStartup,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoLoadOnStartup': autoLoadOnStartup,
      };

  factory ModelSettings.fromJson(Map<String, dynamic> json) {
    return ModelSettings(
      autoLoadOnStartup: json['autoLoadOnStartup'] as bool? ?? true,
    );
  }
}

/// Contract for persisting [ModelSettings].
abstract class ModelSettingsRepository {
  Future<ModelSettings> loadSettings();
  Future<void> saveSettings(ModelSettings settings);
}

/// JSON file-backed repository for [ModelSettings] with safe in-memory fallback.
class LocalModelSettingsRepository implements ModelSettingsRepository {
  final Future<String> Function()? _directoryResolver;
  ModelSettings _memoryFallback = const ModelSettings();

  LocalModelSettingsRepository({Future<String> Function()? directoryResolver})
    : _directoryResolver = directoryResolver;

  Future<File?> _resolveFile() async {
    try {
      final basePath = await (_directoryResolver?.call() ?? _defaultBaseDir());
      if (basePath.isEmpty) return null;
      final dir = Directory('$basePath/settings');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return File('${dir.path}/model_settings.json');
    } catch (e) {
      AppLogger.w(
        'Using in-memory fallback for model settings: $e',
        tag: 'ModelSettingsRepo',
      );
      return null;
    }
  }

  Future<String> _defaultBaseDir() async {
    if (Platform.isAndroid) {
      return '/data/user/0/com.aicompanion.app.ai_companion/files';
    }
    return '';
  }

  @override
  Future<ModelSettings> loadSettings() async {
    final file = await _resolveFile();
    if (file == null) return _memoryFallback;

    try {
      if (!await file.exists()) return _memoryFallback;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const ModelSettings();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const ModelSettings();
      final parsed = ModelSettings.fromJson(decoded);
      _memoryFallback = parsed;
      return parsed;
    } catch (e) {
      AppLogger.w('Failed reading model settings: $e', tag: 'ModelSettingsRepo');
      return _memoryFallback;
    }
  }

  @override
  Future<void> saveSettings(ModelSettings settings) async {
    _memoryFallback = settings;
    final file = await _resolveFile();
    if (file == null) return;

    try {
      await file.writeAsString(jsonEncode(settings.toJson()));
    } catch (e) {
      AppLogger.w('Failed saving model settings: $e', tag: 'ModelSettingsRepo');
    }
  }
}

final modelSettingsRepositoryProvider = Provider<ModelSettingsRepository>((
  ref,
) {
  return LocalModelSettingsRepository();
});
