package com.aicompanion.app.ai_companion

import android.content.ComponentCallbacks2
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DeviceResourceMonitorTest {

    private class FakeSignalProvider(var snapshot: ResourceSnapshot) : ResourceSignalProvider {
        var readCount: Int = 0
        override fun readSnapshot(): ResourceSnapshot {
            readCount++
            return snapshot
        }
    }

    private fun normalSnapshot(
        sdkInt: Int = 34,
        availMb: Long = 4096L,
        totalMb: Long = 8192L,
        isLowMem: Boolean = false,
        isLowRam: Boolean = false,
        batterySaver: Boolean? = false,
        isCharging: Boolean? = true,
        batteryPct: Int? = 85,
        thermal: ThermalState = ThermalState.NONE
    ) = ResourceSnapshot(
        totalRamBytes = totalMb * 1024L * 1024L,
        availableRamBytes = availMb * 1024L * 1024L,
        lowMemoryThresholdBytes = 256L * 1024L * 1024L,
        isLowMemory = isLowMem,
        isLowRamDevice = isLowRam,
        processPssKb = 512L * 1024L,
        nativeHeapAllocatedBytes = 420L * 1024L * 1024L,
        isBatterySaverEnabled = batterySaver,
        isCharging = isCharging,
        batteryLevelPercent = batteryPct,
        thermalState = thermal,
        sdkInt = sdkInt
    )

    @Test
    fun normalDeviceResourcesReportExpectedValues() {
        var now = 1000L
        val provider = FakeSignalProvider(normalSnapshot())
        val monitor = DeviceResourceMonitor(provider, clockMs = { now })

        val profile = monitor.getResourceProfile(
            EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1, unloadCount = 0)
        )

        assertEquals(4096L, profile.availableRamMb)
        assertEquals(8192L, profile.totalRamMb)
        assertEquals(256L, profile.lowMemoryThresholdMb)
        assertFalse(profile.isLowMemory)
        assertFalse(profile.isLowRamDevice)
        assertEquals(512L, profile.processPssMb)
        assertEquals(420L, profile.nativeHeapAllocatedMb)
        assertEquals(false, profile.isBatterySaverEnabled)
        assertEquals(true, profile.isCharging)
        assertEquals(85, profile.batteryLevelPercent)
        assertEquals("NONE", profile.thermalStatus)
        assertTrue(profile.thermalApiSupported)
        assertTrue(profile.isModelLoaded)
        assertFalse(profile.isGenerating)
        assertEquals("TEXT_READY", profile.modelState)
    }

    @Test
    fun lowMemoryConditionIsReportedAccurately() {
        val provider = FakeSignalProvider(
            normalSnapshot(availMb = 180L, totalMb = 3072L, isLowMem = true, isLowRam = true)
        )
        val monitor = DeviceResourceMonitor(provider, clockMs = { 500L })

        val profile = monitor.getResourceProfile(EngineSnapshot.UNLOADED)
        assertTrue(profile.isLowMemory)
        assertTrue(profile.isLowRamDevice)
        assertEquals(180L, profile.availableRamMb)
    }

    @Test
    fun batterySaverAndChargingDischargingTransitionsAreTracked() {
        var now = 100L
        val provider = FakeSignalProvider(
            normalSnapshot(batterySaver = true, isCharging = false, batteryPct = 22)
        )
        val logs = mutableListOf<String>()
        val monitor = DeviceResourceMonitor(provider, clockMs = { now }, isDebugLoggingEnabled = true) { logs.add(it) }

        val p1 = monitor.onForeground(EngineSnapshot.UNLOADED)
        assertEquals(true, p1.isBatterySaverEnabled)
        assertEquals(false, p1.isCharging)
        assertEquals(22, p1.batteryLevelPercent)

        now += 5000L
        provider.snapshot = normalSnapshot(batterySaver = false, isCharging = true, batteryPct = 25)
        val p2 = monitor.getResourceProfile(EngineSnapshot.UNLOADED)
        assertEquals(false, p2.isBatterySaverEnabled)
        assertEquals(true, p2.isCharging)
        assertTrue(logs.any { it.contains("battery_saver_changed enabled=false") })
    }

    @Test
    fun thermalStateSupportedOnApi29PlusAndUnknownOnApi26To28() {
        val provider29 = FakeSignalProvider(normalSnapshot(sdkInt = 29, thermal = ThermalState.MODERATE))
        val monitor29 = DeviceResourceMonitor(provider29, clockMs = { 100L })
        val p29 = monitor29.getResourceProfile(EngineSnapshot.UNLOADED)
        assertTrue(p29.thermalApiSupported)
        assertEquals("MODERATE", p29.thermalStatus)
        assertEquals(2, p29.thermalStatusCode)

        val provider26 = FakeSignalProvider(normalSnapshot(sdkInt = 26, thermal = ThermalState.UNKNOWN))
        val monitor26 = DeviceResourceMonitor(provider26, clockMs = { 100L })
        val p26 = monitor26.getResourceProfile(EngineSnapshot.UNLOADED)
        assertFalse(p26.thermalApiSupported)
        assertEquals("UNKNOWN", p26.thermalStatus)
        assertEquals(-1, p26.thermalStatusCode)
    }

    @Test
    fun foregroundBackgroundTransitionsTrackMonotonicDurationAndRetention() {
        var now = 10_000L
        val provider = FakeSignalProvider(normalSnapshot())
        val logs = mutableListOf<String>()
        val monitor = DeviceResourceMonitor(provider, clockMs = { now }, isDebugLoggingEnabled = true) { logs.add(it) }
        val loadedEngine = EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1, unloadCount = 0)

        monitor.onForeground(loadedEngine)
        assertTrue(monitor.getResourceProfile(loadedEngine).isForeground)

        now = 15_000L
        val bgProfile = monitor.onActivityStop(loadedEngine)
        assertFalse(bgProfile.isForeground)

        now = 27_500L
        val midBgProfile = monitor.getResourceProfile(loadedEngine)
        assertEquals(12_500L, midBgProfile.currentBackgroundDurationMs)

        now = 30_000L
        val fgProfile = monitor.onForeground(loadedEngine)
        assertTrue(fgProfile.isForeground)
        assertEquals(15_000L, fgProfile.lastBackgroundDurationMs)
        assertEquals(0L, fgProfile.currentBackgroundDurationMs)
        assertEquals(true, fgProfile.modelRetainedAcrossBackground)
        assertTrue(logs.any { it.contains("event=foreground") && it.contains("bgDurationMs=15000") && it.contains("retainedAcrossBg=true") })
    }

    @Test
    fun rapidLifecycleTransitionsAndTrimCallbacksDoNotCorruptState() {
        var now = 1_000L
        val provider = FakeSignalProvider(normalSnapshot())
        val monitor = DeviceResourceMonitor(provider, clockMs = { now })
        val engine = EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1, unloadCount = 0)

        for (i in 1..20) {
            now += 50L
            monitor.onForeground(engine)
            now += 25L
            monitor.onBackground(engine)
        }
        val trimProfile = monitor.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_BACKGROUND, engine)
        assertEquals(ComponentCallbacks2.TRIM_MEMORY_BACKGROUND, trimProfile.lastTrimLevel)
        assertEquals(now, trimProfile.lastTrimTimestampMs)
        assertFalse(trimProfile.isForeground)

        now += 100L
        val backFg = monitor.onForeground(engine)
        assertTrue(backFg.isForeground)
        assertEquals(100L, backFg.lastBackgroundDurationMs)
    }

    @Test
    fun missingOrUnsupportedSignalsFallbackSafelyWithoutEstimates() {
        val provider = FakeSignalProvider(
            ResourceSnapshot(
                totalRamBytes = null,
                availableRamBytes = null,
                lowMemoryThresholdBytes = null,
                isLowMemory = null,
                isLowRamDevice = null,
                processPssKb = null,
                nativeHeapAllocatedBytes = null,
                isBatterySaverEnabled = null,
                isCharging = null,
                batteryLevelPercent = null,
                thermalState = ThermalState.UNKNOWN,
                sdkInt = 27
            )
        )
        val monitor = DeviceResourceMonitor(provider, clockMs = { 42L })
        val profile = monitor.getResourceProfile(EngineSnapshot.UNLOADED)

        assertEquals(-1L, profile.availableRamMb)
        assertEquals(-1L, profile.totalRamMb)
        assertEquals(-1L, profile.processPssMb)
        assertNull(profile.isBatterySaverEnabled)
        assertNull(profile.isCharging)
        assertNull(profile.batteryLevelPercent)
        assertEquals("UNKNOWN", profile.thermalStatus)
        assertFalse(profile.thermalApiSupported)
    }

    @Test
    fun resourceProfileSerializesAllExpectedKeysToMap() {
        val provider = FakeSignalProvider(normalSnapshot())
        val monitor = DeviceResourceMonitor(provider, clockMs = { 777L })
        val engine = EngineSnapshot(isLoaded = true, isGenerating = true, modelState = "TEXT_READY", loadCount = 2, unloadCount = 1)

        val map = monitor.getResourceProfile(engine).toMap()

        assertEquals(4096L, map["availableRamMb"])
        assertEquals(8192L, map["totalRamMb"])
        assertEquals("NONE", map["thermalStatus"])
        assertEquals(true, map["thermalApiSupported"])
        assertEquals(true, map["isModelLoaded"])
        assertEquals(true, map["isGenerating"])
        assertEquals("TEXT_READY", map["modelState"])
        assertEquals(2, map["loadCount"])
        assertEquals(1, map["unloadCount"])
        assertEquals(777L, map["sampledAtElapsedMs"])
    }

    @Test
    fun repeatedCallsDoNotTriggerUnintendedLoadUnloadOrLogSpam() {
        var now = 100L
        val provider = FakeSignalProvider(normalSnapshot())
        val logs = mutableListOf<String>()
        val monitor = DeviceResourceMonitor(provider, clockMs = { now }, isDebugLoggingEnabled = true) { logs.add(it) }
        val engine = EngineSnapshot(isLoaded = true, isGenerating = false, modelState = "TEXT_READY", loadCount = 1, unloadCount = 0)

        monitor.onForeground(engine)
        val initialLogs = logs.size

        repeat(15) {
            now += 10L
            val profile = monitor.getResourceProfile(engine)
            assertEquals(1, profile.loadCount)
            assertEquals(0, profile.unloadCount)
        }
        assertEquals(initialLogs, logs.size)
        assertEquals(16, provider.readCount)
    }
}
