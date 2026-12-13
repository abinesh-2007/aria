import 'package:flutter/material.dart';

/// Consistent 4dp-based spacing scale for ARIA P10.
class AriaSpacing {
  AriaSpacing._();

  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  /// Standard horizontal page gutter on compact phones.
  static const double pageHorizontalCompact = 16;

  /// Standard horizontal page gutter on medium/expanded screens.
  static const double pageHorizontalMedium = 24;

  /// Standard minimum accessible touch target dimension (Material & WCAG).
  static const double minTouchTarget = 48;
}

/// Consistent corner radius tokens for ARIA P10.
class AriaRadius {
  AriaRadius._();

  static const double xs = 8;
  static const double sm = 10;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double pill = 999;

  static final BorderRadius card = BorderRadius.circular(lg);
  static final BorderRadius button = BorderRadius.circular(md);
  static final BorderRadius input = BorderRadius.circular(lg);
  static const BorderRadius sheet = BorderRadius.vertical(
    top: Radius.circular(xxl),
  );
  static final BorderRadius dialog = BorderRadius.circular(xl);
  static final BorderRadius badge = BorderRadius.circular(pill);
}

/// Adaptive screen size classes for phone vs. tablet/landscape layouts.
enum AriaWindowSizeClass { compact, medium, expanded }

/// Layout utilities for adaptive breakpoints, safe-area insets, and
/// guaranteed >= 48dp accessible touch targets.
class AriaLayout {
  AriaLayout._();

  static AriaWindowSizeClass sizeClassOf(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 840) return AriaWindowSizeClass.expanded;
    if (width >= 600) return AriaWindowSizeClass.medium;
    return AriaWindowSizeClass.compact;
  }

  static double horizontalGutter(BuildContext context) {
    return switch (sizeClassOf(context)) {
      AriaWindowSizeClass.compact => AriaSpacing.pageHorizontalCompact,
      AriaWindowSizeClass.medium => AriaSpacing.pageHorizontalMedium,
      AriaWindowSizeClass.expanded => AriaSpacing.xxxl,
    };
  }

  /// Returns bottom inset combining system gesture bar + keyboard inset
  /// so bottom sheets and composers never clip under system bars.
  static double bottomSafeInset(BuildContext context, {double extra = 0}) {
    final padding = MediaQuery.paddingOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    return (viewInsets.bottom > 0 ? viewInsets.bottom : padding.bottom) + extra;
  }
}

/// Ensures any interactive control meets the >= 48x48dp accessible touch target
/// size without distorting compact visual icons.
class AriaTouchTarget extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final String? tooltip;
  final BorderRadius? borderRadius;
  final double minSize;

  const AriaTouchTarget({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.tooltip,
    this.borderRadius,
    this.minSize = AriaSpacing.minTouchTarget,
  });

  @override
  Widget build(BuildContext context) {
    Widget content = ConstrainedBox(
      constraints: BoxConstraints(minWidth: minSize, minHeight: minSize),
      child: Center(widthFactor: 1, heightFactor: 1, child: child),
    );

    if (onTap != null || onLongPress != null) {
      content = InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: borderRadius ?? BorderRadius.circular(AriaRadius.md),
        child: content,
      );
    }

    if (tooltip != null && tooltip!.isNotEmpty) {
      content = Tooltip(message: tooltip!, child: content);
    }

    if (semanticLabel != null && semanticLabel!.isNotEmpty) {
      content = Semantics(
        button: onTap != null || onLongPress != null,
        label: semanticLabel,
        child: content,
      );
    }

    return content;
  }
}

/// Safe-area wrapper with optional adaptive horizontal gutter and max-width
/// centering for tablets / landscape devices.
class AriaSafeContent extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final bool top;
  final bool bottom;
  final bool includeHorizontalGutter;
  final EdgeInsetsGeometry? extraPadding;

  const AriaSafeContent({
    super.key,
    required this.child,
    this.maxWidth = 720,
    this.top = false,
    this.bottom = true,
    this.includeHorizontalGutter = true,
    this.extraPadding,
  });

  @override
  Widget build(BuildContext context) {
    final gutter = includeHorizontalGutter
        ? AriaLayout.horizontalGutter(context)
        : 0.0;

    return SafeArea(
      top: top,
      bottom: bottom,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter).add(
              extraPadding ?? EdgeInsets.zero,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
