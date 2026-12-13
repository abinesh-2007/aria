package com.aicompanion.app.ai_companion.navigation

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Handler
import android.os.Looper
import android.util.Base64
import androidx.core.content.ContextCompat
import com.aicompanion.app.ai_companion.companion.CompanionPreferences
import com.aicompanion.app.ai_companion.companion.CompanionSyncService
import com.aicompanion.app.ai_companion.companion.MediaSessionMonitor
import kotlin.math.abs

/**
 * Coordinates the native navigation lifecycle across both:
 * 1) Independent ARIA OSM + OSRM navigation (`aria_osm`).
 * 2) Automatic Google Maps Companion Mode (`google_maps`) via active Google Maps notifications,
 *    phone GPS location/bearing, and real OpenStreetMap surrounding roads.
 *
 * Operates independently of any mounted Flutter widget and never wakes or loads Gemma AI.
 */
object NavigationSessionManager {

    enum class ActiveSource(val wire: String) {
        NONE("none"),
        ARIA_OSM("aria_osm"),
        GOOGLE_MAPS("google_maps")
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val headingFilter = HeadingFilter()
    private val progressTracker = RouteProgressTracker()
    private val zoomController = AdaptiveZoomController()

    @Volatile
    private var initialized = false
    private var appContext: Context? = null

    private var navigationSource: String = CompanionPreferences.NAV_SOURCE_AUTO_GMAPS
    private var autoDetectGoogleMaps: Boolean = true
    private var overpassBaseUrl: String = CompanionPreferences.DEFAULT_OVERPASS_URL
    private var strictOnDeviceOnly: Boolean = false

    private var activeSource: ActiveSource = ActiveSource.NONE
    private var isNavigating: Boolean = false
    private var isTestMode: Boolean = false
    private var isArmedGoogleMaps: Boolean = false
    private var backgroundLocationBlocked: Boolean = false
    private var liveNavDisplayEnabled: Boolean = true
    private var autoSwitchNavDisplay: Boolean = true
    private var targetFps: Double = 1.5
    private var showBuildingsOnOled: Boolean = false

    private var activeRoute: ActiveRouteData? = null
    private var surroundingRoads: List<RenderRoadSegment> = emptyList()
    private var surroundingRoadsSourceLabel: String = "OpenStreetMap"
    private var mapDataUnavailable: Boolean = false
    private var buildings: List<List<RoutePoint>> = emptyList()
    private var latestMotion: FilteredMotionState? = null
    private var latestProgress: RouteProgressResult? = null
    private var lastFrameBytes: ByteArray = ByteArray(MiniMapRenderer.FRAME_BYTES)
    private var currentMetersPerPixel: Double = 3.5

    private var googleMapsState: GoogleMapsNavigationMonitor.GoogleMapsNavState =
        GoogleMapsNavigationMonitor.GoogleMapsNavState.INACTIVE

    private var lastValidFixWallMs: Long = 0L
    private var lastRenderWallMs: Long = 0L
    private var lastManeuverRendered: String? = null
    private var lastGridFetchPoint: RoutePoint? = null
    private var lastRerouteEventWallMs: Long = 0L

    var onNavigationEvent: ((Map<String, Any?>) -> Unit)? = null

    private val watchdogRunnable = object : Runnable {
        override fun run() {
            if (!isNavigating || isTestMode) return
            val now = System.currentTimeMillis()
            if (lastValidFixWallMs > 0L && (now - lastValidFixWallMs) > 12_000L) {
                renderAndDispatch(now, gpsLostOverride = true, forceSend = false)
            }
            mainHandler.postDelayed(this, 2000L)
        }
    }

    fun initialize(context: Context) {
        val ctx = context.applicationContext
        appContext = ctx
        if (initialized) return
        initialized = true

        val prefs = CompanionPreferences(ctx)
        navigationSource = prefs.navigationSource
        autoDetectGoogleMaps = prefs.autoDetectGoogleMaps
        overpassBaseUrl = prefs.overpassBaseUrl
        strictOnDeviceOnly = prefs.strictOnDeviceOnly

        GoogleMapsNavigationMonitor.onStateChanged = { state ->
            onGoogleMapsStateChanged(state)
        }
        val currentGmaps = GoogleMapsNavigationMonitor.currentState
        if (currentGmaps.isActive) {
            onGoogleMapsStateChanged(currentGmaps)
        }
    }

    fun isSessionActive(): Boolean = isNavigating
    fun isGoogleMapsCompanionActive(): Boolean = isNavigating && activeSource == ActiveSource.GOOGLE_MAPS
    fun isBackgroundLocationBlocked(): Boolean = backgroundLocationBlocked

    fun setNavigationPreferences(
        context: Context,
        source: String,
        autoDetect: Boolean
    ) {
        val ctx = context.applicationContext
        appContext = ctx
        val prefs = CompanionPreferences(ctx)
        prefs.navigationSource = source
        prefs.autoDetectGoogleMaps = autoDetect

        mainHandler.post {
            navigationSource = prefs.navigationSource
            autoDetectGoogleMaps = prefs.autoDetectGoogleMaps

            when (navigationSource) {
                CompanionPreferences.NAV_SOURCE_DISABLED -> {
                    stopNavigationInternal(clearGmapsRef = false)
                }
                CompanionPreferences.NAV_SOURCE_ARIA_OSM -> {
                    if (activeSource == ActiveSource.GOOGLE_MAPS) {
                        stopNavigationInternal(clearGmapsRef = false)
                    }
                }
                CompanionPreferences.NAV_SOURCE_AUTO_GMAPS -> {
                    if (autoDetectGoogleMaps &&
                        googleMapsState.isActive &&
                        CompanionSyncService.instance?.isBleConnected() == true &&
                        activeSource != ActiveSource.GOOGLE_MAPS
                    ) {
                        activateGoogleMapsCompanion(System.currentTimeMillis())
                    } else if (!autoDetectGoogleMaps && activeSource == ActiveSource.GOOGLE_MAPS) {
                        stopNavigationInternal(clearGmapsRef = false)
                    }
                }
            }
            emitStateEvent()
        }
    }

    fun syncProviderConfig(context: Context, overpassUrl: String, strictOffline: Boolean) {
        val prefs = CompanionPreferences(context.applicationContext)
        prefs.overpassBaseUrl = overpassUrl
        prefs.strictOnDeviceOnly = strictOffline
        mainHandler.post {
            overpassBaseUrl = prefs.overpassBaseUrl
            strictOnDeviceOnly = prefs.strictOnDeviceOnly
        }
    }

    fun armGoogleMapsCompanion(context: Context): Boolean {
        val ctx = context.applicationContext
        appContext = ctx
        if (!NavigationLocationService.hasLocationPermission(ctx)) {
            backgroundLocationBlocked = true
            emitStateEvent()
            return false
        }
        val started = NavigationLocationService.armGoogleMapsCompanion(ctx)
        mainHandler.post {
            isArmedGoogleMaps = started
            backgroundLocationBlocked = !started
            if (started &&
                navigationSource == CompanionPreferences.NAV_SOURCE_AUTO_GMAPS &&
                autoDetectGoogleMaps &&
                googleMapsState.isActive &&
                CompanionSyncService.instance?.isBleConnected() == true
            ) {
                activateGoogleMapsCompanion(System.currentTimeMillis())
            } else {
                emitStateEvent()
            }
        }
        return started
    }

    fun onLocationServiceStarted() {
        mainHandler.post {
            if (backgroundLocationBlocked) {
                backgroundLocationBlocked = false
                emitStateEvent()
            }
        }
    }

    fun startNavigation(
        route: ActiveRouteData,
        roads: List<RenderRoadSegment>,
        buildingPolys: List<List<RoutePoint>>,
        liveDisplay: Boolean,
        autoSwitch: Boolean,
        fps: Double,
        includeBuildings: Boolean
    ) {
        mainHandler.post {
            if (navigationSource == CompanionPreferences.NAV_SOURCE_DISABLED) {
                navigationSource = CompanionPreferences.NAV_SOURCE_ARIA_OSM
                appContext?.let { CompanionPreferences(it).navigationSource = navigationSource }
            }
            isTestMode = false
            activeSource = ActiveSource.ARIA_OSM
            isNavigating = true
            backgroundLocationBlocked = false
            liveNavDisplayEnabled = liveDisplay
            autoSwitchNavDisplay = autoSwitch
            targetFps = fps.coerceIn(0.5, 2.0)
            showBuildingsOnOled = includeBuildings

            headingFilter.reset()
            zoomController.reset(3.5)
            progressTracker.setRoute(route)

            activeRoute = route
            surroundingRoads = roads
            surroundingRoadsSourceLabel = if (roads.isNotEmpty()) "OpenStreetMap" else "Route intersections"
            mapDataUnavailable = roads.isEmpty() && route.polyline.isEmpty()
            buildings = buildingPolys
            latestMotion = null
            latestProgress = null
            lastValidFixWallMs = 0L
            lastRenderWallMs = 0L
            lastManeuverRendered = null
            lastGridFetchPoint = null

            val initialPoint = route.polyline.firstOrNull()
            if (initialPoint != null) {
                val initialHeading = if (route.polyline.size >= 2) {
                    HeadingFilter.initialBearingDegrees(
                        route.polyline[0].lat, route.polyline[0].lon,
                        route.polyline[1].lat, route.polyline[1].lon
                    )
                } else 0.0
                val step0 = route.steps.firstOrNull()
                val companion = CompanionSyncService.instance
                val snap = companion?.buildStateMap()
                val batteryMap = snap?.get("battery") as? Map<*, *>
                val batteryPct = (batteryMap?.get("percentage") as? Number)?.toInt()
                val charging = (batteryMap?.get("isCharging") as? Boolean) ?: false
                val bleConnected = companion?.isBleConnected() == true

                lastFrameBytes = MiniMapRenderer.render(
                    RenderInput(
                        centerLat = initialPoint.lat,
                        centerLon = initialPoint.lon,
                        headingDeg = initialHeading,
                        metersPerPixel = 3.5,
                        activeRoute = route.polyline.map { RoutePoint(it.lat, it.lon) },
                        matchedSegmentIndex = 0,
                        surroundingRoads = roads,
                        buildings = if (includeBuildings) buildingPolys else emptyList(),
                        upcomingManeuverType = step0?.maneuverType ?: "depart",
                        nextTurnDistanceMeters = step0?.distanceMeters ?: route.totalDistanceMeters,
                        speedKmh = null,
                        batteryPercent = batteryPct,
                        isCharging = charging,
                        isBleConnected = bleConnected,
                        gpsQuality = GpsQuality.APPROXIMATE,
                        isOffRoute = false,
                        isArrived = false,
                        mapDataUnavailable = false
                    )
                )
                dispatchToCompanion(lastFrameBytes, force = true, gpsLost = false, offRoute = false)
            }

            mainHandler.removeCallbacks(watchdogRunnable)
            mainHandler.postDelayed(watchdogRunnable, 2000L)
            emitStateEvent()
        }
    }

    fun updateRoute(route: ActiveRouteData) {
        mainHandler.post {
            if (!isNavigating || activeSource != ActiveSource.ARIA_OSM) return@post
            activeRoute = route
            progressTracker.setRoute(route)
            val now = System.currentTimeMillis()
            renderAndDispatch(now, gpsLostOverride = false, forceSend = true)
        }
    }

    fun updateRoadContext(roads: List<RenderRoadSegment>, buildingPolys: List<List<RoutePoint>>) {
        mainHandler.post {
            surroundingRoads = roads
            buildings = buildingPolys
            if (roads.isNotEmpty()) {
                surroundingRoadsSourceLabel = "OpenStreetMap"
                mapDataUnavailable = false
            }
            if (isNavigating && !isTestMode) {
                renderAndDispatch(System.currentTimeMillis(), gpsLostOverride = false, forceSend = false)
            }
        }
    }

    fun updateSettings(
        liveDisplay: Boolean,
        autoSwitch: Boolean,
        fps: Double,
        includeBuildings: Boolean
    ) {
        mainHandler.post {
            liveNavDisplayEnabled = liveDisplay
            autoSwitchNavDisplay = autoSwitch
            targetFps = fps.coerceIn(0.5, 2.0)
            showBuildingsOnOled = includeBuildings
            if (!liveDisplay) {
                CompanionSyncService.instance?.getMapTransport()?.sendNavigationStop()
            } else if (isNavigating) {
                renderAndDispatch(System.currentTimeMillis(), gpsLostOverride = false, forceSend = true)
            }
            emitStateEvent()
        }
    }

    fun stopNavigation() {
        mainHandler.post {
            stopNavigationInternal(clearGmapsRef = false)
            emitStateEvent()
        }
    }

    private fun stopNavigationInternal(clearGmapsRef: Boolean) {
        isNavigating = false
        isTestMode = false
        isArmedGoogleMaps = false
        backgroundLocationBlocked = false
        activeSource = ActiveSource.NONE
        mainHandler.removeCallbacks(watchdogRunnable)
        activeRoute = null
        surroundingRoads = emptyList()
        buildings = emptyList()
        mapDataUnavailable = false
        latestMotion = null
        latestProgress = null
        lastFrameBytes = ByteArray(MiniMapRenderer.FRAME_BYTES)
        lastValidFixWallMs = 0L
        lastRenderWallMs = 0L
        lastManeuverRendered = null
        lastGridFetchPoint = null
        progressTracker.clear()
        headingFilter.reset()
        if (clearGmapsRef) {
            googleMapsState = GoogleMapsNavigationMonitor.GoogleMapsNavState.INACTIVE
        }
        appContext?.let { NavigationLocationService.stop(it) }
        CompanionSyncService.instance?.getMapTransport()?.sendNavigationStop()
        CompanionSyncService.instance?.notifyStateChanged()
    }

    fun onGoogleMapsStateChanged(nextState: GoogleMapsNavigationMonitor.GoogleMapsNavState) {
        mainHandler.post {
            val prevActive = googleMapsState.isActive
            googleMapsState = nextState
            val now = System.currentTimeMillis()

            if (!nextState.isActive) {
                if (activeSource == ActiveSource.GOOGLE_MAPS) {
                    stopNavigationInternal(clearGmapsRef = true)
                } else {
                    emitStateEvent()
                }
                return@post
            }

            // Active Google Maps notification received
            val bleConnected = CompanionSyncService.instance?.isBleConnected() == true
            val canAutoActivate = navigationSource == CompanionPreferences.NAV_SOURCE_AUTO_GMAPS &&
                autoDetectGoogleMaps &&
                bleConnected

            if (canAutoActivate) {
                if (activeSource != ActiveSource.GOOGLE_MAPS || !prevActive) {
                    activateGoogleMapsCompanion(now)
                } else if (isNavigating && !isTestMode) {
                    // Immediate re-render if maneuver, turn distance, or reroute status updated
                    currentMetersPerPixel = zoomController.update(
                        nextTurnDistanceMeters = nextState.nextTurnDistanceMeters,
                        speedKmh = latestMotion?.speedKmh,
                        upcomingManeuverType = nextState.maneuverType,
                        nowMs = now
                    )
                    renderAndDispatch(now, gpsLostOverride = latestMotion == null, forceSend = true)
                }
            } else {
                emitStateEvent()
            }
        }
    }

    private fun activateGoogleMapsCompanion(nowMs: Long) {
        // Clear any existing ARIA OSRM trip so two routing engines never conflict
        isTestMode = false
        activeRoute = null
        latestProgress = null
        progressTracker.clear()

        activeSource = ActiveSource.GOOGLE_MAPS
        isNavigating = true
        headingFilter.reset()
        zoomController.reset(3.5)
        lastRenderWallMs = 0L
        lastManeuverRendered = null
        lastGridFetchPoint = null

        val ctx = appContext
        if (ctx != null) {
            val destLabel = googleMapsState.destinationName ?: "Google Maps"
            val started = NavigationLocationService.start(ctx, destLabel, sourceMode = "google_maps")
            backgroundLocationBlocked = !started

            // Seed from last known location immediately while GPS settles
            if (latestMotion == null) {
                seedLastKnownFix(ctx, nowMs)
            }
            latestMotion?.let { m ->
                requestNativeRoadFetchIfNeeded(RoutePoint(m.latitude, m.longitude), nowMs)
            }
        }

        mainHandler.removeCallbacks(watchdogRunnable)
        mainHandler.postDelayed(watchdogRunnable, 2000L)
        renderAndDispatch(nowMs, gpsLostOverride = latestMotion == null, forceSend = true)
        CompanionSyncService.instance?.notifyStateChanged()
    }

    @SuppressLint("MissingPermission")
    private fun seedLastKnownFix(context: Context, nowMs: Long) {
        val hasFine = ContextCompat.checkSelfPermission(
            context, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ContextCompat.checkSelfPermission(
            context, Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasFine && !hasCoarse) return

        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        val best = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
            .mapNotNull { p -> try { lm.getLastKnownLocation(p) } catch (_: Exception) { null } }
            .maxByOrNull { it.time } ?: return

        val filtered = headingFilter.process(
            GpsFix(
                latitude = best.latitude,
                longitude = best.longitude,
                accuracyMeters = if (best.hasAccuracy()) best.accuracy else 50f,
                speedMps = if (best.hasSpeed()) best.speed else null,
                bearingDeg = if (best.hasBearing()) best.bearing else null,
                timestampMs = best.time
            ),
            nowMs
        )
        if (filtered != null) {
            latestMotion = filtered
            lastValidFixWallMs = nowMs
            OsmRoadContextFetcher.getCachedRoadsForLocation(filtered.latitude, filtered.longitude)?.let {
                surroundingRoads = it
                surroundingRoadsSourceLabel = "OpenStreetMap (Cached)"
                mapDataUnavailable = it.isEmpty()
            }
        }
    }

    private fun requestNativeRoadFetchIfNeeded(center: RoutePoint, nowMs: Long) {
        val lastFetch = lastGridFetchPoint
        if (lastFetch != null &&
            HeadingFilter.haversineMeters(lastFetch.lat, lastFetch.lon, center.lat, center.lon) < 450.0 &&
            surroundingRoads.isNotEmpty()
        ) {
            return
        }
        lastGridFetchPoint = center
        OsmRoadContextFetcher.fetchAsync(
            lat = center.lat,
            lon = center.lon,
            overpassUrl = overpassBaseUrl,
            strictOnDeviceOnly = strictOnDeviceOnly,
            nowMs = nowMs
        ) { result ->
            mainHandler.post {
                if (!isNavigating || activeSource != ActiveSource.GOOGLE_MAPS) return@post
                if (result.roads.isNotEmpty()) {
                    surroundingRoads = result.roads
                    surroundingRoadsSourceLabel = result.sourceLabel
                    mapDataUnavailable = false
                } else if (surroundingRoads.isEmpty()) {
                    surroundingRoadsSourceLabel = result.sourceLabel
                    mapDataUnavailable = result.unavailable
                }
                renderAndDispatch(System.currentTimeMillis(), gpsLostOverride = false, forceSend = false)
            }
        }
    }

    fun onLocationUpdate(fix: GpsFix) {
        mainHandler.post {
            if (!isNavigating || isTestMode) return@post
            val now = System.currentTimeMillis()
            val motion = headingFilter.process(fix, now) ?: return@post
            latestMotion = motion
            lastValidFixWallMs = now
            backgroundLocationBlocked = false

            if (activeSource == ActiveSource.GOOGLE_MAPS) {
                currentMetersPerPixel = zoomController.update(
                    nextTurnDistanceMeters = googleMapsState.nextTurnDistanceMeters,
                    speedKmh = motion.speedKmh,
                    upcomingManeuverType = googleMapsState.maneuverType,
                    nowMs = now
                )
                requestNativeRoadFetchIfNeeded(RoutePoint(motion.latitude, motion.longitude), now)
                val minFrameIntervalMs = (1000.0 / targetFps).toLong().coerceIn(500L, 2000L)
                val maneuverChanged = googleMapsState.maneuverType != lastManeuverRendered
                if (maneuverChanged || (now - lastRenderWallMs) >= minFrameIntervalMs) {
                    renderAndDispatch(now, gpsLostOverride = false, forceSend = maneuverChanged)
                } else {
                    emitStateEvent()
                }
                return@post
            }

            // ARIA Independent OSM + OSRM Route Tracking
            val progress = progressTracker.update(motion)
            latestProgress = progress

            if (progress != null) {
                currentMetersPerPixel = zoomController.update(
                    nextTurnDistanceMeters = progress.nextTurnDistanceMeters,
                    speedKmh = motion.speedKmh,
                    upcomingManeuverType = progress.upcomingManeuverType,
                    nowMs = now
                )

                if (progress.shouldReroute && now - lastRerouteEventWallMs > 12_000L) {
                    lastRerouteEventWallMs = now
                    progressTracker.acknowledgeRerouteTriggered()
                    emitStateEvent(requestReroute = true)
                }
            }

            val lastFetch = lastGridFetchPoint
            if (lastFetch == null ||
                HeadingFilter.haversineMeters(lastFetch.lat, lastFetch.lon, motion.latitude, motion.longitude) >= 450.0
            ) {
                lastGridFetchPoint = RoutePoint(motion.latitude, motion.longitude)
                emitStateEvent(requestRoadRefresh = true)
            }

            val minFrameIntervalMs = (1000.0 / targetFps).toLong().coerceIn(500L, 2000L)
            val maneuverChanged = progress?.upcomingManeuverType != lastManeuverRendered
            if (maneuverChanged || (now - lastRenderWallMs) >= minFrameIntervalMs) {
                renderAndDispatch(now, gpsLostOverride = false, forceSend = maneuverChanged)
            } else {
                emitStateEvent()
            }
        }
    }

    fun onBluetoothReadyForNavigation() {
        mainHandler.post {
            if (activeSource == ActiveSource.ARIA_OSM && isNavigating && liveNavDisplayEnabled) {
                dispatchToCompanion(
                    lastFrameBytes,
                    force = true,
                    gpsLost = latestMotion?.quality == GpsQuality.LOST,
                    offRoute = latestProgress?.isOffRoute == true
                )
                emitStateEvent()
                return@post
            }
            if (navigationSource == CompanionPreferences.NAV_SOURCE_AUTO_GMAPS &&
                autoDetectGoogleMaps &&
                googleMapsState.isActive
            ) {
                activateGoogleMapsCompanion(System.currentTimeMillis())
                return@post
            }
            emitStateEvent()
        }
    }

    fun onBluetoothDisconnected() {
        mainHandler.post {
            if (activeSource == ActiveSource.GOOGLE_MAPS) {
                // Clear stale navigation display while disconnected; restore automatically on reconnect
                isNavigating = false
                activeSource = ActiveSource.NONE
                mainHandler.removeCallbacks(watchdogRunnable)
                lastFrameBytes = ByteArray(MiniMapRenderer.FRAME_BYTES)
                surroundingRoads = emptyList()
                lastValidFixWallMs = 0L
                lastRenderWallMs = 0L
                lastGridFetchPoint = null
                if (!isArmedGoogleMaps) {
                    appContext?.let { NavigationLocationService.stop(it) }
                }
            }
            emitStateEvent()
        }
    }

    fun onBatteryOrTransportChanged() {
        mainHandler.post {
            if (isNavigating && !isTestMode) {
                renderAndDispatch(System.currentTimeMillis(), gpsLostOverride = false, forceSend = false)
            } else {
                emitStateEvent()
            }
        }
    }

    fun sendTestFrame(frameBytes: ByteArray, corrupted: Boolean) {
        mainHandler.post {
            if (frameBytes.size != MiniMapRenderer.FRAME_BYTES) return@post
            isTestMode = true
            lastFrameBytes = frameBytes.copyOf()
            val transport = CompanionSyncService.instance?.getMapTransport()
            if (transport != null) {
                if (corrupted) {
                    transport.sendCorruptedTestFrame(lastFrameBytes)
                } else {
                    transport.sendFrame(lastFrameBytes, force = true)
                }
            }
            emitStateEvent()
        }
    }

    fun stopTestFrame() {
        mainHandler.post {
            isTestMode = false
            if (!isNavigating) {
                CompanionSyncService.instance?.getMapTransport()?.sendNavigationStop()
            }
            emitStateEvent()
        }
    }

    fun buildStateMap(
        requestReroute: Boolean = false,
        requestRoadRefresh: Boolean = false
    ): Map<String, Any?> {
        val now = System.currentTimeMillis()
        val motion = latestMotion
        val progress = latestProgress
        val transport = CompanionSyncService.instance?.getMapTransport()?.snapshot()
        val isGmaps = activeSource == ActiveSource.GOOGLE_MAPS

        val gmapsStale = googleMapsState.computeInstructionStale(now)
        val effectiveManeuver = if (isGmaps) {
            if (gmapsStale) "straight" else googleMapsState.maneuverType
        } else {
            progress?.upcomingManeuverType ?: "straight"
        }
        val effectiveNextDist = if (isGmaps) {
            if (gmapsStale) null else googleMapsState.nextTurnDistanceMeters
        } else {
            progress?.nextTurnDistanceMeters
        }
        val effectiveRemDist = if (isGmaps) googleMapsState.remainingDistanceMeters else progress?.remainingDistanceMeters
        val effectiveRemDur = if (isGmaps) googleMapsState.remainingDurationSeconds else progress?.remainingDurationSeconds
        val effectiveInstruction = if (isGmaps) {
            if (gmapsStale) "Waiting for updated Google Maps instruction" else googleMapsState.instruction
        } else {
            progress?.upcomingInstruction ?: ""
        }
        val effectiveRoad = if (isGmaps) googleMapsState.roadName else (progress?.upcomingRoadName ?: "")
        val hasRouteGeometry = activeSource == ActiveSource.ARIA_OSM && activeRoute != null

        return mapOf(
            "isNavigating" to isNavigating,
            "isTestMode" to isTestMode,
            "navigationSource" to navigationSource,
            "autoDetectGoogleMaps" to autoDetectGoogleMaps,
            "activeSource" to activeSource.wire,
            "hasRouteGeometry" to hasRouteGeometry,
            "routeGeometryAvailable" to hasRouteGeometry,
            "roadSourceLabel" to if (isGmaps) surroundingRoadsSourceLabel else "OpenStreetMap",
            "surroundingRoadCount" to surroundingRoads.size,
            "mapDataUnavailable" to mapDataUnavailable,
            "backgroundLocationBlocked" to backgroundLocationBlocked,
            "isGoogleMapsArmed" to isArmedGoogleMaps,
            "hasNotificationAccess" to (appContext?.let { MediaSessionMonitor.isNotificationAccessGranted(it) } ?: false),
            "liveNavDisplayEnabled" to liveNavDisplayEnabled,
            "autoSwitchNavDisplay" to autoSwitchNavDisplay,
            "targetFps" to targetFps,
            "latitude" to motion?.latitude,
            "longitude" to motion?.longitude,
            "accuracyMeters" to motion?.accuracyMeters?.toDouble(),
            "speedKmh" to motion?.speedKmh?.toDouble(),
            "headingDeg" to motion?.headingDeg?.toDouble(),
            "gpsQuality" to (motion?.quality?.name?.lowercase() ?: "lost"),
            "nextTurnDistanceMeters" to effectiveNextDist,
            "remainingDistanceMeters" to effectiveRemDist,
            "remainingDurationSeconds" to effectiveRemDur,
            "upcomingManeuverType" to effectiveManeuver,
            "upcomingInstruction" to effectiveInstruction,
            "upcomingRoadName" to effectiveRoad,
            "roundaboutExit" to if (isGmaps) null else progress?.roundaboutExit,
            "currentStepIndex" to if (isGmaps) 0 else (progress?.currentStepIndex ?: 0),
            "matchedSegmentIndex" to if (isGmaps) 0 else (progress?.matchedSegmentIndex ?: 0),
            "crossTrackMeters" to if (isGmaps) null else progress?.crossTrackMeters,
            "isOffRoute" to if (isGmaps) googleMapsState.isRerouting else (progress?.isOffRoute ?: false),
            "isUncertainMatch" to if (isGmaps) false else (progress?.isUncertainMatch ?: false),
            "isArrived" to if (isGmaps) googleMapsState.isArrived else (progress?.isArrived ?: false),
            "metersPerPixel" to currentMetersPerPixel,
            "requestReroute" to requestReroute,
            "requestRoadRefresh" to requestRoadRefresh,
            "googleMaps" to googleMapsState.toMap(now),
            "oledFrameBase64" to Base64.encodeToString(lastFrameBytes, Base64.NO_WRAP),
            "transport" to transport?.toMap()
        )
    }

    private fun renderAndDispatch(nowMs: Long, gpsLostOverride: Boolean, forceSend: Boolean) {
        val motion = latestMotion
        val companion = CompanionSyncService.instance
        val snap = companion?.buildStateMap()
        val batteryMap = snap?.get("battery") as? Map<*, *>
        val batteryPct = (batteryMap?.get("percentage") as? Number)?.toInt()
        val charging = (batteryMap?.get("isCharging") as? Boolean) ?: false
        val bleConnected = companion?.isBleConnected() == true

        if (activeSource == ActiveSource.GOOGLE_MAPS) {
            val gmapsStale = googleMapsState.computeInstructionStale(nowMs)
            val maneuver = if (gmapsStale) "straight" else googleMapsState.maneuverType
            val nextDist = if (gmapsStale) null else googleMapsState.nextTurnDistanceMeters
            val effectiveQuality = when {
                motion == null || gpsLostOverride -> GpsQuality.LOST
                else -> motion.quality
            }
            val centerLat = motion?.latitude ?: 0.0
            val centerLon = motion?.longitude ?: 0.0
            val heading = motion?.headingDeg?.toDouble() ?: 0.0
            val roadsUnavailableNow = motion == null || (surroundingRoads.isEmpty() && mapDataUnavailable)

            lastManeuverRendered = maneuver
            lastRenderWallMs = nowMs
            lastFrameBytes = MiniMapRenderer.render(
                RenderInput(
                    centerLat = centerLat,
                    centerLon = centerLon,
                    headingDeg = heading,
                    metersPerPixel = currentMetersPerPixel,
                    activeRoute = emptyList(), // No Google Maps route polyline available; never fabricate
                    matchedSegmentIndex = 0,
                    surroundingRoads = if (motion != null) surroundingRoads else emptyList(),
                    buildings = emptyList(),
                    upcomingManeuverType = maneuver,
                    nextTurnDistanceMeters = nextDist,
                    speedKmh = motion?.speedKmh,
                    batteryPercent = batteryPct,
                    isCharging = charging,
                    isBleConnected = bleConnected,
                    gpsQuality = effectiveQuality,
                    isOffRoute = googleMapsState.isRerouting,
                    isArrived = googleMapsState.isArrived,
                    mapDataUnavailable = roadsUnavailableNow
                )
            )

            if (liveNavDisplayEnabled && autoSwitchNavDisplay) {
                dispatchToCompanion(
                    lastFrameBytes,
                    force = forceSend,
                    gpsLost = effectiveQuality == GpsQuality.LOST,
                    offRoute = googleMapsState.isRerouting
                )
            }
            emitStateEvent()
            return
        }

        val route = activeRoute ?: return
        val progress = latestProgress
        val centerLat = motion?.latitude ?: route.polyline.first().lat
        val centerLon = motion?.longitude ?: route.polyline.first().lon
        val heading = if (motion != null && motion.hasReliableHeading) {
            motion.headingDeg.toDouble()
        } else {
            progress?.routeHeadingDeg ?: 0.0
        }

        val effectiveQuality = if (gpsLostOverride) GpsQuality.LOST else (motion?.quality ?: GpsQuality.APPROXIMATE)
        val maneuver = progress?.upcomingManeuverType ?: route.steps.firstOrNull()?.maneuverType ?: "straight"
        lastManeuverRendered = maneuver
        lastRenderWallMs = nowMs

        lastFrameBytes = MiniMapRenderer.render(
            RenderInput(
                centerLat = centerLat,
                centerLon = centerLon,
                headingDeg = heading,
                metersPerPixel = currentMetersPerPixel,
                activeRoute = route.polyline,
                matchedSegmentIndex = progress?.matchedSegmentIndex ?: 0,
                surroundingRoads = surroundingRoads,
                buildings = if (showBuildingsOnOled) buildings else emptyList(),
                upcomingManeuverType = maneuver,
                nextTurnDistanceMeters = progress?.nextTurnDistanceMeters,
                speedKmh = motion?.speedKmh,
                batteryPercent = batteryPct,
                isCharging = charging,
                isBleConnected = bleConnected,
                gpsQuality = effectiveQuality,
                isOffRoute = progress?.isOffRoute ?: false,
                isArrived = progress?.isArrived ?: false,
                mapDataUnavailable = false
            )
        )

        if (liveNavDisplayEnabled && autoSwitchNavDisplay) {
            dispatchToCompanion(
                lastFrameBytes,
                force = forceSend,
                gpsLost = effectiveQuality == GpsQuality.LOST,
                offRoute = progress?.isOffRoute == true
            )
        }
        emitStateEvent()
    }

    private fun dispatchToCompanion(
        frame: ByteArray,
        force: Boolean,
        gpsLost: Boolean,
        offRoute: Boolean
    ) {
        val transport = CompanionSyncService.instance?.getMapTransport() ?: return
        var flags = NavigationFrameEncoder.FLAG_NAV_ACTIVE
        if (offRoute) flags = flags or NavigationFrameEncoder.FLAG_OFF_ROUTE
        if (gpsLost) flags = flags or NavigationFrameEncoder.FLAG_GPS_LOST
        transport.sendFrame(frame, flags = flags, force = force)
    }

    private fun emitStateEvent(
        requestReroute: Boolean = false,
        requestRoadRefresh: Boolean = false
    ) {
        onNavigationEvent?.invoke(
            buildStateMap(
                requestReroute = requestReroute,
                requestRoadRefresh = requestRoadRefresh
            )
        )
    }
}
