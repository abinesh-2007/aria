package com.aicompanion.app.ai_companion

import android.app.ActivityManager
import android.content.ComponentCallbacks2
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.os.BatteryManager
import android.os.Build
import android.os.Debug
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log

/**
 * Normalized Android thermal state across API levels.
 * On Android < 10 (API 26-28), thermal status is unavailable and reported as [UNKNOWN].
 */
enum class ThermalState(val code: Int) {
    UNKNOWN(-1),
    NONE(0),
    LIGHT(1),
    MODERATE(2),
    SEVERE(3),
    CRITICAL(4),
    EMERGENCY(5),
    SHUTDOWN(6);

    companion object {
        fun fromPlatformStatus(status: Int): ThermalState = when (status) {
            0 -> NONE
            1 -> LIGHT
            2 -> MODERATE
            3 -> SEVERE
            4 -> CRITICAL
            5 -> EMERGENCY
            6 -> SHUTDOWN
            else -> UNKNOWN
        }
    }
}

/**
 * Read-only snapshot of native Gemma engine state passed to [DeviceResourceMonitor].
 */
data class EngineSnapshot(
    val isLoaded: Boolean,
    val isGenerating: Boolean,
    val modelState: String = "UNINITIALIZED",
    val loadCount: Int = 0,
    val unloadCount: Int = 0
) {
    companion object {
        val UNLOADED = EngineSnapshot(
            isLoaded = false,
            isGenerating = false,
            modelState = "UNINITIALIZED",
            loadCount = 0,
            unloadCount = 0
        )
    }
}

/**
 * Raw OS resource signal snapshot collected on demand without background polling.
 */
data class ResourceSnapshot(
    val totalRamBytes: Long?,
    val availableRamBytes: Long?,
    val lowMemoryThresholdBytes: Long?,
    val isLowMemory: Boolean?,
    val isLowRamDevice: Boolean?,
    val processPssKb: Long?,
    val nativeHeapAllocatedBytes: Long?,
    val isBatterySaverEnabled: Boolean?,
    val isCharging: Boolean?,
    val batteryLevelPercent: Int?,
    val thermalState: ThermalState,
    val sdkInt: Int
)

/**
 * Sanitized, serializable resource and lifecycle profile exposed to Flutter and diagnostics.
 */
data class ResourceProfile(
    val availableRamMb: Long,
    val totalRamMb: Long,
    val lowMemoryThresholdMb: Long,
    val isLowMemory: Boolean,
    val isLowRamDevice: Boolean,
    val processPssMb: Long,
    val nativeHeapAllocatedMb: Long,
    val isBatterySaverEnabled: Boolean?,
    val isCharging: Boolean?,
    val batteryLevelPercent: Int?,
    val thermalStatus: String,
    val thermalStatusCode: Int,
    val thermalApiSupported: Boolean,
    val isForeground: Boolean,
    val lastBackgroundDurationMs: Long,
    val currentBackgroundDurationMs: Long,
    val lastTrimLevel: Int,
    val lastTrimTimestampMs: Long,
    val isModelLoaded: Boolean,
    val isGenerating: Boolean,
    val modelState: String,
    val loadCount: Int,
    val unloadCount: Int,
    val modelRetainedAcrossBackground: Boolean?,
    val sdkInt: Int,
    val sampledAtElapsedMs: Long
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "availableRamMb" to availableRamMb,
        "totalRamMb" to totalRamMb,
        "lowMemoryThresholdMb" to lowMemoryThresholdMb,
        "isLowMemory" to isLowMemory,
        "isLowRamDevice" to isLowRamDevice,
        "processPssMb" to processPssMb,
        "nativeHeapAllocatedMb" to nativeHeapAllocatedMb,
        "isBatterySaverEnabled" to isBatterySaverEnabled,
        "isCharging" to isCharging,
        "batteryLevelPercent" to batteryLevelPercent,
        "thermalStatus" to thermalStatus,
        "thermalStatusCode" to thermalStatusCode,
        "thermalApiSupported" to thermalApiSupported,
        "isForeground" to isForeground,
        "lastBackgroundDurationMs" to lastBackgroundDurationMs,
        "currentBackgroundDurationMs" to currentBackgroundDurationMs,
        "lastTrimLevel" to lastTrimLevel,
        "lastTrimTimestampMs" to lastTrimTimestampMs,
        "isModelLoaded" to isModelLoaded,
        "isGenerating" to isGenerating,
        "modelState" to modelState,
        "loadCount" to loadCount,
        "unloadCount" to unloadCount,
        "modelRetainedAcrossBackground" to modelRetainedAcrossBackground,
        "sdkInt" to sdkInt,
        "sampledAtElapsedMs" to sampledAtElapsedMs
    )
}

/**
 * Abstraction for reading OS memory, battery, and thermal signals (enables pure-JVM unit tests).
 */
interface ResourceSignalProvider {
    fun readSnapshot(): ResourceSnapshot
}

/**
 * Production Android [ResourceSignalProvider] using supported API 26+ APIs.
 */
class AndroidResourceSignalProvider(context: Context) : ResourceSignalProvider {
    private val appContext = context.applicationContext
    private val activityManager = appContext.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
    private val powerManager = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
    private val memoryInfoLock = Any()
    private val cachedMemoryInfo = ActivityManager.MemoryInfo()
    private val batteryFilter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)

    override fun readSnapshot(): ResourceSnapshot {
        var totalBytes: Long? = null
        var availBytes: Long? = null
        var thresholdBytes: Long? = null
        var lowMem: Boolean? = null
        var lowRamDevice: Boolean? = null

        val am = activityManager
        if (am != null) {
            try {
                synchronized(memoryInfoLock) {
                    am.getMemoryInfo(cachedMemoryInfo)
                    totalBytes = cachedMemoryInfo.totalMem
                    availBytes = cachedMemoryInfo.availMem
                    thresholdBytes = cachedMemoryInfo.threshold
                    lowMem = cachedMemoryInfo.lowMemory
                }
                lowRamDevice = am.isLowRamDevice
            } catch (_: Exception) {
                // Keep unavailable signals null rather than fabricating estimates
            }
        }

        val pssKb = try {
            Debug.getPss()
        } catch (_: Exception) {
            null
        }
        val nativeHeapBytes = try {
            Debug.getNativeHeapAllocatedSize()
        } catch (_: Exception) {
            null
        }

        val batterySaver = try {
            powerManager?.isPowerSaveMode
        } catch (_: Exception) {
            null
        }

        var isCharging: Boolean? = null
        var batteryPct: Int? = null
        try {
            val batteryIntent = appContext.registerReceiver(null, batteryFilter)
            if (batteryIntent != null) {
                val status = batteryIntent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
                val plugged = batteryIntent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)
                if (status != -1 || plugged > 0) {
                    isCharging = plugged > 0 ||
                        status == BatteryManager.BATTERY_STATUS_CHARGING ||
                        status == BatteryManager.BATTERY_STATUS_FULL
                }
                val level = batteryIntent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
                val scale = batteryIntent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
                if (level >= 0 && scale > 0) {
                    batteryPct = ((level * 100f) / scale).toInt().coerceIn(0, 100)
                }
            }
        } catch (_: Exception) {
            // Unavailable
        }

        val thermalState = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val pm = powerManager
                if (pm != null) {
                    ThermalState.fromPlatformStatus(pm.currentThermalStatus)
                } else {
                    ThermalState.UNKNOWN
                }
            } catch (_: Exception) {
                ThermalState.UNKNOWN
            }
        } else {
            ThermalState.UNKNOWN
        }

        return ResourceSnapshot(
            totalRamBytes = totalBytes,
            availableRamBytes = availBytes,
            lowMemoryThresholdBytes = thresholdBytes,
            isLowMemory = lowMem,
            isLowRamDevice = lowRamDevice,
            processPssKb = pssKb,
            nativeHeapAllocatedBytes = nativeHeapBytes,
            isBatterySaverEnabled = batterySaver,
            isCharging = isCharging,
            batteryLevelPercent = batteryPct,
            thermalState = thermalState,
            sdkInt = Build.VERSION.SDK_INT
        )
    }
}

/**
 * Lightweight, read-only device resource and lifecycle monitor for ARIA P3.1.
 *
 * Collects memory, battery, thermal, and Activity/trim lifecycle telemetry without
 * polling timers, wake locks, background inference, or automatic model unloading.
 */
class DeviceResourceMonitor(
    private val signalProvider: ResourceSignalProvider,
    private val clockMs: () -> Long = { SystemClock.elapsedRealtime() },
    private val isDebugLoggingEnabled: Boolean = false,
    private val logger: (String) -> Unit = { msg -> Log.i(TAG, msg) }
) {
    constructor(context: Context) : this(
        signalProvider = AndroidResourceSignalProvider(context),
        clockMs = { SystemClock.elapsedRealtime() },
        isDebugLoggingEnabled = (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
    )

    companion object {
        private const val TAG = "DeviceResourceMonitor"
        private const val BYTES_PER_MB = 1024L * 1024L
        private const val KB_PER_MB = 1024L
    }

    private val lock = Any()
    private var isForeground: Boolean = false
    private var backgroundEnteredAtMs: Long = -1L
    private var lastBackgroundDurationMs: Long = 0L
    private var lastTrimLevel: Int = 0
    private var lastTrimTimestampMs: Long = -1L
    private var modelLoadedAtLastBackground: Boolean? = null
    private var modelRetainedAcrossBackground: Boolean? = null

    private var lastLoggedBatterySaver: Boolean? = null
    private var lastLoggedThermal: ThermalState? = null

    fun onForeground(engineStatus: EngineSnapshot): ResourceProfile {
        val now = clockMs()
        val snap = signalProvider.readSnapshot()
        var bgDuration = 0L
        var transitionLogged = false
        var retained: Boolean? = null

        synchronized(lock) {
            if (!isForeground) {
                if (backgroundEnteredAtMs >= 0L) {
                    bgDuration = (now - backgroundEnteredAtMs).coerceAtLeast(0L)
                    lastBackgroundDurationMs = bgDuration
                    if (modelLoadedAtLastBackground == true) {
                        retained = engineStatus.isLoaded
                        modelRetainedAcrossBackground = retained
                    } else {
                        modelRetainedAcrossBackground = null
                    }
                }
                isForeground = true
                backgroundEnteredAtMs = -1L
                transitionLogged = true
            }
            checkDynamicSignalChangesLocked(snap)
        }

        if (transitionLogged) {
            logDebug(
                "[AdaptiveResource] event=foreground modelLoaded=${engineStatus.isLoaded} " +
                    "generating=${engineStatus.isGenerating} bgDurationMs=$bgDuration retainedAcrossBg=$retained " +
                    "availRamMb=${bytesToMb(snap.availableRamBytes)} batterySaver=${snap.isBatterySaverEnabled} " +
                    "thermal=${snap.thermalState.name} loads=${engineStatus.loadCount} unloads=${engineStatus.unloadCount}"
            )
        }
        return buildProfile(snap, engineStatus, now)
    }

    fun onResume(engineStatus: EngineSnapshot): ResourceProfile {
        val now = clockMs()
        val snap = signalProvider.readSnapshot()
        synchronized(lock) {
            if (!isForeground) {
                isForeground = true
                if (backgroundEnteredAtMs >= 0L) {
                    lastBackgroundDurationMs = (now - backgroundEnteredAtMs).coerceAtLeast(0L)
                    backgroundEnteredAtMs = -1L
                }
            }
            checkDynamicSignalChangesLocked(snap)
        }
        return buildProfile(snap, engineStatus, now)
    }

    fun onBackground(engineStatus: EngineSnapshot): ResourceProfile {
        val now = clockMs()
        val snap = signalProvider.readSnapshot()
        var transitionLogged = false

        synchronized(lock) {
            if (isForeground || backgroundEnteredAtMs < 0L) {
                isForeground = false
                backgroundEnteredAtMs = now
                modelLoadedAtLastBackground = engineStatus.isLoaded
                transitionLogged = true
            }
            checkDynamicSignalChangesLocked(snap)
        }

        if (transitionLogged) {
            logDebug(
                "[AdaptiveResource] event=background modelLoaded=${engineStatus.isLoaded} " +
                    "generating=${engineStatus.isGenerating} availRamMb=${bytesToMb(snap.availableRamBytes)} " +
                    "lowMem=${snap.isLowMemory} batterySaver=${snap.isBatterySaverEnabled} " +
                    "thermal=${snap.thermalState.name} loads=${engineStatus.loadCount} unloads=${engineStatus.unloadCount}"
            )
        }
        return buildProfile(snap, engineStatus, now)
    }

    fun onActivityStop(engineStatus: EngineSnapshot): ResourceProfile =
        onBackground(engineStatus)

    fun onActivityDestroy(engineStatus: EngineSnapshot) {
        val snap = signalProvider.readSnapshot()
        logDebug(
            "[AdaptiveResource] event=activity_destroy modelLoaded=${engineStatus.isLoaded} " +
                "availRamMb=${bytesToMb(snap.availableRamBytes)} loads=${engineStatus.loadCount} unloads=${engineStatus.unloadCount}"
        )
    }

    fun onTrimMemory(level: Int, engineStatus: EngineSnapshot): ResourceProfile {
        val now = clockMs()
        val snap = signalProvider.readSnapshot()
        synchronized(lock) {
            lastTrimLevel = level
            lastTrimTimestampMs = now
            if (level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN && isForeground) {
                isForeground = false
                if (backgroundEnteredAtMs < 0L) {
                    backgroundEnteredAtMs = now
                    modelLoadedAtLastBackground = engineStatus.isLoaded
                }
            }
            checkDynamicSignalChangesLocked(snap)
        }
        logDebug(
            "[AdaptiveResource] event=trim_memory level=$level modelLoaded=${engineStatus.isLoaded} " +
                "generating=${engineStatus.isGenerating} availRamMb=${bytesToMb(snap.availableRamBytes)} " +
                "lowMem=${snap.isLowMemory} loads=${engineStatus.loadCount} unloads=${engineStatus.unloadCount}"
        )
        return buildProfile(snap, engineStatus, now)
    }

    fun getResourceProfile(engineStatus: EngineSnapshot): ResourceProfile {
        val now = clockMs()
        val snap = signalProvider.readSnapshot()
        synchronized(lock) {
            checkDynamicSignalChangesLocked(snap)
        }
        return buildProfile(snap, engineStatus, now)
    }

    private fun checkDynamicSignalChangesLocked(snap: ResourceSnapshot) {
        if (snap.isBatterySaverEnabled != null && snap.isBatterySaverEnabled != lastLoggedBatterySaver) {
            val prev = lastLoggedBatterySaver
            lastLoggedBatterySaver = snap.isBatterySaverEnabled
            if (prev != null) {
                logDebug("[AdaptiveResource] event=battery_saver_changed enabled=${snap.isBatterySaverEnabled}")
            }
        }
        if (snap.thermalState != lastLoggedThermal) {
            val prev = lastLoggedThermal
            lastLoggedThermal = snap.thermalState
            if (prev != null) {
                logDebug("[AdaptiveResource] event=thermal_changed state=${snap.thermalState.name}")
            }
        }
    }

    private fun buildProfile(
        snap: ResourceSnapshot,
        engineStatus: EngineSnapshot,
        nowMs: Long
    ): ResourceProfile {
        val currentBgMs: Long
        val lastBgMs: Long
        val foreground: Boolean
        val trimLevel: Int
        val trimTs: Long
        val retained: Boolean?

        synchronized(lock) {
            foreground = isForeground
            lastBgMs = lastBackgroundDurationMs
            currentBgMs = if (!isForeground && backgroundEnteredAtMs >= 0L) {
                (nowMs - backgroundEnteredAtMs).coerceAtLeast(0L)
            } else {
                0L
            }
            trimLevel = lastTrimLevel
            trimTs = lastTrimTimestampMs
            retained = modelRetainedAcrossBackground
        }

        return ResourceProfile(
            availableRamMb = bytesToMb(snap.availableRamBytes),
            totalRamMb = bytesToMb(snap.totalRamBytes),
            lowMemoryThresholdMb = bytesToMb(snap.lowMemoryThresholdBytes),
            isLowMemory = snap.isLowMemory ?: false,
            isLowRamDevice = snap.isLowRamDevice ?: false,
            processPssMb = kbToMb(snap.processPssKb),
            nativeHeapAllocatedMb = bytesToMb(snap.nativeHeapAllocatedBytes),
            isBatterySaverEnabled = snap.isBatterySaverEnabled,
            isCharging = snap.isCharging,
            batteryLevelPercent = snap.batteryLevelPercent,
            thermalStatus = snap.thermalState.name,
            thermalStatusCode = snap.thermalState.code,
            thermalApiSupported = snap.sdkInt >= Build.VERSION_CODES.Q,
            isForeground = foreground,
            lastBackgroundDurationMs = lastBgMs,
            currentBackgroundDurationMs = currentBgMs,
            lastTrimLevel = trimLevel,
            lastTrimTimestampMs = trimTs,
            isModelLoaded = engineStatus.isLoaded,
            isGenerating = engineStatus.isGenerating,
            modelState = engineStatus.modelState,
            loadCount = engineStatus.loadCount,
            unloadCount = engineStatus.unloadCount,
            modelRetainedAcrossBackground = retained,
            sdkInt = snap.sdkInt,
            sampledAtElapsedMs = nowMs
        )
    }

    private fun bytesToMb(bytes: Long?): Long = if (bytes == null || bytes < 0L) -1L else bytes / BYTES_PER_MB

    private fun kbToMb(kb: Long?): Long = if (kb == null || kb < 0L) -1L else kb / KB_PER_MB

    private fun logDebug(message: String) {
        if (isDebugLoggingEnabled) {
            logger(message)
        }
    }
}
