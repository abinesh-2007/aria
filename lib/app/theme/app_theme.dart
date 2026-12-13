import 'package:flutter/material.dart';
import '../../core/theme/aria_theme.dart';
import '../../core/theme/aria_theme_preset.dart';

/// Application theme definitions supporting Material 3 and the 4 ARIA Living
/// Intelligence presets.
///
/// Delegates to [AriaTheme] in `lib/core/theme/aria_theme.dart` while
/// preserving the [AppTheme.lightTheme] and [AppTheme.darkTheme] API.
class AppTheme {
  AppTheme._();

  static ThemeData get lightTheme => AriaTheme.lightTheme;

  static ThemeData get darkTheme => AriaTheme.darkTheme;

  static ThemeData forPreset(AriaThemePreset preset) =>
      AriaTheme.forPreset(preset);
}
