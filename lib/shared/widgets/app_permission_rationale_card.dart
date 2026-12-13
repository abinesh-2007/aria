import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';
import 'app_button.dart';
import 'app_card.dart';
import 'app_status_badge.dart';

enum PermissionCardStatus { notGranted, granted, permanentlyDenied }

/// Reusable permission rationale card for Microphone, Bluetooth, and
/// Notification Access flows with clear privacy reassurance and >= 48dp CTAs.
class AppPermissionRationaleCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String rationale;
  final String? privacyNote;
  final PermissionCardStatus status;
  final String grantLabel;
  final String openSettingsLabel;
  final VoidCallback? onRequestPermission;
  final VoidCallback? onOpenSettings;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  const AppPermissionRationaleCard({
    super.key,
    required this.icon,
    required this.title,
    required this.rationale,
    this.privacyNote,
    this.status = PermissionCardStatus.notGranted,
    this.grantLabel = 'Allow Permission',
    this.openSettingsLabel = 'Open Settings',
    this.onRequestPermission,
    this.onOpenSettings,
    this.secondaryLabel,
    this.onSecondary,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    final (badgeLabel, badgeType) = switch (status) {
      PermissionCardStatus.granted => ('Granted', StatusType.success),
      PermissionCardStatus.notGranted => ('Needed', StatusType.warning),
      PermissionCardStatus.permanentlyDenied => ('Blocked', StatusType.error),
    };

    return AppCard(
      title: title,
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: status == PermissionCardStatus.granted
              ? tokens.success.container
              : colors.primaryContainer,
          borderRadius: BorderRadius.circular(AriaRadius.md),
        ),
        child: Icon(
          icon,
          size: 22,
          color: status == PermissionCardStatus.granted
              ? tokens.success.onContainer
              : colors.onPrimaryContainer,
        ),
      ),
      trailing: AppStatusBadge(label: badgeLabel, type: badgeType),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            rationale,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (privacyNote != null && privacyNote!.trim().isNotEmpty) ...[
            const SizedBox(height: AriaSpacing.md),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.md,
                vertical: AriaSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AriaRadius.sm),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 16,
                    color: tokens.success.color,
                  ),
                  const SizedBox(width: AriaSpacing.sm),
                  Expanded(
                    child: Text(
                      privacyNote!.trim(),
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (status != PermissionCardStatus.granted) ...[
            const SizedBox(height: AriaSpacing.lg),
            Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.sm,
              children: [
                if (status == PermissionCardStatus.permanentlyDenied &&
                    onOpenSettings != null)
                  AppButton(
                    label: openSettingsLabel,
                    icon: Icons.settings_outlined,
                    onPressed: onOpenSettings,
                    variant: AppButtonVariant.primary,
                    compact: true,
                  )
                else if (onRequestPermission != null)
                  AppButton(
                    label: grantLabel,
                    icon: Icons.check_circle_outline_rounded,
                    onPressed: onRequestPermission,
                    variant: AppButtonVariant.primary,
                    compact: true,
                  ),
                if (secondaryLabel != null && onSecondary != null)
                  AppButton(
                    label: secondaryLabel!,
                    onPressed: onSecondary,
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
