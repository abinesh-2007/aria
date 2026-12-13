package com.aicompanion.app.ai_companion

import android.content.ComponentCallbacks2
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Dynamic operating states for adaptive on-device Gemma lifecycle management.
 * Evaluated at runtime from OS memory, battery, and thermal signals rather than
 * hardcoded phone models or static RAM tiers.
 */
enum class AdaptiveOperatingState {
    RESOURCE_CONSTRAINED,
    BALANCED,
    HIGH_HEADROOM
}

/**
 * Configurable, provisional thresholds for [AdaptiveModelLifecycleManager].
 * Actual values are intended to be tuned across physical-device validation passes.
 */
data class AdaptivePolicyConfig(
    val constrainedAvailableRamMb: Long = 1024L,
    val lowRamDeviceConstrainedAvailMb: Long = 1536L,
    val highHeadroomAvailableRamMb: Long = 2800L,
    val minUnloadCooldownMs: Long = 15_000L
)

/**
 * Result of evaluating current device resource signals against [AdaptivePolicyConfig].
 */
data class PolicyEvaluation(
    val state: AdaptiveOperatingState,
    val reason: String,
    val isCritical: Boolean = false
)

/**
 * Resource-aware policy evaluator and safe lifecycle coordinator for ARIA P3.2.
 *
 * - Never blocks the Android main thread (dispatches async unload via [scope]).
 * - Never interrupts active inference during background/trim transitions.
 * - Never holds wake locks, runs background timers, or performs speculative preloading.
 * - Treats unknown thermal or battery-saver signals conservatively (capped at [BALANCED]).
 */
class AdaptiveModelLifecycleManager(
    private val resourceMonitor: DeviceResourceMonitor,
    private val scope: CoroutineScope,
    private val unloadAction: suspend () -> Boolean,
    private val config: AdaptivePolicyConfig = AdaptivePolicyConfig(),
    private val clockMs: () -> Long = { android.os.SystemClock.elapsedRealtime() },
    private val isDebugLoggingEnabled: Boolean = false,
    private val logger: (String) -> Unit = { msg -> Log.i(TAG, msg) }
) {
    companion object {
        private const val TAG = "AdaptiveModelLifecycle"
    }

    private val lock = Any()
    private val unloadInFlight = AtomicBoolean(false)
    private var lastLoadAtMs: Long = -1L
    private var lastForegroundAtMs: Long = -1L
    private var pendingResumeGenLog: Boolean = false
    private var unloadedSinceLastLoad: Boolean = false
    private var lastPolicyState: AdaptiveOperatingState = AdaptiveOperatingState.BALANCED
    private var lastPolicyReason: String = "initial"
    private var lastPolicyUnloadReason: String? = null
    private var policyUnloadCount: Int = 0

    fun onModelLoaded() {
        val now = clockMs()
        synchronized(lock) {
            lastLoadAtMs = now
            unloadedSinceLastLoad = false
        }
    }

    fun evaluatePolicy(profile: ResourceProfile): PolicyEvaluation {
        if (profile.isLowMemory) {
            return PolicyEvaluation(AdaptiveOperatingState.RESOURCE_CONSTRAINED, "os_low_memory", isCritical = true)
        }
        if (profile.isBatterySaverEnabled == true) {
            return PolicyEvaluation(AdaptiveOperatingState.RESOURCE_CONSTRAINED, "battery_saver_enabled")
        }
        if (profile.thermalStatusCode >= ThermalState.SEVERE.code) {
            return PolicyEvaluation(
                AdaptiveOperatingState.RESOURCE_CONSTRAINED,
                "thermal_${profile.thermalStatus.lowercase()}",
                isCritical = profile.thermalStatusCode >= ThermalState.CRITICAL.code
            )
        }
        if (profile.availableRamMb in 0 until config.constrainedAvailableRamMb) {
            return PolicyEvaluation(
                AdaptiveOperatingState.RESOURCE_CONSTRAINED,
                "low_available_ram_${profile.availableRamMb}mb"
            )
        }
        if (profile.isLowRamDevice &&
            profile.availableRamMb in 0 until config.lowRamDeviceConstrainedAvailMb
        ) {
            return PolicyEvaluation(
                AdaptiveOperatingState.RESOURCE_CONSTRAINED,
                "low_ram_device_avail_${profile.availableRamMb}mb"
            )
        }

        // Unknown signals must never be treated as unlimited headroom.
        val hasKnownHeadroomSignals = profile.availableRamMb >= config.highHeadroomAvailableRamMb &&
            !profile.isLowRamDevice &&
            profile.isBatterySaverEnabled == false &&
            profile.thermalApiSupported &&
            (profile.thermalStatusCode == ThermalState.NONE.code ||
                profile.thermalStatusCode == ThermalState.LIGHT.code)

        if (hasKnownHeadroomSignals) {
            return PolicyEvaluation(AdaptiveOperatingState.HIGH_HEADROOM, "high_memory_and_thermal_headroom")
        }

        return PolicyEvaluation(AdaptiveOperatingState.BALANCED, "balanced_headroom")
    }

    fun onForeground(engineSnapshot: EngineSnapshot): PolicyEvaluation {
        val now = clockMs()
        val profile = resourceMonitor.onForeground(engineSnapshot)
        val eval = evaluatePolicy(profile)
        val unloadReason: String?
        synchronized(lock) {
            lastForegroundAtMs = now
            pendingResumeGenLog = true
            lastPolicyState = eval.state
            lastPolicyReason = eval.reason
            unloadReason = lastPolicyUnloadReason
        }
        logDebug(
            "[AdaptiveResource] policy_fg state=${eval.state.name} reason=${eval.reason} " +
                "modelLoaded=${engineSnapshot.isLoaded} availRamMb=${profile.availableRamMb} " +
                "lastPolicyUnload=$unloadReason policyUnloads=$policyUnloadCount"
        )
        return eval
    }

    fun recordGenerationAfterResume(genId: Long, convId: Int, nativeTtftMs: Long, wasReloaded: Boolean) {
        val now = clockMs()
        val resumeLatencyMs: Long
        val policyState: AdaptiveOperatingState
        val unloads: Int
        synchronized(lock) {
            if (!pendingResumeGenLog || lastForegroundAtMs < 0L) return
            pendingResumeGenLog = false
            resumeLatencyMs = (now - lastForegroundAtMs).coerceAtLeast(0L)
            policyState = lastPolicyState
            unloads = policyUnloadCount
        }
        logDebug(
            "[AdaptiveResource] policy_resume_gen gen=$genId conv=$convId " +
                "sinceForegroundMs=$resumeLatencyMs nativeTtftMs=$nativeTtftMs reloaded=$wasReloaded " +
                "policyState=${policyState.name} policyUnloads=$unloads"
        )
    }

    fun onResume(engineSnapshot: EngineSnapshot): PolicyEvaluation {
        val profile = resourceMonitor.onResume(engineSnapshot)
        val eval = evaluatePolicy(profile)
        synchronized(lock) {
            lastPolicyState = eval.state
            lastPolicyReason = eval.reason
        }
        return eval
    }

    fun onBackground(engineSnapshot: EngineSnapshot): PolicyEvaluation {
        val profile = resourceMonitor.onBackground(engineSnapshot)
        val eval = evaluatePolicy(profile)
        synchronized(lock) {
            lastPolicyState = eval.state
            lastPolicyReason = eval.reason
        }

        if (!engineSnapshot.isLoaded || engineSnapshot.isGenerating) {
            return eval
        }

        if (eval.state == AdaptiveOperatingState.RESOURCE_CONSTRAINED && (eval.isCritical || isCooldownElapsed())) {
            triggerAsyncUnload("background_${eval.reason}")
        }
        return eval
    }

    fun onTrimMemory(level: Int, engineSnapshot: EngineSnapshot): PolicyEvaluation {
        val profile = resourceMonitor.onTrimMemory(level, engineSnapshot)
        val eval = evaluatePolicy(profile)
        synchronized(lock) {
            lastPolicyState = eval.state
            lastPolicyReason = eval.reason
        }

        if (!engineSnapshot.isLoaded || engineSnapshot.isGenerating) {
            return eval
        }

        val shouldUnload = when {
            level >= ComponentCallbacks2.TRIM_MEMORY_COMPLETE -> true
            eval.state == AdaptiveOperatingState.RESOURCE_CONSTRAINED &&
                level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN -> true
            eval.state == AdaptiveOperatingState.BALANCED &&
                level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND -> true
            eval.state == AdaptiveOperatingState.HIGH_HEADROOM &&
                level >= ComponentCallbacks2.TRIM_MEMORY_MODERATE -> true
            else -> false
        }

        if (shouldUnload && (eval.isCritical || level >= ComponentCallbacks2.TRIM_MEMORY_COMPLETE || isCooldownElapsed())) {
            triggerAsyncUnload("trim_level_${level}_${eval.state.name.lowercase()}")
        }
        return eval
    }

    fun getResourceProfileWithPolicy(engineSnapshot: EngineSnapshot): Map<String, Any?> {
        val profile = resourceMonitor.getResourceProfile(engineSnapshot)
        val eval = evaluatePolicy(profile)
        val unloadReason: String?
        val unloadCount: Int
        synchronized(lock) {
            lastPolicyState = eval.state
            lastPolicyReason = eval.reason
            unloadReason = lastPolicyUnloadReason
            unloadCount = policyUnloadCount
        }
        val result = profile.toMap().toMutableMap()
        result["policyState"] = eval.state.name
        result["policyReason"] = eval.reason
        result["lastPolicyUnloadReason"] = unloadReason
        result["policyUnloadCount"] = unloadCount
        return result
    }

    private fun isCooldownElapsed(): Boolean {
        val now = clockMs()
        synchronized(lock) {
            return lastLoadAtMs < 0L || (now - lastLoadAtMs) >= config.minUnloadCooldownMs
        }
    }

    private fun triggerAsyncUnload(reason: String) {
        synchronized(lock) {
            if (unloadedSinceLastLoad) {
                return
            }
        }
        if (!unloadInFlight.compareAndSet(false, true)) {
            return
        }
        logDebug("[AdaptiveResource] policy_unload_scheduled reason=$reason")
        scope.launch {
            try {
                val unloaded = unloadAction()
                if (unloaded) {
                    synchronized(lock) {
                        unloadedSinceLastLoad = true
                        lastPolicyUnloadReason = reason
                        policyUnloadCount++
                    }
                    logDebug("[AdaptiveResource] policy_unload_complete reason=$reason")
                }
            } catch (e: Exception) {
                logDebug("[AdaptiveResource] policy_unload_error reason=$reason err=${e.message}")
            } finally {
                unloadInFlight.set(false)
            }
        }
    }

    private fun logDebug(message: String) {
        if (isDebugLoggingEnabled) {
            logger(message)
        }
    }
}
