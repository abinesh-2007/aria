import 'dart:convert';
import 'dart:io';

import '../../../core/logging/app_logger.dart';
import '../domain/nav_models.dart';

/// Persists configurable navigation map, routing, and geocoding endpoints without
/// embedding private API keys or storing user location/destination history.
abstract class NavigationSettingsRepository {
  Future<NavigationProviderSettings> loadSettings();
  Future<void> saveSettings(NavigationProviderSettings settings);
  Future<NavRoute?> loadCachedActiveRoute();
  Future<void> saveCachedActiveRoute(NavRoute? route);
}

class LocalNavigationSettingsRepository implements NavigationSettingsRepository {
  final Future<String> Function()? _directoryResolver;
  NavigationProviderSettings _memorySettings = const NavigationProviderSettings();
  NavRoute? _memoryCachedRoute;

  LocalNavigationSettingsRepository({
    Future<String> Function()? directoryResolver,
  }) : _directoryResolver = directoryResolver;

  Future<Directory?> _resolveDir() async {
    try {
      final basePath = await (_directoryResolver?.call() ?? _defaultBaseDir());
      if (basePath.isEmpty) return null;
      final dir = Directory('$basePath/navigation');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (e) {
      AppLogger.w('Navigation settings memory fallback: $e', tag: 'NavConfig');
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
  Future<NavigationProviderSettings> loadSettings() async {
    final dir = await _resolveDir();
    if (dir == null) return _memorySettings;
    final file = File('${dir.path}/provider_settings.json');
    try {
      if (!await file.exists()) return _memorySettings;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return _memorySettings;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return _memorySettings;
      _memorySettings = NavigationProviderSettings.fromJson(decoded);
      return _memorySettings;
    } catch (e) {
      AppLogger.w('Failed reading navigation settings: $e', tag: 'NavConfig');
      return _memorySettings;
    }
  }

  @override
  Future<void> saveSettings(NavigationProviderSettings settings) async {
    _memorySettings = settings;
    final dir = await _resolveDir();
    if (dir == null) return;
    final file = File('${dir.path}/provider_settings.json');
    try {
      await file.writeAsString(jsonEncode(settings.toJson()));
    } catch (e) {
      AppLogger.w('Failed saving navigation settings: $e', tag: 'NavConfig');
    }
  }

  @override
  Future<NavRoute?> loadCachedActiveRoute() async {
    final dir = await _resolveDir();
    if (dir == null) return _memoryCachedRoute;
    final file = File('${dir.path}/active_route_cache.json');
    try {
      if (!await file.exists()) return _memoryCachedRoute;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      _memoryCachedRoute = NavRoute.fromMap(decoded);
      return _memoryCachedRoute;
    } catch (e) {
      AppLogger.w('Failed reading cached active route: $e', tag: 'NavConfig');
      return _memoryCachedRoute;
    }
  }

  @override
  Future<void> saveCachedActiveRoute(NavRoute? route) async {
    _memoryCachedRoute = route;
    final dir = await _resolveDir();
    if (dir == null) return;
    final file = File('${dir.path}/active_route_cache.json');
    try {
      if (route == null) {
        if (await file.exists()) await file.delete();
      } else {
        await file.writeAsString(route.toJsonString());
      }
    } catch (e) {
      AppLogger.w('Failed saving cached active route: $e', tag: 'NavConfig');
    }
  }
}
