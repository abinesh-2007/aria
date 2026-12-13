/// Private-storage JSON persistence for per-mode offline TTS voice settings.
///
/// Mirrors [LocalSearchSettingsRepository] with corrupted-file tolerance and
/// safe in-memory fallback for unit tests and non-Android platforms.
library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../logging/app_logger.dart';
import 'tts_interface.dart';

abstract class VoiceSettingsRepository {
  Future<TtsVoiceConfig?> loadConfig(String modeKey);
  Future<void> saveConfig(String modeKey, TtsVoiceConfig config);
}

class LocalVoiceSettingsRepository implements VoiceSettingsRepository {
  static const String _tag = 'VoiceSettingsRepo';
  final Future<String> Function()? _directoryResolver;
  final Map<String, TtsVoiceConfig> _memoryFallback = {};

  LocalVoiceSettingsRepository({Future<String> Function()? directoryResolver})
    : _directoryResolver = directoryResolver;

  Future<File?> _resolveFile(String modeKey) async {
    try {
      final basePath = await (_directoryResolver?.call() ?? _defaultBaseDir());
      if (basePath.isEmpty) return null;
      final safeKey = modeKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final dir = Directory('$basePath/settings');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return File('${dir.path}/voice_settings_$safeKey.json');
    } catch (e) {
      AppLogger.w(
        'Using in-memory fallback for voice settings ($modeKey): $e',
        tag: _tag,
      );
      return null;
    }
  }

  Future<String> _defaultBaseDir() async {
    if (Platform.isAndroid &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      return '/data/user/0/com.aicompanion.app.ai_companion/files';
    }
    return '';
  }

  @override
  Future<TtsVoiceConfig?> loadConfig(String modeKey) async {
    final file = await _resolveFile(modeKey);
    if (file == null) return _memoryFallback[modeKey];

    try {
      if (!await file.exists()) return _memoryFallback[modeKey];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;

      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        AppLogger.w(
          'Corrupted voice settings payload for $modeKey; using defaults.',
          tag: _tag,
        );
        return null;
      }

      final loaded = TtsVoiceConfig.fromMap(decoded);
      _memoryFallback[modeKey] = loaded;
      return loaded;
    } catch (e) {
      AppLogger.w('Failed to read voice settings ($modeKey): $e', tag: _tag);
      return _memoryFallback[modeKey];
    }
  }

  @override
  Future<void> saveConfig(String modeKey, TtsVoiceConfig config) async {
    _memoryFallback[modeKey] = config;
    final file = await _resolveFile(modeKey);
    if (file == null) return;

    try {
      final encoded = jsonEncode(config.toMap());
      await file.writeAsString(encoded, flush: true);
    } catch (e) {
      AppLogger.e(
        'Failed to write voice settings ($modeKey) to disk: $e',
        tag: _tag,
      );
    }
  }
}

final voiceSettingsRepositoryProvider = Provider<VoiceSettingsRepository>((
  ref,
) {
  return LocalVoiceSettingsRepository();
});
