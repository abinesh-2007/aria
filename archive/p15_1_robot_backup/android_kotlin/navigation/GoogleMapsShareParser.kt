package com.aicompanion.app.ai_companion.navigation

import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.net.URLDecoder
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Safely parses shared Google Maps destinations (`ACTION_SEND` text links, `geo:` URIs,
 * coordinates, and `maps.app.goo.gl` redirects) into an ARIA navigation target.
 *
 * Guarantees:
 * - Never scrapes arbitrary websites or bypasses authentication.
 * - Only follows bounded HTTP redirects for allowlisted Google Maps domains.
 * - Marks ambiguous / query-only links explicitly so ARIA never auto-navigates blindly.
 */
object GoogleMapsShareParser {

    enum class ResolutionStatus {
        RESOLVED_COORDINATES,
        QUERY_ONLY,
        AMBIGUOUS,
        UNSUPPORTED
    }

    data class SharedDestination(
        val status: ResolutionStatus,
        val latitude: Double? = null,
        val longitude: Double? = null,
        val placeName: String? = null,
        val queryText: String? = null,
        val sourceUrl: String? = null,
        val rawText: String = "",
        val message: String? = null
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "status" to status.name.lowercase(Locale.ROOT),
            "latitude" to latitude,
            "longitude" to longitude,
            "placeName" to placeName,
            "queryText" to queryText,
            "sourceUrl" to sourceUrl,
            "rawText" to rawText,
            "message" to message
        )
    }

    private val executor = Executors.newSingleThreadExecutor()

    fun resolveAsync(
        sharedText: String?,
        sharedSubject: String?,
        uriString: String?,
        strictOnDeviceOnly: Boolean,
        callback: (SharedDestination) -> Unit
    ) {
        val local = parseShareInput(sharedText, sharedSubject, uriString)
        val url = local.sourceUrl
        if (local.status == ResolutionStatus.RESOLVED_COORDINATES || url == null || !isShortMapsHost(url)) {
            callback(local)
            return
        }

        if (strictOnDeviceOnly) {
            val fallbackQuery = local.placeName ?: local.queryText
            callback(
                if (!fallbackQuery.isNullOrBlank()) {
                    local.copy(
                        status = ResolutionStatus.QUERY_ONLY,
                        queryText = fallbackQuery,
                        message = "Strict On-Device Mode prevented expanding short Maps URL; confirm destination by name."
                    )
                } else {
                    local.copy(
                        status = ResolutionStatus.AMBIGUOUS,
                        message = "Cannot expand short Google Maps URL in Strict On-Device Mode."
                    )
                }
            )
            return
        }

        executor.execute {
            val finalUrl = resolveShortMapsRedirects(url)
            if (finalUrl != null && finalUrl != url) {
                val reparsed = parseShareInput(
                    sharedText = listOfNotNull(sharedSubject, local.placeName, finalUrl).joinToString("\n"),
                    sharedSubject = sharedSubject,
                    uriString = finalUrl
                )
                callback(
                    if (reparsed.placeName.isNullOrBlank() && !local.placeName.isNullOrBlank()) {
                        reparsed.copy(placeName = local.placeName)
                    } else {
                        reparsed
                    }
                )
            } else {
                callback(local)
            }
        }
    }

    fun parseShareInput(
        sharedText: String?,
        sharedSubject: String? = null,
        uriString: String? = null
    ): SharedDestination {
        val trimmedText = sharedText?.trim().orEmpty()
        val trimmedUri = uriString?.trim().orEmpty()
        val rawCombined = listOfNotNull(
            trimmedUri.takeIf { it.isNotEmpty() },
            trimmedText.takeIf { it.isNotEmpty() }
        ).joinToString("\n")

        if (rawCombined.isEmpty()) {
            return SharedDestination(
                status = ResolutionStatus.UNSUPPORTED,
                message = "No Google Maps link or location data found."
            )
        }

        // 1) Check direct geo: URI first
        val geoCandidate = if (trimmedUri.startsWith("geo:", ignoreCase = true)) {
            trimmedUri
        } else {
            GEO_URI_REGEX.find(trimmedText)?.value
        }
        if (geoCandidate != null) {
            parseGeoUri(geoCandidate, sharedSubject, rawCombined)?.let { return it }
        }

        // 2) Extract first URL if present in share text or URI
        val urlCandidate = when {
            trimmedUri.startsWith("http", ignoreCase = true) -> trimmedUri
            else -> HTTP_URL_REGEX.find(trimmedText)?.value
        }
        val labelHint = extractPlaceLabelHint(trimmedText, sharedSubject, urlCandidate)

        if (urlCandidate != null) {
            if (!isAllowedMapsUrl(urlCandidate)) {
                return SharedDestination(
                    status = ResolutionStatus.UNSUPPORTED,
                    sourceUrl = urlCandidate,
                    rawText = rawCombined,
                    message = "Shared link is not a recognized Google Maps URL."
                )
            }
            parseGoogleMapsUrl(urlCandidate, labelHint, rawCombined)?.let { return it }
            return SharedDestination(
                status = if (labelHint != null) ResolutionStatus.QUERY_ONLY else ResolutionStatus.AMBIGUOUS,
                placeName = labelHint,
                queryText = labelHint,
                sourceUrl = urlCandidate,
                rawText = rawCombined,
                message = if (labelHint != null) {
                    "Short or query link ready — confirm destination search in ARIA."
                } else {
                    "Google Maps short link requires expansion or place name confirmation."
                }
            )
        }

        // 3) Check raw coordinate text (e.g., "13.0500, 80.2824")
        val coordMatch = COORD_PAIR_REGEX.find(trimmedText)
        if (coordMatch != null) {
            val lat = coordMatch.groupValues[1].toDoubleOrNull()
            val lon = coordMatch.groupValues[2].toDoubleOrNull()
            if (isValidLatLon(lat, lon)) {
                return SharedDestination(
                    status = ResolutionStatus.RESOLVED_COORDINATES,
                    latitude = lat,
                    longitude = lon,
                    placeName = labelHint ?: String.format(Locale.US, "%.4f, %.4f", lat, lon),
                    rawText = rawCombined
                )
            }
        }

        // 4) Fallback plain destination string
        return if (trimmedText.length in 2..120) {
            SharedDestination(
                status = ResolutionStatus.QUERY_ONLY,
                placeName = labelHint ?: trimmedText,
                queryText = trimmedText,
                rawText = rawCombined,
                message = "Confirm destination search in ARIA."
            )
        } else {
            SharedDestination(
                status = ResolutionStatus.UNSUPPORTED,
                rawText = rawCombined,
                message = "Unsupported share content."
            )
        }
    }

    private fun parseGeoUri(geoUri: String, subject: String?, rawCombined: String): SharedDestination? {
        val afterScheme = geoUri.substring(4)
        val qIdx = afterScheme.indexOf('?')
        val coordPart = (if (qIdx >= 0) afterScheme.substring(0, qIdx) else afterScheme).trim()
        val queryPart = if (qIdx >= 0) afterScheme.substring(qIdx + 1) else ""

        val params = parseQueryParams(queryPart)
        val qParam = params["q"]

        val baseParts = coordPart.split(',')
        val baseLat = baseParts.getOrNull(0)?.toDoubleOrNull()
        val baseLon = baseParts.getOrNull(1)?.toDoubleOrNull()

        if (qParam != null) {
            val parenMatch = GEO_PARAM_COORD_REGEX.find(qParam)
            if (parenMatch != null) {
                val qlat = parenMatch.groupValues[1].toDoubleOrNull()
                val qlon = parenMatch.groupValues[2].toDoubleOrNull()
                val label = parenMatch.groupValues[3].trim().takeIf { it.isNotEmpty() } ?: subject
                if (isValidLatLon(qlat, qlon)) {
                    return SharedDestination(
                        status = ResolutionStatus.RESOLVED_COORDINATES,
                        latitude = qlat,
                        longitude = qlon,
                        placeName = label,
                        sourceUrl = geoUri,
                        rawText = rawCombined
                    )
                }
            }
        }

        if (isValidLatLon(baseLat, baseLon) && (baseLat != 0.0 || baseLon != 0.0)) {
            return SharedDestination(
                status = ResolutionStatus.RESOLVED_COORDINATES,
                latitude = baseLat,
                longitude = baseLon,
                placeName = qParam?.takeIf { it.isNotBlank() } ?: subject,
                sourceUrl = geoUri,
                rawText = rawCombined
            )
        }

        if (!qParam.isNullOrBlank()) {
            return SharedDestination(
                status = ResolutionStatus.QUERY_ONLY,
                placeName = qParam,
                queryText = qParam,
                sourceUrl = geoUri,
                rawText = rawCombined,
                message = "Confirm geo location search in ARIA."
            )
        }
        return null
    }

    private fun parseGoogleMapsUrl(
        url: String,
        labelHint: String?,
        rawCombined: String
    ): SharedDestination? {
        // !3dLAT!4dLON exact pin coordinates take highest precedence when available
        val pinMatch = PIN_3D_4D_REGEX.find(url)
        val urlPlaceName = extractPlaceNameFromPath(url) ?: labelHint

        if (pinMatch != null) {
            val lat = pinMatch.groupValues[1].toDoubleOrNull()
            val lon = pinMatch.groupValues[2].toDoubleOrNull()
            if (isValidLatLon(lat, lon)) {
                return SharedDestination(
                    status = ResolutionStatus.RESOLVED_COORDINATES,
                    latitude = lat,
                    longitude = lon,
                    placeName = urlPlaceName,
                    sourceUrl = url,
                    rawText = rawCombined
                )
            }
        }

        // @LAT,LON viewport or place center
        val atMatch = AT_COORD_REGEX.find(url)
        if (atMatch != null) {
            val lat = atMatch.groupValues[1].toDoubleOrNull()
            val lon = atMatch.groupValues[2].toDoubleOrNull()
            if (isValidLatLon(lat, lon)) {
                return SharedDestination(
                    status = ResolutionStatus.RESOLVED_COORDINATES,
                    latitude = lat,
                    longitude = lon,
                    placeName = urlPlaceName,
                    sourceUrl = url,
                    rawText = rawCombined
                )
            }
        }

        val uri = try {
            URI(url)
        } catch (_: Exception) {
            null
        }
        val params = parseQueryParams(uri?.rawQuery.orEmpty())
        val queryCandidate = params["destination"]
            ?: params["daddr"]
            ?: params["q"]
            ?: params["query"]
            ?: params["ll"]

        if (!queryCandidate.isNullOrBlank()) {
            val coordMatch = COORD_PAIR_REGEX.matchEntire(queryCandidate.trim())
            if (coordMatch != null) {
                val lat = coordMatch.groupValues[1].toDoubleOrNull()
                val lon = coordMatch.groupValues[2].toDoubleOrNull()
                if (isValidLatLon(lat, lon)) {
                    return SharedDestination(
                        status = ResolutionStatus.RESOLVED_COORDINATES,
                        latitude = lat,
                        longitude = lon,
                        placeName = urlPlaceName,
                        sourceUrl = url,
                        rawText = rawCombined
                    )
                }
            }
            return SharedDestination(
                status = ResolutionStatus.QUERY_ONLY,
                placeName = urlPlaceName ?: queryCandidate,
                queryText = queryCandidate,
                sourceUrl = url,
                rawText = rawCombined,
                message = "Confirm destination in ARIA before calculating OSRM route."
            )
        }

        if (!urlPlaceName.isNullOrBlank()) {
            return SharedDestination(
                status = ResolutionStatus.QUERY_ONLY,
                placeName = urlPlaceName,
                queryText = urlPlaceName,
                sourceUrl = url,
                rawText = rawCombined,
                message = "Confirm destination in ARIA before calculating OSRM route."
            )
        }
        return null
    }

    private fun extractPlaceNameFromPath(url: String): String? {
        val m = PLACE_PATH_REGEX.find(url) ?: return null
        return try {
            URLDecoder.decode(m.groupValues[1].replace('+', ' '), "UTF-8")
                .trim()
                .takeIf { it.isNotEmpty() }
        } catch (_: Exception) {
            m.groupValues[1].replace('+', ' ').trim().takeIf { it.isNotEmpty() }
        }
    }

    private fun extractPlaceLabelHint(
        sharedText: String,
        sharedSubject: String?,
        url: String?
    ): String? {
        val lines = sharedText
            .lineSequence()
            .map { it.trim() }
            .filter { line ->
                line.isNotEmpty() &&
                    (url == null || !line.contains(url)) &&
                    !line.startsWith("http", ignoreCase = true) &&
                    !line.startsWith("Shared route", ignoreCase = true) &&
                    !line.startsWith("From ", ignoreCase = true)
            }
            .toList()
        return lines.firstOrNull() ?: sharedSubject?.trim()?.takeIf { it.isNotEmpty() }
    }

    private fun parseQueryParams(rawQuery: String): Map<String, String> {
        if (rawQuery.isBlank()) return emptyMap()
        val out = LinkedHashMap<String, String>()
        for (pair in rawQuery.split('&')) {
            val idx = pair.indexOf('=')
            if (idx <= 0) continue
            val k = pair.substring(0, idx).lowercase(Locale.ROOT)
            val vRaw = pair.substring(idx + 1)
            val v = try {
                URLDecoder.decode(vRaw, "UTF-8")
            } catch (_: Exception) {
                vRaw
            }
            out[k] = v
        }
        return out
    }

    private fun isAllowedMapsUrl(url: String): Boolean {
        val host = try {
            URI(url).host?.lowercase(Locale.ROOT)
        } catch (_: Exception) {
            null
        } ?: return false
        return host == "maps.app.goo.gl" ||
            host == "goo.gl" ||
            host == "maps.google.com" ||
            host.startsWith("maps.google.") ||
            host == "www.google.com" ||
            host == "google.com" ||
            host.startsWith("www.google.")
    }

    private fun isShortMapsHost(url: String): Boolean {
        val host = try {
            URI(url).host?.lowercase(Locale.ROOT)
        } catch (_: Exception) {
            null
        } ?: return false
        return host == "maps.app.goo.gl" || host == "goo.gl"
    }

    private fun resolveShortMapsRedirects(initialUrl: String): String? {
        var current = initialUrl
        repeat(5) {
            if (!isAllowedMapsUrl(current)) return null
            val conn = try {
                (URL(current).openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = false
                    requestMethod = "HEAD"
                    connectTimeout = 5_000
                    readTimeout = 5_000
                    setRequestProperty("User-Agent", "ARIA-Companion/1.0")
                }
            } catch (_: Exception) {
                return current
            }
            try {
                val code = conn.responseCode
                if (code in 300..399) {
                    val loc = conn.getHeaderField("Location") ?: return current
                    val resolved = URI(current).resolve(loc).toString()
                    if (!isAllowedMapsUrl(resolved)) return null
                    current = resolved
                    if (AT_COORD_REGEX.containsMatchIn(current) || PIN_3D_4D_REGEX.containsMatchIn(current)) {
                        return current
                    }
                } else {
                    return current
                }
            } catch (_: Exception) {
                return current
            } finally {
                conn.disconnect()
            }
        }
        return current
    }

    private fun isValidLatLon(lat: Double?, lon: Double?): Boolean {
        return lat != null && lon != null &&
            lat.isFinite() && lon.isFinite() &&
            lat in -90.0..90.0 && lon in -180.0..180.0 &&
            !(lat == 0.0 && lon == 0.0)
    }

    private val HTTP_URL_REGEX = Regex("""https?://\S+""", RegexOption.IGNORE_CASE)
    private val GEO_URI_REGEX = Regex("""geo:[^\s]+""", RegexOption.IGNORE_CASE)
    private val GEO_PARAM_COORD_REGEX = Regex("""^\s*(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)\s*(?:\(([^)]*)\))?""")
    private val PIN_3D_4D_REGEX = Regex("""!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)""")
    private val AT_COORD_REGEX = Regex("""@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)""")
    private val COORD_PAIR_REGEX = Regex("""(-?\d{1,2}\.\d{3,}),\s*(-?\d{1,3}\.\d{3,})""")
    private val PLACE_PATH_REGEX = Regex("""/maps/place/([^/@?]+)""")
}
