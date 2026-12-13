package com.aicompanion.app.ai_companion.navigation

import android.app.Notification
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.notification.StatusBarNotification
import com.aicompanion.app.ai_companion.companion.CompanionNotificationListener
import com.aicompanion.app.ai_companion.companion.MediaSessionMonitor
import java.util.Locale
import kotlin.math.abs

/**
 * Modular monitor and parser for active navigation notifications from
 * standalone Google Maps (`com.google.android.apps.maps`).
 *
 * Privacy guarantee:
 * - Ignores every package except `com.google.android.apps.maps`.
 * - Ignores non-navigation Maps notifications (reviews, photos, timeline, offline maps).
 * - Uses only public Android Notification/Bundle APIs (no AccessibilityService or hidden APIs).
 * - Never fabricates missing turn distances, maneuvers, or routes.
 */
object GoogleMapsNavigationMonitor {

    const val MAPS_PACKAGE = "com.google.android.apps.maps"
    private const val WATCHDOG_INTERVAL_MS = 4_000L
    private const val SHORT_MANEUVER_STALE_MS = 25_000L
    private const val GENERAL_NAV_STALE_MS = 180_000L

    data class RawNotificationInput(
        val packageName: String,
        val key: String? = null,
        val category: String? = null,
        val channelId: String? = null,
        val flags: Int = 0,
        val template: String? = null,
        val title: String? = null,
        val titleBig: String? = null,
        val text: String? = null,
        val bigText: String? = null,
        val subText: String? = null,
        val summaryText: String? = null,
        val infoText: String? = null,
        val textLines: List<String> = emptyList(),
        val actionTitles: List<String> = emptyList(),
        val postTimeMs: Long = System.currentTimeMillis(),
        val hasProgress: Boolean = false
    )

    data class GoogleMapsNavState(
        val isActive: Boolean = false,
        val isRerouting: Boolean = false,
        val isArrived: Boolean = false,
        val isInstructionStale: Boolean = false,
        val maneuverType: String = "straight",
        val maneuverDetected: Boolean = false,
        val instruction: String = "",
        val roadName: String = "",
        val destinationName: String? = null,
        val nextTurnDistanceMeters: Double? = null,
        val remainingDistanceMeters: Double? = null,
        val remainingDistanceText: String? = null,
        val remainingDurationSeconds: Double? = null,
        val remainingDurationText: String? = null,
        val etaText: String? = null,
        val lastUpdateMs: Long = 0L,
        val notificationKey: String? = null
    ) {
        fun toMap(nowMs: Long = System.currentTimeMillis()): Map<String, Any?> {
            val stale = isInstructionStale || computeInstructionStale(nowMs)
            return mapOf(
                "isActive" to isActive,
                "isRerouting" to isRerouting,
                "isArrived" to isArrived,
                "isInstructionStale" to stale,
                "maneuverType" to if (stale) "straight" else maneuverType,
                "maneuverDetected" to (maneuverDetected && !stale),
                "instruction" to if (stale) "Waiting for updated Google Maps instruction" else instruction,
                "roadName" to roadName,
                "destinationName" to destinationName,
                "nextTurnDistanceMeters" to if (stale) null else nextTurnDistanceMeters,
                "remainingDistanceMeters" to remainingDistanceMeters,
                "remainingDistanceText" to remainingDistanceText,
                "remainingDurationSeconds" to remainingDurationSeconds,
                "remainingDurationText" to remainingDurationText,
                "etaText" to etaText,
                "lastUpdateMs" to lastUpdateMs,
                "lastUpdateAgeMs" to if (lastUpdateMs > 0L) (nowMs - lastUpdateMs).coerceAtLeast(0L) else null
            )
        }

        fun computeInstructionStale(nowMs: Long): Boolean {
            if (!isActive || lastUpdateMs <= 0L) return false
            val age = nowMs - lastUpdateMs
            if (age > GENERAL_NAV_STALE_MS) return true
            val d = nextTurnDistanceMeters
            // A very close turn (<250m) that hasn't refreshed in >25s may be outdated
            if (d != null && d < 250.0 && age > SHORT_MANEUVER_STALE_MS) return true
            return false
        }

        companion object {
            val INACTIVE = GoogleMapsNavState(isActive = false)
        }
    }

    private data class TripSummary(
        val remainingDurationText: String? = null,
        val remainingDurationSeconds: Double? = null,
        val remainingDistanceText: String? = null,
        val remainingDistanceMeters: Double? = null,
        val etaText: String? = null
    )

    private val mainHandler: Handler? by lazy {
        try {
            Looper.getMainLooper()?.let { Handler(it) }
        } catch (_: Throwable) {
            null
        }
    }

    @Volatile
    var currentState: GoogleMapsNavState = GoogleMapsNavState.INACTIVE
        private set

    var onStateChanged: ((GoogleMapsNavState) -> Unit)? = null

    private var activeSbnSnapshotProvider: (() -> List<RawNotificationInput>)? = null
    private var appContext: Context? = null

    private val watchdogRunnable = object : Runnable {
        override fun run() {
            if (!currentState.isActive) return
            val ctx = appContext
            if (ctx != null && !MediaSessionMonitor.isNotificationAccessGranted(ctx)) {
                clearState()
                return
            }
            val activeInputs = activeSbnSnapshotProvider?.invoke()
            if (activeInputs != null) {
                syncFromRawInputs(activeInputs, System.currentTimeMillis())
            }
            if (currentState.isActive) {
                mainHandler?.postDelayed(this, WATCHDOG_INTERVAL_MS)
            }
        }
    }

    fun attachContext(
        context: Context,
        activeMapsProvider: () -> List<StatusBarNotification>
    ) {
        appContext = context.applicationContext
        activeSbnSnapshotProvider = {
            try {
                activeMapsProvider()
                    .filter { it.packageName == MAPS_PACKAGE }
                    .map { toRawInput(it) }
            } catch (_: SecurityException) {
                emptyList()
            } catch (_: Exception) {
                emptyList()
            }
        }
    }

    fun onNotificationPosted(
        sbn: StatusBarNotification?,
        nowMs: Long = System.currentTimeMillis()
    ) {
        if (sbn == null || sbn.packageName != MAPS_PACKAGE) return
        val raw = toRawInput(sbn)
        val parsed = parseNotification(raw) ?: return
        val normalized = parsed.copy(
            lastUpdateMs = if (parsed.lastUpdateMs > 0L) parsed.lastUpdateMs else nowMs
        )
        updateState(normalized)
    }

    fun onNotificationRemoved(
        sbn: StatusBarNotification?,
        remainingActiveMaps: List<StatusBarNotification>,
        nowMs: Long = System.currentTimeMillis()
    ) {
        if (sbn == null || sbn.packageName != MAPS_PACKAGE) return
        if (!currentState.isActive) return

        // Only dismiss navigation if no active Google Maps navigation notification remains
        val activeReplacement = remainingActiveMaps
            .asSequence()
            .filter { it.packageName == MAPS_PACKAGE && it.key != sbn.key }
            .mapNotNull { parseNotification(toRawInput(it)) }
            .firstOrNull()

        if (activeReplacement != null) {
            updateState(
                activeReplacement.copy(
                    lastUpdateMs = if (activeReplacement.lastUpdateMs > 0L) activeReplacement.lastUpdateMs else nowMs
                )
            )
        } else if (currentState.notificationKey == null || currentState.notificationKey == sbn.key) {
            clearState()
        }
    }

    fun syncActiveNotifications(
        notifications: List<StatusBarNotification>,
        nowMs: Long = System.currentTimeMillis()
    ) {
        val raws = notifications
            .filter { it.packageName == MAPS_PACKAGE }
            .map { toRawInput(it) }
        syncFromRawInputs(raws, nowMs)
    }

    fun syncFromRawInputs(
        inputs: List<RawNotificationInput>,
        nowMs: Long = System.currentTimeMillis()
    ) {
        val activeParsed = inputs
            .asSequence()
            .filter { it.packageName == MAPS_PACKAGE }
            .mapNotNull { parseNotification(it) }
            .firstOrNull()
        if (activeParsed != null) {
            val stale = activeParsed.computeInstructionStale(nowMs)
            updateState(activeParsed.copy(isInstructionStale = stale))
        } else if (currentState.isActive) {
            clearState()
        }
    }

    fun onListenerDisconnected() {
        clearState()
    }

    fun clearState() {
        mainHandler?.removeCallbacks(watchdogRunnable)
        if (currentState.isActive) {
            currentState = GoogleMapsNavState.INACTIVE
            onStateChanged?.invoke(currentState)
        }
    }

    private fun updateState(next: GoogleMapsNavState) {
        val wasActive = currentState.isActive
        currentState = next
        if (next.isActive && !wasActive) {
            mainHandler?.removeCallbacks(watchdogRunnable)
            mainHandler?.postDelayed(watchdogRunnable, WATCHDOG_INTERVAL_MS)
        } else if (!next.isActive) {
            mainHandler?.removeCallbacks(watchdogRunnable)
        }
        onStateChanged?.invoke(next)
    }

    fun toRawInput(sbn: StatusBarNotification): RawNotificationInput {
        val n = sbn.notification
        val extras: Bundle = n.extras ?: Bundle.EMPTY
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
        val titleBig = extras.getCharSequence(Notification.EXTRA_TITLE_BIG)?.toString()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
        val subText = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()
        val summaryText = extras.getCharSequence(Notification.EXTRA_SUMMARY_TEXT)?.toString()
        val infoText = extras.getCharSequence(Notification.EXTRA_INFO_TEXT)?.toString()
        val template = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            extras.getString(Notification.EXTRA_TEMPLATE)
        } else null
        val textLines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            ?.mapNotNull { it?.toString()?.trim()?.takeIf { s -> s.isNotEmpty() } }
            ?: emptyList()
        val actionTitles = n.actions
            ?.mapNotNull { it?.title?.toString()?.trim()?.takeIf { s -> s.isNotEmpty() } }
            ?: emptyList()
        val channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) n.channelId else null
        val hasProgress = extras.containsKey(Notification.EXTRA_PROGRESS_MAX) &&
            extras.getInt(Notification.EXTRA_PROGRESS_MAX, 0) > 0

        return RawNotificationInput(
            packageName = sbn.packageName,
            key = sbn.key,
            category = n.category,
            channelId = channel,
            flags = n.flags,
            template = template,
            title = title,
            titleBig = titleBig,
            text = text,
            bigText = bigText,
            subText = subText,
            summaryText = summaryText,
            infoText = infoText,
            textLines = textLines,
            actionTitles = actionTitles,
            postTimeMs = sbn.postTime,
            hasProgress = hasProgress
        )
    }

    /**
     * Pure Kotlin notification parser for unit tests and live [StatusBarNotification] inspection.
     * Returns null when [input] is not from Google Maps or is not an active navigation session.
     */
    fun parseNotification(input: RawNotificationInput): GoogleMapsNavState? {
        if (input.packageName != MAPS_PACKAGE) return null

        val combinedForFilter = listOfNotNull(
            input.title,
            input.titleBig,
            input.text,
            input.bigText,
            input.subText,
            input.summaryText,
            input.infoText
        ).plus(input.textLines).joinToString(" ").trim()

        if (combinedForFilter.isEmpty() && input.actionTitles.isEmpty()) return null

        val lowerAll = combinedForFilter.lowercase(Locale.ROOT)
        val channelLower = input.channelId?.lowercase(Locale.ROOT) ?: ""

        // Explicitly reject non-navigation Google Maps notifications
        if (EXCLUDED_CHANNEL_HINTS.any { channelLower.contains(it) }) return null
        if (EXCLUDED_CONTENT_HINTS.any { lowerAll.contains(it) }) return null

        val isOngoing = (input.flags and Notification.FLAG_ONGOING_EVENT) != 0
        val isNavCategory = input.category == Notification.CATEGORY_NAVIGATION
        val hasNavChannel = NAV_CHANNEL_HINTS.any { channelLower.contains(it) }
        val hasExitAction = input.actionTitles.any { act ->
            val a = act.lowercase(Locale.ROOT)
            EXIT_ACTION_KEYWORDS.any { a.contains(it) }
        }
        val isProgressLiveUpdate =
            input.template?.contains("ProgressStyle", ignoreCase = true) == true && isOngoing
        val hasTurnSignal = detectManeuverToken(lowerAll) != null || extractStepDistanceMeters(lowerAll) != null
        val hasTripSummarySignal = extractTripSummary(listOfNotNull(input.subText, input.summaryText, input.infoText))
            .let { it.remainingDurationText != null || it.remainingDistanceText != null || it.etaText != null }

        val qualifiesAsNav = isNavCategory ||
            hasExitAction ||
            hasNavChannel ||
            isProgressLiveUpdate ||
            (isOngoing && (hasTurnSignal || hasTripSummarySignal))

        if (!qualifiesAsNav) return null

        val primaryTitle = (input.titleBig ?: input.title)?.trim().orEmpty()
        val secondaryText = (input.bigText ?: input.text)?.trim().orEmpty()
        val summaryCandidates = listOfNotNull(
            input.subText?.trim(),
            input.summaryText?.trim(),
            input.infoText?.trim()
        ).filter { it.isNotEmpty() }

        val summary = extractTripSummary(
            summaryCandidates + listOfNotNull(secondaryText.takeIf { looksLikeTripSummary(it) }) + input.textLines
        )

        val rerouting = isReroutingText(lowerAll)
        val arrived = !rerouting && isArrivalText(lowerAll)

        // Extract turn distance strictly from turn/instruction lines (never from total remaining trip summary)
        val turnDistance = when {
            arrived -> 0.0
            rerouting -> null
            else -> extractStepDistanceFromOrderedCandidates(
                listOf(primaryTitle, secondaryText) + input.textLines
            )
        }

        val maneuverCandidateTexts = listOf(primaryTitle, secondaryText) + input.textLines
        val detectedManeuver = when {
            arrived -> "arrive"
            rerouting -> "straight"
            else -> maneuverCandidateTexts
                .asSequence()
                .mapNotNull { detectManeuverToken(it.lowercase(Locale.ROOT)) }
                .firstOrNull()
        }

        val instruction = buildCleanInstruction(
            primaryTitle = primaryTitle,
            secondaryText = secondaryText,
            textLines = input.textLines,
            rerouting = rerouting,
            arrived = arrived
        )
        val roadName = extractRoadName(primaryTitle, secondaryText, input.textLines)
        val destName = extractExplicitDestination(
            listOf(primaryTitle, secondaryText) + summaryCandidates + input.textLines,
            arrived = arrived
        )

        return GoogleMapsNavState(
            isActive = true,
            isRerouting = rerouting,
            isArrived = arrived,
            isInstructionStale = false,
            maneuverType = detectedManeuver ?: "straight",
            maneuverDetected = detectedManeuver != null,
            instruction = instruction,
            roadName = roadName,
            destinationName = destName,
            nextTurnDistanceMeters = turnDistance,
            remainingDistanceMeters = summary.remainingDistanceMeters,
            remainingDistanceText = summary.remainingDistanceText,
            remainingDurationSeconds = summary.remainingDurationSeconds,
            remainingDurationText = summary.remainingDurationText,
            etaText = summary.etaText,
            lastUpdateMs = input.postTimeMs,
            notificationKey = input.key
        )
    }

    private fun extractStepDistanceFromOrderedCandidates(candidates: List<String>): Double? {
        for (raw in candidates) {
            if (raw.isBlank()) continue
            if (looksLikeTripSummary(raw)) continue
            // Split paired segments (e.g., "150 m · Turn right onto Main St")
            val segments = raw.split("·", "|", "\n", " - ", " – ")
            for (seg in segments) {
                val trimmed = seg.trim()
                if (trimmed.isEmpty() || looksLikeTripSummary(trimmed)) continue
                val d = extractStepDistanceMeters(trimmed)
                if (d != null) return d
            }
            val whole = extractStepDistanceMeters(raw)
            if (whole != null) return whole
        }
        return null
    }

    internal fun extractStepDistanceMeters(raw: String): Double? {
        val m = STEP_DISTANCE_REGEX.find(raw.replace('\u00A0', ' ')) ?: return null
        val valueStr = m.groupValues[1].replace(',', '.')
        val unit = m.groupValues[2].lowercase(Locale.ROOT)
        val value = valueStr.toDoubleOrNull() ?: return null
        if (!value.isFinite() || value < 0.0) return null
        val meters = unitToMeters(value, unit) ?: return null
        // Guard against obviously non-navigation absurd numbers
        return if (meters <= 2_500_000.0) meters else null
    }

    private fun unitToMeters(value: Double, unitLower: String): Double? {
        return when {
            unitLower == "m" || unitLower == "மீ" || unitLower == "मी" -> value
            unitLower == "km" || unitLower == "கி.மீ" || unitLower == "கிமீ" || unitLower == "किमी" -> value * 1000.0
            unitLower == "ft" -> value * 0.3048
            unitLower == "yd" -> value * 0.9144
            unitLower == "mi" -> value * 1609.344
            else -> null
        }
    }

    private fun extractTripSummary(candidates: List<String>): TripSummary {
        var durText: String? = null
        var durSec: Double? = null
        var distText: String? = null
        var distMeters: Double? = null
        var etaText: String? = null

        for (raw in candidates) {
            val cleaned = raw.replace('\u00A0', ' ').trim()
            if (cleaned.isEmpty()) continue

            if (durText == null) {
                val dm = DURATION_REGEX.find(cleaned)
                if (dm != null) {
                    durText = dm.value.trim()
                    val hr = dm.groupValues.getOrNull(1)?.toDoubleOrNull() ?: 0.0
                    val min = dm.groupValues.getOrNull(2)?.toDoubleOrNull()
                        ?: dm.groupValues.getOrNull(3)?.toDoubleOrNull()
                        ?: 0.0
                    durSec = (hr * 3600.0) + (min * 60.0)
                }
            }
            if (distText == null) {
                val distM = SUMMARY_DISTANCE_REGEX.find(cleaned)
                if (distM != null && looksLikeTripSummary(cleaned)) {
                    distText = distM.value.trim()
                    val num = distM.groupValues[1].replace(',', '.').toDoubleOrNull()
                    val unit = distM.groupValues[2].lowercase(Locale.ROOT)
                    if (num != null) distMeters = unitToMeters(num, unit)
                }
            }
            if (etaText == null) {
                val etaM = ETA_REGEX.find(cleaned)
                if (etaM != null) {
                    etaText = etaM.groupValues[1].trim()
                }
            }
        }
        return TripSummary(durText, durSec, distText, distMeters, etaText)
    }

    private fun looksLikeTripSummary(text: String): Boolean {
        val lower = text.lowercase(Locale.ROOT)
        return DURATION_REGEX.containsMatchIn(text) ||
            lower.contains("eta") ||
            lower.contains("arrives") ||
            lower.contains("arrive at")
    }

    private fun isReroutingText(lower: String): Boolean {
        return REROUTING_KEYWORDS.any { lower.contains(it) }
    }

    private fun isArrivalText(lower: String): Boolean {
        return ARRIVAL_KEYWORDS.any { lower.contains(it) }
    }

    internal fun detectManeuverToken(lower: String): String? {
        return when {
            ARRIVAL_KEYWORDS.any { lower.contains(it) } -> "arrive"
            UTURN_KEYWORDS.any { lower.contains(it) } -> "uturn"
            ROUNDABOUT_KEYWORDS.any { lower.contains(it) } -> "roundabout"
            EXIT_KEYWORDS.any { lower.contains(it) } -> "exit"
            SHARP_LEFT_KEYWORDS.any { lower.contains(it) } -> "sharp_left"
            SHARP_RIGHT_KEYWORDS.any { lower.contains(it) } -> "sharp_right"
            SLIGHT_LEFT_KEYWORDS.any { lower.contains(it) } -> "slight_left"
            SLIGHT_RIGHT_KEYWORDS.any { lower.contains(it) } -> "slight_right"
            LEFT_KEYWORDS.any { lower.contains(it) } -> "left"
            RIGHT_KEYWORDS.any { lower.contains(it) } -> "right"
            MERGE_KEYWORDS.any { lower.contains(it) } -> "merge"
            FORK_KEYWORDS.any { lower.contains(it) } -> "fork"
            STRAIGHT_KEYWORDS.any { lower.contains(it) } -> "straight"
            else -> null
        }
    }

    private fun buildCleanInstruction(
        primaryTitle: String,
        secondaryText: String,
        textLines: List<String>,
        rerouting: Boolean,
        arrived: Boolean
    ): String {
        if (rerouting) return "Rerouting in Google Maps..."
        if (arrived && primaryTitle.isBlank() && secondaryText.isBlank()) {
            return "You have arrived"
        }

        // Remove raw trip summary strings if paired alongside actual maneuver instructions
        val primaryClean = primaryTitle.takeIf { it.isNotEmpty() && !looksLikeTripSummary(it) }
        val secondaryClean = secondaryText.takeIf { it.isNotEmpty() && !looksLikeTripSummary(it) }

        val parts = mutableListOf<String>()
        if (primaryClean != null) parts.add(primaryClean)
        if (secondaryClean != null &&
            !secondaryClean.equals(primaryClean, ignoreCase = true) &&
            !(primaryClean != null && primaryClean.contains(secondaryClean, ignoreCase = true))
        ) {
            if (primaryClean != null && secondaryClean.contains(primaryClean, ignoreCase = true)) {
                parts.clear()
            }
            parts.add(secondaryClean)
        }
        if (parts.isEmpty()) {
            val lineFallback = textLines.firstOrNull { !looksLikeTripSummary(it) }
            if (lineFallback != null) return lineFallback
            return secondaryText.ifEmpty { primaryTitle }.ifEmpty { "Google Maps Navigation" }
        }
        // If parts[0] is strictly a distance ("200 m") and parts[1] has the instruction, join cleanly
        return if (parts.size >= 2) "${parts[0]} • ${parts[1]}" else parts[0]
    }

    private fun extractRoadName(
        primaryTitle: String,
        secondaryText: String,
        textLines: List<String>
    ): String {
        val candidates = listOf(secondaryText, primaryTitle) + textLines
        for (c in candidates) {
            if (c.isBlank() || looksLikeTripSummary(c)) continue
            val m = ROAD_AFTER_PREPOSITION_REGEX.find(c)
            if (m != null) {
                val name = m.groupValues[1].trim().trimEnd('.', ',')
                if (name.length >= 2 && !STEP_DISTANCE_REGEX.matches(name)) return name
            }
            // If secondaryText itself looks like a bare street name (no turn verb, no distance)
            val lower = c.lowercase(Locale.ROOT)
            if (c == secondaryText &&
                detectManeuverToken(lower) == null &&
                extractStepDistanceMeters(c) == null &&
                c.length in 3..64
            ) {
                return c
            }
        }
        return ""
    }

    private fun extractExplicitDestination(candidates: List<String>, arrived: Boolean): String? {
        for (c in candidates) {
            if (c.isBlank()) continue
            val destMatch = DESTINATION_PREFIX_REGEX.find(c)
            if (destMatch != null) {
                val dest = destMatch.groupValues[1].trim().trimEnd('.', ',')
                if (dest.length >= 2) return dest
            }
            if (arrived) {
                val arrMatch = ARRIVED_AT_REGEX.find(c)
                if (arrMatch != null) {
                    val dest = arrMatch.groupValues[1].trim().trimEnd('.', ',')
                    if (dest.length >= 2) return dest
                }
            }
        }
        return null
    }

    private val EXCLUDED_CHANNEL_HINTS = listOf(
        "promo", "marketing", "recommendations", "local_guides", "timeline", "offline_map", "upload", "location_sharing"
    )
    private val EXCLUDED_CONTENT_HINTS = listOf(
        "how was ", "rate your visit", "share your photos", "add a review", "timeline",
        "offline map", "downloading offline", "location sharing", "manage your location"
    )
    private val NAV_CHANNEL_HINTS = listOf("navigation", "nav_", "turn_by_turn", "live_update")
    private val EXIT_ACTION_KEYWORDS = listOf(
        "exit navigation", "stop navigation", "end navigation", "exit route",
        "arrêter", "beenden", "detener", "நிறுத்து", "बंद"
    )
    private val REROUTING_KEYWORDS = listOf(
        "rerouting", "re-routing", "recalculating", "finding faster route", "finding alternate",
        "neu berechnen", "recalcul", "recalculando", "வழி மாற்றம்", "पुनर्गणना"
    )
    private val ARRIVAL_KEYWORDS = listOf(
        "you have arrived", "arrived at", "destination is on", "destination will be",
        "angekommen", "vous êtes arrivé", "has llegado", "வந்துவிட்டீர்கள்", "पहुँच गए"
    )
    private val UTURN_KEYWORDS = listOf("u-turn", "uturn", "make a u", "turn around", "bitte wenden", "demi-tour", "giro en u", "யு-டர்ன்")
    private val ROUNDABOUT_KEYWORDS = listOf("roundabout", "rotary", "traffic circle", "rond-point", "kreisel", "rotonda", "ரவுண்டானா")
    private val EXIT_KEYWORDS = listOf("take exit", "exit onto", "off-ramp", "off ramp", "exit ramp", "ausfahrt", "sortie", "salida")
    private val SHARP_LEFT_KEYWORDS = listOf("sharp left", "hard left", "scharf links")
    private val SHARP_RIGHT_KEYWORDS = listOf("sharp right", "hard right", "scharf rechts")
    private val SLIGHT_LEFT_KEYWORDS = listOf("slight left", "bear left", "keep left", "veer left", "leicht links", "serrer à gauche")
    private val SLIGHT_RIGHT_KEYWORDS = listOf("slight right", "bear right", "keep right", "veer right", "leicht rechts", "serrer à droite")
    private val LEFT_KEYWORDS = listOf("turn left", "left onto", "left toward", "left on ", "turn_left", "links abbiegen", "à gauche", "a la izquierda", "இடது", "बाएं")
    private val RIGHT_KEYWORDS = listOf("turn right", "right onto", "right toward", "right on ", "turn_right", "rechts abbiegen", "à droite", "a la derecha", "வலது", "दाएं")
    private val MERGE_KEYWORDS = listOf("merge onto", "merge into", "merge left", "merge right", "einfädeln", "rejoindre")
    private val FORK_KEYWORDS = listOf("at the fork", "take the fork", "fork left", "fork right")
    private val STRAIGHT_KEYWORDS = listOf(
        "continue", "head ", "go straight", "proceed", "stay straight", "follow ", "toward",
        "geradeaus", "continuer", "siga recto", "நேராக", "सीधे"
    )

    private val STEP_DISTANCE_REGEX = Regex(
        """(?:\bin\s+)?(\d+(?:[.,]\d+)?)\s*(km|m|ft|mi|yd|மீ|கி\.மீ|கிமீ|मी|किमी)(?:\b|(?=\s|$|[·•\-]))""",
        RegexOption.IGNORE_CASE
    )
    private val SUMMARY_DISTANCE_REGEX = Regex(
        """(\d+(?:[.,]\d+)?)\s*(km|m|ft|mi|yd|மீ|கி\.மீ|கிமீ|मी|किमी)(?:\b|(?=\s|\)|$|[·•]))""",
        RegexOption.IGNORE_CASE
    )
    private val DURATION_REGEX = Regex(
        """(?:(\d+)\s*(?:hours?|hrs?|h|மணி|घं)\b\s*(?:(\d+)\s*(?:minutes?|mins?|m|நிமி|मि)\b)?|(\d+)\s*(?:minutes?|mins?|நிமி|मि)\b)""",
        RegexOption.IGNORE_CASE
    )
    private val ETA_REGEX = Regex(
        """(?:eta\s*[:\-]?\s*|arrives?\s*)?(\d{1,2}:\d{2}(?:\s*[AP]M)?)(?:\s*eta)?""",
        RegexOption.IGNORE_CASE
    )
    private val ROAD_AFTER_PREPOSITION_REGEX = Regex(
        """\b(?:onto|on|via|along)\s+([^·•|\n(]{2,48})""",
        RegexOption.IGNORE_CASE
    )
    private val DESTINATION_PREFIX_REGEX = Regex(
        """(?:destination\s*[:\-]\s*|navigation\s+to\s+)([^·•|\n(]{2,48})""",
        RegexOption.IGNORE_CASE
    )
    private val ARRIVED_AT_REGEX = Regex(
        """(?:arrived\s+at\s+)([^·•|\n(]{2,48})""",
        RegexOption.IGNORE_CASE
    )
}
