import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../domain/companion_state.dart';
import '../../domain/sentient_catalog.dart';

/// Deterministic 240x240 circular TFT simulator preview matching the Codex
/// SENTIENT geometry & palettes. Explicitly labeled as simulated state preview.
class SentientCircularPreview extends StatelessWidget {
  final CompanionState state;
  final double size;

  const SentientCircularPreview({
    super.key,
    required this.state,
    this.size = 180,
  });

  @override
  Widget build(BuildContext context) {
    final theme = findSentientTheme(state.themeId);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: theme.background,
            border: Border.all(
              color: theme.primary.withValues(alpha: 0.45),
              width: 2.5,
            ),
            boxShadow: [
              BoxShadow(
                color: theme.primary.withValues(alpha: 0.18),
                blurRadius: 16,
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: CustomPaint(
            painter: _SentientPreviewPainter(state: state, theme: theme),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Simulated Preview • ${state.currentExpression} • ${theme.name}',
          style: Theme.of(context).textTheme.labelSmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _SentientPreviewPainter extends CustomPainter {
  final CompanionState state;
  final SentientThemeMeta theme;

  _SentientPreviewPainter({required this.state, required this.theme});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final scale = size.width / 240.0;

    canvas.drawCircle(
      Offset(cx, cy),
      size.width / 2,
      Paint()..color = theme.background,
    );

    if (state.displayMode == CompanionDisplayMode.battery) {
      _paintBattery(canvas, cx, cy, scale);
      return;
    }
    if (state.displayMode == CompanionDisplayMode.musicDashboard &&
        state.media.status != 'stopped') {
      _paintMusic(canvas, cx, cy, scale);
      return;
    }

    // Pure Orbit / SENTIENT twin eyes
    final primaryPaint = Paint()
      ..color = theme.primary
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6.6 * scale;
    final secondaryPaint = Paint()
      ..color = theme.secondary
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5.5 * scale;
    final irisPaint = Paint()..color = theme.secondary;
    final hiPaint = Paint()..color = theme.highlight;

    // Optional halo
    if (state.haloIntensity > 5) {
      final haloPaint = Paint()
        ..color = theme.primary.withValues(alpha: (state.haloIntensity / 100.0) * 0.7)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.2 * scale;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: 108 * scale),
        -2.2,
        0.72,
        false,
        haloPaint,
      );
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: 108 * scale),
        math.pi - 2.2,
        0.72,
        false,
        haloPaint,
      );
    }

    final expr = state.currentExpression.toLowerCase();
    final isSleeping = expr == 'sleeping';
    final isHappy = expr == 'happy' || expr == 'joyful' || expr == 'laughing';
    final isLove = expr == 'love' || expr == 'heart_burst' || expr == 'romantic';

    for (final side in [-1.0, 1.0]) {
      final ex = (120.0 + side * 43.0) * scale;
      final ey = 119.0 * scale;
      if (isSleeping) {
        final path = Path()
          ..moveTo(ex - 24 * scale, ey)
          ..quadraticBezierTo(ex, ey + 14 * scale, ex + 24 * scale, ey);
        canvas.drawPath(path, primaryPaint);
        continue;
      }
      final rect = Rect.fromCenter(
        center: Offset(ex, ey),
        width: 56 * scale,
        height: (isHappy ? 42 : 62) * scale,
      );
      canvas.drawArc(rect, 0.84, 4.96, false, primaryPaint);
      canvas.drawArc(rect, 0.055, 0.435, false, secondaryPaint);

      // Iris & Catchlight
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(ex, ey),
          width: 20 * scale,
          height: 26 * scale,
        ),
        isLove ? (Paint()..color = theme.highlight) : irisPaint,
      );
      canvas.drawCircle(
        Offset(ex - 3.5 * scale, ey - 5 * scale),
        2.6 * scale,
        hiPaint,
      );
    }

    // Battery overlay badge
    if (state.battery != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${state.battery!.isCharging ? 'CHG' : 'BAT'} ${state.battery!.percentage}%',
          style: TextStyle(color: const Color(0xFFA1B7BD), fontSize: 11 * scale, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, 194 * scale));
    }
  }

  void _paintBattery(Canvas canvas, double cx, double cy, double scale) {
    final pct = state.battery?.percentage ?? 0;
    final track = Paint()
      ..color = const Color(0xFFA1B7BD).withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6 * scale;
    final fill = Paint()
      ..color = theme.primary
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6 * scale;
    final rect = Rect.fromCircle(center: Offset(cx, cy - 3 * scale), radius: 84 * scale);
    canvas.drawArc(rect, math.pi * 0.76, math.pi * 1.48, false, track);
    canvas.drawArc(rect, math.pi * 0.76, math.pi * 1.48 * (pct / 100.0), false, fill);
    final tp = TextPainter(
      text: TextSpan(
        text: '$pct%',
        style: TextStyle(color: const Color(0xFFE8F0EE), fontSize: 34 * scale, fontWeight: FontWeight.bold),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
  }

  void _paintMusic(Canvas canvas, double cx, double cy, double scale) {
    canvas.drawCircle(
      Offset(112 * scale, 93 * scale),
      44 * scale,
      Paint()..color = theme.secondary.withValues(alpha: 0.35),
    );
    canvas.drawCircle(
      Offset(112 * scale, 93 * scale),
      16 * scale,
      Paint()..color = theme.primary,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: state.media.title.isEmpty ? 'Music' : state.media.title,
        style: TextStyle(color: const Color(0xFFE8F0EE), fontSize: 13 * scale, fontWeight: FontWeight.w600),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 170 * scale);
    tp.paint(canvas, Offset(cx - tp.width / 2, 152 * scale));
  }

  @override
  bool shouldRepaint(covariant _SentientPreviewPainter oldDelegate) {
    return oldDelegate.state != state || oldDelegate.theme.id != theme.id;
  }
}
