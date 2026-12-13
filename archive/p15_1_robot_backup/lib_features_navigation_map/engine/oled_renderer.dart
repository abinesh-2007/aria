import 'dart:math' as math;
import 'dart:typed_data';

import '../domain/nav_models.dart';
import '../domain/navigation_state.dart';

class OledRenderInput {
  final GeoPoint center;
  final double headingDeg;
  final double metersPerPixel;
  final List<GeoPoint> activeRoute;
  final int matchedSegmentIndex;
  final List<RoadSegment> surroundingRoads;
  final List<BuildingFootprint> buildings;
  final NavManeuverType upcomingManeuver;
  final double? nextTurnDistanceMeters;
  final double? speedKmh;
  final int? batteryPercent;
  final bool isCharging;
  final bool isBleConnected;
  final bool gpsLost;
  final bool isOffRoute;
  final bool isArrived;
  final bool mapDataUnavailable;

  const OledRenderInput({
    required this.center,
    required this.headingDeg,
    required this.metersPerPixel,
    required this.activeRoute,
    this.matchedSegmentIndex = 0,
    this.surroundingRoads = const [],
    this.buildings = const [],
    required this.upcomingManeuver,
    this.nextTurnDistanceMeters,
    this.speedKmh,
    this.batteryPercent,
    this.isCharging = false,
    this.isBleConnected = true,
    this.gpsLost = false,
    this.isOffRoute = false,
    this.isArrived = false,
    this.mapDataUnavailable = false,
  });
}

/// Pure-Dart deterministic 128x64 monochrome SSD1306 renderer mirroring the native
/// Kotlin [MiniMapRenderer]. Used for golden image tests and Developer Test Mode
/// simulations without polluting real navigation tracking.
class OledMiniMapRenderer {
  static const int width = 128;
  static const int height = 64;
  static const int frameBytes = 1024;
  static const int topBarBottom = 11;
  static const int markerX = 64;
  static const int markerY = 46;

  static Uint8List render(OledRenderInput input) {
    final buf = Uint8List(frameBytes);

    final cosLat = math.cos(input.center.lat * math.pi / 180.0).clamp(0.1, 1.0);
    final headingRad = input.headingDeg * math.pi / 180.0;
    final cosH = math.cos(headingRad);
    final sinH = math.sin(headingRad);
    final scale = 1.0 / input.metersPerPixel.clamp(1.0, 20.0);

    (int, int) toScreen(GeoPoint p) {
      final eastM = (p.lon - input.center.lon) * 111320.0 * cosLat;
      final northM = (p.lat - input.center.lat) * 111320.0;
      final rightM = eastM * cosH - northM * sinH;
      final forwardM = eastM * sinH + northM * cosH;
      final sx = markerX + (rightM * scale).round();
      final sy = markerY - (forwardM * scale).round();
      return (sx, sy);
    }

    for (final b in input.buildings) {
      if (b.points.length < 3) continue;
      for (var i = 0; i < b.points.length; i++) {
        final (x0, y0) = toScreen(b.points[i]);
        final (x1, y1) = toScreen(b.points[(i + 1) % b.points.length]);
        _drawClippedLine(buf, x0, y0, x1, y1, topBarBottom + 1, height - 1, 1);
      }
    }

    for (final road in input.surroundingRoads) {
      if (road.points.length < 2) continue;
      for (var i = 0; i < road.points.length - 1; i++) {
        final (x0, y0) = toScreen(road.points[i]);
        final (x1, y1) = toScreen(road.points[i + 1]);
        _drawClippedLine(buf, x0, y0, x1, y1, topBarBottom + 1, height - 1, 1);
      }
    }

    if (input.activeRoute.length >= 2) {
      final split = input.matchedSegmentIndex.clamp(0, input.activeRoute.length - 1);
      for (var i = 0; i < split; i++) {
        final (x0, y0) = toScreen(input.activeRoute[i]);
        final (x1, y1) = toScreen(input.activeRoute[i + 1]);
        _drawClippedDashedLine(buf, x0, y0, x1, y1, topBarBottom + 1, height - 1);
      }
      for (var i = split; i < input.activeRoute.length - 1; i++) {
        final (x0, y0) = toScreen(input.activeRoute[i]);
        final (x1, y1) = toScreen(input.activeRoute[i + 1]);
        _drawClippedLine(buf, x0, y0, x1, y1, topBarBottom + 1, height - 1, 3);
      }
    }

    if (input.mapDataUnavailable &&
        input.activeRoute.isEmpty &&
        input.surroundingRoads.isEmpty) {
      _drawMapUnavailableFallback(buf, input.upcomingManeuver);
    } else {
      _drawPositionMarker(buf, markerX, markerY);
    }

    if (input.gpsLost) {
      _fillRect(buf, 34, 13, 60, 9, false);
      _drawRect(buf, 34, 13, 60, 9, true);
      _drawText3x5(buf, 40, 15, 'NO GPS', true);
    } else if (input.isOffRoute) {
      _fillRect(buf, 32, 13, 64, 9, false);
      _drawRect(buf, 32, 13, 64, 9, true);
      _drawText3x5(buf, 38, 15, 'OFF ROUTE', true);
    } else if (input.isArrived) {
      _fillRect(buf, 36, 13, 56, 9, false);
      _drawRect(buf, 36, 13, 56, 9, true);
      _drawText3x5(buf, 43, 15, 'ARRIVED', true);
    }

    _drawSpeedWidget(buf, input.speedKmh);

    _fillRect(buf, 0, 0, width, topBarBottom, false);
    _drawHLine(buf, 0, width - 1, topBarBottom - 1, true);
    _drawManeuverIcon(buf, 1, 1, input.upcomingManeuver);
    final distText = input.gpsLost
        ? '--'
        : formatTurnDistance(input.nextTurnDistanceMeters, input.isArrived);
    _drawText5x7(buf, 13, 2, distText, true);
    _drawBluetoothIcon(buf, 77, 2, input.isBleConnected);
    _drawBatteryWidget(buf, 85, 2, input.batteryPercent, input.isCharging);

    return buf;
  }

  static bool getPixel(Uint8List buf, int x, int y) {
    if (x < 0 || x >= width || y < 0 || y >= height) return false;
    final idx = (y >> 3) * width + x;
    return ((buf[idx] >> (y & 7)) & 1) == 1;
  }

  static void setPixel(Uint8List buf, int x, int y, bool on) {
    if (x < 0 || x >= width || y < 0 || y >= height) return;
    final idx = (y >> 3) * width + x;
    final mask = 1 << (y & 7);
    if (on) {
      buf[idx] = buf[idx] | mask;
    } else {
      buf[idx] = buf[idx] & ~mask;
    }
  }

  static String formatTurnDistance(double? meters, bool isArrived) {
    if (isArrived) return 'ARR';
    if (meters == null || !meters.isFinite) return '--';
    final m = meters.round().clamp(0, 999999);
    if (m < 1000) {
      return m < 20 ? '${m}m' : '${(m ~/ 10) * 10}m';
    }
    if (m < 10000) {
      final tenths = (m / 100.0).round();
      return '${tenths ~/ 10}.${tenths % 10}k';
    }
    return '${(m / 1000.0).round()}k';
  }

  static void _fillRect(Uint8List buf, int x, int y, int w, int h, bool on) {
    for (var yy = y; yy < y + h; yy++) {
      for (var xx = x; xx < x + w; xx++) {
        setPixel(buf, xx, yy, on);
      }
    }
  }

  static void _drawRect(Uint8List buf, int x, int y, int w, int h, bool on) {
    _drawHLine(buf, x, x + w - 1, y, on);
    _drawHLine(buf, x, x + w - 1, y + h - 1, on);
    _drawVLine(buf, x, y, y + h - 1, on);
    _drawVLine(buf, x + w - 1, y, y + h - 1, on);
  }

  static void _drawHLine(Uint8List buf, int x0, int x1, int y, bool on) {
    final a = math.min(x0, x1);
    final b = math.max(x0, x1);
    for (var x = a; x <= b; x++) {
      setPixel(buf, x, y, on);
    }
  }

  static void _drawVLine(Uint8List buf, int x, int y0, int y1, bool on) {
    final a = math.min(y0, y1);
    final b = math.max(y0, y1);
    for (var y = a; y <= b; y++) {
      setPixel(buf, x, y, on);
    }
  }

  static void _drawPositionMarker(Uint8List buf, int cx, int cy) {
    for (var dy = -6; dy <= 5; dy++) {
      final hw = (dy <= -3
              ? (dy + 6) + 1
              : dy <= 2
                  ? (dy + 6)
                  : 5 - (dy - 2))
          .clamp(1, 7);
      for (var dx = -hw; dx <= hw; dx++) {
        setPixel(buf, cx + dx, cy + dy, false);
      }
    }
    const rows = [
      (-4, 0),
      (-3, 1),
      (-2, 1),
      (-1, 2),
      (0, 2),
      (1, 3),
      (2, 3),
      (3, 1),
    ];
    for (final (dy, hw) in rows) {
      for (var dx = -hw; dx <= hw; dx++) {
        if (dy == 3 && dx == 0) continue;
        setPixel(buf, cx + dx, cy + dy, true);
      }
    }
  }

  static void _drawMapUnavailableFallback(
    Uint8List buf,
    NavManeuverType maneuver,
  ) {
    _drawManeuverIcon(buf, 55, 22, maneuver, scale: 2);
    _drawText3x5(buf, 42, 44, 'MAP OFFLINE', true);
  }

  static void _drawSpeedWidget(Uint8List buf, double? speedKmh) {
    final label = speedKmh?.round().clamp(0, 299).toString() ?? '--';
    const boxW = 36;
    const boxH = 14;
    const bx = width - boxW;
    const by = height - boxH;
    _fillRect(buf, bx, by, boxW, boxH, false);
    _drawHLine(buf, bx, width - 1, by, true);
    _drawVLine(buf, bx, by, height - 1, true);
    _drawText5x7(buf, bx + 3, by + 4, label, true);
    _drawText3x5(buf, width - 13, by + 6, 'KM', true);
  }

  static void _drawBluetoothIcon(Uint8List buf, int x, int y, bool connected) {
    _drawVLine(buf, x + 2, y, y + 6, true);
    setPixel(buf, x + 3, y + 1, true);
    setPixel(buf, x + 4, y + 2, true);
    setPixel(buf, x + 3, y + 3, true);
    setPixel(buf, x + 1, y + 2, true);
    setPixel(buf, x + 1, y + 4, true);
    setPixel(buf, x + 3, y + 5, true);
    setPixel(buf, x + 4, y + 4, true);
    if (!connected) {
      for (var i = 0; i <= 5; i++) {
        setPixel(buf, x + i, y + 6 - i, false);
      }
    }
  }

  static void _drawBatteryWidget(
    Uint8List buf,
    int x,
    int y,
    int? pct,
    bool charging,
  ) {
    final safePct = pct?.clamp(0, 100);
    _drawRect(buf, x, y, 9, 7, true);
    _drawVLine(buf, x + 9, y + 2, y + 4, true);
    if (safePct != null) {
      final fillCols = (((safePct * 5) + 50) ~/ 100).clamp(0, 5);
      for (var c = 0; c < fillCols; c++) {
        _drawVLine(buf, x + 2 + c, y + 2, y + 4, true);
      }
    }
    final text = safePct != null
        ? (charging ? '$safePct+' : '$safePct%')
        : '--';
    _drawText3x5(buf, x + 12, y + 1, text, true);
  }

  static void _drawManeuverIcon(
    Uint8List buf,
    int x,
    int y,
    NavManeuverType type, {
    int scale = 1,
  }) {
    void px(int dx, int dy) {
      if (scale <= 1) {
        setPixel(buf, x + dx, y + dy, true);
      } else {
        _fillRect(buf, x + dx * scale, y + dy * scale, scale, scale, true);
      }
    }

    void hline(int dx0, int dx1, int dy) {
      final a = math.min(dx0, dx1);
      final b = math.max(dx0, dx1);
      for (var d = a; d <= b; d++) {
        px(d, dy);
      }
    }

    void vline(int dx, int dy0, int dy1) {
      final a = math.min(dy0, dy1);
      final b = math.max(dy0, dy1);
      for (var d = a; d <= b; d++) {
        px(dx, d);
      }
    }

    switch (type) {
      case NavManeuverType.left:
      case NavManeuverType.slightLeft:
      case NavManeuverType.sharpLeft:
        vline(6, 2, 7);
        vline(7, 2, 7);
        hline(1, 6, 2);
        hline(1, 6, 3);
        px(2, 1);
        px(3, 0);
        px(2, 4);
        px(3, 5);
      case NavManeuverType.right:
      case NavManeuverType.slightRight:
      case NavManeuverType.sharpRight:
        vline(1, 2, 7);
        vline(2, 2, 7);
        hline(2, 7, 2);
        hline(2, 7, 3);
        px(6, 1);
        px(5, 0);
        px(6, 4);
        px(5, 5);
      case NavManeuverType.uTurn:
        vline(6, 2, 7);
        hline(2, 6, 1);
        vline(2, 2, 6);
        px(1, 5);
        px(3, 5);
      case NavManeuverType.roundabout:
      case NavManeuverType.exit:
        hline(2, 6, 2);
        hline(2, 6, 6);
        vline(2, 2, 6);
        vline(6, 2, 6);
        vline(4, 0, 2);
        px(3, 1);
        px(5, 1);
        vline(4, 6, 7);
      case NavManeuverType.arrive:
        vline(2, 1, 7);
        for (var ry = 1; ry <= 4; ry++) {
          for (var rx = 3; rx <= 7; rx++) {
            if ((rx == 4 && ry == 2) || (rx == 6 && ry == 3)) continue;
            px(rx, ry);
          }
        }
      default:
        vline(4, 1, 7);
        vline(5, 1, 7);
        px(3, 2);
        px(6, 2);
        px(2, 3);
        px(7, 3);
    }
  }

  static void _drawClippedLine(
    Uint8List buf,
    int x0In,
    int y0In,
    int x1In,
    int y1In,
    int minY,
    int maxY,
    int thickness,
  ) {
    final clipped = _clipSegment(
      x0In.toDouble(),
      y0In.toDouble(),
      x1In.toDouble(),
      y1In.toDouble(),
      0,
      minY.toDouble(),
      (width - 1).toDouble(),
      maxY.toDouble(),
    );
    if (clipped == null) return;
    _bresenham(
      buf,
      clipped[0].round(),
      clipped[1].round(),
      clipped[2].round(),
      clipped[3].round(),
      thickness,
      minY,
      maxY,
    );
  }

  static void _drawClippedDashedLine(
    Uint8List buf,
    int x0In,
    int y0In,
    int x1In,
    int y1In,
    int minY,
    int maxY,
  ) {
    final clipped = _clipSegment(
      x0In.toDouble(),
      y0In.toDouble(),
      x1In.toDouble(),
      y1In.toDouble(),
      0,
      minY.toDouble(),
      (width - 1).toDouble(),
      maxY.toDouble(),
    );
    if (clipped == null) return;
    var x0 = clipped[0].round();
    var y0 = clipped[1].round();
    final x1 = clipped[2].round();
    final y1 = clipped[3].round();
    final dx = (x1 - x0).abs();
    final sx = x0 < x1 ? 1 : -1;
    final dy = -(y1 - y0).abs();
    final sy = y0 < y1 ? 1 : -1;
    var err = dx + dy;
    var step = 0;
    while (true) {
      if ((step % 4) < 2 && y0 >= minY && y0 <= maxY) {
        setPixel(buf, x0, y0, true);
      }
      if (x0 == x1 && y0 == y1) break;
      final e2 = 2 * err;
      if (e2 >= dy) {
        err += dy;
        x0 += sx;
      }
      if (e2 <= dx) {
        err += dx;
        y0 += sy;
      }
      step++;
    }
  }

  static void _bresenham(
    Uint8List buf,
    int x0In,
    int y0In,
    int x1,
    int y1,
    int thickness,
    int minY,
    int maxY,
  ) {
    var x0 = x0In;
    var y0 = y0In;
    final dx = (x1 - x0).abs();
    final sx = x0 < x1 ? 1 : -1;
    final dy = -(y1 - y0).abs();
    final sy = y0 < y1 ? 1 : -1;
    var err = dx + dy;
    final r = thickness >= 3 ? 1 : 0;
    while (true) {
      if (r == 0) {
        if (y0 >= minY && y0 <= maxY) setPixel(buf, x0, y0, true);
      } else {
        for (var oy = -r; oy <= r; oy++) {
          final py = y0 + oy;
          if (py < minY || py > maxY) continue;
          for (var ox = -r; ox <= r; ox++) {
            setPixel(buf, x0 + ox, py, true);
          }
        }
      }
      if (x0 == x1 && y0 == y1) break;
      final e2 = 2 * err;
      if (e2 >= dy) {
        err += dy;
        x0 += sx;
      }
      if (e2 <= dx) {
        err += dx;
        y0 += sy;
      }
    }
  }

  static List<double>? _clipSegment(
    double x0In,
    double y0In,
    double x1In,
    double y1In,
    double minX,
    double minY,
    double maxX,
    double maxY,
  ) {
    var x0 = x0In;
    var y0 = y0In;
    var x1 = x1In;
    var y1 = y1In;

    int code(double x, double y) {
      var c = 0;
      if (x < minX) {
        c |= 1;
      } else if (x > maxX) {
        c |= 2;
      }
      if (y < minY) {
        c |= 4;
      } else if (y > maxY) {
        c |= 8;
      }
      return c;
    }

    var c0 = code(x0, y0);
    var c1 = code(x1, y1);
    while (true) {
      if ((c0 | c1) == 0) return [x0, y0, x1, y1];
      if ((c0 & c1) != 0) return null;
      final out = c0 != 0 ? c0 : c1;
      var x = 0.0;
      var y = 0.0;
      if ((out & 8) != 0) {
        x = x0 + (x1 - x0) * (maxY - y0) / (y1 - y0);
        y = maxY;
      } else if ((out & 4) != 0) {
        x = x0 + (x1 - x0) * (minY - y0) / (y1 - y0);
        y = minY;
      } else if ((out & 2) != 0) {
        y = y0 + (y1 - y0) * (maxX - x0) / (x1 - x0);
        x = maxX;
      } else if ((out & 1) != 0) {
        y = y0 + (y1 - y0) * (minX - x0) / (x1 - x0);
        x = minX;
      }
      if (out == c0) {
        x0 = x;
        y0 = y;
        c0 = code(x0, y0);
      } else {
        x1 = x;
        y1 = y;
        c1 = code(x1, y1);
      }
    }
  }

  static void _drawText3x5(
    Uint8List buf,
    int x,
    int y,
    String text,
    bool on,
  ) {
    var cx = x;
    for (var idx = 0; idx < text.length; idx++) {
      final ch = text[idx].toUpperCase();
      final glyph = _font3x5[ch];
      if (glyph != null) {
        for (var row = 0; row < 5; row++) {
          final bits = glyph[row];
          for (var col = 0; col < 3; col++) {
            if (((bits >> (2 - col)) & 1) == 1) {
              setPixel(buf, cx + col, y + row, on);
            }
          }
        }
      }
      cx += 4;
    }
  }

  static void _drawText5x7(
    Uint8List buf,
    int x,
    int y,
    String text,
    bool on,
  ) {
    var cx = x;
    for (var idx = 0; idx < text.length; idx++) {
      final ch = text[idx];
      final glyph = _font5x7[ch] ?? _font5x7[ch.toUpperCase()];
      if (glyph != null) {
        for (var row = 0; row < 7; row++) {
          final bits = glyph[row];
          for (var col = 0; col < 5; col++) {
            if (((bits >> (4 - col)) & 1) == 1) {
              setPixel(buf, cx + col, y + row, on);
            }
          }
        }
      }
      cx += (ch == '.' || ch == ' ') ? 3 : 6;
    }
  }

  static const Map<String, List<int>> _font3x5 = {
    '0': [7, 5, 5, 5, 7],
    '1': [2, 6, 2, 2, 7],
    '2': [7, 1, 7, 4, 7],
    '3': [7, 1, 7, 1, 7],
    '4': [5, 5, 7, 1, 1],
    '5': [7, 4, 7, 1, 7],
    '6': [7, 4, 7, 5, 7],
    '7': [7, 1, 1, 2, 2],
    '8': [7, 5, 7, 5, 7],
    '9': [7, 5, 7, 1, 7],
    '%': [5, 1, 2, 4, 5],
    '+': [0, 2, 7, 2, 0],
    '-': [0, 0, 7, 0, 0],
    'A': [2, 5, 7, 5, 5],
    'D': [6, 5, 5, 5, 6],
    'E': [7, 4, 6, 4, 7],
    'F': [7, 4, 6, 4, 4],
    'G': [7, 4, 5, 5, 7],
    'I': [7, 2, 2, 2, 7],
    'K': [5, 6, 4, 6, 5],
    'M': [5, 7, 7, 5, 5],
    'N': [5, 7, 7, 7, 5],
    'O': [7, 5, 5, 5, 7],
    'P': [7, 5, 7, 4, 4],
    'R': [6, 5, 6, 5, 5],
    'S': [7, 4, 7, 1, 7],
    'T': [7, 2, 2, 2, 2],
    'U': [5, 5, 5, 5, 7],
    'V': [5, 5, 5, 5, 2],
  };

  static const Map<String, List<int>> _font5x7 = {
    '0': [14, 17, 19, 21, 25, 17, 14],
    '1': [4, 12, 4, 4, 4, 4, 14],
    '2': [14, 17, 1, 6, 8, 16, 31],
    '3': [31, 2, 4, 6, 1, 17, 14],
    '4': [2, 6, 10, 18, 31, 2, 2],
    '5': [31, 16, 30, 1, 1, 17, 14],
    '6': [6, 8, 16, 30, 17, 17, 14],
    '7': [31, 1, 2, 4, 8, 8, 8],
    '8': [14, 17, 17, 14, 17, 17, 14],
    '9': [14, 17, 17, 15, 1, 2, 12],
    '.': [0, 0, 0, 0, 0, 12, 12],
    '-': [0, 0, 0, 14, 0, 0, 0],
    'm': [0, 0, 26, 21, 21, 17, 17],
    'k': [16, 16, 18, 20, 24, 20, 18],
    'A': [14, 17, 17, 31, 17, 17, 17],
    'R': [30, 17, 17, 30, 20, 18, 17],
  };

  /// Builds strictly isolated Developer Test Mode fixtures for verifying OLED rendering
  /// and ESP32-C3 CRC rejection without mixing with live GPS state.
  static Uint8List buildTestScenarioFrame(
    NavTestScenario scenario, {
    int? batteryPercent = 84,
    bool isCharging = false,
    bool isBleConnected = true,
  }) {
    const center = GeoPoint(13.0827, 80.2707);
    const straightRoads = [
      RoadSegment(
        points: [GeoPoint(13.0835, 80.2695), GeoPoint(13.0835, 80.2720)],
      ),
      RoadSegment(
        points: [GeoPoint(13.0822, 80.2698), GeoPoint(13.0842, 80.2698)],
      ),
      RoadSegment(
        points: [GeoPoint(13.0820, 80.2715), GeoPoint(13.0844, 80.2715)],
      ),
    ];

    return switch (scenario) {
      NavTestScenario.straightRoad => render(
        OledRenderInput(
          center: center,
          headingDeg: 0,
          metersPerPixel: 3.5,
          activeRoute: const [
            GeoPoint(13.0822, 80.2707),
            GeoPoint(13.0845, 80.2707),
          ],
          surroundingRoads: straightRoads,
          upcomingManeuver: NavManeuverType.straight,
          nextTurnDistanceMeters: 850,
          speedKmh: 58,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
        ),
      ),
      NavTestScenario.rightTurn => render(
        OledRenderInput(
          center: center,
          headingDeg: 0,
          metersPerPixel: 2.3,
          activeRoute: const [
            GeoPoint(13.0824, 80.2707),
            GeoPoint(13.0834, 80.2707),
            GeoPoint(13.0834, 80.2720),
          ],
          surroundingRoads: const [
            RoadSegment(
              points: [GeoPoint(13.0834, 80.2692), GeoPoint(13.0834, 80.2720)],
            ),
            RoadSegment(
              points: [GeoPoint(13.0834, 80.2707), GeoPoint(13.0844, 80.2707)],
            ),
          ],
          upcomingManeuver: NavManeuverType.right,
          nextTurnDistanceMeters: 78,
          speedKmh: 34,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
        ),
      ),
      NavTestScenario.leftTurn => render(
        OledRenderInput(
          center: center,
          headingDeg: 0,
          metersPerPixel: 2.3,
          activeRoute: const [
            GeoPoint(13.0824, 80.2707),
            GeoPoint(13.0834, 80.2707),
            GeoPoint(13.0834, 80.2694),
          ],
          surroundingRoads: const [
            RoadSegment(
              points: [GeoPoint(13.0834, 80.2692), GeoPoint(13.0834, 80.2720)],
            ),
            RoadSegment(
              points: [GeoPoint(13.0834, 80.2707), GeoPoint(13.0844, 80.2707)],
            ),
          ],
          upcomingManeuver: NavManeuverType.left,
          nextTurnDistanceMeters: 90,
          speedKmh: 28,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
        ),
      ),
      NavTestScenario.curvedRoad => render(
        OledRenderInput(
          center: center,
          headingDeg: 18,
          metersPerPixel: 2.8,
          activeRoute: const [
            GeoPoint(13.0822, 80.2707),
            GeoPoint(13.0829, 80.2708),
            GeoPoint(13.0835, 80.2712),
            GeoPoint(13.0840, 80.2718),
            GeoPoint(13.0844, 80.2723),
          ],
          surroundingRoads: straightRoads,
          upcomingManeuver: NavManeuverType.slightRight,
          nextTurnDistanceMeters: 240,
          speedKmh: 46,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
        ),
      ),
      NavTestScenario.roundabout => render(
        OledRenderInput(
          center: center,
          headingDeg: 0,
          metersPerPixel: 2.1,
          activeRoute: const [
            GeoPoint(13.0824, 80.2707),
            GeoPoint(13.0831, 80.2707),
            GeoPoint(13.0833, 80.2709),
            GeoPoint(13.0835, 80.2709),
            GeoPoint(13.0836, 80.2718),
          ],
          surroundingRoads: const [
            RoadSegment(
              points: [
                GeoPoint(13.0831, 80.2707),
                GeoPoint(13.0832, 80.2705),
                GeoPoint(13.0835, 80.2705),
                GeoPoint(13.0836, 80.2707),
                GeoPoint(13.0835, 80.2709),
                GeoPoint(13.0832, 80.2709),
                GeoPoint(13.0831, 80.2707),
              ],
              isRoundabout: true,
            ),
            RoadSegment(
              points: [GeoPoint(13.0836, 80.2707), GeoPoint(13.0845, 80.2707)],
            ),
            RoadSegment(
              points: [GeoPoint(13.08335, 80.2705), GeoPoint(13.08335, 80.2695)],
            ),
          ],
          upcomingManeuver: NavManeuverType.roundabout,
          nextTurnDistanceMeters: 65,
          speedKmh: 22,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
        ),
      ),
      NavTestScenario.googleMapsRoads => render(
        OledRenderInput(
          center: center,
          headingDeg: 15,
          metersPerPixel: 2.5,
          activeRoute: const [], // No Google route polyline; real surrounding OSM roads only
          surroundingRoads: const [
            RoadSegment(
              points: [GeoPoint(13.0818, 80.2707), GeoPoint(13.0846, 80.2707)],
            ),
            RoadSegment(
              points: [GeoPoint(13.0834, 80.2692), GeoPoint(13.0834, 80.2722)],
            ),
            RoadSegment(
              points: [GeoPoint(13.0825, 80.2696), GeoPoint(13.0825, 80.2718)],
            ),
          ],
          upcomingManeuver: NavManeuverType.right,
          nextTurnDistanceMeters: 140,
          speedKmh: 38,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
        ),
      ),
      NavTestScenario.gpsLoss => render(
        OledRenderInput(
          center: center,
          headingDeg: 0,
          metersPerPixel: 3.5,
          activeRoute: const [
            GeoPoint(13.0822, 80.2707),
            GeoPoint(13.0845, 80.2707),
          ],
          surroundingRoads: straightRoads,
          upcomingManeuver: NavManeuverType.straight,
          nextTurnDistanceMeters: null,
          speedKmh: null,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
          gpsLost: true,
        ),
      ),
      NavTestScenario.navComplete => render(
        OledRenderInput(
          center: center,
          headingDeg: 0,
          metersPerPixel: 2.1,
          activeRoute: const [
            GeoPoint(13.0822, 80.2707),
            GeoPoint(13.0828, 80.2707),
          ],
          matchedSegmentIndex: 1,
          surroundingRoads: straightRoads,
          upcomingManeuver: NavManeuverType.arrive,
          nextTurnDistanceMeters: 0,
          speedKmh: 4,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
          isArrived: true,
        ),
      ),
      NavTestScenario.corruptedFrame => render(
        OledRenderInput(
          center: center,
          headingDeg: 0,
          metersPerPixel: 3.0,
          activeRoute: const [
            GeoPoint(13.0822, 80.2707),
            GeoPoint(13.0842, 80.2707),
          ],
          surroundingRoads: straightRoads,
          upcomingManeuver: NavManeuverType.straight,
          nextTurnDistanceMeters: 150,
          speedKmh: 40,
          batteryPercent: batteryPercent,
          isCharging: isCharging,
          isBleConnected: isBleConnected,
        ),
      ),
    };
  }
}
