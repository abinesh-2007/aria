import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../logging/app_logger.dart';
import '../domain/search_settings.dart';

/// Contract for loading and persisting SearchMob configuration.
abstract class SearchSettingsRepository {
  Future<SearchSettings> loadSettings();
  Future<void> saveSettings(SearchSettings settings);
  Future<void> resetSettings();
}

/// JSON file-backed repository for SearchMob settings with safe in-memory fallback.
class LocalSearchSettingsRepository implements SearchSettingsRepository {
  final Future<String> Function()? _directoryResolver;
  SearchSettings _memoryFallback = const SearchSettings();

  LocalSearchSettingsRepository({Future<String> Function()? directoryResolver})
    : _directoryResolver = directoryResolver;

  Future<File?> _resolveFile() async {
    try {
      final basePath = await (_directoryResolver?.call() ?? _defaultBaseDir());
      if (basePath.isEmpty) return null;
      final dir = Directory('$basePath/settings');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return File('${dir.path}/search_settings.json');
    } catch (e) {
      AppLogger.w(
        'Using in-memory fallback for search settings: $e',
        tag: 'SearchSettingsRepo',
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
  Future<SearchSettings> loadSettings() async {
    final file = await _resolveFile();
    if (file == null) return _memoryFallback;

    try {
      if (!await file.exists()) return _memoryFallback;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const SearchSettings();

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        AppLogger.w(
          'Corrupted search settings payload; using defaults.',
          tag: 'SearchSettingsRepo',
        );
        return const SearchSettings();
      }

      final loaded = SearchSettings.fromJson(decoded);
      _memoryFallback = loaded;
      return loaded;
    } catch (e) {
      AppLogger.w(
        'Error reading search settings, using in-memory: $e',
        tag: 'SearchSettingsRepo',
      );
      return _memoryFallback;
    }
  }

  @override
  Future<void> saveSettings(SearchSettings settings) async {
    _memoryFallback = settings;
    final file = await _resolveFile();
    if (file == null) return;

    try {
      final encoded = jsonEncode(settings.toJson());
      await file.writeAsString(encoded, flush: true);
    } catch (e) {
      AppLogger.e(
        'Failed to write search settings to disk: $e',
        tag: 'SearchSettingsRepo',
      );
    }
  }

  @override
  Future<void> resetSettings() async {
    _memoryFallback = const SearchSettings();
    final file = await _resolveFile();
    if (file == null) return;

    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      AppLogger.e(
        'Failed to reset search settings file: $e',
        tag: 'SearchSettingsRepo',
      );
    }
  }
}

/// Riverpod provider for SearchSettingsRepository.
final searchSettingsRepositoryProvider = Provider<SearchSettingsRepository>((
  ref,
) {
  return LocalSearchSettingsRepository();
});
