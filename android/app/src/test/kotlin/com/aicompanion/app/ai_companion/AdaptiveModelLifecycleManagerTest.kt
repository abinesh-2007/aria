package com.aicompanion.app.ai_companion

import android.content.ComponentCallbacks2
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AdaptiveModelLifecycleManagerTest {

    private class FakeSignalProvider(var snapshot: ResourceSnapshot) : ResourceSignalProvider {
        override fun readSnapshot(): ResourceSnapshot = snapshot
    }

    private fun makeSnapshot(
        sdkInt: Int = 34,
        availMb: Long = 2200L,
        totalMb: Long = 6144L,
        isLowMem: Boolean = false,
        isLowRam: Boolean = false,
        batterySaver: Boolean? = false,
        thermal: ThermalState = ThermalState.NONE
    ) = ResourceSnapshot(
        totalRamBytes = totalMb * 1024L * 1024L,
        availableRamBytes = availMb * 1024L * 1024L,
        lowMemoryThresholdBytes = 256L * 1024L * 1024L,
        isLowMemory = isLowMem,
        isLowRamDevice = isLowRam,
        processPssKb = 1900L * 1024L,
        nativeHeapAllocatedBytes = 480L * 1024L * 1024L,
        isBatterySaverEnabled = batterySaver,
        isCharging = false,
        batteryLevelPercent = 75,
        thermalState = thermal,
        sdkInt = sdkInt
    )

    @Test
    fun balancedDeviceRetainsIdleModelAcrossNormalHomeSwitchAndReleasesOnTrimBackground() = runBlocking {
        var now = 20_000L
        var unloadCalls = 0
        val provider = FakeSignalProvider(makeSnapshot(availMb = 2200L))
        val monitor = DeviceResourceMonitor(provider, clockMs = { now })
        val manager = AdaptiveModelLifecycleManager(
            resourceMonitor = monitor,
            scope = CoroutineScope(Dispatchers.Unconfined),
            unloadAction = {
                unloadCalls++
                true
            },
            clockMs = { now }
        )
        val loaded = EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1)

        val fgEval = manager.onForeground(loaded)
        assertEquals(AdaptiveOperatingState.BALANCED, fgEval.state)

        now += 5_000L
        val bgEval = manager.onBackground(loaded)
        assertEquals(AdaptiveOperatingState.BALANCED, bgEval.state)
        assertEquals(0, unloadCalls)

        // OS signals TRIM_MEMORY_BACKGROUND -> balanced releases idle model
        now += 10_000L
        manager.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_BACKGROUND, loaded)
        assertEquals(1, unloadCalls)
    }

    @Test
    fun resourceConstrainedConditionsTriggerBackgroundUnloadAfterCooldown() = runBlocking {
        var now = 1_000L
        var unloadCalls = 0
        val provider = FakeSignalProvider(makeSnapshot(availMb = 800L))
        val monitor = DeviceResourceMonitor(provider, clockMs = { now })
        val manager = AdaptiveModelLifecycleManager(
            resourceMonitor = monitor,
            scope = CoroutineScope(Dispatchers.Unconfined),
            unloadAction = {
                unloadCalls++
                true
            },
            clockMs = { now }
        )
        val loaded = EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1)

        manager.onModelLoaded()
        manager.onForeground(loaded)

        // Rapid switch within 15s cooldown does NOT thrash
        now += 3_000L
        val rapidBg = manager.onBackground(loaded)
        assertEquals(AdaptiveOperatingState.RESOURCE_CONSTRAINED, rapidBg.state)
        assertEquals(0, unloadCalls)

        // After cooldown, backgrounding under constrained RAM unloads cleanly
        manager.onForeground(loaded)
        now += 20_000L
        manager.onBackground(loaded)
        assertEquals(1, unloadCalls)
    }

    @Test
    fun batterySaverLowMemoryAndSevereThermalAllClassifyAsResourceConstrained() {
        val unconfined = CoroutineScope(Dispatchers.Unconfined)
        val monitorSaver = DeviceResourceMonitor(FakeSignalProvider(makeSnapshot(availMb = 4000L, batterySaver = true)), clockMs = { 100L })
        val mgrSaver = AdaptiveModelLifecycleManager(monitorSaver, unconfined, { true }, clockMs = { 100L })
        assertEquals(
            AdaptiveOperatingState.RESOURCE_CONSTRAINED,
            mgrSaver.onForeground(EngineSnapshot.UNLOADED).state
        )

        val monitorLowMem = DeviceResourceMonitor(FakeSignalProvider(makeSnapshot(availMb = 4000L, isLowMem = true)), clockMs = { 100L })
        val mgrLowMem = AdaptiveModelLifecycleManager(monitorLowMem, unconfined, { true }, clockMs = { 100L })
        assertEquals(
            AdaptiveOperatingState.RESOURCE_CONSTRAINED,
            mgrLowMem.onForeground(EngineSnapshot.UNLOADED).state
        )

        val monitorThermal = DeviceResourceMonitor(FakeSignalProvider(makeSnapshot(availMb = 4000L, thermal = ThermalState.SEVERE)), clockMs = { 100L })
        val mgrThermal = AdaptiveModelLifecycleManager(monitorThermal, unconfined, { true }, clockMs = { 100L })
        assertEquals(
            AdaptiveOperatingState.RESOURCE_CONSTRAINED,
            mgrThermal.onForeground(EngineSnapshot.UNLOADED).state
        )
    }

    @Test
    fun highHeadroomRetainsAcrossTrimBackgroundAndUnknownThermalCapsAtBalanced() = runBlocking {
        var now = 30_000L
        var unloadCalls = 0
        val provider = FakeSignalProvider(makeSnapshot(sdkInt = 34, availMb = 3600L, thermal = ThermalState.NONE))
        val monitor = DeviceResourceMonitor(provider, clockMs = { now })
        val manager = AdaptiveModelLifecycleManager(
            resourceMonitor = monitor,
            scope = CoroutineScope(Dispatchers.Unconfined),
            unloadAction = {
                unloadCalls++
                true
            },
            clockMs = { now }
        )
        val loaded = EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1)

        assertEquals(AdaptiveOperatingState.HIGH_HEADROOM, manager.onForeground(loaded).state)
        manager.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_BACKGROUND, loaded)
        assertEquals(0, unloadCalls)

        manager.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_MODERATE, loaded)
        assertEquals(1, unloadCalls)

        // API 26-28 unknown thermal must NOT qualify for HIGH_HEADROOM
        val oldApiMonitor = DeviceResourceMonitor(FakeSignalProvider(makeSnapshot(sdkInt = 27, availMb = 4000L, thermal = ThermalState.UNKNOWN)), clockMs = { now })
        val oldApiMgr = AdaptiveModelLifecycleManager(oldApiMonitor, CoroutineScope(Dispatchers.Unconfined), { true }, clockMs = { now })
        assertEquals(AdaptiveOperatingState.BALANCED, oldApiMgr.onForeground(loaded).state)
    }

    @Test
    fun activeInferenceIsNeverInterruptedOnBackgroundOrNonCriticalTrim() = runBlocking {
        var now = 50_000L
        var unloadCalls = 0
        val provider = FakeSignalProvider(makeSnapshot(availMb = 600L, isLowMem = true))
        val monitor = DeviceResourceMonitor(provider, clockMs = { now })
        val manager = AdaptiveModelLifecycleManager(
            resourceMonitor = monitor,
            scope = CoroutineScope(Dispatchers.Unconfined),
            unloadAction = {
                unloadCalls++
                true
            },
            clockMs = { now }
        )
        val generating = EngineSnapshot(isLoaded = true, isGenerating = true, modelState = "TEXT_READY", loadCount = 1)

        manager.onBackground(generating)
        manager.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_COMPLETE, generating)
        assertEquals(0, unloadCalls)
    }

    @Test
    fun getResourceProfileWithPolicyIncludesPolicyFieldsAndPreventsDuplicateUnloads() = runBlocking {
        var now = 50_000L
        var unloadCalls = 0
        val provider = FakeSignalProvider(makeSnapshot(availMb = 700L))
        val monitor = DeviceResourceMonitor(provider, clockMs = { now })
        val manager = AdaptiveModelLifecycleManager(
            resourceMonitor = monitor,
            scope = CoroutineScope(Dispatchers.Unconfined),
            unloadAction = {
                unloadCalls++
                true
            },
            clockMs = { now }
        )
        val loaded = EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1)

        manager.onBackground(loaded)
        manager.onBackground(loaded)
        assertEquals(1, unloadCalls)

        val profileMap = manager.getResourceProfileWithPolicy(EngineSnapshot.UNLOADED)
        assertEquals("RESOURCE_CONSTRAINED", profileMap["policyState"])
        assertEquals("low_available_ram_700mb", profileMap["policyReason"])
        assertEquals("background_low_available_ram_700mb", profileMap["lastPolicyUnloadReason"])
        assertEquals(1, profileMap["policyUnloadCount"])
    }

    @Test
    fun criticalLowMemoryAndCriticalThermalBypassCooldownAndRecordResumeGenLog() = runBlocking {
        var now = 10_000L
        var unloadCalls = 0
        val logs = mutableListOf<String>()
        val provider = FakeSignalProvider(makeSnapshot(availMb = 3000L, isLowMem = true))
        val monitor = DeviceResourceMonitor(provider, clockMs = { now })
        val manager = AdaptiveModelLifecycleManager(
            resourceMonitor = monitor,
            scope = CoroutineScope(Dispatchers.Unconfined),
            unloadAction = {
                unloadCalls++
                true
            },
            clockMs = { now },
            isDebugLoggingEnabled = true,
            logger = { logs.add(it) }
        )
        val loaded = EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1)

        manager.onModelLoaded()
        manager.onForeground(loaded)
        now += 1_000L // Within 15s cooldown, but os_low_memory is critical
        val bgEval = manager.onBackground(loaded)
        assertTrue(bgEval.isCritical)
        assertEquals(1, unloadCalls)

        now += 2_000L
        manager.onForeground(loaded)
        now += 500L
        manager.recordGenerationAfterResume(genId = 2L, convId = 1, nativeTtftMs = 450L, wasReloaded = true)
        assertTrue(logs.any { it.contains("policy_resume_gen") && it.contains("sinceForegroundMs=500") && it.contains("reloaded=true") })
    }

    @Test
    fun simulatedMultiDeviceMatrixTransitionsDynamicallyWithoutRamHardcoding() {
        val monitor = DeviceResourceMonitor(
            FakeSignalProvider(makeSnapshot(sdkInt = 27, availMb = 900L, totalMb = 3072L, isLowRam = true, thermal = ThermalState.UNKNOWN)),
            clockMs = { 100L }
        )
        val mgr = AdaptiveModelLifecycleManager(monitor, CoroutineScope(Dispatchers.Unconfined), { true }, clockMs = { 100L })

        // 1. Constrained 3 GB low-RAM phone (API 27) -> RESOURCE_CONSTRAINED
        assertEquals(
            AdaptiveOperatingState.RESOURCE_CONSTRAINED,
            mgr.evaluatePolicy(
                monitor.getResourceProfile(EngineSnapshot.UNLOADED)
            ).state
        )

        // 2. Older API 26-28 phone with 4500 MB avail & UNKNOWN thermal -> capped at BALANCED
        val api27HighAvail = DeviceResourceMonitor(
            FakeSignalProvider(makeSnapshot(sdkInt = 28, availMb = 4500L, totalMb = 8192L, thermal = ThermalState.UNKNOWN)),
            clockMs = { 100L }
        )
        assertEquals(
            AdaptiveOperatingState.BALANCED,
            mgr.evaluatePolicy(api27HighAvail.getResourceProfile(EngineSnapshot.UNLOADED)).state
        )

        // 3. Midrange 6 GB phone (API 31) with 2100 MB avail -> BALANCED
        val midrange = DeviceResourceMonitor(
            FakeSignalProvider(makeSnapshot(sdkInt = 31, availMb = 2100L, totalMb = 6144L, thermal = ThermalState.NONE)),
            clockMs = { 100L }
        )
        assertEquals(
            AdaptiveOperatingState.BALANCED,
            mgr.evaluatePolicy(midrange.getResourceProfile(EngineSnapshot.UNLOADED)).state
        )

        // 4. Flagship 12 GB phone (API 36) with 5200 MB avail -> HIGH_HEADROOM,
        //    but drops to RESOURCE_CONSTRAINED when Battery Saver or SEVERE thermal activates
        val flagshipOk = DeviceResourceMonitor(
            FakeSignalProvider(makeSnapshot(sdkInt = 36, availMb = 5200L, totalMb = 12288L, thermal = ThermalState.LIGHT)),
            clockMs = { 100L }
        )
        assertEquals(
            AdaptiveOperatingState.HIGH_HEADROOM,
            mgr.evaluatePolicy(flagshipOk.getResourceProfile(EngineSnapshot.UNLOADED)).state
        )

        val flagshipHot = DeviceResourceMonitor(
            FakeSignalProvider(makeSnapshot(sdkInt = 36, availMb = 5200L, totalMb = 12288L, thermal = ThermalState.SEVERE)),
            clockMs = { 100L }
        )
        assertEquals(
            AdaptiveOperatingState.RESOURCE_CONSTRAINED,
            mgr.evaluatePolicy(flagshipHot.getResourceProfile(EngineSnapshot.UNLOADED)).state
        )
    }
}
