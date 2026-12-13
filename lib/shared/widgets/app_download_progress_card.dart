import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';
import 'app_button.dart';
import 'app_card.dart';
import 'app_status_badge.dart';

enum DownloadVisualState {
  idle,
  downloading,
  paused,
  verifying,
  completed,
  failed,
}

/// Reusable download progress card for LLM models and offline voice packs.
class AppDownloadProgressCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final double? progress; // 0.0 to 1.0, or null for indeterminate
  final String? progressDetail; // e.g. "1.2 GB / 2.4 GB • 14 MB/s"
  final DownloadVisualState state;
  final String? errorMessage;
  final VoidCallback? onPrimaryAction;
  final String? primaryActionLabel;
  final VoidCallback? onCancel;
  final VoidCallback? onPauseOrResume;

  const AppDownloadProgressCard({
    super.key,
    required this.title,
    this.subtitle,
    this.progress,
    this.progressDetail,
    this.state = DownloadVisualState.downloading,
    this.errorMessage,
    this.onPrimaryAction,
    this.primaryActionLabel,
    this.onCancel,
    this.onPauseOrResume,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    final (badgeLabel, badgeType, barColor) = switch (state) {
      DownloadVisualState.idle => ('Ready', StatusType.offline, colors.primary),
      DownloadVisualState.downloading => (
        progress != null ? '${(progress!.clamp(0.0, 1.0) * 100).round()}%' : 'Downloading',
        StatusType.info,
        colors.primary,
      ),
      DownloadVisualState.paused => (
        'Paused',
        StatusType.warning,
        tokens.warning.color,
      ),
      DownloadVisualState.verifying => (
        'Verifying',
        StatusType.localAI,
        colors.secondary,
      ),
      DownloadVisualState.completed => (
        'Installed',
        StatusType.success,
        tokens.success.color,
      ),
      DownloadVisualState.failed => (
        'Failed',
        StatusType.error,
        tokens.error.color,
      ),
    };

    final showProgressBar =
        state == DownloadVisualState.downloading ||
        state == DownloadVisualState.paused ||
        state == DownloadVisualState.verifying;

    return AppCard(
      title: title,
      subtitle: subtitle,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colors.primaryContainer.withAlpha(150),
          borderRadius: BorderRadius.circular(AriaRadius.md),
        ),
        child: Icon(
          state == DownloadVisualState.completed
              ? Icons.download_done_rounded
              : state == DownloadVisualState.failed
              ? Icons.error_outline_rounded
              : Icons.downloading_rounded,
          color: state == DownloadVisualState.failed
              ? tokens.error.color
              : colors.primary,
          size: 22,
        ),
      ),
      trailing: AppStatusBadge(label: badgeLabel, type: badgeType),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showProgressBar) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(AriaRadius.pill),
              child: LinearProgressIndicator(
                value: state == DownloadVisualState.verifying
                    ? null
                    : progress?.clamp(0.0, 1.0),
                minHeight: 7,
                color: barColor,
                backgroundColor: colors.surfaceContainerHighest,
              ),
            ),
            if (progressDetail != null) ...[
              const SizedBox(height: AriaSpacing.sm),
              Text(
                progressDetail!,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
          if (state == DownloadVisualState.failed &&
              errorMessage != null &&
              errorMessage!.trim().isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AriaSpacing.md),
              decoration: BoxDecoration(
                color: tokens.error.container,
                borderRadius: BorderRadius.circular(AriaRadius.md),
              ),
              child: Text(
                errorMessage!.trim(),
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.error.onContainer,
                ),
              ),
            ),
          ],
          if (onPrimaryAction != null ||
              onPauseOrResume != null ||
              onCancel != null) ...[
            const SizedBox(height: AriaSpacing.md),
            Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.sm,
              children: [
                if (onPrimaryAction != null && primaryActionLabel != null)
                  AppButton(
                    label: primaryActionLabel!,
                    onPressed: onPrimaryAction,
                    variant: AppButtonVariant.primary,
                    compact: true,
                  ),
                if (onPauseOrResume != null)
                  AppButton(
                    label: state == DownloadVisualState.paused
                        ? 'Resume'
                        : 'Pause',
                    icon: state == DownloadVisualState.paused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    onPressed: onPauseOrResume,
                    variant: AppButtonVariant.outlined,
                    compact: true,
                  ),
                if (onCancel != null)
                  AppButton(
                    label: 'Cancel',
                    onPressed: onCancel,
                    variant: AppButtonVariant.ghost,
                    compact: true,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
