import 'package:flutter/material.dart';

/// Typography system for ARIA P10.
///
/// Uses the platform system font family (`null`) so Android's native Noto Sans,
/// Noto Sans Tamil, and Noto Sans Devanagari fallback chain renders offline
/// without missing glyphs. Line heights and [TextLeadingDistribution.even] are
/// tuned so tall Indic vowel signs (Tamil uyirmei / Devanagari matras) never
/// clip at 1.0x–2.0x accessibility text scale factors.
class AriaTypography {
  AriaTypography._();

  /// Recommended [TextHeightBehavior] for multilingual paragraphs (English,
  /// Tamil, Hindi, Tanglish, Hinglish) to avoid top/bottom glyph clipping.
  static const TextHeightBehavior multilingualHeightBehavior =
      TextHeightBehavior(
        applyHeightToFirstAscent: true,
        applyHeightToLastDescent: true,
        leadingDistribution: TextLeadingDistribution.even,
      );

  /// Builds the full Material 3 [TextTheme] with consistent multilingual
  /// line heights. Preserves `bodyMedium` at 15sp / 1.45 line height.
  static TextTheme buildTextTheme({
    required Color onSurface,
    required Color onSurfaceVariant,
  }) {
    return TextTheme(
      displaySmall: TextStyle(
        fontSize: 30,
        height: 1.32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      headlineMedium: TextStyle(
        fontSize: 24,
        height: 1.34,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      headlineSmall: TextStyle(
        fontSize: 20,
        height: 1.36,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        height: 1.38,
        fontWeight: FontWeight.w600,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.05,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        height: 1.48,
        fontWeight: FontWeight.w400,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      bodyMedium: TextStyle(
        fontSize: 15,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      bodySmall: TextStyle(
        fontSize: 13,
        height: 1.4,
        fontWeight: FontWeight.w400,
        color: onSurfaceVariant,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        height: 1.35,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: onSurface,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        height: 1.35,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.15,
        color: onSurfaceVariant,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        height: 1.35,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        color: onSurfaceVariant,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    );
  }

  /// Returns a [TextStyle] with extra breathing room when rendering dense
  /// Tamil or Devanagari script blocks.
  static TextStyle multilingualBody(TextStyle? base, {bool isIndic = false}) {
    final effective = base ?? const TextStyle(fontSize: 15, height: 1.45);
    return effective.copyWith(
      height: isIndic ? 1.58 : (effective.height ?? 1.45),
      leadingDistribution: TextLeadingDistribution.even,
    );
  }

  /// Detects whether [text] contains Tamil (U+0B80–U+0BFF) or Devanagari
  /// (U+0900–U+097F) Unicode code points.
  static bool containsIndicScript(String text) {
    for (final codeUnit in text.codeUnits) {
      if ((codeUnit >= 0x0900 && codeUnit <= 0x097F) ||
          (codeUnit >= 0x0B80 && codeUnit <= 0x0BFF)) {
        return true;
      }
    }
    return false;
  }
}
