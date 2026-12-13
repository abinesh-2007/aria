import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/logging/app_logger.dart';
import '../../core/theme/aria_theme_preset.dart';

/// Provider for managing [ThemeMode] (system, light, dark) with local JSON
/// persistence.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(() {
  return ThemeModeNotifier();
});

/// Provider for managing the active [AriaThemePreset] (Solar Forge, Abyss
/// Bloom, Porcelain Voltage, Velvet Plasma) with local Android JSON
/// persistence.
final ariaThemePresetProvider =
    NotifierProvider<AriaThemePresetNotifier, AriaThemePreset>(() {
      return AriaThemePresetNotifier();
    });

/// Provider remembering the preferred dark [AriaThemePreset] so switching to
/// [ThemeMode.system] or toggling between light and dark always restores the
/// user's chosen dark preset ([AriaThemePreset.solarForge] by default).
final ariaDarkThemePresetProvider =
    NotifierProvider<AriaDarkThemePresetNotifier, AriaThemePreset>(() {
      return AriaDarkThemePresetNotifier();
    });

class AriaDarkThemePresetNotifier extends Notifier<AriaThemePreset> {
  @override
  AriaThemePreset build() => AriaThemePreset.solarForge;

  void setDarkPreset(AriaThemePreset preset) {
    if (!preset.isDark) return;
    if (state != preset) {
      state = preset;
    }
  }
}

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const String _tag = 'ThemeMode';
  bool _hasLoadedFromDisk = false;

  @override
  ThemeMode build() {
    if (!_hasLoadedFromDisk) {
      _hasLoadedFromDisk = true;
      unawaited(_loadPersistedThemeMode());
    }
    return ThemeMode.dark;
  }

  void setThemeMode(ThemeMode mode, {bool syncPreset = true}) {
    state = mode;
    unawaited(_persistThemeMode(mode));
    if (syncPreset) {
      ref.read(ariaThemePresetProvider.notifier).syncFromThemeMode(mode);
    }
  }

  void toggleTheme() {
    final next = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    setThemeMode(next);
  }

  File? _resolveStorageFile() {
    try {
      if (!Platform.isAndroid ||
          Platform.environment.containsKey('FLUTTER_TEST')) {
        return null;
      }
      final dir = Directory(
        '/data/user/0/com.aicompanion.app.ai_companion/files/settings',
      );
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return File('${dir.path}/theme_mode.json');
    } catch (e) {
      AppLogger.w('Theme persistence unavailable: $e', tag: _tag);
      return null;
    }
  }

  Future<void> _loadPersistedThemeMode() async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && ref.mounted) {
        final modeName = decoded['themeMode'] as String?;
        final parsed = _parseThemeMode(modeName);
        if (parsed != null && parsed != state) {
          state = parsed;
        }
      }
    } catch (e) {
      AppLogger.w('Failed to load saved theme mode: $e', tag: _tag);
    }
  }

  Future<void> _persistThemeMode(ThemeMode mode) async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      await file.writeAsString(jsonEncode({'themeMode': mode.name}));
    } catch (e) {
      AppLogger.w('Failed to persist theme mode: $e', tag: _tag);
    }
  }

  static ThemeMode? _parseThemeMode(String? raw) {
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => null,
    };
  }
}

class AriaThemePresetNotifier extends Notifier<AriaThemePreset> {
  static const String _tag = 'AriaThemePreset';
  bool _hasLoadedFromDisk = false;

  @override
  AriaThemePreset build() {
    if (!_hasLoadedFromDisk) {
      _hasLoadedFromDisk = true;
      unawaited(_loadPersistedPreset());
    }
    return AriaThemePreset.solarForge;
  }

  /// Active dark preset used for `darkTheme` in [MaterialApp] (including under
  /// [ThemeMode.system]).
  AriaThemePreset get activeDarkPreset =>
      state.isDark ? state : ref.read(ariaDarkThemePresetProvider);

  /// Selects one of the 4 ARIA Living Intelligence theme presets.
  ///
  /// When [syncThemeMode] is `true` (default):
  /// - Selecting [AriaThemePreset.porcelainVoltage] switches `themeMode` to
  ///   [ThemeMode.light].
  /// - Selecting any dark preset ([AriaThemePreset.solarForge],
  ///   [AriaThemePreset.abyssBloom], [AriaThemePreset.velvetPlasma]) switches
  ///   `themeMode` to [ThemeMode.dark] and records it as the preferred dark
  ///   preset for [ThemeMode.system].
  void setPreset(AriaThemePreset preset, {bool syncThemeMode = true}) {
    state = preset;
    if (preset.isDark) {
      ref.read(ariaDarkThemePresetProvider.notifier).setDarkPreset(preset);
    }
    if (syncThemeMode) {
      final targetMode = preset.isLight ? ThemeMode.light : ThemeMode.dark;
      ref
          .read(themeModeProvider.notifier)
          .setThemeMode(targetMode, syncPreset: false);
    }
    unawaited(_persistPreset(preset, activeDarkPreset));
  }

  /// Updates the preferred dark preset while preserving [ThemeMode.system].
  void setDarkPresetForSystem(AriaThemePreset preset) {
    if (!preset.isDark) return;
    ref.read(ariaDarkThemePresetProvider.notifier).setDarkPreset(preset);
    if (state.isDark || ref.read(themeModeProvider) == ThemeMode.system) {
      state = preset;
    }
    unawaited(_persistPreset(state, preset));
  }

  /// Synchronizes preset polarity when the user toggles [ThemeMode] directly.
  void syncFromThemeMode(ThemeMode mode) {
    if (mode == ThemeMode.light) {
      if (!state.isLight) {
        final preservedDark = activeDarkPreset;
        state = AriaThemePreset.porcelainVoltage;
        unawaited(_persistPreset(state, preservedDark));
      }
    } else if (mode == ThemeMode.dark) {
      if (state.isLight) {
        final restoredDark = ref.read(ariaDarkThemePresetProvider);
        state = restoredDark;
        unawaited(_persistPreset(state, restoredDark));
      }
    }
  }

  File? _resolveStorageFile() {
    try {
      if (!Platform.isAndroid ||
          Platform.environment.containsKey('FLUTTER_TEST')) {
        return null;
      }
      final dir = Directory(
        '/data/user/0/com.aicompanion.app.ai_companion/files/settings',
      );
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return File('${dir.path}/theme_preset.json');
    } catch (e) {
      AppLogger.w('Theme preset persistence unavailable: $e', tag: _tag);
      return null;
    }
  }

  Future<void> _loadPersistedPreset() async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && ref.mounted) {
        final presetId = decoded['preset'] as String?;
        final lastDarkId = decoded['lastDarkPreset'] as String?;
        final parsedPreset = AriaThemePreset.tryFromId(presetId);
        final parsedLastDark = AriaThemePreset.tryFromId(lastDarkId);

        if (parsedLastDark != null && parsedLastDark.isDark) {
          ref
              .read(ariaDarkThemePresetProvider.notifier)
              .setDarkPreset(parsedLastDark);
        } else if (parsedPreset != null && parsedPreset.isDark) {
          ref
              .read(ariaDarkThemePresetProvider.notifier)
              .setDarkPreset(parsedPreset);
        }

        if (parsedPreset != null && parsedPreset != state) {
          state = parsedPreset;
        }
      }
    } catch (e) {
      AppLogger.w('Failed to load saved theme preset: $e', tag: _tag);
    }
  }

  Future<void> _persistPreset(
    AriaThemePreset preset,
    AriaThemePreset lastDarkPreset,
  ) async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      await file.writeAsString(
        jsonEncode({
          'preset': preset.id,
          'lastDarkPreset': lastDarkPreset.id,
        }),
      );
    } catch (e) {
      AppLogger.w('Failed to persist theme preset: $e', tag: _tag);
    }
  }
}
