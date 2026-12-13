import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_motion.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';

/// Grouped settings section card with accessible header, crisp 1px luminous
/// hairline borders, and clean row dividers.
class AppSettingsSection extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final List<Widget> children;

  const AppSettingsSection({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AriaSpacing.xs,
            AriaSpacing.xs,
            AriaSpacing.xs,
            AriaSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.primary,
                        letterSpacing: 0.25,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: AriaRadius.card,
            boxShadow: [
              BoxShadow(
                color: tokens.coreShadow.withValues(
                  alpha: tokens.cardElevationShadowOpacity * 0.45,
                ),
                blurRadius: 14,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: AriaRadius.card,
              side: BorderSide(color: tokens.luminousBorder, width: 1),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < children.length; i++) ...[
                  children[i],
                  if (i < children.length - 1)
                    Divider(
                      height: 1,
                      indent: AriaSpacing.lg,
                      endIndent: AriaSpacing.lg,
                      color: tokens.subtleBorder,
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Accessible settings row with >= 56dp height, luminous icon badge,
/// multilingual text, tactile press deformation, and optional trailing widget.
class AppSettingsRow extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final String? valueText;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool enabled;
  final bool? semanticToggled;

  const AppSettingsRow({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.valueText,
    this.trailing,
    this.onTap,
    this.showChevron = true,
    this.enabled = true,
    this.semanticToggled,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final effectiveColor = iconColor ?? colors.primary;

    Widget row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.lg,
          vertical: AriaSpacing.md,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: effectiveColor.withValues(
                    alpha: enabled ? (isDark ? 0.14 : 0.10) : 0.05,
                  ),
                  borderRadius: BorderRadius.circular(AriaRadius.sm),
                  border: Border.all(
                    color: effectiveColor.withValues(
                      alpha: enabled ? (isDark ? 0.28 : 0.20) : 0.08,
                    ),
                    width: 1,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 19,
                  color: enabled
                      ? effectiveColor
                      : colors.onSurfaceVariant.withValues(alpha: 0.48),
                ),
              ),
              const SizedBox(width: AriaSpacing.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    textHeightBehavior:
                        AriaTypography.multilingualHeightBehavior,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: enabled
                          ? colors.onSurface
                          : colors.onSurfaceVariant.withValues(alpha: 0.55),
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            if (valueText != null) ...[
              const SizedBox(width: AriaSpacing.sm),
              Flexible(
                flex: 0,
                child: Text(
                  valueText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: AriaSpacing.sm),
              trailing!,
            ] else if (onTap != null && showChevron) ...[
              const SizedBox(width: AriaSpacing.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );

    if (onTap != null && enabled) {
      row = AriaTactileScale(
        pressedScale: 0.985,
        child: InkWell(onTap: onTap, child: row),
      );
    }

    if (semanticToggled != null) {
      return MergeSemantics(
        child: Semantics(
          toggled: semanticToggled,
          enabled: enabled,
          child: row,
        ),
      );
    }

    return Semantics(
      button: onTap != null,
      enabled: enabled,
      label: subtitle != null ? '$title. $subtitle' : title,
      child: row,
    );
  }
}

/// Accessible toggle row with >= 56dp tap target, icon badge, and Material 3 Switch.
class AppToggleRow extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  const AppToggleRow({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final canToggle = enabled && onChanged != null;
    return AppSettingsRow(
      icon: icon,
      iconColor: iconColor,
      title: title,
      subtitle: subtitle,
      enabled: canToggle,
      showChevron: false,
      semanticToggled: value,
      onTap: canToggle ? () => onChanged!(!value) : null,
      trailing: ExcludeSemantics(
        child: Switch(
          value: value,
          onChanged: canToggle ? onChanged : null,
        ),
      ),
    );
  }
}
