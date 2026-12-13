import 'package:flutter/material.dart';

/// Four intentionally crafted Living Intelligence visual themes for ARIA.
///
/// - [solarForge]: Primary default dark theme — obsidian darkness with
///   molten-orange luminescence and restrained electric-lime highlights.
/// - [abyssBloom]: Deep oceanic dark theme — abyssal teal surfaces with
///   bioluminescent mint and warm champagne accents.
/// - [porcelainVoltage]: Editorial light theme — warm porcelain surfaces with
///   electric cobalt and coral clarity.
/// - [velvetPlasma]: Midnight velvet dark theme — plush plum-black surfaces
///   with rose plasma and ice-mint highlights.
enum AriaThemePreset {
  solarForge(
    id: 'solarForge',
    displayName: 'Solar Forge',
    shortLabel: 'Solar',
    tagline:
        'Obsidian darkness with molten-orange highlights and electric-lime accents',
    brightness: Brightness.dark,
    previewBackground: Color(0xFF0B0E13),
    previewSurface: Color(0xFF171B24),
    previewPrimary: Color(0xFFFF7145),
    previewSecondary: Color(0xFFC9F66C),
    previewText: Color(0xFFF5F2E9),
  ),
  abyssBloom(
    id: 'abyssBloom',
    displayName: 'Abyss Bloom',
    shortLabel: 'Abyss',
    tagline:
        'Deep oceanic slate with bioluminescent mint and champagne warmth',
    brightness: Brightness.dark,
    previewBackground: Color(0xFF061C1D),
    previewSurface: Color(0xFF0C282A),
    previewPrimary: Color(0xFF55E9C7),
    previewSecondary: Color(0xFFFFB979),
    previewText: Color(0xFFF2F7F4),
  ),
  porcelainVoltage(
    id: 'porcelainVoltage',
    displayName: 'Porcelain Voltage',
    shortLabel: 'Porcelain',
    tagline:
        'Editorial warm porcelain light theme with electric cobalt and coral',
    brightness: Brightness.light,
    previewBackground: Color(0xFFF3F0E8),
    previewSurface: Color(0xFFFCFBF7),
    previewPrimary: Color(0xFF2F55E7),
    previewSecondary: Color(0xFFFC765D),
    previewText: Color(0xFF1C2740),
  ),
  velvetPlasma(
    id: 'velvetPlasma',
    displayName: 'Velvet Plasma',
    shortLabel: 'Velvet',
    tagline:
        'Midnight velvet surfaces with rose plasma luminance and ice mint',
    brightness: Brightness.dark,
    previewBackground: Color(0xFF16101E),
    previewSurface: Color(0xFF22192E),
    previewPrimary: Color(0xFFF6A2DB),
    previewSecondary: Color(0xFF92F2E1),
    previewText: Color(0xFFFCF7FD),
  );

  /// Stable JSON persistence key.
  final String id;

  /// Human-readable theme name shown in Settings and Appearance Studio.
  final String displayName;

  /// Compact chip/pill label for tight horizontal layouts.
  final String shortLabel;

  /// Concise atmospheric description of the theme aesthetic.
  final String tagline;

  /// Light or dark polarity of this theme preset.
  final Brightness brightness;

  /// Representative scaffold background swatch color.
  final Color previewBackground;

  /// Representative elevated surface swatch color.
  final Color previewSurface;

  /// Representative primary accent swatch color.
  final Color previewPrimary;

  /// Representative secondary accent swatch color.
  final Color previewSecondary;

  /// Representative primary foreground text swatch color.
  final Color previewText;

  const AriaThemePreset({
    required this.id,
    required this.displayName,
    required this.shortLabel,
    required this.tagline,
    required this.brightness,
    required this.previewBackground,
    required this.previewSurface,
    required this.previewPrimary,
    required this.previewSecondary,
    required this.previewText,
  });

  /// Whether this preset is a dark theme.
  bool get isDark => brightness == Brightness.dark;

  /// Whether this preset is a light theme.
  bool get isLight => brightness == Brightness.light;

  /// Ordered 4-color preview swatch: `[background, surface, primary, secondary]`.
  List<Color> get swatchColors => [
    previewBackground,
    previewSurface,
    previewPrimary,
    previewSecondary,
  ];

  /// Default dark theme preset for ARIA Living Intelligence.
  static const AriaThemePreset defaultPreset = AriaThemePreset.solarForge;

  /// Default editorial light theme preset.
  static const AriaThemePreset defaultLightPreset =
      AriaThemePreset.porcelainVoltage;

  /// All dark-mode presets.
  static const List<AriaThemePreset> darkPresets = [
    AriaThemePreset.solarForge,
    AriaThemePreset.abyssBloom,
    AriaThemePreset.velvetPlasma,
  ];

  /// All light-mode presets.
  static const List<AriaThemePreset> lightPresets = [
    AriaThemePreset.porcelainVoltage,
  ];

  /// Parses a persisted preset identifier, returning `null` if unrecognized.
  static AriaThemePreset? tryFromId(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final normalized = raw.trim().toLowerCase().replaceAll('_', '');
    return switch (normalized) {
      'solarforge' => AriaThemePreset.solarForge,
      'abyssbloom' => AriaThemePreset.abyssBloom,
      'porcelainvoltage' => AriaThemePreset.porcelainVoltage,
      'velvetplasma' => AriaThemePreset.velvetPlasma,
      _ => null,
    };
  }

  /// Parses a persisted preset identifier, defaulting to [solarForge].
  static AriaThemePreset fromId(String? raw) {
    return tryFromId(raw) ?? AriaThemePreset.solarForge;
  }
}
