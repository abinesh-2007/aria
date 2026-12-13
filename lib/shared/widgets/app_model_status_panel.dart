import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';
import 'app_button.dart';
import 'app_card.dart';
import 'app_status_badge.dart';

/// Reusable panel displaying active on-device AI model status, runtime backend,
/// size/memory metadata, and quick management action.
class AppModelStatusPanel extends StatelessWidget {
  final String modelName;
  final String statusLabel;
  final StatusType statusType;
  final String? subtitle;
  final List<String> metadataChips;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;
  final bool compact;

  const AppModelStatusPanel({
    super.key,
    required this.modelName,
    required this.statusLabel,
    this.statusType = StatusType.localAI,
    this.subtitle,
    this.metadataChips = const [],
    this.actionLabel,
    this.onAction,
    this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return AppCard(
      variant: compact ? AppCardVariant.tonal : AppCardVariant.outlined,
      onTap: onTap,
      padding: EdgeInsets.all(compact ? AriaSpacing.md : AriaSpacing.lg),
      leading: Container(
        width: compact ? 36 : 42,
        height: compact ? 36 : 42,
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(AriaRadius.md),
          border: Border.all(
            color: colors.primary.withValues(alpha: 0.28),
            width: 1,
          ),
        ),
        child: Icon(
          Icons.memory_rounded,
          size: compact ? 20 : 22,
          color: colors.onPrimaryContainer,
        ),
      ),
      title: modelName,
      subtitle: subtitle,
      trailing: AppStatusBadge(label: statusLabel, type: statusType),
      child: (metadataChips.isEmpty && (actionLabel == null || onAction == null))
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (metadataChips.isNotEmpty)
                  Wrap(
                    spacing: AriaSpacing.sm,
                    runSpacing: AriaSpacing.xs,
                    children: [
                      for (final chip in metadataChips)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(AriaRadius.xs),
                            border: Border.all(
                              color: tokens.luminousBorder,
                              width: 1,
                            ),
                          ),
                          child: Text(
                            chip,
                            textHeightBehavior:
                                AriaTypography.multilingualHeightBehavior,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                if (actionLabel != null && onAction != null) ...[
                  if (metadataChips.isNotEmpty)
                    const SizedBox(height: AriaSpacing.md),
                  AppButton(
                    label: actionLabel!,
                    onPressed: onAction,
                    variant: AppButtonVariant.tonal,
                    compact: true,
                  ),
                ],
              ],
            ),
    );
  }
}
