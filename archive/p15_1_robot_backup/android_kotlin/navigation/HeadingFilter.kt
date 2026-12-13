package com.aicompanion.app.ai_companion.navigation

import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/**
 * GPS quality classification used to gate navigation guidance and prevent
 * unreliable heading rotation or false off-route triggers.
 */
enum class GpsQuality {
    GOOD,
    APPROXIMATE,
    LOST
}

data class GpsFix(
    val latitude: Double,
    val longitude: Double,
    val accuracyMeters: Float,
    val speedMps: Float?,
    val bearingDeg: Float?,
    val timestampMs: Long
)

data class FilteredMotionState(
    val latitude: Double,
    val longitude: Double,
    val accuracyMeters: Float,
    val speedKmh: Float?,
    val headingDeg: Float,
    val hasReliableHeading: Boolean,
    val quality: GpsQuality,
    val isStationary: Boolean,
    val timestampMs: Long
)

/**
 * Validates raw Android location fixes, rejects stale or wildly inaccurate coordinates,
 * smooths speed, and maintains a stable circular heading across 0/360 degree wraparound
 * and stationary pauses.
 */
class HeadingFilter(
    private val maxAcceptedAccuracyMeters: Float = 65f,
    private val approximateAccuracyThresholdMeters: Float = 22f,
    private val staleAgeMs: Long = 15_000L,
    private val stationarySpeedThresholdMps: Float = 1.2f,
    private val minCourseDisplacementMeters: Double = 6.0,
    private val headingAlpha: Double = 0.35,
    private val speedAlpha: Float = 0.40f
) {
    private var lastFix: GpsFix? = null
    private var lastMovementAnchor: GpsFix? = null
    private var smoothedHeadingDeg: Double? = null
    private var smoothedSpeedMps: Float? = null

    fun reset() {
        lastFix = null
        lastMovementAnchor = null
        smoothedHeadingDeg = null
        smoothedSpeedMps = null
    }

    fun process(fix: GpsFix, nowMs: Long = fix.timestampMs): FilteredMotionState? {
        if (!fix.latitude.isFinite() || !fix.longitude.isFinite()) return null
        if (fix.latitude < -90.0 || fix.latitude > 90.0 || fix.longitude < -180.0 || fix.longitude > 180.0) {
            return null
        }

        // Reject outdated GPS updates
        if (nowMs - fix.timestampMs > staleAgeMs) {
            return null
        }
        val prev = lastFix
        if (prev != null && fix.timestampMs < prev.timestampMs) {
            return null
        }

        if (!fix.accuracyMeters.isFinite() || fix.accuracyMeters < 0f || fix.accuracyMeters > maxAcceptedAccuracyMeters) {
            return null
        }

        val quality = if (fix.accuracyMeters <= approximateAccuracyThresholdMeters) {
            GpsQuality.GOOD
        } else {
            GpsQuality.APPROXIMATE
        }

        // Speed handling: never invent speed when unavailable
        val rawSpeed = fix.speedMps?.takeIf { it.isFinite() && it >= 0f && it <= 90f }
        val updatedSpeed = when {
            rawSpeed == null -> null
            smoothedSpeedMps == null -> rawSpeed
            else -> smoothedSpeedMps!! + speedAlpha * (rawSpeed - smoothedSpeedMps!!)
        }
        if (updatedSpeed != null) {
            smoothedSpeedMps = updatedSpeed
        } else if (rawSpeed == null) {
            smoothedSpeedMps = null
        }

        val speedKmh = updatedSpeed?.let { if (it < 0.35f) 0f else it * 3.6f }
        val isStationary = rawSpeed != null && rawSpeed < stationarySpeedThresholdMps

        // Determine candidate bearing only when moving reliably
        var candidateBearing: Double? = null
        val anchor = lastMovementAnchor
        if (anchor != null) {
            val distFromAnchor = haversineMeters(
                anchor.latitude, anchor.longitude,
                fix.latitude, fix.longitude
            )
            if (distFromAnchor >= minCourseDisplacementMeters) {
                candidateBearing = initialBearingDegrees(
                    anchor.latitude, anchor.longitude,
                    fix.latitude, fix.longitude
                )
                lastMovementAnchor = fix
            }
        } else {
            lastMovementAnchor = fix
        }

        val sensorBearing = fix.bearingDeg?.takeIf { it.isFinite() }?.let { normalizeAngleDeg(it.toDouble()) }
        val activeBearing = when {
            !isStationary && sensorBearing != null -> sensorBearing
            !isStationary && candidateBearing != null -> candidateBearing
            rawSpeed == null && candidateBearing != null -> candidateBearing
            else -> null
        }

        if (activeBearing != null) {
            val prevHeading = smoothedHeadingDeg
            smoothedHeadingDeg = if (prevHeading == null) {
                activeBearing
            } else {
                smoothCircularAngleDeg(prevHeading, activeBearing, headingAlpha)
            }
        } else if (smoothedHeadingDeg == null && sensorBearing != null) {
            smoothedHeadingDeg = sensorBearing
        }

        lastFix = fix
        val finalHeading = smoothedHeadingDeg ?: 0.0
        return FilteredMotionState(
            latitude = fix.latitude,
            longitude = fix.longitude,
            accuracyMeters = fix.accuracyMeters,
            speedKmh = speedKmh,
            headingDeg = normalizeAngleDeg(finalHeading).toFloat(),
            hasReliableHeading = smoothedHeadingDeg != null,
            quality = quality,
            isStationary = isStationary,
            timestampMs = fix.timestampMs
        )
    }

    companion object {
        private const val EARTH_RADIUS_M = 6_371_000.0

        fun normalizeAngleDeg(deg: Double): Double {
            var d = deg % 360.0
            if (d < 0.0) d += 360.0
            return d
        }

        /**
         * Shortest-arc circular interpolation handling 0/360 degree wraparound cleanly.
         */
        fun smoothCircularAngleDeg(fromDeg: Double, toDeg: Double, alpha: Double): Double {
            val a = normalizeAngleDeg(fromDeg) * PI / 180.0
            val b = normalizeAngleDeg(toDeg) * PI / 180.0
            val x = (1.0 - alpha) * cos(a) + alpha * cos(b)
            val y = (1.0 - alpha) * sin(a) + alpha * sin(b)
            if (hypot(x, y) < 1e-6) return normalizeAngleDeg(toDeg)
            val angle = atan2(y, x) * 180.0 / PI
            return normalizeAngleDeg(angle)
        }

        fun angleDeltaDeg(a: Double, b: Double): Double {
            var diff = normalizeAngleDeg(b) - normalizeAngleDeg(a)
            while (diff > 180.0) diff -= 360.0
            while (diff < -180.0) diff += 360.0
            return diff
        }

        fun haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
            val phi1 = lat1 * PI / 180.0
            val phi2 = lat2 * PI / 180.0
            val dPhi = (lat2 - lat1) * PI / 180.0
            val dLambda = (lon2 - lon1) * PI / 180.0
            val sinDPhi = sin(dPhi / 2.0)
            val sinDLambda = sin(dLambda / 2.0)
            val a = sinDPhi * sinDPhi + cos(phi1) * cos(phi2) * sinDLambda * sinDLambda
            val c = 2.0 * atan2(kotlin.math.sqrt(a), kotlin.math.sqrt((1.0 - a).coerceAtLeast(0.0)))
            return EARTH_RADIUS_M * c
        }

        fun initialBearingDegrees(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
            val phi1 = lat1 * PI / 180.0
            val phi2 = lat2 * PI / 180.0
            val dLambda = (lon2 - lon1) * PI / 180.0
            val y = sin(dLambda) * cos(phi2)
            val x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(dLambda)
            val deg = atan2(y, x) * 180.0 / PI
            return normalizeAngleDeg(deg)
        }
    }
}
