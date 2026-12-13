import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'aria_colors.dart';
import 'aria_theme_preset.dart';

/// Semantic color pair with surface container and accessible foregrounds.
@immutable
class AriaSemanticColor {
  final Color color;
  final Color onColor;
  final Color container;
  final Color onContainer;

  const AriaSemanticColor({
    required this.color,
    required this.onColor,
    required this.container,
    required this.onContainer,
  });

  static AriaSemanticColor lerp(
    AriaSemanticColor a,
    AriaSemanticColor b,
    double t,
  ) {
    return AriaSemanticColor(
      color: Color.lerp(a.color, b.color, t) ?? a.color,
      onColor: Color.lerp(a.onColor, b.onColor, t) ?? a.onColor,
      container: Color.lerp(a.container, b.container, t) ?? a.container,
      onContainer: Color.lerp(a.onContainer, b.onContainer, t) ?? a.onContainer,
    );
  }
}

/// Custom [ThemeExtension] exposing ARIA Living Intelligence semantic surfaces,
/// depth gradients, luminous hairline borders, and 3D ARIA Core material tokens
/// across all 4 crafted themes ([AriaThemePreset]).
@immutable
class AriaThemeTokens extends ThemeExtension<AriaThemeTokens> {
  final AriaThemePreset preset;
  final AriaSemanticColor success;
  final AriaSemanticColor warning;
  final AriaSemanticColor error;
  final AriaSemanticColor info;
  final Color neutral;
  final Color neutralContainer;
  final LinearGradient heroGradient;
  final LinearGradient surfaceGradient;
  final LinearGradient voiceActiveGradient;
  final Color subtleBorder;
  final Color luminousBorder;
  final Color focusGlow;
  final Color glassSurface;
  final Color corePrimary;
  final Color coreSecondary;
  final Color coreGlow;
  final Color coreShadow;
  final double cardElevationShadowOpacity;

  const AriaThemeTokens({
    this.preset = AriaThemePreset.solarForge,
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
    required this.neutral,
    required this.neutralContainer,
    required this.heroGradient,
    required this.surfaceGradient,
    required this.voiceActiveGradient,
    required this.subtleBorder,
    required this.luminousBorder,
    required this.focusGlow,
    required this.glassSurface,
    required this.corePrimary,
    required this.coreSecondary,
    required this.coreGlow,
    required this.coreShadow,
    required this.cardElevationShadowOpacity,
  });

  /// Builds [AriaThemeTokens] directly from an [AriaColorPalette].
  factory AriaThemeTokens.fromPalette(AriaColorPalette palette) {
    return AriaThemeTokens(
      preset: palette.preset,
      success: AriaSemanticColor(
        color: palette.success,
        onColor: palette.onSuccess,
        container: palette.successContainer,
        onContainer: palette.onSuccessContainer,
      ),
      warning: AriaSemanticColor(
        color: palette.warning,
        onColor: palette.onWarning,
        container: palette.warningContainer,
        onContainer: palette.onWarningContainer,
      ),
      error: AriaSemanticColor(
        color: palette.error,
        onColor: palette.onError,
        container: palette.errorContainer,
        onContainer: palette.onErrorContainer,
      ),
      info: AriaSemanticColor(
        color: palette.info,
        onColor: palette.onInfo,
        container: palette.infoContainer,
        onContainer: palette.onInfoContainer,
      ),
      neutral: palette.neutral,
      neutralContainer: palette.neutralContainer,
      heroGradient: palette.heroGradient,
      surfaceGradient: palette.surfaceGradient,
      voiceActiveGradient: palette.voiceActiveGradient,
      subtleBorder: palette.outlineVariant,
      luminousBorder: palette.luminousBorder,
      focusGlow: palette.focusGlow,
      glassSurface: palette.glassSurface,
      corePrimary: palette.corePrimary,
      coreSecondary: palette.coreSecondary,
      coreGlow: palette.coreGlow,
      coreShadow: palette.coreShadow,
      cardElevationShadowOpacity: palette.cardElevationShadowOpacity,
    );
  }

  /// Solar Forge tokens (Primary Default Dark Theme).
  static final AriaThemeTokens solarForge = AriaThemeTokens.fromPalette(
    AriaColors.solarForge,
  );

  /// Abyss Bloom tokens (Deep Ocean Dark Theme).
  static final AriaThemeTokens abyssBloom = AriaThemeTokens.fromPalette(
    AriaColors.abyssBloom,
  );

  /// Porcelain Voltage tokens (Editorial Light Theme).
  static final AriaThemeTokens porcelainVoltage = AriaThemeTokens.fromPalette(
    AriaColors.porcelainVoltage,
  );

  /// Velvet Plasma tokens (Midnight Velvet Dark Theme).
  static final AriaThemeTokens velvetPlasma = AriaThemeTokens.fromPalette(
    AriaColors.velvetPlasma,
  );

  /// Backwards-compatible Light token preset ([porcelainVoltage]).
  static AriaThemeTokens get light => porcelainVoltage;

  /// Backwards-compatible Dark token preset ([solarForge]).
  static AriaThemeTokens get dark => solarForge;

  /// Resolves [AriaThemeTokens] for the requested [AriaThemePreset].
  static AriaThemeTokens forPreset(AriaThemePreset preset) {
    return switch (preset) {
      AriaThemePreset.solarForge => solarForge,
      AriaThemePreset.abyssBloom => abyssBloom,
      AriaThemePreset.porcelainVoltage => porcelainVoltage,
      AriaThemePreset.velvetPlasma => velvetPlasma,
    };
  }

  /// Safely resolves [AriaThemeTokens] from [context], falling back to the
  /// matching brightness preset when a test builds a bare [MaterialApp].
  static AriaThemeTokens of(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<AriaThemeTokens>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark ? dark : light;
  }

  @override
  AriaThemeTokens copyWith({
    AriaThemePreset? preset,
    AriaSemanticColor? success,
    AriaSemanticColor? warning,
    AriaSemanticColor? error,
    AriaSemanticColor? info,
    Color? neutral,
    Color? neutralContainer,
    LinearGradient? heroGradient,
    LinearGradient? surfaceGradient,
    LinearGradient? voiceActiveGradient,
    Color? subtleBorder,
    Color? luminousBorder,
    Color? focusGlow,
    Color? glassSurface,
    Color? corePrimary,
    Color? coreSecondary,
    Color? coreGlow,
    Color? coreShadow,
    double? cardElevationShadowOpacity,
  }) {
    return AriaThemeTokens(
      preset: preset ?? this.preset,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      error: error ?? this.error,
      info: info ?? this.info,
      neutral: neutral ?? this.neutral,
      neutralContainer: neutralContainer ?? this.neutralContainer,
      heroGradient: heroGradient ?? this.heroGradient,
      surfaceGradient: surfaceGradient ?? this.surfaceGradient,
      voiceActiveGradient: voiceActiveGradient ?? this.voiceActiveGradient,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      luminousBorder: luminousBorder ?? this.luminousBorder,
      focusGlow: focusGlow ?? this.focusGlow,
      glassSurface: glassSurface ?? this.glassSurface,
      corePrimary: corePrimary ?? this.corePrimary,
      coreSecondary: coreSecondary ?? this.coreSecondary,
      coreGlow: coreGlow ?? this.coreGlow,
      coreShadow: coreShadow ?? this.coreShadow,
      cardElevationShadowOpacity:
          cardElevationShadowOpacity ?? this.cardElevationShadowOpacity,
    );
  }

  @override
  AriaThemeTokens lerp(covariant ThemeExtension<AriaThemeTokens>? other, double t) {
    if (other is! AriaThemeTokens) return this;
    return AriaThemeTokens(
      preset: t < 0.5 ? preset : other.preset,
      success: AriaSemanticColor.lerp(success, other.success, t),
      warning: AriaSemanticColor.lerp(warning, other.warning, t),
      error: AriaSemanticColor.lerp(error, other.error, t),
      info: AriaSemanticColor.lerp(info, other.info, t),
      neutral: Color.lerp(neutral, other.neutral, t) ?? neutral,
      neutralContainer:
          Color.lerp(neutralContainer, other.neutralContainer, t) ??
              neutralContainer,
      heroGradient:
          LinearGradient.lerp(heroGradient, other.heroGradient, t) ??
              heroGradient,
      surfaceGradient:
          LinearGradient.lerp(surfaceGradient, other.surfaceGradient, t) ??
              surfaceGradient,
      voiceActiveGradient:
          LinearGradient.lerp(
                voiceActiveGradient,
                other.voiceActiveGradient,
                t,
              ) ??
              voiceActiveGradient,
      subtleBorder: Color.lerp(subtleBorder, other.subtleBorder, t) ??
          subtleBorder,
      luminousBorder: Color.lerp(luminousBorder, other.luminousBorder, t) ??
          luminousBorder,
      focusGlow: Color.lerp(focusGlow, other.focusGlow, t) ?? focusGlow,
      glassSurface: Color.lerp(glassSurface, other.glassSurface, t) ??
          glassSurface,
      corePrimary: Color.lerp(corePrimary, other.corePrimary, t) ?? corePrimary,
      coreSecondary:
          Color.lerp(coreSecondary, other.coreSecondary, t) ?? coreSecondary,
      coreGlow: Color.lerp(coreGlow, other.coreGlow, t) ?? coreGlow,
      coreShadow: Color.lerp(coreShadow, other.coreShadow, t) ?? coreShadow,
      cardElevationShadowOpacity:
          lerpDouble(
            cardElevationShadowOpacity,
            other.cardElevationShadowOpacity,
            t,
          ) ??
          cardElevationShadowOpacity,
    );
  }
}

/// Convenience BuildContext accessor for ARIA Living Intelligence design tokens.
extension AriaThemeContextX on BuildContext {
  AriaThemeTokens get ariaTokens => AriaThemeTokens.of(this);
  AriaThemePreset get ariaPreset => AriaThemeTokens.of(this).preset;
  ColorScheme get ariaColors => Theme.of(this).colorScheme;
  TextTheme get ariaText => Theme.of(this).textTheme;
}
