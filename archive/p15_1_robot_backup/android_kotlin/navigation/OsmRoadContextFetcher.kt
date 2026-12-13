package com.aicompanion.app.ai_companion.navigation

import android.util.Log
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.LinkedHashMap
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.sqrt

/**
 * Native OpenStreetMap Overpass surrounding-road fetcher for background
 * Google Maps Companion Mode when the Flutter Activity may be minimized or stopped.
 *
 * Uses grid-cell caching (0.012 deg ~1.3 km), strict 15s cooldown, single in-flight guard,
 * and never fabricates synthetic road geometry when offline or throttled.
 */
object OsmRoadContextFetcher {

    private const val TAG = "OsmRoadContextFetcher"
    private const val CELL_DEGREES = 0.012
    private const val FETCH_RADIUS_DEG = 0.010
    private const val COOLDOWN_MS = 15_000L
    private const val CONNECT_TIMEOUT_MS = 8_000
    private const val READ_TIMEOUT_MS = 10_000
    private const val USER_AGENT = "ARIA-Companion/1.0 (OpenStreetMap Overpass Background Cache)"

    data class FetchResult(
        val roads: List<RenderRoadSegment>,
        val sourceLabel: String,
        val fromCache: Boolean,
        val unavailable: Boolean
    )

    private val executor = Executors.newSingleThreadExecutor()
    private val cellCache = object : LinkedHashMap<String, List<RenderRoadSegment>>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, List<RenderRoadSegment>>?): Boolean {
            return size > 12
        }
    }

    @Volatile
    private var lastAttemptMs: Long = 0L

    @Volatile
    private var inFlight: Boolean = false

    fun cellKeyFor(lat: Double, lon: Double): String {
        val latIdx = floor(lat / CELL_DEGREES).toInt()
        val lonIdx = floor(lon / CELL_DEGREES).toInt()
        return "$latIdx:$lonIdx"
    }

    fun getCachedRoadsForLocation(lat: Double, lon: Double): List<RenderRoadSegment>? {
        synchronized(cellCache) {
            return cellCache[cellKeyFor(lat, lon)]
        }
    }

    fun fetchAsync(
        lat: Double,
        lon: Double,
        overpassUrl: String,
        strictOnDeviceOnly: Boolean,
        nowMs: Long = System.currentTimeMillis(),
        callback: (FetchResult) -> Unit
    ) {
        val key = cellKeyFor(lat, lon)
        val cached = synchronized(cellCache) { cellCache[key] }
        if (cached != null) {
            callback(
                FetchResult(
                    roads = cached,
                    sourceLabel = "OpenStreetMap (Cached)",
                    fromCache = true,
                    unavailable = cached.isEmpty()
                )
            )
            return
        }

        if (strictOnDeviceOnly) {
            callback(
                FetchResult(
                    roads = emptyList(),
                    sourceLabel = "Strict On-Device Mode (no network map fetch)",
                    fromCache = false,
                    unavailable = true
                )
            )
            return
        }

        if (inFlight || (nowMs - lastAttemptMs) < COOLDOWN_MS) {
            return
        }

        inFlight = true
        lastAttemptMs = nowMs

        executor.execute {
            try {
                val roads = queryOverpass(lat, lon, overpassUrl)
                synchronized(cellCache) {
                    cellCache[key] = roads
                }
                callback(
                    FetchResult(
                        roads = roads,
                        sourceLabel = if (roads.isNotEmpty()) {
                            "OpenStreetMap (Overpass)"
                        } else {
                            "OSM road data unavailable here"
                        },
                        fromCache = false,
                        unavailable = roads.isEmpty()
                    )
                )
            } catch (e: Exception) {
                Log.w(TAG, "Overpass background road fetch failed: ${e.message}")
                callback(
                    FetchResult(
                        roads = emptyList(),
                        sourceLabel = "OSM map fetch offline",
                        fromCache = false,
                        unavailable = true
                    )
                )
            } finally {
                inFlight = false
            }
        }
    }

    private fun queryOverpass(lat: Double, lon: Double, overpassUrl: String): List<RenderRoadSegment> {
        val minLat = String.format(Locale.US, "%.5f", lat - FETCH_RADIUS_DEG)
        val maxLat = String.format(Locale.US, "%.5f", lat + FETCH_RADIUS_DEG)
        val minLon = String.format(Locale.US, "%.5f", lon - FETCH_RADIUS_DEG)
        val maxLon = String.format(Locale.US, "%.5f", lon + FETCH_RADIUS_DEG)

        val query = "[out:json][timeout:8];(" +
            "way[\"highway\"~\"motorway|trunk|primary|secondary|tertiary|unclassified|residential|service|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link\"]" +
            "($minLat,$minLon,$maxLat,$maxLon);" +
            ");out body geom;"

        val conn = (URL(overpassUrl).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = CONNECT_TIMEOUT_MS
            readTimeout = READ_TIMEOUT_MS
            setRequestProperty("User-Agent", USER_AGENT)
            setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
            setRequestProperty("Accept", "application/json")
        }

        try {
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write("data=${URLEncoder.encode(query, "UTF-8")}")
                writer.flush()
            }
            if (conn.responseCode != HttpURLConnection.HTTP_OK) {
                return emptyList()
            }
            val body = BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use { it.readText() }
            return parseOverpassJson(body)
        } finally {
            conn.disconnect()
        }
    }

    @Suppress("UNCHECKED_CAST")
    fun parseOverpassJson(rawJson: String): List<RenderRoadSegment> {
        if (rawJson.isBlank()) return emptyList()
        val root = try {
            MiniJsonParser(rawJson).parseValue() as? Map<String, Any?>
        } catch (_: Exception) {
            null
        } ?: return emptyList()

        val elements = root["elements"] as? List<Any?> ?: return emptyList()
        val roads = mutableListOf<RenderRoadSegment>()

        for (elObj in elements) {
            val el = elObj as? Map<String, Any?> ?: continue
            if (el["type"] != "way") continue
            val tags = el["tags"] as? Map<String, Any?> ?: continue
            val highway = tags["highway"] as? String
            if (highway.isNullOrBlank()) continue
            val geom = el["geometry"] as? List<Any?> ?: continue
            val pts = mutableListOf<RoutePoint>()
            for (nodeObj in geom) {
                val node = nodeObj as? Map<String, Any?> ?: continue
                val lat = (node["lat"] as? Number)?.toDouble() ?: Double.NaN
                val lon = (node["lon"] as? Number)?.toDouble() ?: Double.NaN
                if (lat.isFinite() && lon.isFinite()) {
                    pts.add(RoutePoint(lat, lon))
                }
            }
            if (pts.size < 2) continue
            roads.add(
                RenderRoadSegment(
                    points = simplifyDouglasPeucker(pts, 0.00003),
                    roadPriority = roadPriorityFromOsm(highway),
                    isRoundabout = tags["junction"] == "roundabout"
                )
            )
        }
        return roads
    }

    /** Compact pure-Kotlin RFC-8259 JSON parser (runs identically on Android & JVM unit tests). */
    private class MiniJsonParser(private val s: String) {
        private var pos = 0

        fun parseValue(): Any? {
            skipWs()
            if (pos >= s.length) return null
            return when (val ch = s[pos]) {
                '{' -> parseObject()
                '[' -> parseArray()
                '"' -> parseString()
                't', 'f' -> parseBoolean()
                'n' -> parseNull()
                else -> if (ch == '-' || ch.isDigit()) parseNumber() else null
            }
        }

        private fun parseObject(): Map<String, Any?> {
            pos++ // '{'
            val map = LinkedHashMap<String, Any?>()
            skipWs()
            if (pos < s.length && s[pos] == '}') {
                pos++
                return map
            }
            while (pos < s.length) {
                skipWs()
                if (pos >= s.length || s[pos] != '"') break
                val key = parseString()
                skipWs()
                if (pos < s.length && s[pos] == ':') pos++
                map[key] = parseValue()
                skipWs()
                if (pos < s.length && s[pos] == ',') {
                    pos++
                } else {
                    if (pos < s.length && s[pos] == '}') pos++
                    break
                }
            }
            return map
        }

        private fun parseArray(): List<Any?> {
            pos++ // '['
            val list = ArrayList<Any?>()
            skipWs()
            if (pos < s.length && s[pos] == ']') {
                pos++
                return list
            }
            while (pos < s.length) {
                list.add(parseValue())
                skipWs()
                if (pos < s.length && s[pos] == ',') {
                    pos++
                } else {
                    if (pos < s.length && s[pos] == ']') pos++
                    break
                }
            }
            return list
        }

        private fun parseString(): String {
            pos++ // '"'
            val sb = StringBuilder()
            while (pos < s.length) {
                val ch = s[pos++]
                if (ch == '"') return sb.toString()
                if (ch == '\\' && pos < s.length) {
                    val esc = s[pos++]
                    when (esc) {
                        '"', '\\', '/' -> sb.append(esc)
                        'b' -> sb.append('\b')
                        'f' -> sb.append('\u000C')
                        'n' -> sb.append('\n')
                        'r' -> sb.append('\r')
                        't' -> sb.append('\t')
                        'u' -> {
                            if (pos + 4 <= s.length) {
                                sb.append(s.substring(pos, pos + 4).toInt(16).toChar())
                                pos += 4
                            }
                        }
                        else -> sb.append(esc)
                    }
                } else {
                    sb.append(ch)
                }
            }
            return sb.toString()
        }

        private fun parseNumber(): Double {
            val start = pos
            while (pos < s.length && (s[pos].isDigit() || s[pos] in "-+.eE")) pos++
            return s.substring(start, pos).toDouble()
        }

        private fun parseBoolean(): Boolean {
            return if (s.startsWith("true", pos)) {
                pos += 4; true
            } else {
                pos += 5; false
            }
        }

        private fun parseNull(): Any? {
            if (s.startsWith("null", pos)) pos += 4
            return null
        }

        private fun skipWs() {
            while (pos < s.length && s[pos].isWhitespace()) pos++
        }
    }

    private fun roadPriorityFromOsm(tag: String): Int {
        return when (tag.lowercase(Locale.ROOT)) {
            "motorway", "trunk", "primary" -> 3
            "secondary", "tertiary" -> 2
            else -> 1
        }
    }

    internal fun simplifyDouglasPeucker(points: List<RoutePoint>, eps: Double): List<RoutePoint> {
        if (points.size <= 2) return points
        var maxDist = 0.0
        var index = 0
        val start = points.first()
        val end = points.last()

        for (i in 1 until points.size - 1) {
            val d = perpDistance(points[i], start, end)
            if (d > maxDist) {
                maxDist = d
                index = i
            }
        }

        return if (maxDist > eps) {
            val left = simplifyDouglasPeucker(points.subList(0, index + 1), eps)
            val right = simplifyDouglasPeucker(points.subList(index, points.size), eps)
            left.dropLast(1) + right
        } else {
            listOf(start, end)
        }
    }

    private fun perpDistance(p: RoutePoint, a: RoutePoint, b: RoutePoint): Double {
        val dx = b.lon - a.lon
        val dy = b.lat - a.lat
        if (dx == 0.0 && dy == 0.0) {
            val px = p.lon - a.lon
            val py = p.lat - a.lat
            return sqrt(px * px + py * py)
        }
        val num = abs(dy * p.lon - dx * p.lat + b.lon * a.lat - b.lat * a.lon)
        return num / sqrt(dx * dx + dy * dy)
    }
}
