import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_motion.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';

/// Reusable loading indicator with optional status message.
class AppLoadingIndicator extends StatelessWidget {
  final String? message;
  final double size;

  const AppLoadingIndicator({super.key, this.message, this.size = 36.0});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: theme.colorScheme.primary,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: AriaSpacing.lg),
            Text(
              message!,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

/// Reduced-motion-safe shimmer/pulse skeleton block for async loading surfaces.
class AppSkeletonBox extends StatefulWidget {
  final double? width;
  final double height;
  final BorderRadius? borderRadius;

  const AppSkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius,
  });

  @override
  State<AppSkeletonBox> createState() => _AppSkeletonBoxState();
}

class _AppSkeletonBoxState extends State<AppSkeletonBox>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AriaMotion.isReducedMotion(context);
    if (reduced) {
      _controller?.dispose();
      _controller = null;
    } else {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final baseColor = colors.surfaceContainerHigh;
    final highlightColor = colors.surfaceContainerHighest;
    final radius = widget.borderRadius ?? BorderRadius.circular(AriaRadius.sm);

    if (_controller == null) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(color: baseColor, borderRadius: radius),
      );
    }

    return AnimatedBuilder(
      animation: _controller!,
      builder: (context, _) {
        final color = Color.lerp(baseColor, highlightColor, _controller!.value);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(color: color, borderRadius: radius),
        );
      },
    );
  }
}

/// Convenience skeleton card matching [AppCard] geometry.
class AppSkeletonCard extends StatelessWidget {
  final double height;
  final bool showSubtitle;

  const AppSkeletonCard({
    super.key,
    this.height = 104,
    this.showSubtitle = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return Semantics(
      label: 'Loading content',
      child: Container(
        height: height,
        padding: const EdgeInsets.all(AriaSpacing.lg),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: AriaRadius.card,
          border: Border.all(color: tokens.luminousBorder, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const AppSkeletonBox(width: 160, height: 16),
            if (showSubtitle) ...[
              const SizedBox(height: AriaSpacing.sm),
              const AppSkeletonBox(width: double.infinity, height: 12),
              const SizedBox(height: 6),
              const AppSkeletonBox(width: 220, height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

/// Convenience skeleton list row for models, memories, or conversation history.
class AppSkeletonListTile extends StatelessWidget {
  final bool showLeadingAvatar;

  const AppSkeletonListTile({super.key, this.showLeadingAvatar = true});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading item',
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.lg,
          vertical: AriaSpacing.md,
        ),
        child: Row(
          children: [
            if (showLeadingAvatar) ...[
              AppSkeletonBox(
                width: 40,
                height: 40,
                borderRadius: BorderRadius.circular(AriaRadius.pill),
              ),
              const SizedBox(width: AriaSpacing.md),
            ],
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSkeletonBox(width: 150, height: 14),
                  SizedBox(height: AriaSpacing.sm),
                  AppSkeletonBox(width: double.infinity, height: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
