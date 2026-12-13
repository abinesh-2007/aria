import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';
import 'app_button.dart';

/// Shows a themed ARIA P10 modal bottom sheet with safe-area and keyboard
/// awareness.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool isDismissible = true,
  bool enableDrag = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: AriaRadius.sheet),
    builder: builder,
  );
}

/// Reusable Material 3 bottom sheet shell with title, optional subtitle,
/// scrollable body, keyboard inset padding, and optional pinned footer actions.
class AppBottomSheet extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget child;
  final Widget? footer;
  final bool showCloseButton;
  final double maxHeightFactor;

  const AppBottomSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    required this.child,
    this.footer,
    this.showCloseButton = true,
    this.maxHeightFactor = 0.88,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final bottomInset = AriaLayout.bottomSafeInset(
      context,
      extra: AriaSpacing.lg,
    );
    final maxHeight = MediaQuery.sizeOf(context).height * maxHeightFactor;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AriaSpacing.xl,
                AriaSpacing.xs,
                AriaSpacing.md,
                AriaSpacing.md,
              ),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(AriaRadius.md),
                        border: Border.all(
                          color: colors.primary.withValues(alpha: 0.28),
                          width: 1,
                        ),
                      ),
                      child: Icon(
                        icon,
                        size: 20,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: AriaSpacing.md),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          textHeightBehavior:
                              AriaTypography.multilingualHeightBehavior,
                          style: theme.textTheme.titleLarge,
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
                  if (showCloseButton)
                    AppIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.subtleBorder),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.xl,
                  vertical: AriaSpacing.lg,
                ),
                child: child,
              ),
            ),
            if (footer != null) ...[
              Divider(height: 1, color: tokens.subtleBorder),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AriaSpacing.xl,
                  AriaSpacing.md,
                  AriaSpacing.xl,
                  0,
                ),
                child: footer!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
