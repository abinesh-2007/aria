package com.aicompanion.app.ai_companion

import com.aicompanion.app.ai_companion.companion.CompanionBleManager
import com.aicompanion.app.ai_companion.companion.CompanionProtocol
import com.aicompanion.app.ai_companion.navigation.ActiveRouteData
import com.aicompanion.app.ai_companion.navigation.AdaptiveZoomController
import com.aicompanion.app.ai_companion.navigation.BleMapLink
import com.aicompanion.app.ai_companion.navigation.CompanionMapTransport
import com.aicompanion.app.ai_companion.navigation.FirmwareCompatibilityStatus
import com.aicompanion.app.ai_companion.navigation.GpsFix
import com.aicompanion.app.ai_companion.navigation.GpsQuality
import com.aicompanion.app.ai_companion.navigation.HeadingFilter
import com.aicompanion.app.ai_companion.navigation.MiniMapRenderer
import com.aicompanion.app.ai_companion.navigation.NavigationFrameEncoder
import com.aicompanion.app.ai_companion.navigation.RenderInput
import com.aicompanion.app.ai_companion.navigation.RenderRoadSegment
import com.aicompanion.app.ai_companion.navigation.RoutePoint
import com.aicompanion.app.ai_companion.navigation.RouteProgressTracker
import com.aicompanion.app.ai_companion.navigation.RouteStepInfo
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NavigationEngineTest {

    @Test
    fun circularHeadingSmoothingHandlesZeroTo360Wraparound() {
        val smoothed = HeadingFilter.smoothCircularAngleDeg(355.0, 5.0, 0.5)
        // Midpoint between 355 and 5 must cross 0, not wrap backwards through 180
        assertTrue("Expected angle near 0/360, got $smoothed", smoothed < 1.0 || smoothed > 359.0)
    }

    @Test
    fun headingFilterRejectsInaccurateAndOutdatedFixesAndRetainsStationaryHeading() {
        val filter = HeadingFilter()
        // Reject inaccurate fix (> 65m)
        assertNull(filter.process(GpsFix(13.0, 80.0, 120f, 5f, 90f, 1000L), 1000L))
        // Reject outdated fix (> 15s old)
        assertNull(filter.process(GpsFix(13.0, 80.0, 10f, 5f, 90f, 1000L), 25_000L))

        val moving = filter.process(GpsFix(13.0, 80.0, 8f, 6.0f, 88f, 30_000L), 30_000L)
        assertNotNull(moving)
        assertEquals(GpsQuality.GOOD, moving!!.quality)
        assertEquals(88f, moving.headingDeg, 1.0f)

        // When stationary (< 1.2 m/s), heading must stabilize and ignore noisy bearing jump
        val stopped = filter.process(GpsFix(13.0, 80.0, 8f, 0.2f, 240f, 31_000L), 31_000L)
        assertNotNull(stopped)
        assertTrue(stopped!!.isStationary)
        assertEquals(88f, stopped.headingDeg, 1.0f)

        // When speed unavailable, speedKmh must remain null (never fabricated)
        val noSpeed = filter.process(GpsFix(13.00001, 80.0, 35f, null, null, 32_000L), 32_000L)
        assertNotNull(noSpeed)
        assertEquals(GpsQuality.APPROXIMATE, noSpeed!!.quality)
        assertNull(noSpeed.speedKmh)
    }

    @Test
    fun routeMatchingComputesAlongRouteTurnDistanceAndConservativeOffRoute() {
        // L-shaped route: 0->1 north (~222m), 1->2 east (~220m)
        val route = ActiveRouteData(
            polyline = listOf(
                RoutePoint(13.0800, 80.2700),
                RoutePoint(13.0820, 80.2700),
                RoutePoint(13.0820, 80.2720)
            ),
            steps = listOf(
                RouteStepInfo("depart", 13.0800, 80.2700, 222.0, 20.0, "Head north", "Main Rd", null, 0, 1),
                RouteStepInfo("right", 13.0820, 80.2700, 217.0, 20.0, "Turn right", "Cross St", null, 1, 2),
                RouteStepInfo("arrive", 13.0820, 80.2720, 0.0, 0.0, "Arrive", "", null, 2, 2)
            ),
            totalDistanceMeters = 439.0,
            totalDurationSeconds = 40.0,
            destinationName = "Target"
        )

        val tracker = RouteProgressTracker()
        tracker.setRoute(route)
        val filter = HeadingFilter()

        val fix1 = filter.process(GpsFix(13.0810, 80.2700, 6f, 8f, 0f, 10_000L), 10_000L)!!
        val prog1 = tracker.update(fix1)!!
        assertEquals(0, prog1.matchedSegmentIndex)
        assertEquals("right", prog1.upcomingManeuverType)
        // Roughly 111m to the turn corner along route
        assertTrue(prog1.nextTurnDistanceMeters in 105.0..118.0)
        assertFalse(prog1.isOffRoute)

        // Single GPS spike off-route must NOT trigger rerouting immediately
        val spike = filter.process(GpsFix(13.0810, 80.2710, 8f, 8f, 0f, 11_000L), 11_000L)!!
        val spikeProg = tracker.update(spike)!!
        assertFalse(spikeProg.isOffRoute)
        assertFalse(spikeProg.shouldReroute)

        // 3 more consecutive off-route fixes -> conservative off-route triggers on 4th
        for (k in 2..4) {
            val f = filter.process(GpsFix(13.0810, 80.2710, 8f, 8f, 0f, 10_000L + k * 1000L), 10_000L + k * 1000L)!!
            val p = tracker.update(f)!!
            if (k < 4) {
                assertFalse(p.isOffRoute)
            } else {
                assertTrue(p.isOffRoute)
                assertTrue(p.shouldReroute)
            }
        }
    }

    @Test
    fun adaptiveZoomUsesHysteresisToAvoidOscillation() {
        val zoom = AdaptiveZoomController(minHoldMs = 4000L)
        zoom.reset(3.5)

        // Close turn zooms in immediately
        val closeTurnScale = zoom.update(80.0, 35f, "right", 1000L)
        assertEquals(2.2, closeTurnScale, 0.01)

        // Trying to zoom out within hold window must stay zoomed in
        val heldScale = zoom.update(900.0, 80f, "straight", 3000L)
        assertEquals(2.2, heldScale, 0.01)

        // After hold window expires, zooms out cleanly for high speed straight
        val highwayScale = zoom.update(900.0, 80f, "straight", 6000L)
        assertEquals(6.5, highwayScale, 0.01)
    }

    @Test
    fun miniMapRendererProducesExact1024ByteSsd1306FormatAndClipsGeometry() {
        val clipped = MiniMapRenderer.clipSegment(-50.0, 30.0, 200.0, 30.0, 0.0, 12.0, 127.0, 63.0)
        assertNotNull(clipped)
        assertEquals(0.0, clipped!![0], 0.01)
        assertEquals(127.0, clipped[2], 0.01)

        val buf = MiniMapRenderer.render(
            RenderInput(
                centerLat = 13.0827,
                centerLon = 80.2707,
                headingDeg = 0.0,
                metersPerPixel = 2.5,
                activeRoute = listOf(RoutePoint(13.0822, 80.2707), RoutePoint(13.0840, 80.2707)),
                matchedSegmentIndex = 0,
                surroundingRoads = listOf(
                    RenderRoadSegment(listOf(RoutePoint(13.0830, 80.2690), RoutePoint(13.0830, 80.2720)))
                ),
                upcomingManeuverType = "right",
                nextTurnDistanceMeters = 120.0,
                speedKmh = 42f,
                batteryPercent = 82,
                isCharging = true,
                isBleConnected = true,
                gpsQuality = GpsQuality.GOOD,
                isOffRoute = false,
                isArrived = false
            )
        )

        assertEquals(1024, buf.size)
        // Top bar divider line at y=10 must have lit pixels across display width
        assertTrue(MiniMapRenderer.getPixel(buf, 10, 10))
        assertTrue(MiniMapRenderer.getPixel(buf, 100, 10))
        // Lower-center directional marker at (64, 46) must have lit tip pixels
        assertTrue(MiniMapRenderer.getPixel(buf, 64, 43))
    }

    @Test
    fun bleFrameEncoderChunksReassemblesAndValidatesCrc32() {
        val frame = ByteArray(1024) { (it * 7 and 0xFF).toByte() }
        // Test conservative 20-byte ATT payload fallback
        val packets20 = NavigationFrameEncoder.encodeFrame(frameId = 7, frameBuffer = frame, maxAttPayloadBytes = 20)
        assertEquals(66, packets20.size) // 1 start + 64 chunks (16B each) + 1 commit
        assertTrue(packets20.all { it.size <= 20 })

        // Reassemble chunks and verify CRC-32 matches
        val reassembled = ByteArray(1024)
        var cursor = 0
        for (i in 1 until packets20.size - 1) {
            val pkt = packets20[i]
            assertEquals(NavigationFrameEncoder.PKT_FRAME_CHUNK, pkt[0])
            val sliceLen = pkt.size - 4
            System.arraycopy(pkt, 4, reassembled, cursor, sliceLen)
            cursor += sliceLen
        }
        assertEquals(1024, cursor)
        assertArrayEquals(frame, reassembled)
        assertEquals(
            NavigationFrameEncoder.computeCrc32(frame),
            NavigationFrameEncoder.computeCrc32(reassembled)
        )
    }

    @Test
    fun mapTransportHandlesLegacyFirmwareCapabilityNegotiationBackpressureAndAcks() {
        class FakeLink(var mapSupported: Boolean = true) : BleMapLink {
            var connected = true
            var inFlight = false
            val sentBatches = mutableListOf<Pair<CompanionBleManager.MessageKind, List<ByteArray>>>()
            override fun isConnected() = connected
            override fun isFirmwareMapSupported() = mapSupported
            override fun getNegotiatedMtu() = 185
            override fun getNegotiatedMaxPayload() = 180
            override fun isMapFrameInFlight() = inFlight
            override fun enqueueMapPackets(
                kind: CompanionBleManager.MessageKind,
                packets: List<ByteArray>,
                onComplete: ((Boolean) -> Unit)?
            ): Boolean {
                sentBatches.add(kind to packets)
                return true
            }
        }

        // 1) Older V1 firmware without binary map characteristic must be marked outdated safely
        val legacyLink = FakeLink(mapSupported = false)
        val legacyTransport = CompanionMapTransport(legacyLink)
        legacyTransport.onBleConnected()
        assertEquals(FirmwareCompatibilityStatus.OUTDATED_FIRMWARE, legacyTransport.snapshot().compatibility)
        assertFalse(legacyTransport.sendFrame(ByteArray(1024)))

        // 2) V2 firmware negotiates capability, deduplicates, handles ACK/NACK, and clears on disconnect
        var now = 1000L
        val v2Link = FakeLink(mapSupported = true)
        val transport = CompanionMapTransport(v2Link) { now }
        transport.onBleConnected()
        assertEquals(1, v2Link.sentBatches.size)
        assertEquals(NavigationFrameEncoder.PKT_CAP_REQ, v2Link.sentBatches[0].second[0][0])

        transport.onNotifyPacket(byteArrayOf(0x81.toByte(), 2, 128.toByte(), 64, 3, 0, 4))
        assertEquals(FirmwareCompatibilityStatus.COMPATIBLE, transport.snapshot().compatibility)

        val frame = ByteArray(1024) { 1 }
        assertTrue(transport.sendFrame(frame))
        assertEquals(1, transport.snapshot().framesSent)
        // Duplicate frame suppressed within window
        now += 500L
        assertFalse(transport.sendFrame(frame))
        assertEquals(1, transport.snapshot().framesSkipped)

        // Firmware ACK notification
        transport.onNotifyPacket(byteArrayOf(0x82.toByte(), 1, 0, 0))
        assertEquals(1, transport.snapshot().framesAcked)

        // Corrupted frame NACK tracking
        transport.sendCorruptedTestFrame(frame)
        transport.onNotifyPacket(byteArrayOf(0x82.toByte(), 2, 0, 1))
        assertEquals(1, transport.snapshot().framesRejected)

        // Existing companion protocol constants unaffected
        assertEquals("B|82|1\n", CompanionProtocol.encodeBattery(82, true))
        assertEquals("M|P|1000|5000|Song|Artist\n", CompanionProtocol.encodeMedia(CompanionProtocol.PlaybackStatus.PLAYING, 1000, 5000, "Song", "Artist"))

        v2Link.connected = false
        transport.onBleDisconnected()
        assertEquals(FirmwareCompatibilityStatus.DISCONNECTED, transport.snapshot().compatibility)
    }
}
