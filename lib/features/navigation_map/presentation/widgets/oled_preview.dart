import 'dart:typed_data';
import 'package:flutter/material.dart';

/// Renders the exact 1,024-byte SSD1306 128x64 monochrome OLED framebuffer
/// (8 vertical pages, LSB top pixel, 1 = blue pixel on) inside an adaptive OLED bezel.
class OledPreview extends StatelessWidget {
  final Uint8List frameBytes;
  final String? badgeLabel;

  const OledPreview({
    super.key,
    required this.frameBytes,
    this.badgeLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF060B14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF38BDF8).withValues(alpha: 0.08),
            blurRadius: 14,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: Color(0xFF38BDF8),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'SSD1306 128×64 OLED PREVIEW',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: const Color(0xFF94A3B8),
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (badgeLabel != null) ...[
                const SizedBox(width: 6),
                Text(
                  badgeLabel!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: const Color(0xFF38BDF8),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Container(
              color: const Color(0xFF02060E),
              child: AspectRatio(
                aspectRatio: 2.0, // Exact 128:64
                child: CustomPaint(
                  painter: _Ssd1306Painter(frameBytes),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Ssd1306Painter extends CustomPainter {
  final Uint8List frameBytes;
  const _Ssd1306Painter(this.frameBytes);

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = const Color(0xFF02060E);
    canvas.drawRect(Offset.zero & size, bgPaint);

    if (frameBytes.length < 1024) return;

    final pxW = size.width / 128.0;
    final pxH = size.height / 64.0;
    final pixelPaint = Paint()
      ..color = const Color(0xFF38BDF8) // SSD1306 monochrome blue
      ..style = PaintingStyle.fill;

    for (var page = 0; page < 8; page++) {
      final pageOffset = page * 128;
      for (var x = 0; x < 128; x++) {
        final byte = frameBytes[pageOffset + x];
        if (byte == 0) continue;
        for (var bit = 0; bit < 8; bit++) {
          if (((byte >> bit) & 1) != 0) {
            final y = (page << 3) + bit;
            canvas.drawRect(
              Rect.fromLTWH(x * pxW, y * pxH, pxW + 0.15, pxH + 0.15),
              pixelPaint,
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Ssd1306Painter oldDelegate) {
    if (identical(oldDelegate.frameBytes, frameBytes)) return false;
    if (oldDelegate.frameBytes.length != frameBytes.length) return true;
    for (var i = 0; i < frameBytes.length; i++) {
      if (oldDelegate.frameBytes[i] != frameBytes[i]) return true;
    }
    return false;
  }
}
