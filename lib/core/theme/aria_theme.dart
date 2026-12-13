import 'package:flutter/material.dart';
import 'aria_colors.dart';
import 'aria_layout.dart';
import 'aria_theme_extensions.dart';
import 'aria_theme_preset.dart';
import 'aria_typography.dart';

/// Complete Material 3 [ThemeData] definitions for **ARIA — LIVING INTELLIGENCE**.
///
/// Builds all 4 signature theme presets ([AriaThemePreset.solarForge],
/// [AriaThemePreset.abyssBloom], [AriaThemePreset.porcelainVoltage],
/// [AriaThemePreset.velvetPlasma]) while keeping [lightTheme] and [darkTheme]
/// intact for backwards compatibility.
class AriaTheme {
  AriaTheme._();

  static final ThemeData _solarForgeTheme = _buildFromPalette(
    AriaColors.solarForge,
  );
  static final ThemeData _abyssBloomTheme = _buildFromPalette(
    AriaColors.abyssBloom,
  );
  static final ThemeData _porcelainVoltageTheme = _buildFromPalette(
    AriaColors.porcelainVoltage,
  );
  static final ThemeData _velvetPlasmaTheme = _buildFromPalette(
    AriaColors.velvetPlasma,
  );

  /// Solar Forge (Primary Default Dark Theme).
  static ThemeData get solarForge => _solarForgeTheme;

  /// Abyss Bloom (Deep Oceanic Dark Theme).
  static ThemeData get abyssBloom => _abyssBloomTheme;

  /// Porcelain Voltage (Editorial Light Theme).
  static ThemeData get porcelainVoltage => _porcelainVoltageTheme;

  /// Velvet Plasma (Midnight Velvet Dark Theme).
  static ThemeData get velvetPlasma => _velvetPlasmaTheme;

  /// Resolves the complete Material 3 [ThemeData] for [preset].
  static ThemeData forPreset(AriaThemePreset preset) {
    return switch (preset) {
      AriaThemePreset.solarForge => _solarForgeTheme,
      AriaThemePreset.abyssBloom => _abyssBloomTheme,
      AriaThemePreset.porcelainVoltage => _porcelainVoltageTheme,
      AriaThemePreset.velvetPlasma => _velvetPlasmaTheme,
    };
  }

  /// Default editorial light theme ([AriaThemePreset.porcelainVoltage]).
  static ThemeData get lightTheme => _porcelainVoltageTheme;

  /// Primary default dark theme ([AriaThemePreset.solarForge]).
  static ThemeData get darkTheme => _solarForgeTheme;

  static ThemeData _buildFromPalette(AriaColorPalette palette) {
    return _buildTheme(
      brightness: palette.brightness,
      colorScheme: palette.toColorScheme(),
      scaffoldBackground: palette.background,
      tokens: AriaThemeTokens.forPreset(palette.preset),
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required Color scaffoldBackground,
    required AriaThemeTokens tokens,
  }) {
    final textTheme = AriaTypography.buildTextTheme(
      onSurface: colorScheme.onSurface,
      onSurfaceVariant: colorScheme.onSurfaceVariant,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      fontFamily: null, // Uses system font with full Tamil/Hindi Noto fallback
      textTheme: textTheme,
      extensions: [tokens],
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        surfaceTintColor: Colors.transparent,
        backgroundColor: scaffoldBackground,
        foregroundColor: colorScheme.onSurface,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(color: colorScheme.onSurface, size: 22),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AriaRadius.card,
          side: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(64, AriaSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: AriaRadius.button),
          textStyle: textTheme.labelLarge,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(64, AriaSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: AriaRadius.button),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, AriaSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: AriaRadius.button),
          side: BorderSide(color: tokens.luminousBorder, width: 1),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, AriaSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: AriaRadius.button),
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(
            AriaSpacing.minTouchTarget,
            AriaSpacing.minTouchTarget,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: brightness == Brightness.dark
            ? colorScheme.surfaceContainerLow
            : colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
        ),
        labelStyle: textTheme.bodyMedium?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
        border: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: colorScheme.error, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AriaRadius.input,
          borderSide: BorderSide(color: colorScheme.error, width: 1.6),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colorScheme.onPrimary;
          }
          return colorScheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colorScheme.primary;
          }
          return colorScheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return tokens.luminousBorder;
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        selectedColor: colorScheme.primaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AriaRadius.sm),
        ),
        side: BorderSide(color: tokens.luminousBorder, width: 1),
        labelStyle: textTheme.labelMedium?.copyWith(
          color: colorScheme.onSurface,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: AriaRadius.dialog,
          side: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: colorScheme.outline,
        shape: const RoundedRectangleBorder(borderRadius: AriaRadius.sheet),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colorScheme.primaryContainer,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return textTheme.labelMedium?.copyWith(
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: isSelected
                ? colorScheme.onPrimaryContainer
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        minVerticalPadding: 10,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        titleTextStyle: textTheme.bodyLarge?.copyWith(
          fontWeight: FontWeight.w500,
        ),
        subtitleTextStyle: textTheme.bodySmall,
        iconColor: colorScheme.onSurfaceVariant,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: brightness == Brightness.dark
            ? colorScheme.surfaceContainerHighest
            : colorScheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: brightness == Brightness.dark
              ? colorScheme.onSurface
              : colorScheme.onInverseSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: AriaRadius.button,
          side: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: brightness == Brightness.dark
              ? colorScheme.surfaceContainerHighest
              : colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(AriaRadius.sm),
          border: Border.all(color: tokens.luminousBorder, width: 1),
        ),
        textStyle: textTheme.bodySmall?.copyWith(
          color: brightness == Brightness.dark
              ? colorScheme.onSurface
              : colorScheme.onInverseSurface,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorScheme.primary,
        linearTrackColor: colorScheme.surfaceContainerHighest,
        circularTrackColor: colorScheme.surfaceContainerHighest,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStateProperty.all(
            const Size(48, AriaSpacing.minTouchTarget),
          ),
          side: WidgetStateProperty.all(
            BorderSide(color: tokens.luminousBorder, width: 1),
          ),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: AriaRadius.button),
          ),
        ),
      ),
    );
  }
}
