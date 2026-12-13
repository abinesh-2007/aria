import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_motion.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';

enum AppCardVariant { outlined, elevated, tonal, hero }

/// Reusable Living Intelligence card component with crisp 1px luminous hairline
/// borders, atmospheric surface depth, and tactile press feedback when tappable.
class AppCard extends StatelessWidget {
  final Widget? child;
  final String? title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final AppCardVariant variant;

  const AppCard({
    super.key,
    this.child,
    this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.padding = const EdgeInsets.all(16.0),
    this.backgroundColor,
    this.borderColor,
    this.variant = AppCardVariant.outlined,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final useElevatedGradient =
        variant == AppCardVariant.elevated && backgroundColor == null;

    final resolvedBg = switch (variant) {
      AppCardVariant.outlined =>
        backgroundColor ?? theme.cardTheme.color ?? colors.surface,
      AppCardVariant.elevated =>
        useElevatedGradient ? Colors.transparent : backgroundColor!,
      AppCardVariant.tonal => backgroundColor ?? colors.surfaceContainerLow,
      AppCardVariant.hero => Colors.transparent,
    };

    final resolvedBorder = borderColor ??
        switch (variant) {
          AppCardVariant.outlined => tokens.luminousBorder,
          AppCardVariant.elevated => tokens.luminousBorder,
          AppCardVariant.tonal => tokens.subtleBorder,
          AppCardVariant.hero => colors.primary.withValues(
            alpha: isDark ? 0.34 : 0.24,
          ),
        };

    final cardShape = RoundedRectangleBorder(
      borderRadius: AriaRadius.card,
      side: BorderSide(color: resolvedBorder, width: 1),
    );

    Widget content = Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null || leading != null || trailing != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: AriaSpacing.md),
                ],
                if (title != null)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title!,
                          textHeightBehavior:
                              AriaTypography.multilingualHeightBehavior,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            textHeightBehavior:
                                AriaTypography.multilingualHeightBehavior,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else if (leading != null && trailing != null)
                  const Spacer(),
                ?trailing,
              ],
            ),
          if (child != null && (title != null || leading != null))
            const SizedBox(height: AriaSpacing.md),
          ?child,
        ],
      ),
    );

    Widget surface = Material(
      color: resolvedBg,
      shape: cardShape,
      clipBehavior: Clip.antiAlias,
      child: onTap != null
          ? InkWell(
              onTap: onTap,
              borderRadius: AriaRadius.card,
              child: content,
            )
          : content,
    );

    if (variant == AppCardVariant.hero) {
      surface = DecoratedBox(
        decoration: BoxDecoration(
          gradient: tokens.heroGradient,
          borderRadius: AriaRadius.card,
          boxShadow: [
            BoxShadow(
              color: tokens.coreShadow.withValues(
                alpha: tokens.cardElevationShadowOpacity * 0.75,
              ),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: tokens.corePrimary.withValues(alpha: isDark ? 0.08 : 0.05),
              blurRadius: 24,
              spreadRadius: -2,
            ),
          ],
        ),
        child: surface,
      );
    } else if (variant == AppCardVariant.elevated) {
      surface = DecoratedBox(
        decoration: BoxDecoration(
          gradient: useElevatedGradient ? tokens.surfaceGradient : null,
          borderRadius: AriaRadius.card,
          boxShadow: [
            BoxShadow(
              color: tokens.coreShadow.withValues(
                alpha: tokens.cardElevationShadowOpacity,
              ),
              blurRadius: 18,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: surface,
      );
    }

    if (onTap != null) {
      return AriaTactileScale(pressedScale: 0.985, child: surface);
    }

    return surface;
  }
}
