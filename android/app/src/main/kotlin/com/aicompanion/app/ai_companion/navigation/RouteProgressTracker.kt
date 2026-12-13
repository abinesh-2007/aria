package com.aicompanion.app.ai_companion.navigation

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

data class RoutePoint(val lat: Double, val lon: Double)

data class RouteStepInfo(
    val maneuverType: String,
    val lat: Double,
    val lon: Double,
    val distanceMeters: Double,
    val durationSeconds: Double,
    val instruction: String,
    val roadName: String,
    val roundaboutExit: Int?,
    val geometryIndexStart: Int,
    val geometryIndexEnd: Int
)

data class ActiveRouteData(
    val polyline: List<RoutePoint>,
    val steps: List<RouteStepInfo>,
    val totalDistanceMeters: Double,
    val totalDurationSeconds: Double,
    val destinationName: String
)

data class RouteProgressResult(
    val matchedLat: Double,
    val matchedLon: Double,
    val matchedSegmentIndex: Int,
    val segmentFraction: Double,
    val crossTrackMeters: Double,
    val nextTurnDistanceMeters: Double,
    val remainingDistanceMeters: Double,
    val remainingDurationSeconds: Double,
    val currentStepIndex: Int,
    val upcomingManeuverType: String,
    val upcomingInstruction: String,
    val upcomingRoadName: String,
    val roundaboutExit: Int?,
    val isOffRoute: Boolean,
    val shouldReroute: Boolean,
    val isUncertainMatch: Boolean,
    val isArrived: Boolean,
    val routeHeadingDeg: Double
)

/**
 * Matches live GPS positions onto the active polyline using local tangent projection,
 * heading-weighted segment selection (handling parallel roads & route loops),
 * cumulative along-route distance calculation, and conservative multi-observation
 * off-route detection.
 */
class RouteProgressTracker(
    private val offRouteThresholdMeters: Double = 38.0,
    private val requiredConsecutiveOffRoute: Int = 4,
    private val arrivalRadiusMeters: Double = 25.0
) {
    private var route: ActiveRouteData? = null
    private var cumulativeMeters: DoubleArray = DoubleArray(0)
    private var lastMatchedSegIndex: Int = 0
    private var consecutiveOffRouteCount: Int = 0
    private var rerouteRequestedForCurrentDeviation: Boolean = false

    fun setRoute(newRoute: ActiveRouteData) {
        route = newRoute
        lastMatchedSegIndex = 0
        consecutiveOffRouteCount = 0
        rerouteRequestedForCurrentDeviation = false

        val poly = newRoute.polyline
        cumulativeMeters = DoubleArray(poly.size)
        var acc = 0.0
        for (i in 1 until poly.size) {
            acc += HeadingFilter.haversineMeters(
                poly[i - 1].lat, poly[i - 1].lon,
                poly[i].lat, poly[i].lon
            )
            cumulativeMeters[i] = acc
        }
    }

    fun clear() {
        route = null
        cumulativeMeters = DoubleArray(0)
        lastMatchedSegIndex = 0
        consecutiveOffRouteCount = 0
        rerouteRequestedForCurrentDeviation = false
    }

    fun acknowledgeRerouteTriggered() {
        rerouteRequestedForCurrentDeviation = true
    }

    fun update(motion: FilteredMotionState): RouteProgressResult? {
        val active = route ?: return null
        val poly = active.polyline
        if (poly.size < 2) return null

        val cosRef = cos(motion.latitude * PI / 180.0).coerceIn(0.1, 1.0)
        val segCount = poly.size - 1

        // Search locally forward/slightly backward first to respect route loops & avoid backward jumps
        val windowStart = max(0, lastMatchedSegIndex - 3)
        val windowEnd = min(segCount - 1, lastMatchedSegIndex + 40)

        var bestMatch = findBestSegment(
            poly = poly,
            lat = motion.latitude,
            lon = motion.longitude,
            cosRef = cosRef,
            headingDeg = if (motion.hasReliableHeading) motion.headingDeg.toDouble() else null,
            startSeg = windowStart,
            endSeg = windowEnd
        )

        // If local window distance is far, search full route (handles GPS jumps or resume mid-route)
        if (bestMatch.crossTrackMeters > offRouteThresholdMeters) {
            val globalMatch = findBestSegment(
                poly = poly,
                lat = motion.latitude,
                lon = motion.longitude,
                cosRef = cosRef,
                headingDeg = if (motion.hasReliableHeading) motion.headingDeg.toDouble() else null,
                startSeg = 0,
                endSeg = segCount - 1
            )
            if (globalMatch.score < bestMatch.score) {
                bestMatch = globalMatch
            }
        }

        // Prevent backward snap unless actual distance improved significantly
        if (bestMatch.segmentIndex >= lastMatchedSegIndex ||
            bestMatch.crossTrackMeters < offRouteThresholdMeters
        ) {
            lastMatchedSegIndex = bestMatch.segmentIndex
        }

        val segStartCum = cumulativeMeters[bestMatch.segmentIndex]
        val segEndCum = cumulativeMeters[bestMatch.segmentIndex + 1]
        val traveledAlongRoute = segStartCum + (segEndCum - segStartCum) * bestMatch.fraction
        val totalRouteMeters = cumulativeMeters.lastOrNull() ?: active.totalDistanceMeters
        val remainingMeters = max(0.0, totalRouteMeters - traveledAlongRoute)

        // Conservative off-route detection
        val isReliableFix = motion.quality == GpsQuality.GOOD
        val currentlyOff = bestMatch.crossTrackMeters > offRouteThresholdMeters
        if (currentlyOff && isReliableFix) {
            consecutiveOffRouteCount++
        } else if (!currentlyOff) {
            consecutiveOffRouteCount = 0
            rerouteRequestedForCurrentDeviation = false
        }

        val confirmedOffRoute = consecutiveOffRouteCount >= requiredConsecutiveOffRoute
        val shouldReroute = confirmedOffRoute && !rerouteRequestedForCurrentDeviation
        val uncertain = motion.quality == GpsQuality.APPROXIMATE ||
            (currentlyOff && !confirmedOffRoute)

        // Check arrival
        val dest = poly.last()
        val distToDest = HeadingFilter.haversineMeters(
            motion.latitude, motion.longitude,
            dest.lat, dest.lon
        )
        val isArrived = distToDest <= arrivalRadiusMeters &&
            bestMatch.segmentIndex >= max(0, segCount - 4)

        // Find upcoming step along the route using geometry indices + along-route distance
        val steps = active.steps
        var currentStepIdx = 0
        var upcomingStepIdx = 0
        if (steps.isNotEmpty()) {
            for (i in steps.indices) {
                if (bestMatch.segmentIndex >= steps[i].geometryIndexStart) {
                    currentStepIdx = i
                }
            }
            upcomingStepIdx = if (currentStepIdx + 1 < steps.size) {
                currentStepIdx + 1
            } else {
                currentStepIdx
            }
        }

        val nextStep = steps.getOrNull(upcomingStepIdx)
        val nextTurnDistance = if (isArrived) {
            0.0
        } else if (nextStep != null && nextStep.geometryIndexStart in poly.indices) {
            val nextTurnCum = cumulativeMeters[nextStep.geometryIndexStart]
            max(0.0, nextTurnCum - traveledAlongRoute)
        } else {
            remainingMeters
        }

        val remainingRatio = if (totalRouteMeters > 1.0) {
            (remainingMeters / totalRouteMeters).coerceIn(0.0, 1.0)
        } else 0.0
        val remainingDuration = active.totalDurationSeconds * remainingRatio

        return RouteProgressResult(
            matchedLat = bestMatch.projLat,
            matchedLon = bestMatch.projLon,
            matchedSegmentIndex = bestMatch.segmentIndex,
            segmentFraction = bestMatch.fraction,
            crossTrackMeters = bestMatch.crossTrackMeters,
            nextTurnDistanceMeters = nextTurnDistance,
            remainingDistanceMeters = remainingMeters,
            remainingDurationSeconds = remainingDuration,
            currentStepIndex = currentStepIdx,
            upcomingManeuverType = if (isArrived) "arrive" else (nextStep?.maneuverType ?: "straight"),
            upcomingInstruction = if (isArrived) {
                "Arrived at ${active.destinationName}"
            } else {
                nextStep?.instruction ?: "Follow route"
            },
            upcomingRoadName = nextStep?.roadName ?: "",
            roundaboutExit = nextStep?.roundaboutExit,
            isOffRoute = confirmedOffRoute,
            shouldReroute = shouldReroute,
            isUncertainMatch = uncertain,
            isArrived = isArrived,
            routeHeadingDeg = bestMatch.segmentBearingDeg
        )
    }

    private data class SegmentMatch(
        val segmentIndex: Int,
        val fraction: Double,
        val projLat: Double,
        val projLon: Double,
        val crossTrackMeters: Double,
        val segmentBearingDeg: Double,
        val score: Double
    )

    private fun findBestSegment(
        poly: List<RoutePoint>,
        lat: Double,
        lon: Double,
        cosRef: Double,
        headingDeg: Double?,
        startSeg: Int,
        endSeg: Int
    ): SegmentMatch {
        var best: SegmentMatch? = null
        for (i in startSeg..endSeg) {
            val a = poly[i]
            val b = poly[i + 1]
            val ax = 0.0
            val ay = 0.0
            val bx = (b.lon - a.lon) * 111320.0 * cosRef
            val by = (b.lat - a.lat) * 111320.0
            val px = (lon - a.lon) * 111320.0 * cosRef
            val py = (lat - a.lat) * 111320.0

            val abLen2 = bx * bx + by * by
            val t = if (abLen2 > 1e-6) {
                ((px - ax) * bx + (py - ay) * by) / abLen2
            } else 0.0
            val clampedT = t.coerceIn(0.0, 1.0)
            val projX = ax + bx * clampedT
            val projY = ay + by * clampedT
            val dist = hypot(px - projX, py - projY)

            val segBearing = HeadingFilter.initialBearingDegrees(a.lat, a.lon, b.lat, b.lon)
            // Heading penalty prevents parallel opposite-direction roads or perpendicular streets from winning
            val headingPenalty = if (headingDeg != null) {
                val delta = abs(HeadingFilter.angleDeltaDeg(headingDeg, segBearing))
                if (delta > 105.0) 32.0 else (delta / 180.0) * 12.0
            } else 0.0

            val score = dist + headingPenalty
            if (best == null || score < best.score) {
                best = SegmentMatch(
                    segmentIndex = i,
                    fraction = clampedT,
                    projLat = a.lat + (b.lat - a.lat) * clampedT,
                    projLon = a.lon + (b.lon - a.lon) * clampedT,
                    crossTrackMeters = dist,
                    segmentBearingDeg = segBearing,
                    score = score
                )
            }
        }
        return best!!
    }
}

/**
 * Adaptive navigation zoom controller with hysteresis to prevent rapid scale oscillation.
 */
class AdaptiveZoomController(
    private val minHoldMs: Long = 3500L
) {
    private var currentMetersPerPixel: Double = 3.5
    private var lastChangeTimeMs: Long = 0L

    fun reset(initialMetersPerPixel: Double = 3.5) {
        currentMetersPerPixel = initialMetersPerPixel
        lastChangeTimeMs = 0L
    }

    fun update(
        nextTurnDistanceMeters: Double?,
        speedKmh: Float?,
        upcomingManeuverType: String?,
        nowMs: Long
    ): Double {
        val target = computeTargetMetersPerPixel(
            nextTurnDistanceMeters = nextTurnDistanceMeters,
            speedKmh = speedKmh,
            upcomingManeuverType = upcomingManeuverType
        )

        val ratio = abs(target - currentMetersPerPixel) / currentMetersPerPixel
        if (ratio < 0.16) {
            return currentMetersPerPixel
        }

        // Allow zooming in promptly for safety near turns, but enforce hold hysteresis before zooming out
        val zoomingIn = target < currentMetersPerPixel
        if (!zoomingIn && nowMs - lastChangeTimeMs < minHoldMs) {
            return currentMetersPerPixel
        }

        currentMetersPerPixel = target
        lastChangeTimeMs = nowMs
        return currentMetersPerPixel
    }

    internal fun computeTargetMetersPerPixel(
        nextTurnDistanceMeters: Double?,
        speedKmh: Float?,
        upcomingManeuverType: String?
    ): Double {
        val isComplex = upcomingManeuverType == "roundabout" ||
            upcomingManeuverType == "exit" ||
            upcomingManeuverType == "uturn" ||
            upcomingManeuverType == "fork"

        val dist = nextTurnDistanceMeters ?: 250.0
        val spd = speedKmh ?: 30f

        return when {
            isComplex && dist <= 180.0 -> 2.1
            dist <= 110.0 -> 2.2
            dist <= 260.0 -> 3.0
            dist > 650.0 && spd >= 65f -> 6.5
            dist > 450.0 && spd >= 45f -> 4.8
            else -> 3.6
        }
    }
}
