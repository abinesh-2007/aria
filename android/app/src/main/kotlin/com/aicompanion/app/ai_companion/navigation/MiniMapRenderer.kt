package com.aicompanion.app.ai_companion.navigation

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

data class RenderRoadSegment(
    val points: List<RoutePoint>,
    val roadPriority: Int = 2,
    val isRoundabout: Boolean = false
)

data class RenderInput(
    val centerLat: Double,
    val centerLon: Double,
    val headingDeg: Double,
    val metersPerPixel: Double,
    val activeRoute: List<RoutePoint>,
    val matchedSegmentIndex: Int,
    val surroundingRoads: List<RenderRoadSegment>,
    val buildings: List<List<RoutePoint>> = emptyList(),
    val upcomingManeuverType: String,
    val nextTurnDistanceMeters: Double?,
    val speedKmh: Float?,
    val batteryPercent: Int?,
    val isCharging: Boolean,
    val isBleConnected: Boolean,
    val gpsQuality: GpsQuality,
    val isOffRoute: Boolean,
    val isArrived: Boolean,
    val mapDataUnavailable: Boolean = false
)

/**
 * Deterministic 128x64 monochrome 1-bit OLED renderer producing native SSD1306
 * page-major frames (1,024 bytes: 8 vertical pages x 128 columns, LSB = top pixel).
 *
 * Pure Kotlin (no Android Canvas/Bitmap dependency) so identical binary frames can be
 * verified in JVM unit tests, previewed in Flutter, and sent directly to ESP32-C3.
 */
object MiniMapRenderer {
    const val WIDTH = 128
    const val HEIGHT = 64
    const val FRAME_BYTES = 1024
    const val TOP_BAR_BOTTOM = 11
    const val MARKER_X = 64
    const val MARKER_Y = 46

    fun render(input: RenderInput): ByteArray {
        val buf = ByteArray(FRAME_BYTES)

        val cosLat = cos(input.centerLat * PI / 180.0).coerceIn(0.1, 1.0)
        val headingRad = input.headingDeg * PI / 180.0
        val cosH = cos(headingRad)
        val sinH = sin(headingRad)
        val scale = (1.0 / input.metersPerPixel.coerceIn(1.0, 20.0))

        fun toScreen(p: RoutePoint): Pair<Int, Int> {
            val eastM = (p.lon - input.centerLon) * 111320.0 * cosLat
            val northM = (p.lat - input.centerLat) * 111320.0
            // Heading-up rotation: forward along heading maps to -Y (top of OLED)
            val rightM = eastM * cosH - northM * sinH
            val forwardM = eastM * sinH + northM * cosH
            val sx = MARKER_X + (rightM * scale).roundToInt()
            val sy = MARKER_Y - (forwardM * scale).roundToInt()
            return Pair(sx, sy)
        }

        // 1) Optional real building footprints (subtle 1px outline)
        for (poly in input.buildings) {
            if (poly.size < 3) continue
            for (i in poly.indices) {
                val (x0, y0) = toScreen(poly[i])
                val (x1, y1) = toScreen(poly[(i + 1) % poly.size])
                drawClippedLine(buf, x0, y0, x1, y1, TOP_BAR_BOTTOM + 1, HEIGHT - 1, 1)
            }
        }

        // 2) Real surrounding roads (thin 1px lines)
        for (road in input.surroundingRoads) {
            val pts = road.points
            if (pts.size < 2) continue
            for (i in 0 until pts.size - 1) {
                val (x0, y0) = toScreen(pts[i])
                val (x1, y1) = toScreen(pts[i + 1])
                drawClippedLine(buf, x0, y0, x1, y1, TOP_BAR_BOTTOM + 1, HEIGHT - 1, 1)
            }
        }

        // 3) Active route: completed portion thin dashed, upcoming portion thick 3px corridor
        val route = input.activeRoute
        if (route.size >= 2) {
            val splitIdx = input.matchedSegmentIndex.coerceIn(0, route.size - 1)
            // Completed portion (1px)
            for (i in 0 until splitIdx) {
                val (x0, y0) = toScreen(route[i])
                val (x1, y1) = toScreen(route[i + 1])
                drawClippedDashedLine(buf, x0, y0, x1, y1, TOP_BAR_BOTTOM + 1, HEIGHT - 1)
            }
            // Upcoming portion (thick 3px corridor)
            for (i in splitIdx until route.size - 1) {
                val (x0, y0) = toScreen(route[i])
                val (x1, y1) = toScreen(route[i + 1])
                drawClippedLine(buf, x0, y0, x1, y1, TOP_BAR_BOTTOM + 1, HEIGHT - 1, 3)
            }
        }

        // 4) Fixed lower-center directional position marker with black separation border
        //    (when surrounding map data is unavailable and no route exists, show fallback maneuver card instead of empty map)
        if (input.mapDataUnavailable && input.activeRoute.isEmpty() && input.surroundingRoads.isEmpty()) {
            drawMapUnavailableFallback(buf, input.upcomingManeuverType)
        } else {
            drawPositionMarker(buf, MARKER_X, MARKER_Y)
        }

        // 5) Optional off-route or GPS lost micro-banner at top of map area
        if (input.gpsQuality == GpsQuality.LOST) {
            fillRect(buf, 34, 13, 60, 9, false)
            drawRect(buf, 34, 13, 60, 9, true)
            drawText3x5(buf, 40, 15, "NO GPS", true)
        } else if (input.isOffRoute) {
            fillRect(buf, 32, 13, 64, 9, false)
            drawRect(buf, 32, 13, 64, 9, true)
            drawText3x5(buf, 38, 15, "OFF ROUTE", true)
        } else if (input.isArrived) {
            fillRect(buf, 36, 13, 56, 9, false)
            drawRect(buf, 36, 13, 56, 9, true)
            drawText3x5(buf, 43, 15, "ARRIVED", true)
        }

        // 6) Bottom-right speed readout pill (km/h)
        drawSpeedWidget(buf, input.speedKmh)

        // 7) Top 10px status bar (clear black background + crisp bottom divider at y=10)
        fillRect(buf, 0, 0, WIDTH, TOP_BAR_BOTTOM, false)
        drawHLine(buf, 0, WIDTH - 1, TOP_BAR_BOTTOM - 1, true)
        drawManeuverIcon(buf, 1, 1, input.upcomingManeuverType)
        val distText = if (input.gpsQuality == GpsQuality.LOST) {
            "--"
        } else {
            formatTurnDistance(input.nextTurnDistanceMeters, input.isArrived)
        }
        drawText5x7(buf, 13, 2, distText, true)
        drawBluetoothIcon(buf, 77, 2, input.isBleConnected)
        drawBatteryWidget(buf, 85, 2, input.batteryPercent, input.isCharging)

        return buf
    }

    fun setPixel(buf: ByteArray, x: Int, y: Int, on: Boolean) {
        if (x !in 0 until WIDTH || y !in 0 until HEIGHT) return
        val idx = (y ushr 3) * WIDTH + x
        val mask = 1 shl (y and 7)
        if (on) {
            buf[idx] = (buf[idx].toInt() or mask).toByte()
        } else {
            buf[idx] = (buf[idx].toInt() and mask.inv()).toByte()
        }
    }

    fun getPixel(buf: ByteArray, x: Int, y: Int): Boolean {
        if (x !in 0 until WIDTH || y !in 0 until HEIGHT) return false
        val idx = (y ushr 3) * WIDTH + x
        return ((buf[idx].toInt() ushr (y and 7)) and 1) == 1
    }

    private fun fillRect(buf: ByteArray, x: Int, y: Int, w: Int, h: Int, on: Boolean) {
        for (yy in y until (y + h)) {
            for (xx in x until (x + w)) {
                setPixel(buf, xx, yy, on)
            }
        }
    }

    private fun drawRect(buf: ByteArray, x: Int, y: Int, w: Int, h: Int, on: Boolean) {
        drawHLine(buf, x, x + w - 1, y, on)
        drawHLine(buf, x, x + w - 1, y + h - 1, on)
        drawVLine(buf, x, y, y + h - 1, on)
        drawVLine(buf, x + w - 1, y, y + h - 1, on)
    }

    private fun drawHLine(buf: ByteArray, x0: Int, x1: Int, y: Int, on: Boolean) {
        val a = minOf(x0, x1)
        val b = maxOf(x0, x1)
        for (x in a..b) setPixel(buf, x, y, on)
    }

    private fun drawVLine(buf: ByteArray, x: Int, y0: Int, y1: Int, on: Boolean) {
        val a = minOf(y0, y1)
        val b = maxOf(y0, y1)
        for (y in a..b) setPixel(buf, x, y, on)
    }

    private fun drawPositionMarker(buf: ByteArray, cx: Int, cy: Int) {
        // Black separation halo around directional chevron
        for (dy in -6..5) {
            val halfW = when {
                dy <= -3 -> (dy + 6) + 1
                dy <= 2 -> (dy + 6)
                else -> 5 - (dy - 2)
            }.coerceAtLeast(1)
            for (dx in -halfW..halfW) {
                setPixel(buf, cx + dx, cy + dy, false)
            }
        }
        // Bright directional arrow pointing UP
        val rows = arrayOf(
            -4 to 0,
            -3 to 1,
            -2 to 1,
            -1 to 2,
            0 to 2,
            1 to 3,
            2 to 3,
            3 to 1
        )
        for ((dy, hw) in rows) {
            for (dx in -hw..hw) {
                // Notch bottom center for crisp chevron look
                if (dy == 3 && kotlin.math.abs(dx) == 0) continue
                setPixel(buf, cx + dx, cy + dy, true)
            }
        }
    }

    private fun drawMapUnavailableFallback(buf: ByteArray, maneuverType: String) {
        // Scaled 2x maneuver icon in center + crisp status caption when offline with zero road geometry
        drawManeuverIcon(buf, 55, 22, maneuverType, scale = 2)
        drawText3x5(buf, 42, 44, "MAP OFFLINE", true)
    }

    private fun drawSpeedWidget(buf: ByteArray, speedKmh: Float?) {
        val label = speedKmh?.roundToInt()?.coerceIn(0, 299)?.toString() ?: "--"
        val boxW = 36
        val boxH = 14
        val bx = WIDTH - boxW
        val by = HEIGHT - boxH
        fillRect(buf, bx, by, boxW, boxH, false)
        drawHLine(buf, bx, WIDTH - 1, by, true)
        drawVLine(buf, bx, by, HEIGHT - 1, true)
        drawText5x7(buf, bx + 3, by + 4, label, true)
        drawText3x5(buf, WIDTH - 13, by + 6, "KM", true)
    }

    private fun drawBluetoothIcon(buf: ByteArray, x: Int, y: Int, connected: Boolean) {
        // 5x7 stylized B-rune
        drawVLine(buf, x + 2, y, y + 6, true)
        setPixel(buf, x + 3, y + 1, true)
        setPixel(buf, x + 4, y + 2, true)
        setPixel(buf, x + 3, y + 3, true)
        setPixel(buf, x + 1, y + 2, true)
        setPixel(buf, x + 1, y + 4, true)
        setPixel(buf, x + 3, y + 5, true)
        setPixel(buf, x + 4, y + 4, true)
        if (!connected) {
            // Diagonal slash to indicate disconnected BLE
            for (i in 0..5) setPixel(buf, x + i, y + 6 - i, false)
        }
    }

    private fun drawBatteryWidget(buf: ByteArray, x: Int, y: Int, pct: Int?, charging: Boolean) {
        val safePct = pct?.coerceIn(0, 100)
        // 10x7 battery shell
        drawRect(buf, x, y, 9, 7, true)
        drawVLine(buf, x + 9, y + 2, y + 4, true)
        if (safePct != null) {
            val fillCols = ((safePct * 5) + 50) / 100
            for (c in 0 until fillCols.coerceIn(0, 5)) {
                drawVLine(buf, x + 2 + c, y + 2, y + 4, true)
            }
        }
        val text = if (safePct != null) {
            if (charging) "$safePct+" else "$safePct%"
        } else {
            "--"
        }
        drawText3x5(buf, x + 12, y + 1, text, true)
    }

    private fun drawManeuverIcon(buf: ByteArray, x: Int, y: Int, type: String, scale: Int = 1) {
        fun px(dx: Int, dy: Int) {
            if (scale <= 1) {
                setPixel(buf, x + dx, y + dy, true)
            } else {
                fillRect(buf, x + dx * scale, y + dy * scale, scale, scale, true)
            }
        }
        fun hline(dx0: Int, dx1: Int, dy: Int) {
            val a = minOf(dx0, dx1); val b = maxOf(dx0, dx1)
            for (d in a..b) px(d, dy)
        }
        fun vline(dx: Int, dy0: Int, dy1: Int) {
            val a = minOf(dy0, dy1); val b = maxOf(dy0, dy1)
            for (d in a..b) px(dx, d)
        }
        // 9x8 crisp maneuver arrow (or 18x16 when scale == 2)
        when (type) {
            "left", "slight_left", "sharp_left" -> {
                vline(6, 2, 7)
                vline(7, 2, 7)
                hline(1, 6, 2)
                hline(1, 6, 3)
                px(2, 1)
                px(3, 0)
                px(2, 4)
                px(3, 5)
            }
            "right", "slight_right", "sharp_right" -> {
                vline(1, 2, 7)
                vline(2, 2, 7)
                hline(2, 7, 2)
                hline(2, 7, 3)
                px(6, 1)
                px(5, 0)
                px(6, 4)
                px(5, 5)
            }
            "uturn" -> {
                vline(6, 2, 7)
                hline(2, 6, 1)
                vline(2, 2, 6)
                px(1, 5)
                px(3, 5)
            }
            "roundabout", "exit" -> {
                hline(2, 6, 2); hline(2, 6, 6); vline(2, 2, 6); vline(6, 2, 6)
                vline(4, 0, 2)
                px(3, 1)
                px(5, 1)
                vline(4, 6, 7)
            }
            "arrive" -> {
                vline(2, 1, 7)
                for (ry in 1..4) {
                    for (rx in 3..7) {
                        if ((rx == 4 && ry == 2) || (rx == 6 && ry == 3)) continue
                        px(rx, ry)
                    }
                }
            }
            else -> {
                vline(4, 1, 7)
                vline(5, 1, 7)
                px(3, 2)
                px(6, 2)
                px(2, 3)
                px(7, 3)
            }
        }
    }

    internal fun formatTurnDistance(meters: Double?, isArrived: Boolean): String {
        if (isArrived) return "ARR"
        if (meters == null || !meters.isFinite()) return "--"
        val m = meters.roundToInt().coerceAtLeast(0)
        return when {
            m < 1000 -> "${(m / 10) * 10}m".let { if (m < 20) "${m}m" else it }
            m < 10000 -> {
                val tenths = (m / 100.0).roundToInt()
                "${tenths / 10}.${tenths % 10}k"
            }
            else -> "${(m / 1000.0).roundToInt()}k"
        }
    }

    // Cohen-Sutherland clipping against [0, WIDTH-1] x [minY, maxY]
    private fun drawClippedLine(
        buf: ByteArray,
        x0In: Int,
        y0In: Int,
        x1In: Int,
        y1In: Int,
        minY: Int,
        maxY: Int,
        thickness: Int
    ) {
        val clipped = clipSegment(x0In.toDouble(), y0In.toDouble(), x1In.toDouble(), y1In.toDouble(), 0.0, minY.toDouble(), (WIDTH - 1).toDouble(), maxY.toDouble())
            ?: return
        val x0 = clipped[0].roundToInt()
        val y0 = clipped[1].roundToInt()
        val x1 = clipped[2].roundToInt()
        val y1 = clipped[3].roundToInt()
        bresenham(buf, x0, y0, x1, y1, thickness, minY, maxY)
    }

    private fun drawClippedDashedLine(
        buf: ByteArray,
        x0In: Int,
        y0In: Int,
        x1In: Int,
        y1In: Int,
        minY: Int,
        maxY: Int
    ) {
        val clipped = clipSegment(x0In.toDouble(), y0In.toDouble(), x1In.toDouble(), y1In.toDouble(), 0.0, minY.toDouble(), (WIDTH - 1).toDouble(), maxY.toDouble())
            ?: return
        var x0 = clipped[0].roundToInt()
        var y0 = clipped[1].roundToInt()
        val x1 = clipped[2].roundToInt()
        val y1 = clipped[3].roundToInt()
        val dx = kotlin.math.abs(x1 - x0)
        val sx = if (x0 < x1) 1 else -1
        val dy = -kotlin.math.abs(y1 - y0)
        val sy = if (y0 < y1) 1 else -1
        var err = dx + dy
        var step = 0
        while (true) {
            if ((step % 4) < 2 && y0 in minY..maxY) {
                setPixel(buf, x0, y0, true)
            }
            if (x0 == x1 && y0 == y1) break
            val e2 = 2 * err
            if (e2 >= dy) {
                err += dy; x0 += sx
            }
            if (e2 <= dx) {
                err += dx; y0 += sy
            }
            step++
        }
    }

    private fun bresenham(
        buf: ByteArray,
        x0In: Int,
        y0In: Int,
        x1: Int,
        y1: Int,
        thickness: Int,
        minY: Int,
        maxY: Int
    ) {
        var x0 = x0In
        var y0 = y0In
        val dx = kotlin.math.abs(x1 - x0)
        val sx = if (x0 < x1) 1 else -1
        val dy = -kotlin.math.abs(y1 - y0)
        val sy = if (y0 < y1) 1 else -1
        var err = dx + dy
        val r = if (thickness >= 3) 1 else 0
        while (true) {
            if (r == 0) {
                if (y0 in minY..maxY) setPixel(buf, x0, y0, true)
            } else {
                for (oy in -r..r) {
                    val py = y0 + oy
                    if (py !in minY..maxY) continue
                    for (ox in -r..r) {
                        setPixel(buf, x0 + ox, py, true)
                    }
                }
            }
            if (x0 == x1 && y0 == y1) break
            val e2 = 2 * err
            if (e2 >= dy) {
                err += dy; x0 += sx
            }
            if (e2 <= dx) {
                err += dx; y0 += sy
            }
        }
    }

    internal fun clipSegment(
        x0In: Double,
        y0In: Double,
        x1In: Double,
        y1In: Double,
        minX: Double,
        minY: Double,
        maxX: Double,
        maxY: Double
    ): DoubleArray? {
        var x0 = x0In; var y0 = y0In; var x1 = x1In; var y1 = y1In
        fun code(x: Double, y: Double): Int {
            var c = 0
            if (x < minX) c = c or 1
            else if (x > maxX) c = c or 2
            if (y < minY) c = c or 4
            else if (y > maxY) c = c or 8
            return c
        }
        var c0 = code(x0, y0)
        var c1 = code(x1, y1)
        while (true) {
            if ((c0 or c1) == 0) return doubleArrayOf(x0, y0, x1, y1)
            if ((c0 and c1) != 0) return null
            val out = if (c0 != 0) c0 else c1
            var x = 0.0; var y = 0.0
            when {
                (out and 8) != 0 -> { x = x0 + (x1 - x0) * (maxY - y0) / (y1 - y0); y = maxY }
                (out and 4) != 0 -> { x = x0 + (x1 - x0) * (minY - y0) / (y1 - y0); y = minY }
                (out and 2) != 0 -> { y = y0 + (y1 - y0) * (maxX - x0) / (x1 - x0); x = maxX }
                (out and 1) != 0 -> { y = y0 + (y1 - y0) * (minX - x0) / (x1 - x0); x = minX }
            }
            if (out == c0) { x0 = x; y0 = y; c0 = code(x0, y0) }
            else { x1 = x; y1 = y; c1 = code(x1, y1) }
        }
    }

    // Crisp 3x5 micro bitmap font
    private fun drawText3x5(buf: ByteArray, x: Int, y: Int, text: String, on: Boolean) {
        var cx = x
        for (ch in text.uppercase()) {
            val glyph = FONT_3X5[ch]
            if (glyph != null) {
                for (row in 0..4) {
                    val bits = glyph[row]
                    for (col in 0..2) {
                        if (((bits ushr (2 - col)) and 1) == 1) {
                            setPixel(buf, cx + col, y + row, on)
                        }
                    }
                }
            }
            cx += 4
        }
    }

    // Crisp 5x7 status bitmap font
    private fun drawText5x7(buf: ByteArray, x: Int, y: Int, text: String, on: Boolean) {
        var cx = x
        for (ch in text) {
            val glyph = FONT_5X7[ch] ?: FONT_5X7[ch.uppercaseChar()]
            if (glyph != null) {
                for (row in 0..6) {
                    val bits = glyph[row]
                    for (col in 0..4) {
                        if (((bits ushr (4 - col)) and 1) == 1) {
                            setPixel(buf, cx + col, y + row, on)
                        }
                    }
                }
            }
            cx += if (ch == '.' || ch == ' ') 3 else 6
        }
    }

    private val FONT_3X5 = mapOf(
        '0' to intArrayOf(7, 5, 5, 5, 7),
        '1' to intArrayOf(2, 6, 2, 2, 7),
        '2' to intArrayOf(7, 1, 7, 4, 7),
        '3' to intArrayOf(7, 1, 7, 1, 7),
        '4' to intArrayOf(5, 5, 7, 1, 1),
        '5' to intArrayOf(7, 4, 7, 1, 7),
        '6' to intArrayOf(7, 4, 7, 5, 7),
        '7' to intArrayOf(7, 1, 1, 2, 2),
        '8' to intArrayOf(7, 5, 7, 5, 7),
        '9' to intArrayOf(7, 5, 7, 1, 7),
        '%' to intArrayOf(5, 1, 2, 4, 5),
        '+' to intArrayOf(0, 2, 7, 2, 0),
        '-' to intArrayOf(0, 0, 7, 0, 0),
        'A' to intArrayOf(2, 5, 7, 5, 5),
        'D' to intArrayOf(6, 5, 5, 5, 6),
        'E' to intArrayOf(7, 4, 6, 4, 7),
        'F' to intArrayOf(7, 4, 6, 4, 4),
        'G' to intArrayOf(7, 4, 5, 5, 7),
        'I' to intArrayOf(7, 2, 2, 2, 7),
        'K' to intArrayOf(5, 6, 4, 6, 5),
        'M' to intArrayOf(5, 7, 7, 5, 5),
        'N' to intArrayOf(5, 7, 7, 7, 5),
        'O' to intArrayOf(7, 5, 5, 5, 7),
        'P' to intArrayOf(7, 5, 7, 4, 4),
        'R' to intArrayOf(6, 5, 6, 5, 5),
        'S' to intArrayOf(7, 4, 7, 1, 7),
        'T' to intArrayOf(7, 2, 2, 2, 2),
        'U' to intArrayOf(5, 5, 5, 5, 7),
        'V' to intArrayOf(5, 5, 5, 5, 2)
    )

    private val FONT_5X7 = mapOf(
        '0' to intArrayOf(14, 17, 19, 21, 25, 17, 14),
        '1' to intArrayOf(4, 12, 4, 4, 4, 4, 14),
        '2' to intArrayOf(14, 17, 1, 6, 8, 16, 31),
        '3' to intArrayOf(31, 2, 4, 6, 1, 17, 14),
        '4' to intArrayOf(2, 6, 10, 18, 31, 2, 2),
        '5' to intArrayOf(31, 16, 30, 1, 1, 17, 14),
        '6' to intArrayOf(6, 8, 16, 30, 17, 17, 14),
        '7' to intArrayOf(31, 1, 2, 4, 8, 8, 8),
        '8' to intArrayOf(14, 17, 17, 14, 17, 17, 14),
        '9' to intArrayOf(14, 17, 17, 15, 1, 2, 12),
        '.' to intArrayOf(0, 0, 0, 0, 0, 12, 12),
        '-' to intArrayOf(0, 0, 0, 14, 0, 0, 0),
        'm' to intArrayOf(0, 0, 26, 21, 21, 17, 17),
        'k' to intArrayOf(16, 16, 18, 20, 24, 20, 18),
        'A' to intArrayOf(14, 17, 17, 31, 17, 17, 17),
        'R' to intArrayOf(30, 17, 17, 30, 20, 18, 17)
    )
}
