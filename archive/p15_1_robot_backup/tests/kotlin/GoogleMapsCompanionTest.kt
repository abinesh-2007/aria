package com.aicompanion.app.ai_companion

import android.app.Notification
import com.aicompanion.app.ai_companion.navigation.GoogleMapsNavigationMonitor
import com.aicompanion.app.ai_companion.navigation.GoogleMapsShareParser
import com.aicompanion.app.ai_companion.navigation.GpsQuality
import com.aicompanion.app.ai_companion.navigation.MiniMapRenderer
import com.aicompanion.app.ai_companion.navigation.OsmRoadContextFetcher
import com.aicompanion.app.ai_companion.navigation.RenderInput
import com.aicompanion.app.ai_companion.navigation.RenderRoadSegment
import com.aicompanion.app.ai_companion.navigation.RoutePoint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class GoogleMapsCompanionTest {

    @Before
    fun resetMonitor() {
        GoogleMapsNavigationMonitor.clearState()
    }

    @Test
    fun parsesClassicMetricGoogleMapsNavigationNotification() {
        val parsed = GoogleMapsNavigationMonitor.parseNotification(
            GoogleMapsNavigationMonitor.RawNotificationInput(
                packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                key = "gmaps_nav_1",
                category = Notification.CATEGORY_NAVIGATION,
                flags = Notification.FLAG_ONGOING_EVENT,
                title = "150 m",
                text = "Turn right onto Anna Salai",
                subText = "14 min (5.2 km) • 14:25 ETA",
                actionTitles = listOf("Exit navigation"),
                postTimeMs = 10_000L
            )
        )

        assertNotNull(parsed)
        assertTrue(parsed!!.isActive)
        assertFalse(parsed.isRerouting)
        assertFalse(parsed.isArrived)
        assertEquals("right", parsed.maneuverType)
        assertTrue(parsed.maneuverDetected)
        assertEquals(150.0, parsed.nextTurnDistanceMeters!!, 0.5)
        assertEquals("Anna Salai", parsed.roadName)
        assertEquals(5200.0, parsed.remainingDistanceMeters!!, 5.0)
        assertEquals("5.2 km", parsed.remainingDistanceText)
        assertEquals("14 min", parsed.remainingDurationText)
        assertEquals("14:25", parsed.etaText)
    }

    @Test
    fun parsesProgressStyleLiveUpdatesAndImperialUnits() {
        val parsed = GoogleMapsNavigationMonitor.parseNotification(
            GoogleMapsNavigationMonitor.RawNotificationInput(
                packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                key = "gmaps_live_2",
                channelId = "navigation_live_updates",
                flags = Notification.FLAG_ONGOING_EVENT,
                template = "android.app.Notification\$ProgressStyle",
                title = "500 ft · Slight left toward Oak Ave",
                text = "Oak Ave",
                subText = "1 hr 10 min (42.5 mi) • Arrives 6:15 PM",
                postTimeMs = 20_000L,
                hasProgress = true
            )
        )

        assertNotNull(parsed)
        assertTrue(parsed!!.isActive)
        assertEquals("slight_left", parsed.maneuverType)
        assertEquals(152.4, parsed.nextTurnDistanceMeters!!, 1.0)
        assertEquals("1 hr 10 min", parsed.remainingDurationText)
        assertEquals("42.5 mi", parsed.remainingDistanceText)
        assertEquals("6:15 PM", parsed.etaText)
    }

    @Test
    fun supportsMultilingualManeuverKeywordsAndMissingFieldsGracefully() {
        val tamil = GoogleMapsNavigationMonitor.parseNotification(
            GoogleMapsNavigationMonitor.RawNotificationInput(
                packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                category = Notification.CATEGORY_NAVIGATION,
                flags = Notification.FLAG_ONGOING_EVENT,
                title = "வலது திரும்பவும்",
                text = "Anna Salai",
                postTimeMs = 30_000L
            )
        )
        assertNotNull(tamil)
        assertEquals("right", tamil!!.maneuverType)
        assertNull(tamil.nextTurnDistanceMeters) // Not fabricated when absent

        val spanish = GoogleMapsNavigationMonitor.parseNotification(
            GoogleMapsNavigationMonitor.RawNotificationInput(
                packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                category = Notification.CATEGORY_NAVIGATION,
                flags = Notification.FLAG_ONGOING_EVENT,
                title = "300 m",
                text = "Gire a la izquierda hacia Calle Mayor",
                postTimeMs = 31_000L
            )
        )
        assertNotNull(spanish)
        assertEquals("left", spanish!!.maneuverType)
        assertEquals(300.0, spanish.nextTurnDistanceMeters!!, 0.5)
    }

    @Test
    fun handlesReroutingAndArrivalAndStaleInstructionClearing() {
        val rerouting = GoogleMapsNavigationMonitor.parseNotification(
            GoogleMapsNavigationMonitor.RawNotificationInput(
                packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                category = Notification.CATEGORY_NAVIGATION,
                flags = Notification.FLAG_ONGOING_EVENT,
                title = "Rerouting...",
                text = "Finding faster route",
                postTimeMs = 1_000L
            )
        )
        assertNotNull(rerouting)
        assertTrue(rerouting!!.isRerouting)
        assertNull(rerouting.nextTurnDistanceMeters)

        val arrived = GoogleMapsNavigationMonitor.parseNotification(
            GoogleMapsNavigationMonitor.RawNotificationInput(
                packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                category = Notification.CATEGORY_NAVIGATION,
                flags = Notification.FLAG_ONGOING_EVENT,
                title = "You have arrived",
                text = "Arrived at Marina Beach",
                postTimeMs = 2_000L
            )
        )
        assertNotNull(arrived)
        assertTrue(arrived!!.isArrived)
        assertEquals("arrive", arrived.maneuverType)
        assertEquals("Marina Beach", arrived.destinationName)

        // Close maneuver becomes stale after >25s without fresh notification update
        val closeTurn = GoogleMapsNavigationMonitor.parseNotification(
            GoogleMapsNavigationMonitor.RawNotificationInput(
                packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                category = Notification.CATEGORY_NAVIGATION,
                flags = Notification.FLAG_ONGOING_EVENT,
                title = "80 m",
                text = "Turn left onto Elm St",
                postTimeMs = 10_000L
            )
        )!!
        assertFalse(closeTurn.computeInstructionStale(25_000L))
        assertTrue(closeTurn.computeInstructionStale(40_000L))
        val staleMap = closeTurn.toMap(40_000L)
        assertEquals(true, staleMap["isInstructionStale"])
        assertNull(staleMap["nextTurnDistanceMeters"])
        assertEquals("straight", staleMap["maneuverType"])
    }

    @Test
    fun rejectsUnrelatedAppsAndNonNavigationGoogleMapsNotifications() {
        // SMS OTP / Banking / WhatsApp must NEVER be parsed
        assertNull(
            GoogleMapsNavigationMonitor.parseNotification(
                GoogleMapsNavigationMonitor.RawNotificationInput(
                    packageName = "com.whatsapp",
                    category = Notification.CATEGORY_NAVIGATION,
                    flags = Notification.FLAG_ONGOING_EVENT,
                    title = "150 m",
                    text = "Turn right! Also your OTP is 839201"
                )
            )
        )

        // Google Maps review / offline / promo alerts must NEVER start navigation
        assertNull(
            GoogleMapsNavigationMonitor.parseNotification(
                GoogleMapsNavigationMonitor.RawNotificationInput(
                    packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                    title = "How was Marina Beach?",
                    text = "Share your photos and review"
                )
            )
        )
        assertNull(
            GoogleMapsNavigationMonitor.parseNotification(
                GoogleMapsNavigationMonitor.RawNotificationInput(
                    packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                    flags = Notification.FLAG_ONGOING_EVENT,
                    channelId = "offline_maps",
                    title = "Downloading offline map",
                    text = "45% complete"
                )
            )
        )
    }

    @Test
    fun monitorLifecycleTracksStartStopAndPermissionRevocation() {
        val events = mutableListOf<GoogleMapsNavigationMonitor.GoogleMapsNavState>()
        GoogleMapsNavigationMonitor.onStateChanged = { events.add(it) }

        GoogleMapsNavigationMonitor.syncFromRawInputs(
            listOf(
                GoogleMapsNavigationMonitor.RawNotificationInput(
                    packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                    key = "nav_key",
                    category = Notification.CATEGORY_NAVIGATION,
                    flags = Notification.FLAG_ONGOING_EVENT,
                    title = "220 m",
                    text = "Turn right onto Mount Rd",
                    postTimeMs = 5_000L
                )
            ),
            nowMs = 5_000L
        )
        assertTrue(GoogleMapsNavigationMonitor.currentState.isActive)
        assertEquals("right", GoogleMapsNavigationMonitor.currentState.maneuverType)

        // Sync with empty active notifications -> Google Maps stopped
        GoogleMapsNavigationMonitor.syncFromRawInputs(emptyList(), nowMs = 8_000L)
        assertFalse(GoogleMapsNavigationMonitor.currentState.isActive)

        // Permission revoked clears active navigation immediately
        GoogleMapsNavigationMonitor.syncFromRawInputs(
            listOf(
                GoogleMapsNavigationMonitor.RawNotificationInput(
                    packageName = GoogleMapsNavigationMonitor.MAPS_PACKAGE,
                    key = "nav_key",
                    category = Notification.CATEGORY_NAVIGATION,
                    flags = Notification.FLAG_ONGOING_EVENT,
                    title = "100 m",
                    text = "Turn left",
                    postTimeMs = 9_000L
                )
            ),
            nowMs = 9_000L
        )
        assertTrue(GoogleMapsNavigationMonitor.currentState.isActive)
        GoogleMapsNavigationMonitor.onListenerDisconnected()
        assertFalse(GoogleMapsNavigationMonitor.currentState.isActive)
        assertTrue(events.size >= 4)
    }

    @Test
    fun parsesGoogleMapsShareLinksCoordinatesAndRejectsUnsafeLinks() {
        val geo = GoogleMapsShareParser.parseShareInput(
            sharedText = null,
            uriString = "geo:13.0500,80.2824?q=13.0500,80.2824(Marina+Beach)"
        )
        assertEquals(GoogleMapsShareParser.ResolutionStatus.RESOLVED_COORDINATES, geo.status)
        assertEquals(13.05, geo.latitude!!, 0.001)
        assertEquals(80.2824, geo.longitude!!, 0.001)

        val placePin = GoogleMapsShareParser.parseShareInput(
            sharedText = "Central Station\nhttps://www.google.com/maps/place/Central+Station/@13.0810,80.2740,17z/data=!3m1!4b1!3d13.0825!4d80.2755"
        )
        assertEquals(GoogleMapsShareParser.ResolutionStatus.RESOLVED_COORDINATES, placePin.status)
        assertEquals(13.0825, placePin.latitude!!, 0.0001)
        assertEquals(80.2755, placePin.longitude!!, 0.0001)
        assertEquals("Central Station", placePin.placeName)

        // Short URL without coordinates falls back safely to query_only confirmation
        val shortOnly = GoogleMapsShareParser.parseShareInput(
            sharedText = "Marina Beach\nhttps://maps.app.goo.gl/AbCdEf12345"
        )
        assertEquals(GoogleMapsShareParser.ResolutionStatus.QUERY_ONLY, shortOnly.status)
        assertEquals("Marina Beach", shortOnly.queryText)
        assertNull(shortOnly.latitude)

        // Non-Google links rejected safely
        val unsafe = GoogleMapsShareParser.parseShareInput(
            sharedText = "https://untrusted.example.com/maps?q=13.0,80.0"
        )
        assertEquals(GoogleMapsShareParser.ResolutionStatus.UNSUPPORTED, unsafe.status)
    }

    @Test
    fun nativeOverpassParserAndRouteFreeMiniMapRendererWorkCleanly() {
        val rawOverpass = """
            {
              "elements": [
                {
                  "type": "way",
                  "tags": {"highway": "primary", "name": "Anna Salai"},
                  "geometry": [{"lat": 13.0820, "lon": 80.2707}, {"lat": 13.0840, "lon": 80.2707}]
                },
                {
                  "type": "way",
                  "tags": {"building": "yes"},
                  "geometry": [{"lat": 13.0825, "lon": 80.2710}, {"lat": 13.0826, "lon": 80.2712}, {"lat": 13.0824, "lon": 80.2712}]
                }
              ]
            }
        """.trimIndent()
        val parsedRoads = OsmRoadContextFetcher.parseOverpassJson(rawOverpass)
        assertEquals(1, parsedRoads.size)
        assertEquals(3, parsedRoads.first().roadPriority)

        // Google Maps Companion frame with real OSM surrounding roads and empty activeRoute
        val routeFreeBuf = MiniMapRenderer.render(
            RenderInput(
                centerLat = 13.0827,
                centerLon = 80.2707,
                headingDeg = 0.0,
                metersPerPixel = 2.5,
                activeRoute = emptyList(),
                matchedSegmentIndex = 0,
                surroundingRoads = parsedRoads,
                upcomingManeuverType = "right",
                nextTurnDistanceMeters = 140.0,
                speedKmh = 40f,
                batteryPercent = 85,
                isCharging = false,
                isBleConnected = true,
                gpsQuality = GpsQuality.GOOD,
                isOffRoute = false,
                isArrived = false,
                mapDataUnavailable = false
            )
        )
        assertEquals(1024, routeFreeBuf.size)
        // Lower-center vehicle marker is drawn cleanly without fake 3px route below it
        assertTrue(MiniMapRenderer.getPixel(routeFreeBuf, 64, 43))

        // Map offline fallback renders safely when no roads and mapDataUnavailable = true
        val offlineBuf = MiniMapRenderer.render(
            RenderInput(
                centerLat = 0.0,
                centerLon = 0.0,
                headingDeg = 0.0,
                metersPerPixel = 3.5,
                activeRoute = emptyList(),
                matchedSegmentIndex = 0,
                surroundingRoads = emptyList(),
                upcomingManeuverType = "left",
                nextTurnDistanceMeters = 90.0,
                speedKmh = null,
                batteryPercent = 70,
                isCharging = true,
                isBleConnected = true,
                gpsQuality = GpsQuality.LOST,
                isOffRoute = false,
                isArrived = false,
                mapDataUnavailable = true
            )
        )
        assertEquals(1024, offlineBuf.size)
        assertTrue(MiniMapRenderer.getPixel(offlineBuf, 10, 10))
    }
}
