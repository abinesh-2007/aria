import 'package:flutter/material.dart';
import 'aria_theme_preset.dart';

/// Complete, WCAG AA verified color specification for one ARIA Living
/// Intelligence theme preset.
@immutable
class AriaColorPalette {
  final AriaThemePreset preset;
  final Brightness brightness;

  // Primary accent
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;

  // Secondary accent
  final Color secondary;
  final Color onSecondary;
  final Color secondaryContainer;
  final Color onSecondaryContainer;

  // Tertiary accent
  final Color tertiary;
  final Color onTertiary;
  final Color tertiaryContainer;
  final Color onTertiaryContainer;

  // Surface elevation hierarchy
  final Color background;
  final Color surfaceLowest;
  final Color surfaceLow;
  final Color surface;
  final Color surfaceHigh;
  final Color surfaceHighest;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color outline;
  final Color outlineVariant;
  final Color luminousBorder;
  final Color scrim;
  final Color inverseSurface;
  final Color onInverseSurface;
  final Color inversePrimary;

  // Semantic status pairs (WCAG AA compliant)
  final Color success;
  final Color onSuccess;
  final Color successContainer;
  final Color onSuccessContainer;

  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;

  final Color error;
  final Color onError;
  final Color errorContainer;
  final Color onErrorContainer;

  final Color info;
  final Color onInfo;
  final Color infoContainer;
  final Color onInfoContainer;

  final Color neutral;
  final Color neutralContainer;

  // ARIA Core & Living Intelligence luminous tokens
  final Color corePrimary;
  final Color coreSecondary;
  final Color coreGlow;
  final Color coreShadow;
  final Color focusGlow;
  final Color glassSurface;

  // Depth & atmosphere gradients
  final LinearGradient heroGradient;
  final LinearGradient surfaceGradient;
  final LinearGradient voiceActiveGradient;
  final double cardElevationShadowOpacity;

  const AriaColorPalette({
    required this.preset,
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.tertiary,
    required this.onTertiary,
    required this.tertiaryContainer,
    required this.onTertiaryContainer,
    required this.background,
    required this.surfaceLowest,
    required this.surfaceLow,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceHighest,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outline,
    required this.outlineVariant,
    required this.luminousBorder,
    required this.scrim,
    required this.inverseSurface,
    required this.onInverseSurface,
    required this.inversePrimary,
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.error,
    required this.onError,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.info,
    required this.onInfo,
    required this.infoContainer,
    required this.onInfoContainer,
    required this.neutral,
    required this.neutralContainer,
    required this.corePrimary,
    required this.coreSecondary,
    required this.coreGlow,
    required this.coreShadow,
    required this.focusGlow,
    required this.glassSurface,
    required this.heroGradient,
    required this.surfaceGradient,
    required this.voiceActiveGradient,
    required this.cardElevationShadowOpacity,
  });

  /// Builds the Material 3 [ColorScheme] corresponding to this palette.
  ColorScheme toColorScheme() {
    return ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: primaryContainer,
      onPrimaryContainer: onPrimaryContainer,
      secondary: secondary,
      onSecondary: onSecondary,
      secondaryContainer: secondaryContainer,
      onSecondaryContainer: onSecondaryContainer,
      tertiary: tertiary,
      onTertiary: onTertiary,
      tertiaryContainer: tertiaryContainer,
      onTertiaryContainer: onTertiaryContainer,
      error: error,
      onError: onError,
      errorContainer: errorContainer,
      onErrorContainer: onErrorContainer,
      surface: surface,
      onSurface: onSurface,
      surfaceContainerLowest: surfaceLowest,
      surfaceContainerLow: surfaceLow,
      surfaceContainer: surface,
      surfaceContainerHigh: surfaceHigh,
      surfaceContainerHighest: surfaceHighest,
      onSurfaceVariant: onSurfaceVariant,
      outline: outline,
      outlineVariant: outlineVariant,
      scrim: scrim,
      inverseSurface: inverseSurface,
      onInverseSurface: onInverseSurface,
      inversePrimary: inversePrimary,
    );
  }
}

/// Core color palettes and design tokens for **ARIA — LIVING INTELLIGENCE**.
///
/// Houses all 4 signature theme palettes ([solarForge], [abyssBloom],
/// [porcelainVoltage], [velvetPlasma]) with mathematically verified WCAG AA
/// contrast pairs (>= 4.5:1 text) while keeping all legacy `AriaColors.*Light`
/// and `AriaColors.*Dark` constants intact for backwards compatibility.
class AriaColors {
  AriaColors._();

  // ===========================================================================
  // 1. SOLAR FORGE (Primary Default Dark Theme)
  //    Obsidian darkness, molten-orange highlights, restrained electric-lime.
  // ===========================================================================
  static const AriaColorPalette solarForge = AriaColorPalette(
    preset: AriaThemePreset.solarForge,
    brightness: Brightness.dark,
    primary: Color(0xFFFF7145),
    onPrimary: Color(0xFF1A0802),
    primaryContainer: Color(0xFF3B1B11),
    onPrimaryContainer: Color(0xFFFFD6C8),
    secondary: Color(0xFFC9F66C),
    onSecondary: Color(0xFF152004),
    secondaryContainer: Color(0xFF233010),
    onSecondaryContainer: Color(0xFFE4FCAA),
    tertiary: Color(0xFFFFB35C),
    onTertiary: Color(0xFF241200),
    tertiaryContainer: Color(0xFF3A240D),
    onTertiaryContainer: Color(0xFFFFE0B8),
    background: Color(0xFF0B0E13),
    surfaceLowest: Color(0xFF080A0E),
    surfaceLow: Color(0xFF11151D),
    surface: Color(0xFF171B24),
    surfaceHigh: Color(0xFF1F2532),
    surfaceHighest: Color(0xFF282F3F),
    onSurface: Color(0xFFF5F2E9),
    onSurfaceVariant: Color(0xFFAAB0B9),
    outline: Color(0xFF3E4658),
    outlineVariant: Color(0xFF252C3A),
    luminousBorder: Color(0xFF333B4D),
    scrim: Color(0xA604060A),
    inverseSurface: Color(0xFFF5F2E9),
    onInverseSurface: Color(0xFF141821),
    inversePrimary: Color(0xFFC7421A),
    success: Color(0xFF5BE59B),
    onSuccess: Color(0xFF042415),
    successContainer: Color(0xFF0E2C1E),
    onSuccessContainer: Color(0xFFC4F9DC),
    warning: Color(0xFFFFC257),
    onWarning: Color(0xFF261600),
    warningContainer: Color(0xFF33230B),
    onWarningContainer: Color(0xFFFFE6B5),
    error: Color(0xFFFF7575),
    onError: Color(0xFF2D0505),
    errorContainer: Color(0xFF3B1417),
    onErrorContainer: Color(0xFFFFD4D4),
    info: Color(0xFF6CC8FF),
    onInfo: Color(0xFF031D30),
    infoContainer: Color(0xFF0E2538),
    onInfoContainer: Color(0xFFCFEFFF),
    neutral: Color(0xFF8C95A3),
    neutralContainer: Color(0xFF1C212C),
    corePrimary: Color(0xFFFF7145),
    coreSecondary: Color(0xFFC9F66C),
    coreGlow: Color(0xFFFF8E5E),
    coreShadow: Color(0xFF05070B),
    focusGlow: Color(0xFFFF7145),
    glassSurface: Color(0xCC171B24),
    heroGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF241718), Color(0xFF171B24), Color(0xFF0E1219)],
    ),
    surfaceGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF1C212D), Color(0xFF141821)],
    ),
    voiceActiveGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFFF7145), Color(0xFFFF9A5A)],
    ),
    cardElevationShadowOpacity: 0.32,
  );

  // ===========================================================================
  // 2. ABYSS BLOOM (Deep Oceanic Dark Theme)
  //    Deep ocean slate, bioluminescent mint, warm champagne highlights.
  // ===========================================================================
  static const AriaColorPalette abyssBloom = AriaColorPalette(
    preset: AriaThemePreset.abyssBloom,
    brightness: Brightness.dark,
    primary: Color(0xFF55E9C7),
    onPrimary: Color(0xFF02221B),
    primaryContainer: Color(0xFF0E3B35),
    onPrimaryContainer: Color(0xFFC7FBF0),
    secondary: Color(0xFFFFB979),
    onSecondary: Color(0xFF2B1500),
    secondaryContainer: Color(0xFF3B2816),
    onSecondaryContainer: Color(0xFFFFE2C6),
    tertiary: Color(0xFF7AD6FF),
    onTertiary: Color(0xFF02202E),
    tertiaryContainer: Color(0xFF0E3547),
    onTertiaryContainer: Color(0xFFD2F1FF),
    background: Color(0xFF061C1D),
    surfaceLowest: Color(0xFF041415),
    surfaceLow: Color(0xFF092224),
    surface: Color(0xFF0C282A),
    surfaceHigh: Color(0xFF133437),
    surfaceHighest: Color(0xFF1B4246),
    onSurface: Color(0xFFF2F7F4),
    onSurfaceVariant: Color(0xFF9EB7B5),
    outline: Color(0xFF325E62),
    outlineVariant: Color(0xFF1A3A3D),
    luminousBorder: Color(0xFF245054),
    scrim: Color(0xA6020B0C),
    inverseSurface: Color(0xFFF2F7F4),
    onInverseSurface: Color(0xFF082022),
    inversePrimary: Color(0xFF0B7D66),
    success: Color(0xFF55E9C7),
    onSuccess: Color(0xFF02221B),
    successContainer: Color(0xFF0D3831),
    onSuccessContainer: Color(0xFFC8FBF0),
    warning: Color(0xFFFFB979),
    onWarning: Color(0xFF2B1500),
    warningContainer: Color(0xFF3A2715),
    onWarningContainer: Color(0xFFFFE3C7),
    error: Color(0xFFFF8585),
    onError: Color(0xFF2E0608),
    errorContainer: Color(0xFF3E171D),
    onErrorContainer: Color(0xFFFFD8D8),
    info: Color(0xFF6CD4FF),
    onInfo: Color(0xFF031F2E),
    infoContainer: Color(0xFF0E3245),
    onInfoContainer: Color(0xFFD1F0FF),
    neutral: Color(0xFF86A6A4),
    neutralContainer: Color(0xFF112F32),
    corePrimary: Color(0xFF55E9C7),
    coreSecondary: Color(0xFFFFB979),
    coreGlow: Color(0xFF7DF5D9),
    coreShadow: Color(0xFF031011),
    focusGlow: Color(0xFF55E9C7),
    glassSurface: Color(0xCC0C282A),
    heroGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF0F3537), Color(0xFF0C282A), Color(0xFF071E20)],
    ),
    surfaceGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF113134), Color(0xFF0A2325)],
    ),
    voiceActiveGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF55E9C7), Color(0xFF38C9B5)],
    ),
    cardElevationShadowOpacity: 0.30,
  );

  // ===========================================================================
  // 3. PORCELAIN VOLTAGE (Editorial Light Theme)
  //    Warm porcelain paper, electric cobalt clarity, editorial coral accents.
  // ===========================================================================
  static const AriaColorPalette porcelainVoltage = AriaColorPalette(
    preset: AriaThemePreset.porcelainVoltage,
    brightness: Brightness.light,
    primary: Color(0xFF2F55E7),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFDFE6FF),
    onPrimaryContainer: Color(0xFF12246B),
    secondary: Color(0xFFFC765D),
    onSecondary: Color(0xFF240B06),
    secondaryContainer: Color(0xFFFFE2DC),
    onSecondaryContainer: Color(0xFF6B1D11),
    tertiary: Color(0xFF0D7A5F),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFD2F4EA),
    onTertiaryContainer: Color(0xFF053B2E),
    background: Color(0xFFF3F0E8),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFF7F5EE),
    surface: Color(0xFFFCFBF7),
    surfaceHigh: Color(0xFFECE8DD),
    surfaceHighest: Color(0xFFE2DDD0),
    onSurface: Color(0xFF1C2740),
    onSurfaceVariant: Color(0xFF556075),
    outline: Color(0xFFB5B0A3),
    outlineVariant: Color(0xFFDFDAD0),
    luminousBorder: Color(0xFFD4CFC2),
    scrim: Color(0x521C2740),
    inverseSurface: Color(0xFF1C2740),
    onInverseSurface: Color(0xFFFCFBF7),
    inversePrimary: Color(0xFF9DB2FF),
    success: Color(0xFF0B7A58),
    onSuccess: Color(0xFFFFFFFF),
    successContainer: Color(0xFFD4F5E9),
    onSuccessContainer: Color(0xFF053D2C),
    warning: Color(0xFFA84B00),
    onWarning: Color(0xFFFFFFFF),
    warningContainer: Color(0xFFFDEBD2),
    onWarningContainer: Color(0xFF5E2800),
    error: Color(0xFFC92A2A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFDE2E2),
    onErrorContainer: Color(0xFF6E1111),
    info: Color(0xFF2249CC),
    onInfo: Color(0xFFFFFFFF),
    infoContainer: Color(0xFFDFE7FF),
    onInfoContainer: Color(0xFF112466),
    neutral: Color(0xFF5E677A),
    neutralContainer: Color(0xFFEAE6DB),
    corePrimary: Color(0xFF2F55E7),
    coreSecondary: Color(0xFFFC765D),
    coreGlow: Color(0xFF6B8BFF),
    coreShadow: Color(0xFF1C2740),
    focusGlow: Color(0xFF2F55E7),
    glassSurface: Color(0xD9FCFBF7),
    heroGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFE8EEFF), Color(0xFFFAF6EE), Color(0xFFF3F0E8)],
    ),
    surfaceGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFFFFFFFF), Color(0xFFF8F6EE)],
    ),
    voiceActiveGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF2F55E7), Color(0xFF5573F2)],
    ),
    cardElevationShadowOpacity: 0.08,
  );

  // ===========================================================================
  // 4. VELVET PLASMA (Midnight Velvet Dark Theme)
  //    Midnight velvet darkness, rose plasma luminance, ice-mint accents.
  // ===========================================================================
  static const AriaColorPalette velvetPlasma = AriaColorPalette(
    preset: AriaThemePreset.velvetPlasma,
    brightness: Brightness.dark,
    primary: Color(0xFFF6A2DB),
    onPrimary: Color(0xFF290920),
    primaryContainer: Color(0xFF44213B),
    onPrimaryContainer: Color(0xFFFDE0F4),
    secondary: Color(0xFF92F2E1),
    onSecondary: Color(0xFF042520),
    secondaryContainer: Color(0xFF163B38),
    onSecondaryContainer: Color(0xFFD4FCF5),
    tertiary: Color(0xFFB8A4FF),
    onTertiary: Color(0xFF1B1040),
    tertiaryContainer: Color(0xFF312559),
    onTertiaryContainer: Color(0xFFE9E2FF),
    background: Color(0xFF16101E),
    surfaceLowest: Color(0xFF100B16),
    surfaceLow: Color(0xFF1C1426),
    surface: Color(0xFF22192E),
    surfaceHigh: Color(0xFF2C213B),
    surfaceHighest: Color(0xFF372A49),
    onSurface: Color(0xFFFCF7FD),
    onSurfaceVariant: Color(0xFFB7AAC7),
    outline: Color(0xFF55446B),
    outlineVariant: Color(0xFF342745),
    luminousBorder: Color(0xFF47365E),
    scrim: Color(0xA608050D),
    inverseSurface: Color(0xFFFCF7FD),
    onInverseSurface: Color(0xFF1C1426),
    inversePrimary: Color(0xFF9E3B80),
    success: Color(0xFF85F0C8),
    onSuccess: Color(0xFF05261A),
    successContainer: Color(0xFF16382E),
    onSuccessContainer: Color(0xFFD4FCEB),
    warning: Color(0xFFFFCA7A),
    onWarning: Color(0xFF2B1800),
    warningContainer: Color(0xFF3D2B17),
    onWarningContainer: Color(0xFFFFEACC),
    error: Color(0xFFFF8599),
    onError: Color(0xFF2E050E),
    errorContainer: Color(0xFF451825),
    onErrorContainer: Color(0xFFFFD9E0),
    info: Color(0xFF8CD6FF),
    onInfo: Color(0xFF041E30),
    infoContainer: Color(0xFF162F47),
    onInfoContainer: Color(0xFFD4F0FF),
    neutral: Color(0xFF9B8DAD),
    neutralContainer: Color(0xFF281E36),
    corePrimary: Color(0xFFF6A2DB),
    coreSecondary: Color(0xFF92F2E1),
    coreGlow: Color(0xFFFFB8EA),
    coreShadow: Color(0xFF0B0710),
    focusGlow: Color(0xFFF6A2DB),
    glassSurface: Color(0xCC22192E),
    heroGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF301D3D), Color(0xFF22192E), Color(0xFF181122)],
    ),
    surfaceGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF271D35), Color(0xFF1D1528)],
    ),
    voiceActiveGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFF6A2DB), Color(0xFFB8A4FF)],
    ),
    cardElevationShadowOpacity: 0.30,
  );

  /// Resolves the complete [AriaColorPalette] for a given [AriaThemePreset].
  static AriaColorPalette forPreset(AriaThemePreset preset) {
    return switch (preset) {
      AriaThemePreset.solarForge => solarForge,
      AriaThemePreset.abyssBloom => abyssBloom,
      AriaThemePreset.porcelainVoltage => porcelainVoltage,
      AriaThemePreset.velvetPlasma => velvetPlasma,
    };
  }

  // ---------------------------------------------------------------------------
  // Backwards-Compatible Light Constants (mapped to Porcelain Voltage)
  // ---------------------------------------------------------------------------
  static const Color primaryLight = Color(0xFF2F55E7);
  static const Color onPrimaryLight = Color(0xFFFFFFFF);
  static const Color primaryContainerLight = Color(0xFFDFE6FF);
  static const Color onPrimaryContainerLight = Color(0xFF12246B);

  static const Color secondaryLight = Color(0xFFFC765D);
  static const Color onSecondaryLight = Color(0xFF240B06);
  static const Color secondaryContainerLight = Color(0xFFFFE2DC);
  static const Color onSecondaryContainerLight = Color(0xFF6B1D11);

  static const Color tertiaryLight = Color(0xFF0D7A5F);
  static const Color onTertiaryLight = Color(0xFFFFFFFF);
  static const Color tertiaryContainerLight = Color(0xFFD2F4EA);
  static const Color onTertiaryContainerLight = Color(0xFF053B2E);

  static const Color backgroundLight = Color(0xFFF3F0E8);
  static const Color surfaceLowestLight = Color(0xFFFFFFFF);
  static const Color surfaceLowLight = Color(0xFFF7F5EE);
  static const Color surfaceLight = Color(0xFFFCFBF7);
  static const Color surfaceHighLight = Color(0xFFECE8DD);
  static const Color surfaceHighestLight = Color(0xFFE2DDD0);
  static const Color onSurfaceLight = Color(0xFF1C2740);
  static const Color onSurfaceVariantLight = Color(0xFF556075);
  static const Color outlineLight = Color(0xFFB5B0A3);
  static const Color outlineVariantLight = Color(0xFFDFDAD0);
  static const Color scrimLight = Color(0x521C2740);

  static const Color successLight = Color(0xFF0B7A58);
  static const Color onSuccessLight = Color(0xFFFFFFFF);
  static const Color successContainerLight = Color(0xFFD4F5E9);
  static const Color onSuccessContainerLight = Color(0xFF053D2C);

  static const Color warningLight = Color(0xFFA84B00);
  static const Color onWarningLight = Color(0xFFFFFFFF);
  static const Color warningContainerLight = Color(0xFFFDEBD2);
  static const Color onWarningContainerLight = Color(0xFF5E2800);

  static const Color errorLight = Color(0xFFC92A2A);
  static const Color onErrorLight = Color(0xFFFFFFFF);
  static const Color errorContainerLight = Color(0xFFFDE2E2);
  static const Color onErrorContainerLight = Color(0xFF6E1111);

  static const Color infoLight = Color(0xFF2249CC);
  static const Color onInfoLight = Color(0xFFFFFFFF);
  static const Color infoContainerLight = Color(0xFFDFE7FF);
  static const Color onInfoContainerLight = Color(0xFF112466);

  static const Color neutralLight = Color(0xFF5E677A);
  static const Color neutralContainerLight = Color(0xFFEAE6DB);

  // ---------------------------------------------------------------------------
  // Backwards-Compatible Dark Constants (mapped to Solar Forge)
  // ---------------------------------------------------------------------------
  static const Color primaryDark = Color(0xFFFF7145);
  static const Color onPrimaryDark = Color(0xFF1A0802);
  static const Color primaryContainerDark = Color(0xFF3B1B11);
  static const Color onPrimaryContainerDark = Color(0xFFFFD6C8);

  static const Color secondaryDark = Color(0xFFC9F66C);
  static const Color onSecondaryDark = Color(0xFF152004);
  static const Color secondaryContainerDark = Color(0xFF233010);
  static const Color onSecondaryContainerDark = Color(0xFFE4FCAA);

  static const Color tertiaryDark = Color(0xFFFFB35C);
  static const Color onTertiaryDark = Color(0xFF241200);
  static const Color tertiaryContainerDark = Color(0xFF3A240D);
  static const Color onTertiaryContainerDark = Color(0xFFFFE0B8);

  static const Color backgroundDark = Color(0xFF0B0E13);
  static const Color surfaceLowestDark = Color(0xFF080A0E);
  static const Color surfaceLowDark = Color(0xFF11151D);
  static const Color surfaceDark = Color(0xFF171B24);
  static const Color surfaceHighDark = Color(0xFF1F2532);
  static const Color surfaceHighestDark = Color(0xFF282F3F);
  static const Color onSurfaceDark = Color(0xFFF5F2E9);
  static const Color onSurfaceVariantDark = Color(0xFFAAB0B9);
  static const Color outlineDark = Color(0xFF3E4658);
  static const Color outlineVariantDark = Color(0xFF252C3A);
  static const Color scrimDark = Color(0xA604060A);

  static const Color successDark = Color(0xFF5BE59B);
  static const Color onSuccessDark = Color(0xFF042415);
  static const Color successContainerDark = Color(0xFF0E2C1E);
  static const Color onSuccessContainerDark = Color(0xFFC4F9DC);

  static const Color warningDark = Color(0xFFFFC257);
  static const Color onWarningDark = Color(0xFF261600);
  static const Color warningContainerDark = Color(0xFF33230B);
  static const Color onWarningContainerDark = Color(0xFFFFE6B5);

  static const Color errorDark = Color(0xFFFF7575);
  static const Color onErrorDark = Color(0xFF2D0505);
  static const Color errorContainerDark = Color(0xFF3B1417);
  static const Color onErrorContainerDark = Color(0xFFFFD4D4);

  static const Color infoDark = Color(0xFF6CC8FF);
  static const Color onInfoDark = Color(0xFF031D30);
  static const Color infoContainerDark = Color(0xFF0E2538);
  static const Color onInfoContainerDark = Color(0xFFCFEFFF);

  static const Color neutralDark = Color(0xFF8C95A3);
  static const Color neutralContainerDark = Color(0xFF1C212C);

  // ---------------------------------------------------------------------------
  // Legacy Convenience Aliases (backwards compatible with AppColors)
  // ---------------------------------------------------------------------------
  static const Color statusOnline = Color(0xFF10B981);
  static const Color statusWarning = Color(0xFFF59E0B);
  static const Color statusError = Color(0xFFEF4444);
}
