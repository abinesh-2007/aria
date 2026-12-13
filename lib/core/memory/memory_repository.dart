import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../logging/app_logger.dart';
import 'memory_item.dart';
import 'memory_settings.dart';

/// Persisted bundle containing schema version, memory settings, and records.
class MemoryStoreSnapshot {
  final int schemaVersion;
  final MemorySettings settings;
  final List<MemoryItem> items;

  const MemoryStoreSnapshot({
    this.schemaVersion = 1,
    this.settings = const MemorySettings(),
    this.items = const [],
  });
}

/// Persistence contract for local long-term memories and privacy settings.
abstract class MemoryRepository {
  Future<MemoryStoreSnapshot> loadStore();
  Future<void> saveStore(MemoryStoreSnapshot snapshot);
  Future<void> clearAll();
}

/// Private-storage JSON repository with schema migration and corrupted-record tolerance.
class LocalMemoryRepository implements MemoryRepository {
  static const int currentSchemaVersion = 1;

  final Future<String> Function()? _directoryResolver;
  MemoryStoreSnapshot _memoryFallback = const MemoryStoreSnapshot();

  LocalMemoryRepository({Future<String> Function()? directoryResolver})
    : _directoryResolver = directoryResolver;

  Future<File?> _resolveFile() async {
    try {
      final basePath = await (_directoryResolver?.call() ?? _defaultBaseDir());
      if (basePath.isEmpty) return null;
      final dir = Directory('$basePath/memory');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return File('${dir.path}/memory_store.json');
    } catch (e) {
      AppLogger.w(
        'Using in-memory fallback for memory store: $e',
        tag: 'MemoryRepo',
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
  Future<MemoryStoreSnapshot> loadStore() async {
    final file = await _resolveFile();
    if (file == null) return _memoryFallback;

    try {
      if (!await file.exists()) return _memoryFallback;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const MemoryStoreSnapshot();

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        AppLogger.w(
          'Corrupted memory store root; resetting.',
          tag: 'MemoryRepo',
        );
        return const MemoryStoreSnapshot();
      }

      final migrated = _migrateIfNeeded(decoded);
      final settingsMap = migrated['settings'];
      final settings = settingsMap is Map<String, dynamic>
          ? MemorySettings.fromJson(settingsMap)
          : const MemorySettings();

      final rawItems = migrated['items'];
      final items = <MemoryItem>[];
      if (rawItems is List) {
        for (final entry in rawItems) {
          if (entry is Map<String, dynamic>) {
            final parsed = MemoryItem.tryFromJson(entry);
            if (parsed != null) {
              items.add(parsed);
            }
          }
        }
      }

      final snapshot = MemoryStoreSnapshot(
        schemaVersion: currentSchemaVersion,
        settings: settings,
        items: items,
      );
      _memoryFallback = snapshot;
      return snapshot;
    } catch (e) {
      AppLogger.e('Failed to load memory store: $e', tag: 'MemoryRepo');
      return _memoryFallback;
    }
  }

  Map<String, dynamic> _migrateIfNeeded(Map<String, dynamic> raw) {
    final version = raw['schemaVersion'] as int? ?? 0;
    if (version >= currentSchemaVersion) return raw;

    // Safe migration from unversioned / v0 layouts to v1.
    return {
      'schemaVersion': currentSchemaVersion,
      'settings': raw['settings'] ?? const MemorySettings().toJson(),
      'items': raw['items'] ?? const [],
    };
  }

  @override
  Future<void> saveStore(MemoryStoreSnapshot snapshot) async {
    _memoryFallback = snapshot;
    final file = await _resolveFile();
    if (file == null) return;

    try {
      final payload = {
        'schemaVersion': currentSchemaVersion,
        'settings': snapshot.settings.toJson(),
        'items': snapshot.items.map((i) => i.toJson()).toList(),
      };
      await file.writeAsString(jsonEncode(payload));
    } catch (e) {
      AppLogger.e('Failed to save memory store: $e', tag: 'MemoryRepo');
    }
  }

  @override
  Future<void> clearAll() async {
    _memoryFallback = MemoryStoreSnapshot(
      settings: _memoryFallback.settings,
      items: const [],
    );
    await saveStore(_memoryFallback);
  }
}

final memoryRepositoryProvider = Provider<MemoryRepository>((ref) {
  return LocalMemoryRepository();
});
