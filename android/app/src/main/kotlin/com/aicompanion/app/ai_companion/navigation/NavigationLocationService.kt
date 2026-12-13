package com.aicompanion.app.ai_companion.navigation

import android.Manifest
import android.annotation.SuppressLint
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.aicompanion.app.ai_companion.MainActivity

/**
 * Foreground location service dedicated to active P12 Live MiniMap Navigation journeys
 * and P12.7 Google Maps Companion Mode.
 *
 * Android 14+ compliance:
 * - Attempts foreground service launch cleanly inside try/catch; if Android blocks starting
 *   a `location` foreground service from background, returns `false` so ARIA can notify the
 *   user with an explicit user-initiated activation option rather than crashing or bypassing OS checks.
 * - Reuses the existing Companion BLE connection without waking the local Gemma AI model.
 */
class NavigationLocationService : Service() {

    companion object {
        private const val TAG = "NavigationLocationSvc"
        const val CHANNEL_ID = "aria_navigation_channel"
        const val NOTIFICATION_ID = 4201

        const val ACTION_START_NAV = "com.aicompanion.app.navigation.START"
        const val ACTION_ARM_GMAPS = "com.aicompanion.app.navigation.ARM_GMAPS"
        const val ACTION_STOP_NAV = "com.aicompanion.app.navigation.STOP"
        const val EXTRA_DESTINATION = "extra_destination"
        const val EXTRA_SOURCE_MODE = "extra_source_mode"

        @Volatile
        var instance: NavigationLocationService? = null
            private set

        /**
         * Starts foreground location updates for active navigation.
         * Returns false if Android 12+/14+ prevented background foreground-service start
         * (caller should surface a user-initiated notification/action).
         */
        fun start(
            context: Context,
            destinationName: String,
            sourceMode: String = "aria_osm"
        ): Boolean {
            if (!hasLocationPermission(context)) {
                return false
            }
            val intent = Intent(context, NavigationLocationService::class.java).apply {
                action = ACTION_START_NAV
                putExtra(EXTRA_DESTINATION, destinationName)
                putExtra(EXTRA_SOURCE_MODE, sourceMode)
            }
            return tryStartForegroundService(context, intent)
        }

        /**
         * User-initiated foreground activation for Google Maps Companion Mode so location tracking
         * is already authorized before switching to Google Maps on Android 14+.
         */
        fun armGoogleMapsCompanion(context: Context): Boolean {
            if (!hasLocationPermission(context)) {
                return false
            }
            val intent = Intent(context, NavigationLocationService::class.java).apply {
                action = ACTION_ARM_GMAPS
                putExtra(EXTRA_DESTINATION, "Google Maps Companion")
                putExtra(EXTRA_SOURCE_MODE, "google_maps")
            }
            return tryStartForegroundService(context, intent)
        }

        fun stop(context: Context) {
            if (instance == null) return
            val intent = Intent(context, NavigationLocationService::class.java).apply {
                action = ACTION_STOP_NAV
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {
            }
        }

        fun hasLocationPermission(context: Context): Boolean {
            val hasFine = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_FINE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
            val hasCoarse = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_COARSE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
            return hasFine || hasCoarse
        }

        private fun tryStartForegroundService(context: Context, intent: Intent): Boolean {
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (e: Exception) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    e is ForegroundServiceStartNotAllowedException
                ) {
                    Log.w(TAG, "OS prevented background location foreground service launch: ${e.message}")
                } else {
                    Log.w(TAG, "Unable to start location foreground service: ${e.message}")
                }
                false
            }
        }
    }

    private var locationManager: LocationManager? = null
    private var isListening = false
    private var isForeground = false
    private var isArmedStandbyOnly = false
    private var destinationName: String = "Destination"
    private var sourceMode: String = "aria_osm"

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            NavigationSessionManager.onLocationUpdate(
                GpsFix(
                    latitude = location.latitude,
                    longitude = location.longitude,
                    accuracyMeters = if (location.hasAccuracy()) location.accuracy else 999f,
                    speedMps = if (location.hasSpeed()) location.speed else null,
                    bearingDeg = if (location.hasBearing()) location.bearing else null,
                    timestampMs = location.time
                )
            )
            updateNotification()
        }

        @Deprecated("Deprecated in Android SDK")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP_NAV -> {
                isArmedStandbyOnly = false
                stopLocationUpdates()
                NavigationSessionManager.stopNavigation()
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_ARM_GMAPS -> {
                destinationName = intent.getStringExtra(EXTRA_DESTINATION)?.takeIf { it.isNotBlank() }
                    ?: "Google Maps Companion"
                sourceMode = "google_maps"
                isArmedStandbyOnly = true
                if (ensureForeground()) {
                    startLocationUpdates(lowPowerStandby = !NavigationSessionManager.isSessionActive())
                    NavigationSessionManager.onLocationServiceStarted()
                    updateNotification()
                }
            }
            ACTION_START_NAV, null -> {
                destinationName = intent?.getStringExtra(EXTRA_DESTINATION)?.takeIf { it.isNotBlank() }
                    ?: destinationName
                sourceMode = intent?.getStringExtra(EXTRA_SOURCE_MODE)?.takeIf { it.isNotBlank() }
                    ?: sourceMode
                isArmedStandbyOnly = false
                if (ensureForeground()) {
                    // Restart updates at full navigation rate if previously in standby
                    if (isListening) {
                        stopLocationUpdates()
                    }
                    startLocationUpdates(lowPowerStandby = false)
                    NavigationSessionManager.onLocationServiceStarted()
                    updateNotification()
                }
            }
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        stopLocationUpdates()
        if (instance === this) {
            instance = null
        }
        super.onDestroy()
    }

    @SuppressLint("MissingPermission")
    private fun startLocationUpdates(lowPowerStandby: Boolean) {
        if (isListening) return
        if (!hasLocationPermission(this)) {
            Log.w(TAG, "Location permission missing; cannot start GPS updates")
            return
        }

        val lm = locationManager ?: return
        val intervalMs = if (lowPowerStandby) 3_000L else 700L
        val minDistM = if (lowPowerStandby) 15.0f else 1.5f
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                lm.allProviders.contains(LocationManager.FUSED_PROVIDER)
            ) {
                lm.requestLocationUpdates(
                    LocationManager.FUSED_PROVIDER,
                    intervalMs,
                    minDistM,
                    locationListener,
                    Looper.getMainLooper()
                )
            }
            if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                lm.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    intervalMs,
                    if (lowPowerStandby) 15.0f else 1.0f,
                    locationListener,
                    Looper.getMainLooper()
                )
                lm.getLastKnownLocation(LocationManager.GPS_PROVIDER)?.let { loc ->
                    locationListener.onLocationChanged(loc)
                }
            } else if (lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                lm.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    intervalMs * 2L,
                    10.0f,
                    locationListener,
                    Looper.getMainLooper()
                )
            }
            isListening = true
        } catch (e: Exception) {
            Log.e(TAG, "Failed requesting location updates", e)
        }
    }

    private fun stopLocationUpdates() {
        if (!isListening) return
        try {
            locationManager?.removeUpdates(locationListener)
        } catch (e: Exception) {
            Log.w(TAG, "Error removing location updates: ${e.message}")
        } finally {
            isListening = false
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "ARIA Live Navigation",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Active turn-by-turn MiniMap navigation to ARIA-Orbit"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun ensureForeground(): Boolean {
        if (isForeground) return true
        val notification = buildNotification()
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isForeground = true
            true
        } catch (se: SecurityException) {
            Log.w(TAG, "Missing foreground location permission: ${se.message}")
            false
        } catch (e: Exception) {
            Log.e(TAG, "Failed starting foreground navigation service", e)
            false
        }
    }

    private fun stopForegroundCompat() {
        isForeground = false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
    }

    private fun updateNotification() {
        if (!isForeground) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            10,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stopIntent = Intent(this, NavigationLocationService::class.java).apply {
            action = ACTION_STOP_NAV
        }
        val stopPending = PendingIntent.getService(
            this,
            11,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val state = NavigationSessionManager.buildStateMap()
        val isGmaps = sourceMode == "google_maps" || state["activeSource"] == "google_maps"
        val title = when {
            isArmedStandbyOnly && state["isNavigating"] != true ->
                "ARIA • Google Maps Companion Armed"
            isGmaps ->
                "ARIA • Google Maps Companion"
            else ->
                "ARIA Navigation • $destinationName"
        }
        val instruction = (state["upcomingInstruction"] as? String)?.takeIf { it.isNotBlank() }
            ?: if (isArmedStandbyOnly) {
                "Waiting for Google Maps navigation to start"
            } else {
                "Navigating to $destinationName"
            }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(instruction)
            .setSmallIcon(android.R.drawable.ic_menu_directions)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPending)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Stop Navigation",
                stopPending
            )
            .build()
    }
}
