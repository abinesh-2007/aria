import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'aria_layout.dart';
import 'aria_theme_extensions.dart';

/// Purposeful motion tokens, reduced-motion helpers, and tactile
/// microinteraction primitives for **ARIA — LIVING INTELLIGENCE**.
///
/// All animations automatically respect [MediaQuery.maybeDisableAnimationsOf]
/// (falling back to platform accessibility settings above [MaterialApp]) so
/// users with reduced motion enabled experience instant, crisp transitions.
class AriaMotion {
  AriaMotion._();

  static const Duration instant = Duration.zero;
  static const Duration tactile = Duration(milliseconds: 110);
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration standard = Duration(milliseconds: 220);
  static const Duration medium = Duration(milliseconds: 280);
  static const Duration emphasized = Duration(milliseconds: 320);
  static const Duration slow = Duration(milliseconds: 450);

  static const Curve standardCurve = Curves.easeOutCubic;
  static const Curve emphasizedCurve = Curves.easeInOutCubicEmphasized;
  static const Curve decelerateCurve = Curves.easeOutQuart;
  static const Curve tactileCurve = Curves.easeOutCubic;

  /// Returns `true` when the platform or user requests reduced motion.
  ///
  /// Safe to call both inside and above [MaterialApp] (e.g. in root app build).
  static bool isReducedMotion(BuildContext context) {
    final maybeDisabled = MediaQuery.maybeDisableAnimationsOf(context);
    if (maybeDisabled != null) return maybeDisabled;
    return WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
  }

  /// Resolves [normal] duration to [Duration.zero] when reduced motion is active.
  static Duration duration(
    BuildContext context, [
    Duration normal = standard,
  ]) {
    return isReducedMotion(context) ? Duration.zero : normal;
  }

  /// Resolves [normal] curve to [Curves.linear] when reduced motion is active.
  static Curve curve(
    BuildContext context, [
    Curve normal = standardCurve,
  ]) {
    return isReducedMotion(context) ? Curves.linear : normal;
  }
}

/// Subtle tactile press deformation (`0.97` default scale) with optional
/// [HapticFeedback.selectionClick], automatically respecting reduced motion.
///
/// Uses a non-intrusive [Listener] so nested [ElevatedButton], [IconButton],
/// and [InkWell] gestures and ripples remain unaffected.
class AriaTactileScale extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final double pressedScale;
  final Duration duration;
  final Curve curve;
  final bool enableHaptics;
  final VoidCallback? onTap;

  const AriaTactileScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = 0.97,
    this.duration = AriaMotion.tactile,
    this.curve = AriaMotion.tactileCurve,
    this.enableHaptics = true,
    this.onTap,
  });

  @override
  State<AriaTactileScale> createState() => _AriaTactileScaleState();
}

class _AriaTactileScaleState extends State<AriaTactileScale> {
  bool _isPressed = false;

  void _setPressed(bool pressed) {
    if (!mounted || _isPressed == pressed) return;
    setState(() => _isPressed = pressed);
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!widget.enabled) return;
    _setPressed(true);
    if (widget.enableHaptics && !AriaMotion.isReducedMotion(context)) {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  void _handlePointerRelease() {
    if (_isPressed) {
      _setPressed(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content = widget.child;

    if (widget.onTap != null && widget.enabled) {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: content,
      );
    }

    if (!widget.enabled || AriaMotion.isReducedMotion(context)) {
      return content;
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerUp: (_) => _handlePointerRelease(),
      onPointerCancel: (_) => _handlePointerRelease(),
      child: AnimatedScale(
        scale: _isPressed ? widget.pressedScale : 1.0,
        duration: widget.duration,
        curve: widget.curve,
        child: content,
      ),
    );
  }
}

/// Smooth luminous border and outer focus glow transition for text inputs,
/// search bars, and chat composers.
///
/// Tracks focus automatically from an explicit [focusNode], a manual [isFocused]
/// override, or any focusable descendant inside [child]. Uses [BlurStyle.outer]
/// so the glow radiates cleanly outside the surface without tinting transparent
/// interiors, and collapses animation duration to [Duration.zero] under
/// reduced motion.
class AriaFocusGlow extends StatefulWidget {
  final Widget child;
  final FocusNode? focusNode;
  final bool? isFocused;
  final bool hasError;
  final BorderRadius? borderRadius;
  final Color? glowColor;
  final Color? focusedBorderColor;
  final Color? unfocusedBorderColor;
  final Color? backgroundColor;
  final double borderWidth;
  final double focusedBorderWidth;
  final double glowBlurRadius;
  final double glowSpreadRadius;
  final Duration duration;
  final bool drawBorder;
  final EdgeInsetsGeometry? padding;

  const AriaFocusGlow({
    super.key,
    required this.child,
    this.focusNode,
    this.isFocused,
    this.hasError = false,
    this.borderRadius,
    this.glowColor,
    this.focusedBorderColor,
    this.unfocusedBorderColor,
    this.backgroundColor,
    this.borderWidth = 1.0,
    this.focusedBorderWidth = 1.5,
    this.glowBlurRadius = 16.0,
    this.glowSpreadRadius = 0.0,
    this.duration = AriaMotion.fast,
    this.drawBorder = true,
    this.padding,
  });

  @override
  State<AriaFocusGlow> createState() => _AriaFocusGlowState();
}

class _AriaFocusGlowState extends State<AriaFocusGlow> {
  bool _descendantFocused = false;
  bool _nodeFocused = false;

  @override
  void initState() {
    super.initState();
    _attachNode(widget.focusNode);
  }

  @override
  void didUpdateWidget(covariant AriaFocusGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_handleNodeFocusChange);
      _attachNode(widget.focusNode);
    }
  }

  void _attachNode(FocusNode? node) {
    _nodeFocused = node?.hasFocus ?? false;
    node?.addListener(_handleNodeFocusChange);
  }

  void _handleNodeFocusChange() {
    final next = widget.focusNode?.hasFocus ?? false;
    if (mounted && _nodeFocused != next) {
      setState(() => _nodeFocused = next);
    }
  }

  @override
  void dispose() {
    widget.focusNode?.removeListener(_handleNodeFocusChange);
    super.dispose();
  }

  bool get _effectiveFocused =>
      widget.isFocused ??
      (widget.focusNode != null ? _nodeFocused : _descendantFocused);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final focused = _effectiveFocused;
    final isDark = theme.brightness == Brightness.dark;
    final radius = widget.borderRadius ?? AriaRadius.input;

    final activeGlowColor = widget.hasError
        ? colors.error
        : (widget.glowColor ?? tokens.focusGlow);
    final activeBorderColor = widget.hasError
        ? colors.error
        : (focused
            ? (widget.focusedBorderColor ?? colors.primary)
            : (widget.unfocusedBorderColor ?? tokens.luminousBorder));
    final activeBorderWidth = focused || widget.hasError
        ? widget.focusedBorderWidth
        : widget.borderWidth;

    final glowAlpha = widget.hasError
        ? (isDark ? 0.28 : 0.18)
        : (isDark ? 0.24 : 0.16);

    final decorated = AnimatedContainer(
      duration: AriaMotion.duration(context, widget.duration),
      curve: AriaMotion.curve(context, AriaMotion.standardCurve),
      padding: widget.padding,
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        borderRadius: radius,
        border: widget.drawBorder
            ? Border.all(color: activeBorderColor, width: activeBorderWidth)
            : null,
        boxShadow: (focused || widget.hasError)
            ? [
                BoxShadow(
                  color: activeGlowColor.withValues(alpha: glowAlpha),
                  blurRadius: widget.glowBlurRadius,
                  spreadRadius: widget.glowSpreadRadius,
                  blurStyle: BlurStyle.outer,
                ),
              ]
            : const [],
      ),
      child: widget.child,
    );

    if (widget.focusNode != null || widget.isFocused != null) {
      return decorated;
    }

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (hasFocus) {
        if (mounted && _descendantFocused != hasFocus) {
          setState(() => _descendantFocused = hasFocus);
        }
      },
      child: decorated,
    );
  }
}

/// Reduced-motion-aware [AnimatedSwitcher] with subtle fade transition.
class AriaAnimatedSwitcher extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final Curve switchInCurve;
  final Curve switchOutCurve;

  const AriaAnimatedSwitcher({
    super.key,
    required this.child,
    this.duration = AriaMotion.standard,
    this.switchInCurve = AriaMotion.standardCurve,
    this.switchOutCurve = Curves.easeInCubic,
  });

  @override
  Widget build(BuildContext context) {
    if (AriaMotion.isReducedMotion(context)) {
      return child;
    }
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: switchInCurve,
      switchOutCurve: switchOutCurve,
      child: child,
    );
  }
}

/// Subtle entrance fade + vertical micro-slide that collapses to an immediate
/// render when reduced motion is enabled.
class AriaFadeSlideIn extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Duration delay;
  final Offset offset;

  const AriaFadeSlideIn({
    super.key,
    required this.child,
    this.duration = AriaMotion.emphasized,
    this.delay = Duration.zero,
    this.offset = const Offset(0, 0.04),
  });

  @override
  State<AriaFadeSlideIn> createState() => _AriaFadeSlideInState();
}

class _AriaFadeSlideInState extends State<AriaFadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    final curved = CurvedAnimation(
      parent: _controller,
      curve: AriaMotion.decelerateCurve,
    );
    _fade = curved;
    _slide = Tween<Offset>(begin: widget.offset, end: Offset.zero).animate(
      curved,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AriaMotion.isReducedMotion(context)) {
      _controller.value = 1.0;
    } else if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AriaMotion.isReducedMotion(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

/// Smooth expand/collapse container that respects reduced motion.
class AriaAnimatedVisibility extends StatelessWidget {
  final bool visible;
  final Widget child;
  final Duration duration;

  const AriaAnimatedVisibility({
    super.key,
    required this.visible,
    required this.child,
    this.duration = AriaMotion.standard,
  });

  @override
  Widget build(BuildContext context) {
    if (AriaMotion.isReducedMotion(context)) {
      return visible ? child : const SizedBox.shrink();
    }
    return AnimatedSize(
      duration: duration,
      curve: AriaMotion.standardCurve,
      alignment: Alignment.topCenter,
      child: AnimatedOpacity(
        duration: duration,
        opacity: visible ? 1.0 : 0.0,
        child: visible ? child : const SizedBox.shrink(),
      ),
    );
  }
}
