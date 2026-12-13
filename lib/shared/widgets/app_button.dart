import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_motion.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';

enum AppButtonVariant { primary, secondary, outlined, tonal, ghost, danger }

/// Reusable button adhering to ARIA Living Intelligence Material 3 specs with
/// guaranteed >= 48dp touch targets, crisp 1px luminous hairline borders,
/// tactile press deformation, and built-in loading indicator support.
class AppButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final bool isLoading;
  final IconData? icon;
  final double? width;
  final bool compact;

  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.isLoading = false,
    this.icon,
    this.width,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isEnabled = onPressed != null && !isLoading;

    final spinnerColor = isLoading && variant == AppButtonVariant.primary
        ? colors.primary
        : switch (variant) {
            AppButtonVariant.primary => colors.onPrimary,
            AppButtonVariant.secondary => colors.onSecondaryContainer,
            AppButtonVariant.tonal => colors.onPrimaryContainer,
            AppButtonVariant.outlined || AppButtonVariant.ghost => colors.primary,
            AppButtonVariant.danger => colors.onError,
          };

    Widget childContent;
    if (isLoading) {
      childContent = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 18,
            width: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              backgroundColor: spinnerColor.withValues(alpha: 0.20),
              valueColor: AlwaysStoppedAnimation<Color>(spinnerColor),
            ),
          ),
          if (label.isNotEmpty) ...[
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              ),
            ),
          ],
        ],
      );
    } else if (icon != null) {
      childContent = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            ),
          ),
        ],
      );
    } else {
      childContent = Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textHeightBehavior: AriaTypography.multilingualHeightBehavior,
      );
    }

    final minSize = Size(compact ? 48 : 64, AriaSpacing.minTouchTarget);
    final padding = compact
        ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
        : const EdgeInsets.symmetric(horizontal: 20, vertical: 12);

    final buttonWidget = switch (variant) {
      AppButtonVariant.primary => ElevatedButton(
        onPressed: isEnabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: minSize,
          padding: padding,
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          disabledBackgroundColor: isLoading
              ? colors.primaryContainer
              : colors.onSurface.withValues(alpha: 0.12),
          disabledForegroundColor: isLoading
              ? colors.onPrimaryContainer
              : colors.onSurface.withValues(alpha: 0.38),
          side: BorderSide(
            color: isEnabled
                ? (isDark
                    ? colors.onPrimary.withValues(alpha: 0.14)
                    : colors.primary.withValues(alpha: 0.24))
                : (isLoading
                    ? colors.primary.withValues(alpha: 0.32)
                    : Colors.transparent),
            width: 1,
          ),
        ),
        child: childContent,
      ),
      AppButtonVariant.secondary => ElevatedButton(
        onPressed: isEnabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: minSize,
          padding: padding,
          backgroundColor: colors.secondaryContainer,
          foregroundColor: colors.onSecondaryContainer,
          side: BorderSide(
            color: isEnabled
                ? colors.secondary.withValues(alpha: isDark ? 0.28 : 0.34)
                : tokens.subtleBorder,
            width: 1,
          ),
        ),
        child: childContent,
      ),
      AppButtonVariant.tonal => ElevatedButton(
        onPressed: isEnabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: minSize,
          padding: padding,
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
          side: BorderSide(
            color: isEnabled
                ? colors.primary.withValues(alpha: isDark ? 0.30 : 0.24)
                : tokens.subtleBorder,
            width: 1,
          ),
        ),
        child: childContent,
      ),
      AppButtonVariant.outlined => OutlinedButton(
        onPressed: isEnabled ? onPressed : null,
        style: OutlinedButton.styleFrom(
          minimumSize: minSize,
          padding: padding,
          foregroundColor: colors.onSurface,
          side: BorderSide(
            color: isEnabled ? tokens.luminousBorder : tokens.subtleBorder,
            width: 1,
          ),
        ),
        child: childContent,
      ),
      AppButtonVariant.ghost => TextButton(
        onPressed: isEnabled ? onPressed : null,
        style: TextButton.styleFrom(
          minimumSize: minSize,
          padding: padding,
        ),
        child: childContent,
      ),
      AppButtonVariant.danger => ElevatedButton(
        onPressed: isEnabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: minSize,
          padding: padding,
          backgroundColor: colors.error,
          foregroundColor: colors.onError,
          side: BorderSide(
            color: isEnabled
                ? colors.onError.withValues(alpha: 0.14)
                : Colors.transparent,
            width: 1,
          ),
        ),
        child: childContent,
      ),
    };

    final tactileButton = AriaTactileScale(
      enabled: isEnabled,
      child: buttonWidget,
    );

    if (width != null) {
      return SizedBox(width: width, child: tactileButton);
    }
    return tactileButton;
  }
}

enum AppIconButtonVariant { standard, tonal, filled, outlined }

/// Accessible Material 3 icon button with guaranteed >= 48x48dp touch target,
/// tooltip, tactile scale feedback, and semantic label.
class AppIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final String? semanticLabel;
  final AppIconButtonVariant variant;
  final Color? color;
  final double iconSize;
  final bool isSelected;

  const AppIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.semanticLabel,
    this.variant = AppIconButtonVariant.standard,
    this.color,
    this.iconSize = 22,
    this.isSelected = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = AriaThemeTokens.of(context);

    final ButtonStyle style = switch (variant) {
      AppIconButtonVariant.standard => IconButton.styleFrom(
        minimumSize: const Size(
          AriaSpacing.minTouchTarget,
          AriaSpacing.minTouchTarget,
        ),
        foregroundColor: color ??
            (isSelected ? colors.primary : colors.onSurfaceVariant),
      ),
      AppIconButtonVariant.tonal => IconButton.styleFrom(
        minimumSize: const Size(
          AriaSpacing.minTouchTarget,
          AriaSpacing.minTouchTarget,
        ),
        backgroundColor: isSelected
            ? colors.primaryContainer
            : colors.surfaceContainerHigh,
        foregroundColor: color ??
            (isSelected ? colors.onPrimaryContainer : colors.onSurface),
        side: BorderSide(
          color: isSelected
              ? colors.primary.withValues(alpha: 0.35)
              : tokens.luminousBorder,
          width: 1,
        ),
      ),
      AppIconButtonVariant.filled => IconButton.styleFrom(
        minimumSize: const Size(
          AriaSpacing.minTouchTarget,
          AriaSpacing.minTouchTarget,
        ),
        backgroundColor: colors.primary,
        foregroundColor: color ?? colors.onPrimary,
      ),
      AppIconButtonVariant.outlined => IconButton.styleFrom(
        minimumSize: const Size(
          AriaSpacing.minTouchTarget,
          AriaSpacing.minTouchTarget,
        ),
        side: BorderSide(color: tokens.luminousBorder, width: 1),
        foregroundColor: color ?? colors.onSurface,
      ),
    };

    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel ?? tooltip,
      child: AriaTactileScale(
        enabled: onPressed != null,
        child: IconButton(
          onPressed: onPressed,
          tooltip: tooltip,
          style: style,
          icon: Icon(icon, size: iconSize),
        ),
      ),
    );
  }
}
