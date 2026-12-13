import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';

enum StatusType {
  online,
  standby,
  offline,
  localAI,
  preview,
  success,
  warning,
  error,
  info,
}

/// Compact semantic badge or pill indicating hardware, model, or runtime status.
///
/// Uses [AriaThemeTokens] for WCAG AA contrast across all 4 themes with crisp
/// 1px luminous hairline borders and subtle indicator glow.
class AppStatusBadge extends StatelessWidget {
  final String label;
  final StatusType type;
  final bool showDot;
  final IconData? icon;

  const AppStatusBadge({
    super.key,
    required this.label,
    this.type = StatusType.online,
    this.showDot = true,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final borderAlpha = isDark ? 0.34 : 0.28;

    final (fgColor, dotColor, bgColor, borderColor) = switch (type) {
      StatusType.online || StatusType.success => (
        tokens.success.onContainer,
        tokens.success.color,
        tokens.success.container,
        tokens.success.color.withValues(alpha: borderAlpha),
      ),
      StatusType.standby || StatusType.warning => (
        tokens.warning.onContainer,
        tokens.warning.color,
        tokens.warning.container,
        tokens.warning.color.withValues(alpha: borderAlpha),
      ),
      StatusType.error => (
        tokens.error.onContainer,
        tokens.error.color,
        tokens.error.container,
        tokens.error.color.withValues(alpha: borderAlpha + 0.04),
      ),
      StatusType.offline => (
        colors.onSurfaceVariant,
        tokens.neutral,
        tokens.neutralContainer,
        tokens.luminousBorder,
      ),
      StatusType.localAI => (
        colors.onPrimaryContainer,
        colors.primary,
        colors.primaryContainer,
        colors.primary.withValues(alpha: borderAlpha),
      ),
      StatusType.preview || StatusType.info => (
        tokens.info.onContainer,
        tokens.info.color,
        tokens.info.container,
        tokens.info.color.withValues(alpha: borderAlpha),
      ),
    };

    final showHalo = type != StatusType.offline;

    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: AriaRadius.badge,
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: fgColor),
              const SizedBox(width: 5),
            ] else if (showDot) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  boxShadow: showHalo
                      ? [
                          BoxShadow(
                            color: dotColor.withValues(
                              alpha: isDark ? 0.50 : 0.30,
                            ),
                            blurRadius: 6,
                            spreadRadius: 0.5,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fgColor,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
