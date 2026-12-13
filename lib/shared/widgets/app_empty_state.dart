import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';
import 'app_button.dart';

/// Reusable empty state component with illustration/icon (or optional [hero]
/// widget such as `AriaCore`), title, subtitle, and actions.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final Widget? hero;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  const AppEmptyState({
    super.key,
    required this.icon,
    this.hero,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(AriaSpacing.xxxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (hero != null)
                hero!
              else
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.72),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colors.primary.withValues(
                        alpha: isDark ? 0.34 : 0.24,
                      ),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: tokens.coreGlow.withValues(
                          alpha: isDark ? 0.16 : 0.10,
                        ),
                        blurRadius: 24,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: Icon(icon, size: 42, color: colors.primary),
                ),
              const SizedBox(height: AriaSpacing.xl),
              Text(
                title,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AriaSpacing.sm),
              Text(
                subtitle,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: AriaSpacing.xxl),
                AppButton(
                  label: actionLabel!,
                  onPressed: onAction,
                  variant: AppButtonVariant.primary,
                ),
              ],
              if (secondaryActionLabel != null &&
                  onSecondaryAction != null) ...[
                const SizedBox(height: AriaSpacing.sm),
                AppButton(
                  label: secondaryActionLabel!,
                  onPressed: onSecondaryAction,
                  variant: AppButtonVariant.ghost,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable recoverable error state with calm semantic styling and retry CTA.
class AppErrorState extends StatelessWidget {
  final String title;
  final String message;
  final String? details;
  final IconData icon;
  final String retryLabel;
  final VoidCallback? onRetry;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  const AppErrorState({
    super.key,
    required this.title,
    required this.message,
    this.details,
    this.icon = Icons.error_outline_rounded,
    this.retryLabel = 'Try Again',
    this.onRetry,
    this.secondaryActionLabel,
    this.onSecondaryAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(AriaSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: tokens.error.container,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: tokens.error.color.withValues(alpha: 0.36),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: tokens.error.color.withValues(alpha: 0.14),
                      blurRadius: 20,
                    ),
                  ],
                ),
                child: Icon(icon, size: 38, color: tokens.error.onContainer),
              ),
              const SizedBox(height: AriaSpacing.lg),
              Text(
                title,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AriaSpacing.sm),
              Text(
                message,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (details != null && details!.trim().isNotEmpty) ...[
                const SizedBox(height: AriaSpacing.md),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AriaSpacing.md),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(AriaRadius.md),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Text(
                    details!.trim(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              if (onRetry != null ||
                  (secondaryActionLabel != null &&
                      onSecondaryAction != null)) ...[
                const SizedBox(height: AriaSpacing.xl),
                Wrap(
                  spacing: AriaSpacing.md,
                  runSpacing: AriaSpacing.sm,
                  alignment: WrapAlignment.center,
                  children: [
                    if (onRetry != null)
                      AppButton(
                        label: retryLabel,
                        icon: Icons.refresh_rounded,
                        onPressed: onRetry,
                        variant: AppButtonVariant.primary,
                      ),
                    if (secondaryActionLabel != null &&
                        onSecondaryAction != null)
                      AppButton(
                        label: secondaryActionLabel!,
                        onPressed: onSecondaryAction,
                        variant: AppButtonVariant.outlined,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
