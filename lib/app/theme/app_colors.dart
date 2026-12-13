import 'package:flutter/material.dart';
import '../../core/theme/aria_colors.dart';

/// App color palettes for Material 3 light and dark themes.
///
/// Delegates to [AriaColors] in `lib/core/theme/aria_colors.dart` (Porcelain
/// Voltage for Light, Solar Forge for Dark) while preserving all existing
/// public constants for backwards compatibility.
class AppColors {
  AppColors._();

  // Primary palette (Light: Electric Cobalt / Dark: Molten Orange)
  static const Color primaryLight = AriaColors.primaryLight;
  static const Color onPrimaryLight = AriaColors.onPrimaryLight;
  static const Color primaryContainerLight = AriaColors.primaryContainerLight;
  static const Color onPrimaryContainerLight =
      AriaColors.onPrimaryContainerLight;

  static const Color primaryDark = AriaColors.primaryDark;
  static const Color onPrimaryDark = AriaColors.onPrimaryDark;
  static const Color primaryContainerDark = AriaColors.primaryContainerDark;
  static const Color onPrimaryContainerDark = AriaColors.onPrimaryContainerDark;

  // Secondary palette (Light: Editorial Coral / Dark: Electric Lime)
  static const Color secondaryLight = AriaColors.secondaryLight;
  static const Color onSecondaryLight = AriaColors.onSecondaryLight;
  static const Color secondaryContainerLight =
      AriaColors.secondaryContainerLight;
  static const Color onSecondaryContainerLight =
      AriaColors.onSecondaryContainerLight;

  static const Color secondaryDark = AriaColors.secondaryDark;
  static const Color onSecondaryDark = AriaColors.onSecondaryDark;
  static const Color secondaryContainerDark = AriaColors.secondaryContainerDark;
  static const Color onSecondaryContainerDark =
      AriaColors.onSecondaryContainerDark;

  // Tertiary palette (Light: Deep Emerald / Dark: Amber Forge Spark)
  static const Color tertiaryLight = AriaColors.tertiaryLight;
  static const Color onTertiaryLight = AriaColors.onTertiaryLight;
  static const Color tertiaryContainerLight = AriaColors.tertiaryContainerLight;
  static const Color onTertiaryContainerLight =
      AriaColors.onTertiaryContainerLight;

  static const Color tertiaryDark = AriaColors.tertiaryDark;
  static const Color onTertiaryDark = AriaColors.onTertiaryDark;
  static const Color tertiaryContainerDark = AriaColors.tertiaryContainerDark;
  static const Color onTertiaryContainerDark =
      AriaColors.onTertiaryContainerDark;

  // Surfaces & Backgrounds
  static const Color backgroundLight = AriaColors.backgroundLight;
  static const Color surfaceLight = AriaColors.surfaceLight;
  static const Color surfaceVariantLight = AriaColors.surfaceHighestLight;
  static const Color onSurfaceLight = AriaColors.onSurfaceLight;
  static const Color onSurfaceVariantLight = AriaColors.onSurfaceVariantLight;
  static const Color outlineLight = AriaColors.outlineLight;

  static const Color backgroundDark = AriaColors.backgroundDark;
  static const Color surfaceDark = AriaColors.surfaceDark;
  static const Color surfaceVariantDark = AriaColors.surfaceHighestDark;
  static const Color onSurfaceDark = AriaColors.onSurfaceDark;
  static const Color onSurfaceVariantDark = AriaColors.onSurfaceVariantDark;
  static const Color outlineDark = AriaColors.outlineDark;

  // Status colors
  static const Color statusOnline = AriaColors.statusOnline;
  static const Color statusWarning = AriaColors.statusWarning;
  static const Color statusError = AriaColors.statusError;
}
