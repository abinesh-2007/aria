package com.aicompanion.app.ai_companion.navigation

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Platform channel connecting Flutter's P12 Navigation feature with
 * [NavigationSessionManager] and [NavigationLocationService].
 */
class NavigationPlatformChannel(
    private val context: Context,
    private var activityProvider: (() -> Activity?)? = null
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL_NAME = "com.aicompanion.app/navigation"
        const val EVENT_CHANNEL_NAME = "com.aicompanion.app/navigation_stream"
        const val REQUEST_CODE_LOCATION = 5301
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    @Volatile
    private var pendingSharedDestination: Map<String, Any?>? = null

    fun register(messenger: BinaryMessenger) {
        NavigationSessionManager.initialize(context)
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME).apply {
            setMethodCallHandler(this@NavigationPlatformChannel)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME).apply {
            setStreamHandler(this@NavigationPlatformChannel)
        }
        NavigationSessionManager.onNavigationEvent = { stateMap ->
            mainHandler.post {
                eventSink?.success(withPendingShare(stateMap))
            }
        }
    }

    fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_VIEW) return

        val sharedText = if (action == Intent.ACTION_SEND) {
            intent.getStringExtra(Intent.EXTRA_TEXT)
        } else null
        val sharedSubject = if (action == Intent.ACTION_SEND) {
            intent.getStringExtra(Intent.EXTRA_SUBJECT)
        } else null
        val uriStr = if (action == Intent.ACTION_VIEW) {
            intent.dataString
        } else null

        if (sharedText.isNullOrBlank() && uriStr.isNullOrBlank()) return

        val strictOffline = com.aicompanion.app.ai_companion.companion.CompanionPreferences(context)
            .strictOnDeviceOnly

        GoogleMapsShareParser.resolveAsync(
            sharedText = sharedText,
            sharedSubject = sharedSubject,
            uriString = uriStr,
            strictOnDeviceOnly = strictOffline
        ) { parsed ->
            val map = parsed.toMap()
            pendingSharedDestination = map
            mainHandler.post {
                eventSink?.success(withPendingShare(NavigationSessionManager.buildStateMap()))
            }
        }
    }

    private fun withPendingShare(base: Map<String, Any?>): Map<String, Any?> {
        val share = pendingSharedDestination ?: return base
        val copy = HashMap<String, Any?>(base.size + 1)
        copy.putAll(base)
        copy["pendingSharedDestination"] = share
        return copy
    }

    fun cleanUp() {
        NavigationSessionManager.onNavigationEvent = null
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)
        methodChannel = null
        eventChannel = null
        eventSink = null
        activityProvider = null
        pendingPermissionResult = null
    }

    fun handleRequestPermissionsResult(
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        @Suppress("UNUSED_PARAMETER") grantResults: IntArray
    ): Boolean {
        if (requestCode != REQUEST_CODE_LOCATION) return false
        val result = pendingPermissionResult
        pendingPermissionResult = null
        result?.success(locationPermissionStatus())
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPermissionAndGpsStatus" -> {
                result.success(locationPermissionStatus())
            }
            "requestLocationPermission" -> {
                requestLocationPermission(result)
            }
            "openLocationSettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_SETTINGS_FAILED", e.message, null)
                }
            }
            "getCurrentLocation" -> {
                result.success(readBestKnownLocation())
            }
            "getNavigationState" -> {
                result.success(withPendingShare(NavigationSessionManager.buildStateMap()))
            }
            "setNavigationSource" -> {
                val source = call.argument<String>("source") ?: "auto_gmaps"
                val autoDetect = call.argument<Boolean>("autoDetectGoogleMaps") ?: true
                NavigationSessionManager.setNavigationPreferences(context, source, autoDetect)
                result.success(true)
            }
            "syncNavigationConfig" -> {
                val overpassUrl = call.argument<String>("overpassBaseUrl")
                    ?: com.aicompanion.app.ai_companion.companion.CompanionPreferences.DEFAULT_OVERPASS_URL
                val strictOffline = call.argument<Boolean>("strictOnDeviceOnly") ?: false
                NavigationSessionManager.syncProviderConfig(context, overpassUrl, strictOffline)
                result.success(true)
            }
            "armGoogleMapsCompanion" -> {
                result.success(NavigationSessionManager.armGoogleMapsCompanion(context))
            }
            "consumePendingSharedDestination" -> {
                val consumed = pendingSharedDestination
                pendingSharedDestination = null
                result.success(consumed)
            }
            "resolveSharedDestination" -> {
                val text = call.argument<String>("text")
                val subject = call.argument<String>("subject")
                val uri = call.argument<String>("uri")
                val strictOffline = com.aicompanion.app.ai_companion.companion.CompanionPreferences(context)
                    .strictOnDeviceOnly
                GoogleMapsShareParser.resolveAsync(text, subject, uri, strictOffline) { parsed ->
                    mainHandler.post { result.success(parsed.toMap()) }
                }
            }
            "startNavigation" -> {
                val routeMap = call.argument<Map<String, Any?>>("route")
                if (routeMap == null) {
                    result.error("INVALID_ROUTE", "Route payload required", null)
                    return
                }
                val route = parseRoute(routeMap)
                val roads = parseRoads(call.argument<List<Map<String, Any?>>>("roads") ?: emptyList())
                val buildings = parseBuildings(call.argument<List<Map<String, Any?>>>("buildings") ?: emptyList())
                val liveDisplay = call.argument<Boolean>("liveNavDisplayEnabled") ?: true
                val autoSwitch = call.argument<Boolean>("autoSwitchNavDisplay") ?: true
                val targetFps = (call.argument<Number>("targetFps") ?: 1.5).toDouble()
                val showBuildings = call.argument<Boolean>("showBuildingsOnOled") ?: false

                NavigationSessionManager.startNavigation(
                    route = route,
                    roads = roads,
                    buildingPolys = buildings,
                    liveDisplay = liveDisplay,
                    autoSwitch = autoSwitch,
                    fps = targetFps,
                    includeBuildings = showBuildings
                )
                NavigationLocationService.start(context, route.destinationName, sourceMode = "aria_osm")
                result.success(true)
            }
            "updateRoute" -> {
                val routeMap = call.argument<Map<String, Any?>>("route")
                if (routeMap != null) {
                    NavigationSessionManager.updateRoute(parseRoute(routeMap))
                }
                result.success(true)
            }
            "updateRoadContext" -> {
                val roads = parseRoads(call.argument<List<Map<String, Any?>>>("roads") ?: emptyList())
                val buildings = parseBuildings(call.argument<List<Map<String, Any?>>>("buildings") ?: emptyList())
                NavigationSessionManager.updateRoadContext(roads, buildings)
                result.success(true)
            }
            "updateSettings" -> {
                val liveDisplay = call.argument<Boolean>("liveNavDisplayEnabled") ?: true
                val autoSwitch = call.argument<Boolean>("autoSwitchNavDisplay") ?: true
                val targetFps = (call.argument<Number>("targetFps") ?: 1.5).toDouble()
                val showBuildings = call.argument<Boolean>("showBuildingsOnOled") ?: false
                NavigationSessionManager.updateSettings(liveDisplay, autoSwitch, targetFps, showBuildings)
                result.success(true)
            }
            "stopNavigation" -> {
                NavigationLocationService.stop(context)
                NavigationSessionManager.stopNavigation()
                result.success(true)
            }
            "sendTestFrame" -> {
                val bytes = call.argument<ByteArray>("frameBytes")
                val corrupted = call.argument<Boolean>("corrupted") ?: false
                if (bytes == null || bytes.size != MiniMapRenderer.FRAME_BYTES) {
                    result.error("INVALID_FRAME", "Frame must be 1024 bytes", null)
                    return
                }
                NavigationSessionManager.sendTestFrame(bytes, corrupted)
                result.success(true)
            }
            "stopTestFrame" -> {
                NavigationSessionManager.stopTestFrame()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        events?.success(withPendingShare(NavigationSessionManager.buildStateMap()))
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun requestLocationPermission(result: MethodChannel.Result) {
        val status = locationPermissionStatus()
        if (status["hasFineLocation"] == true) {
            result.success(status)
            return
        }
        val activity = activityProvider?.invoke()
        if (activity == null) {
            result.error("NO_ACTIVITY", "Activity unavailable to request location permission", null)
            return
        }
        val perms = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(activity, perms.toTypedArray(), REQUEST_CODE_LOCATION)
    }

    private fun locationPermissionStatus(): Map<String, Any> {
        val hasFine = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        val gpsEnabled = lm?.isProviderEnabled(LocationManager.GPS_PROVIDER) == true
        val networkEnabled = lm?.isProviderEnabled(LocationManager.NETWORK_PROVIDER) == true
        return mapOf(
            "hasFineLocation" to hasFine,
            "hasCoarseLocation" to hasCoarse,
            "gpsEnabled" to (gpsEnabled || networkEnabled)
        )
    }

    @SuppressLint("MissingPermission")
    private fun readBestKnownLocation(): Map<String, Any?>? {
        val hasFine = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasFine && !hasCoarse) return null

        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return null
        val candidates = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER
        ).mapNotNull { provider ->
            try {
                lm.getLastKnownLocation(provider)
            } catch (_: Exception) {
                null
            }
        }
        val best: Location = candidates.maxByOrNull { it.time } ?: return null
        return mapOf(
            "lat" to best.latitude,
            "lon" to best.longitude,
            "accuracyMeters" to best.accuracy.toDouble(),
            "speedMps" to if (best.hasSpeed()) best.speed.toDouble() else null,
            "bearingDeg" to if (best.hasBearing()) best.bearing.toDouble() else null,
            "timestampMs" to best.time
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun parseRoute(map: Map<String, Any?>): ActiveRouteData {
        val rawPoly = map["polyline"] as? List<List<Any?>> ?: emptyList()
        val poly = rawPoly.mapNotNull { pair ->
            if (pair.size >= 2) {
                RoutePoint((pair[0] as Number).toDouble(), (pair[1] as Number).toDouble())
            } else null
        }

        val rawSteps = map["steps"] as? List<Map<String, Any?>> ?: emptyList()
        val steps = rawSteps.map { s ->
            RouteStepInfo(
                maneuverType = (s["maneuverType"] as? String) ?: "straight",
                lat = (s["lat"] as? Number)?.toDouble() ?: 0.0,
                lon = (s["lon"] as? Number)?.toDouble() ?: 0.0,
                distanceMeters = (s["distanceMeters"] as? Number)?.toDouble() ?: 0.0,
                durationSeconds = (s["durationSeconds"] as? Number)?.toDouble() ?: 0.0,
                instruction = (s["instruction"] as? String) ?: "",
                roadName = (s["roadName"] as? String) ?: "",
                roundaboutExit = (s["roundaboutExit"] as? Number)?.toInt(),
                geometryIndexStart = (s["geometryIndexStart"] as? Number)?.toInt() ?: 0,
                geometryIndexEnd = (s["geometryIndexEnd"] as? Number)?.toInt() ?: 0
            )
        }

        return ActiveRouteData(
            polyline = poly,
            steps = steps,
            totalDistanceMeters = (map["totalDistanceMeters"] as? Number)?.toDouble() ?: 0.0,
            totalDurationSeconds = (map["totalDurationSeconds"] as? Number)?.toDouble() ?: 0.0,
            destinationName = (map["destinationName"] as? String) ?: "Destination"
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun parseRoads(list: List<Map<String, Any?>>): List<RenderRoadSegment> {
        return list.mapNotNull { item ->
            val rawPts = item["points"] as? List<List<Any?>> ?: return@mapNotNull null
            val pts = rawPts.mapNotNull { pair ->
                if (pair.size >= 2) {
                    RoutePoint((pair[0] as Number).toDouble(), (pair[1] as Number).toDouble())
                } else null
            }
            if (pts.size < 2) return@mapNotNull null
            RenderRoadSegment(
                points = pts,
                roadPriority = 2,
                isRoundabout = (item["isRoundabout"] as? Boolean) ?: false
            )
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun parseBuildings(list: List<Map<String, Any?>>): List<List<RoutePoint>> {
        return list.mapNotNull { item ->
            val rawPts = item["points"] as? List<List<Any?>> ?: return@mapNotNull null
            val pts = rawPts.mapNotNull { pair ->
                if (pair.size >= 2) {
                    RoutePoint((pair[0] as Number).toDouble(), (pair[1] as Number).toDouble())
                } else null
            }
            if (pts.size >= 3) pts else null
        }
    }
}
