import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/aria_layout.dart';
import '../../core/theme/aria_motion.dart';
import '../../core/theme/aria_theme_extensions.dart';
import '../../core/theme/aria_typography.dart';

enum VoiceActivityPhase { idle, listening, thinking, speaking, muted }

/// Animated voice activity waveform indicator for listening, thinking, and
/// speaking states. Automatically falls back to a calm static indicator when
/// [MediaQuery.disableAnimationsOf] is true.
class AppVoiceActivityIndicator extends StatefulWidget {
  final VoiceActivityPhase phase;

  /// Optional normalized microphone/playback amplitude in `0.0..1.0`.
  final double? amplitude;
  final String? label;
  final int barCount;
  final double maxBarHeight;
  final double barWidth;
  final Color? color;

  const AppVoiceActivityIndicator({
    super.key,
    required this.phase,
    this.amplitude,
    this.label,
    this.barCount = 5,
    this.maxBarHeight = 26,
    this.barWidth = 4,
    this.color,
  });

  @override
  State<AppVoiceActivityIndicator> createState() =>
      _AppVoiceActivityIndicatorState();
}

class _AppVoiceActivityIndicatorState extends State<AppVoiceActivityIndicator>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  bool get _shouldAnimate =>
      widget.phase == VoiceActivityPhase.listening ||
      widget.phase == VoiceActivityPhase.thinking ||
      widget.phase == VoiceActivityPhase.speaking;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant AppVoiceActivityIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      _syncController();
    }
  }

  void _syncController() {
    final reduced = AriaMotion.isReducedMotion(context);
    if (reduced || !_shouldAnimate) {
      _controller?.stop();
      return;
    }
    _controller ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (!_controller!.isAnimating) {
      _controller!.repeat();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final reduced = AriaMotion.isReducedMotion(context);

    final activeColor = widget.color ??
        switch (widget.phase) {
          VoiceActivityPhase.listening => colors.primary,
          VoiceActivityPhase.thinking => colors.secondary,
          VoiceActivityPhase.speaking => tokens.success.color,
          VoiceActivityPhase.muted => tokens.error.color,
          VoiceActivityPhase.idle => colors.onSurfaceVariant.withAlpha(130),
        };

    final semanticText = widget.label ??
        switch (widget.phase) {
          VoiceActivityPhase.listening => 'Listening',
          VoiceActivityPhase.thinking => 'Thinking',
          VoiceActivityPhase.speaking => 'Speaking',
          VoiceActivityPhase.muted => 'Microphone muted',
          VoiceActivityPhase.idle => 'Voice idle',
        };

    Widget buildBars(double t) {
      final amp = (widget.amplitude ?? 0.65).clamp(0.15, 1.0);
      final minBar = math.max(5.0, widget.maxBarHeight * 0.24);

      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: List.generate(widget.barCount, (index) {
          final centerDist =
              (index - (widget.barCount - 1) / 2).abs() /
              math.max(1, (widget.barCount - 1) / 2);
          final envelope = 1.0 - (centerDist * 0.45);

          double height;
          if (!_shouldAnimate) {
            height = minBar;
          } else if (reduced) {
            height =
                minBar + (widget.maxBarHeight - minBar) * 0.55 * envelope;
          } else {
            final wave =
                0.5 + 0.5 * math.sin((t * 2 * math.pi) + (index * 0.9));
            height =
                minBar +
                (widget.maxBarHeight - minBar) * wave * amp * envelope;
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Container(
              width: widget.barWidth,
              height: height,
              decoration: BoxDecoration(
                color: activeColor,
                borderRadius: BorderRadius.circular(AriaRadius.pill),
                boxShadow: (_shouldAnimate && !reduced)
                    ? [
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.34),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
            ),
          );
        }),
      );
    }

    final waveform = (_controller != null && _shouldAnimate && !reduced)
        ? AnimatedBuilder(
            animation: _controller!,
            builder: (context, _) => buildBars(_controller!.value),
          )
        : buildBars(0);

    return Semantics(
      label: semanticText,
      liveRegion: _shouldAnimate,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: widget.maxBarHeight,
            child: Center(child: waveform),
          ),
          if (widget.label != null) ...[
            const SizedBox(width: AriaSpacing.sm),
            Text(
              widget.label!,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.labelMedium?.copyWith(
                color: activeColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
