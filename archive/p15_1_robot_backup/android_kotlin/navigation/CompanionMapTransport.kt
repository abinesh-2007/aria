package com.aicompanion.app.ai_companion.navigation

import com.aicompanion.app.ai_companion.companion.CompanionBleManager

interface BleMapLink {
    fun isConnected(): Boolean
    fun isFirmwareMapSupported(): Boolean
    fun getNegotiatedMtu(): Int
    fun getNegotiatedMaxPayload(): Int
    fun isMapFrameInFlight(): Boolean
    fun enqueueMapPackets(
        kind: CompanionBleManager.MessageKind,
        packets: List<ByteArray>,
        onComplete: ((Boolean) -> Unit)? = null
    ): Boolean
}

enum class FirmwareCompatibilityStatus {
    UNKNOWN,
    COMPATIBLE,
    OUTDATED_FIRMWARE,
    DISCONNECTED
}

data class MapTransportSnapshot(
    val compatibility: FirmwareCompatibilityStatus,
    val firmwareProtocolVersion: Int?,
    val negotiatedMtu: Int,
    val maxAttPayload: Int,
    val lastFrameId: Int,
    val lastAckFrameId: Int,
    val lastAckStatus: Int?,
    val lastAckTimestampMs: Long,
    val lastSentTimestampMs: Long,
    val lastTransferDurationMs: Long,
    val measuredFps: Double,
    val framesSent: Int,
    val framesAcked: Int,
    val framesRejected: Int,
    val framesSkipped: Int,
    val transmissionStatus: String,
    val displayWidth: Int = 128,
    val displayHeight: Int = 64,
    val displayType: String = "ssd1306",
    val isColor565: Boolean = false,
    val supportsVectorNavV3: Boolean = false,
    val expressionCount: Int = 16,
    val themeCount: Int = 1,
    val conceptCount: Int = 1,
    val sequenceCount: Int = 0,
    val firmwareVersion: String = "2.0.0",
    val micPinReserved: Boolean = false,
    val spkPinReserved: Boolean = false,
    val micReady: Boolean = false,
    val spkReady: Boolean = false
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "compatibility" to compatibility.name.lowercase(),
        "firmwareProtocolVersion" to firmwareProtocolVersion,
        "negotiatedMtu" to negotiatedMtu,
        "maxAttPayload" to maxAttPayload,
        "lastFrameId" to lastFrameId,
        "lastAckFrameId" to lastAckFrameId,
        "lastAckStatus" to lastAckStatus,
        "lastAckTimestampMs" to lastAckTimestampMs,
        "lastSentTimestampMs" to lastSentTimestampMs,
        "lastTransferDurationMs" to lastTransferDurationMs,
        "measuredFps" to measuredFps,
        "framesSent" to framesSent,
        "framesAcked" to framesAcked,
        "framesRejected" to framesRejected,
        "framesSkipped" to framesSkipped,
        "transmissionStatus" to transmissionStatus,
        "displayWidth" to displayWidth,
        "displayHeight" to displayHeight,
        "displayType" to displayType,
        "isColor565" to isColor565,
        "supportsVectorNavV3" to supportsVectorNavV3,
        "expressionCount" to expressionCount,
        "themeCount" to themeCount,
        "conceptCount" to conceptCount,
        "sequenceCount" to sequenceCount,
        "firmwareVersion" to firmwareVersion,
        "micPinReserved" to micPinReserved,
        "spkPinReserved" to spkPinReserved,
        "micReady" to micReady,
        "spkReady" to spkReady
    )
}

/**
 * Manages versioned MiniMap BLE frame transmission, capability negotiation,
 * duplicate frame suppression, latest-frame backpressure scheduling, and ACK tracking
 * over the single shared BLE connection.
 */
class CompanionMapTransport(
    private val link: BleMapLink,
    private val timeProvider: () -> Long = { System.currentTimeMillis() }
) {
    var onStatusUpdated: ((MapTransportSnapshot) -> Unit)? = null

    private var compatibility: FirmwareCompatibilityStatus = FirmwareCompatibilityStatus.DISCONNECTED
    private var firmwareProtocolVersion: Int? = null
    private var frameCounter: Int = 0
    private var lastFrameId: Int = 0
    private var lastSentCrc: Long? = null
    private var lastSentTimestampMs: Long = 0L
    private var lastTransferDurationMs: Long = 0L
    private var lastAckFrameId: Int = 0
    private var lastAckStatus: Int? = null
    private var lastAckTimestampMs: Long = 0L

    private var framesSent: Int = 0
    private var framesAcked: Int = 0
    private var framesRejected: Int = 0
    private var framesSkipped: Int = 0
    private var transmissionStatus: String = "Idle"
    private var lastCap: NavigationFrameEncoder.CapabilityInfo? = null

    private val completionTimestamps = ArrayDeque<Long>()
    private var pendingLatestFrame: Pair<ByteArray, Int>? = null

    fun onBleConnected() {
        pendingLatestFrame = null
        lastSentCrc = null
        if (!link.isFirmwareMapSupported()) {
            compatibility = FirmwareCompatibilityStatus.OUTDATED_FIRMWARE
            firmwareProtocolVersion = 1
            transmissionStatus = "Outdated firmware (no binary map characteristic)"
            emitSnapshot()
            return
        }
        compatibility = FirmwareCompatibilityStatus.UNKNOWN
        transmissionStatus = "Negotiating map capabilities..."
        link.enqueueMapPackets(
            CompanionBleManager.MessageKind.MAP_CONTROL,
            listOf(NavigationFrameEncoder.encodeCapabilityRequest())
        )
        emitSnapshot()
    }

    fun onBleDisconnected() {
        pendingLatestFrame = null
        lastSentCrc = null
        compatibility = FirmwareCompatibilityStatus.DISCONNECTED
        firmwareProtocolVersion = null
        transmissionStatus = "BLE disconnected"
        completionTimestamps.clear()
        emitSnapshot()
    }

    fun onNotifyPacket(data: ByteArray) {
        when (val parsed = NavigationFrameEncoder.parseResponse(data)) {
            is NavigationFrameEncoder.CapabilityInfo -> {
                lastCap = parsed
                firmwareProtocolVersion = parsed.protocolVersion
                val validV2 = parsed.protocolVersion >= NavigationFrameEncoder.PROTOCOL_VERSION &&
                    parsed.width == MiniMapRenderer.WIDTH && parsed.height == MiniMapRenderer.HEIGHT
                val validV3 = parsed.protocolVersion >= 3 && parsed.width == 240 && parsed.height == 240
                compatibility = if (validV2 || validV3) {
                    FirmwareCompatibilityStatus.COMPATIBLE
                } else {
                    FirmwareCompatibilityStatus.OUTDATED_FIRMWARE
                }
                transmissionStatus = if (compatibility == FirmwareCompatibilityStatus.COMPATIBLE) {
                    "Ready (v${parsed.protocolVersion} ${if (parsed.displayType == 1) "GC9A01" else "OLED"}, MTU ${link.getNegotiatedMtu()})"
                } else {
                    "Incompatible firmware v${parsed.protocolVersion}"
                }
                emitSnapshot()
            }
            is NavigationFrameEncoder.FrameAckInfo -> {
                lastAckFrameId = parsed.frameId
                lastAckStatus = parsed.status
                lastAckTimestampMs = timeProvider()
                if (parsed.status == NavigationFrameEncoder.ACK_OK) {
                    framesAcked++
                    transmissionStatus = "Frame #${parsed.frameId} ACK OK"
                } else {
                    framesRejected++
                    transmissionStatus = "Frame #${parsed.frameId} rejected (code ${parsed.status})"
                }
                emitSnapshot()
            }
        }
    }

    fun onWriteIdle() {
        val pending = pendingLatestFrame ?: return
        pendingLatestFrame = null
        sendFrame(pending.first, pending.second, force = true)
    }

    fun sendNavigationStop(): Boolean {
        pendingLatestFrame = null
        lastSentCrc = null
        if (!link.isConnected() || !link.isFirmwareMapSupported()) {
            return false
        }
        frameCounter = (frameCounter + 1) and 0xFFFF
        val sent = link.enqueueMapPackets(
            CompanionBleManager.MessageKind.MAP_CONTROL,
            listOf(NavigationFrameEncoder.encodeStop(frameCounter))
        )
        if (sent) {
            transmissionStatus = "Navigation stopped"
            emitSnapshot()
        }
        return sent
    }

    fun sendFrame(
        frameBuffer: ByteArray,
        flags: Int = NavigationFrameEncoder.FLAG_NAV_ACTIVE,
        force: Boolean = false
    ): Boolean {
        if (frameBuffer.size != MiniMapRenderer.FRAME_BYTES) return false
        if (!link.isConnected()) {
            transmissionStatus = "BLE disconnected"
            return false
        }
        if (!link.isFirmwareMapSupported()) {
            compatibility = FirmwareCompatibilityStatus.OUTDATED_FIRMWARE
            transmissionStatus = "Outdated firmware (update ESP32-C3)"
            return false
        }

        val now = timeProvider()
        val crc = NavigationFrameEncoder.computeCrc32(frameBuffer)
        if (!force && lastSentCrc == crc && (now - lastSentTimestampMs) < 3500L) {
            framesSkipped++
            return false
        }

        if (link.isMapFrameInFlight()) {
            // Backpressure: hold only the latest frame and drop stale intermediates
            if (pendingLatestFrame != null) {
                framesSkipped++
            }
            pendingLatestFrame = Pair(frameBuffer.copyOf(), flags)
            return false
        }

        frameCounter = ((frameCounter + 1) and 0xFFFF).let { if (it == 0) 1 else it }
        val frameId = frameCounter
        val packets = NavigationFrameEncoder.encodeFrame(
            frameId = frameId,
            frameBuffer = frameBuffer,
            maxAttPayloadBytes = link.getNegotiatedMaxPayload(),
            flags = flags
        )

        val startMs = timeProvider()
        val enqueued = link.enqueueMapPackets(
            CompanionBleManager.MessageKind.MAP_FRAME,
            packets
        ) { success ->
            val endMs = timeProvider()
            if (success) {
                lastTransferDurationMs = (endMs - startMs).coerceAtLeast(1L)
                recordFrameCompletion(endMs)
            } else {
                transmissionStatus = "Frame #$frameId write failed"
            }
            emitSnapshot()
        }

        if (enqueued) {
            lastFrameId = frameId
            lastSentCrc = crc
            lastSentTimestampMs = startMs
            framesSent++
            transmissionStatus = "Sending frame #$frameId (${packets.size} pkts)"
            emitSnapshot()
        }
        return enqueued
    }

    /**
     * Developer Test Mode helper: intentionally transmits a frame with a corrupted byte
     * after CRC calculation so firmware CRC validation & NACK rejection can be verified.
     */
    fun sendCorruptedTestFrame(frameBuffer: ByteArray): Boolean {
        if (!link.isConnected() || !link.isFirmwareMapSupported()) return false
        if (frameBuffer.size != MiniMapRenderer.FRAME_BYTES) return false
        frameCounter = ((frameCounter + 1) and 0xFFFF).let { if (it == 0) 1 else it }
        val frameId = frameCounter
        val packets = NavigationFrameEncoder.encodeFrame(
            frameId = frameId,
            frameBuffer = frameBuffer,
            maxAttPayloadBytes = link.getNegotiatedMaxPayload(),
            flags = NavigationFrameEncoder.FLAG_NAV_ACTIVE
        ).map { it.copyOf() }

        // Corrupt first payload byte in chunk 0 without updating header CRC
        if (packets.size >= 2 && packets[1].size > 4) {
            packets[1][4] = (packets[1][4].toInt() xor 0xFF).toByte()
        }
        val sent = link.enqueueMapPackets(CompanionBleManager.MessageKind.MAP_FRAME, packets)
        if (sent) {
            lastFrameId = frameId
            framesSent++
            transmissionStatus = "Sent corrupted test frame #$frameId"
            emitSnapshot()
        }
        return sent
    }

    fun snapshot(): MapTransportSnapshot {
        val fps = computeRollingFps(timeProvider())
        val cap = lastCap
        return MapTransportSnapshot(
            compatibility = compatibility,
            firmwareProtocolVersion = firmwareProtocolVersion,
            negotiatedMtu = link.getNegotiatedMtu(),
            maxAttPayload = link.getNegotiatedMaxPayload(),
            lastFrameId = lastFrameId,
            lastAckFrameId = lastAckFrameId,
            lastAckStatus = lastAckStatus,
            lastAckTimestampMs = lastAckTimestampMs,
            lastSentTimestampMs = lastSentTimestampMs,
            lastTransferDurationMs = lastTransferDurationMs,
            measuredFps = fps,
            framesSent = framesSent,
            framesAcked = framesAcked,
            framesRejected = framesRejected,
            framesSkipped = framesSkipped,
            transmissionStatus = transmissionStatus,
            displayWidth = cap?.width ?: 128,
            displayHeight = cap?.height ?: 64,
            displayType = if (cap?.displayType == 1) "gc9a01" else "ssd1306",
            isColor565 = cap?.isColor565 ?: false,
            supportsVectorNavV3 = cap?.supportsVectorNavV3 ?: false,
            expressionCount = cap?.expressionCount ?: 16,
            themeCount = cap?.themeCount ?: 1,
            conceptCount = cap?.conceptCount ?: 1,
            sequenceCount = cap?.sequenceCount ?: 0,
            firmwareVersion = cap?.firmwareVersionString ?: "2.0.0",
            micPinReserved = cap?.micPinReserved ?: false,
            spkPinReserved = cap?.spkPinReserved ?: false,
            micReady = cap?.micReady ?: false,
            spkReady = cap?.spkReady ?: false
        )
    }

    private fun recordFrameCompletion(nowMs: Long) {
        completionTimestamps.addLast(nowMs)
        while (completionTimestamps.isNotEmpty() && nowMs - completionTimestamps.first() > 5000L) {
            completionTimestamps.removeFirst()
        }
    }

    private fun computeRollingFps(nowMs: Long): Double {
        while (completionTimestamps.isNotEmpty() && nowMs - completionTimestamps.first() > 5000L) {
            completionTimestamps.removeFirst()
        }
        if (completionTimestamps.size < 2) return completionTimestamps.size.toDouble() / 5.0
        val spanSec = ((completionTimestamps.last() - completionTimestamps.first()).coerceAtLeast(500L)) / 1000.0
        return ((completionTimestamps.size - 1) / spanSec * 10.0).toInt() / 10.0
    }

    private fun emitSnapshot() {
        onStatusUpdated?.invoke(snapshot())
    }
}
