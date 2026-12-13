import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_motion.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';
import 'app_bottom_sheet.dart';
import 'app_button.dart';

enum HelpTileTone { info, tip, warning, privacy }

/// Contextual help callout or expandable FAQ/explanation tile with semantic
/// styling and reduced-motion-safe expand/collapse.
class AppTooltipHelpTile extends StatefulWidget {
  final String title;
  final String body;
  final HelpTileTone tone;
  final IconData? icon;
  final bool expandable;
  final bool initiallyExpanded;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AppTooltipHelpTile({
    super.key,
    required this.title,
    required this.body,
    this.tone = HelpTileTone.info,
    this.icon,
    this.expandable = false,
    this.initiallyExpanded = false,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<AppTooltipHelpTile> createState() => _AppTooltipHelpTileState();
}

class _AppTooltipHelpTileState extends State<AppTooltipHelpTile> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = !widget.expandable || widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AriaThemeTokens.of(context);

    final (fg, bg, border, defaultIcon) = switch (widget.tone) {
      HelpTileTone.info => (
        tokens.info.onContainer,
        tokens.info.container.withAlpha(180),
        tokens.info.color.withAlpha(65),
        Icons.info_outline_rounded,
      ),
      HelpTileTone.tip => (
        theme.colorScheme.onPrimaryContainer,
        theme.colorScheme.primaryContainer.withAlpha(150),
        theme.colorScheme.primary.withAlpha(60),
        Icons.lightbulb_outline_rounded,
      ),
      HelpTileTone.warning => (
        tokens.warning.onContainer,
        tokens.warning.container.withAlpha(190),
        tokens.warning.color.withAlpha(70),
        Icons.warning_amber_rounded,
      ),
      HelpTileTone.privacy => (
        tokens.success.onContainer,
        tokens.success.container.withAlpha(170),
        tokens.success.color.withAlpha(65),
        Icons.verified_user_outlined,
      ),
    };

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(widget.icon ?? defaultIcon, size: 19, color: fg),
        const SizedBox(width: AriaSpacing.sm),
        Expanded(
          child: Text(
            widget.title,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.titleSmall?.copyWith(color: fg),
          ),
        ),
        if (widget.expandable)
          Icon(
            _expanded
                ? Icons.keyboard_arrow_up_rounded
                : Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: fg,
          ),
      ],
    );

    final bodyContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AriaSpacing.sm),
        Text(
          widget.body,
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.bodySmall?.copyWith(
            color: fg.withAlpha(230),
          ),
        ),
        if (widget.actionLabel != null && widget.onAction != null) ...[
          const SizedBox(height: AriaSpacing.sm),
          TextButton(
            onPressed: widget.onAction,
            style: TextButton.styleFrom(
              foregroundColor: fg,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              minimumSize: const Size(
                AriaSpacing.minTouchTarget,
                AriaSpacing.minTouchTarget,
              ),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            child: Text(widget.actionLabel!),
          ),
        ],
      ],
    );

    final content = Padding(
      padding: const EdgeInsets.all(AriaSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AriaSpacing.minTouchTarget - AriaSpacing.md,
            ),
            child: header,
          ),
          if (widget.expandable)
            AriaAnimatedVisibility(visible: _expanded, child: bodyContent)
          else
            bodyContent,
        ],
      ),
    );

    final card = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AriaRadius.md),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.expandable
          ? Semantics(
              button: true,
              expanded: _expanded,
              label: widget.title,
              child: InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: content,
              ),
            )
          : content,
    );

    return widget.expandable
        ? AriaTactileScale(pressedScale: 0.985, child: card)
        : card;
  }
}

/// Accessible >= 48dp help button that opens a clean contextual explanation
/// bottom sheet on tap (and shows a tooltip on long press).
class AppInfoTooltipButton extends StatelessWidget {
  final String title;
  final String explanation;
  final String tooltip;

  const AppInfoTooltipButton({
    super.key,
    required this.title,
    required this.explanation,
    this.tooltip = 'More info',
  });

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: Icons.help_outline_rounded,
      tooltip: tooltip,
      semanticLabel: '$tooltip: $title',
      iconSize: 20,
      onPressed: () {
        showAppBottomSheet<void>(
          context: context,
          builder: (ctx) => AppBottomSheet(
            title: title,
            icon: Icons.info_outline_rounded,
            child: Text(
              explanation,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: Theme.of(ctx).textTheme.bodyMedium,
            ),
          ),
        );
      },
    );
  }
}
