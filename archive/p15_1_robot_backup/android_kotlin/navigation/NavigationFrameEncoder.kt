package com.aicompanion.app.ai_companion.navigation

import java.util.zip.CRC32

/**
 * Versioned binary BLE map frame protocol (Protocol v2) for ARIA-Orbit 128x64 OLED.
 *
 * Packet types on MAP_CHAR_UUID (b3a10003-7c9b-4a28-9f6b-55e5f8020001):
 * - 0x01 FRAME_START: [0]=0x01, [1]=protoVer(2), [2..3]=frameId LE, [4..5]=totalBytes LE,
 *                     [6]=totalChunks, [7]=flags, [8..11]=crc32 LE
 * - 0x02 FRAME_CHUNK: [0]=0x02, [1]=chunkIndex, [2..3]=frameId LE, [4..]=payload slice
 * - 0x03 FRAME_COMMIT:[0]=0x03, [1..2]=frameId LE, [3..6]=crc32 LE
 * - 0x04 NAV_STOP:    [0]=0x04, [1..2]=frameId LE
 * - 0x05 NAV_CAP_REQ: [0]=0x05, [1]=protoVer(2)
 *
 * Firmware responses on CAP_NOTIFY_CHAR_UUID (b3a10004-7c9b-4a28-9f6b-55e5f8020001):
 * - 0x81 CAP_RESP:    [0]=0x81, [1]=protoVer, [2]=width, [3]=height, [4]=flags, [5..6]=maxPayload LE
 * - 0x82 FRAME_ACK:   [0]=0x82, [1..2]=frameId LE, [3]=status (0=OK, non-zero=error)
 */
object NavigationFrameEncoder {
    const val PROTOCOL_VERSION: Int = 2
    const val EXPECTED_FRAME_BYTES: Int = MiniMapRenderer.FRAME_BYTES

    const val PKT_FRAME_START: Byte = 0x01
    const val PKT_FRAME_CHUNK: Byte = 0x02
    const val PKT_FRAME_COMMIT: Byte = 0x03
    const val PKT_NAV_STOP: Byte = 0x04
    const val PKT_CAP_REQ: Byte = 0x05

    const val RESP_CAP: Byte = 0x81.toByte()
    const val RESP_ACK: Byte = 0x82.toByte()

    const val ACK_OK = 0
    const val ACK_CRC_ERR = 1
    const val ACK_INCOMPLETE = 2
    const val ACK_FRAME_MISMATCH = 3
    const val ACK_LEN_ERR = 4
    const val ACK_TIMEOUT = 5

    const val FLAG_NAV_ACTIVE = 1 shl 0
    const val FLAG_OFF_ROUTE = 1 shl 1
    const val FLAG_GPS_LOST = 1 shl 2

    fun computeCrc32(data: ByteArray): Long {
        val crc = CRC32()
        crc.update(data, 0, data.size)
        return crc.value
    }

    fun encodeCapabilityRequest(): ByteArray = byteArrayOf(PKT_CAP_REQ, PROTOCOL_VERSION.toByte())

    fun encodeStop(frameId: Int): ByteArray = byteArrayOf(
        PKT_NAV_STOP,
        (frameId and 0xFF).toByte(),
        ((frameId ushr 8) and 0xFF).toByte()
    )

    /**
     * Encodes a 1,024-byte SSD1306 framebuffer into an ordered list of ATT-bounded BLE packets:
     * [FRAME_START, FRAME_CHUNK_0..N-1, FRAME_COMMIT].
     */
    fun encodeFrame(
        frameId: Int,
        frameBuffer: ByteArray,
        maxAttPayloadBytes: Int,
        flags: Int = FLAG_NAV_ACTIVE
    ): List<ByteArray> {
        require(frameBuffer.size == EXPECTED_FRAME_BYTES) {
            "Expected $EXPECTED_FRAME_BYTES bytes, got ${frameBuffer.size}"
        }
        val safeMtuPayload = maxAttPayloadBytes.coerceAtLeast(20)
        val maxChunkData = (safeMtuPayload - 4).coerceIn(16, 176)
        val totalChunks = (frameBuffer.size + maxChunkData - 1) / maxChunkData
        val crc = computeCrc32(frameBuffer)

        val packets = ArrayList<ByteArray>(totalChunks + 2)

        // 1. FRAME_START (12 bytes)
        packets.add(
            byteArrayOf(
                PKT_FRAME_START,
                PROTOCOL_VERSION.toByte(),
                (frameId and 0xFF).toByte(),
                ((frameId ushr 8) and 0xFF).toByte(),
                (frameBuffer.size and 0xFF).toByte(),
                ((frameBuffer.size ushr 8) and 0xFF).toByte(),
                (totalChunks and 0xFF).toByte(),
                (flags and 0xFF).toByte(),
                (crc and 0xFF).toByte(),
                ((crc ushr 8) and 0xFF).toByte(),
                ((crc ushr 16) and 0xFF).toByte(),
                ((crc ushr 24) and 0xFF).toByte()
            )
        )

        // 2. FRAME_CHUNK packets
        var offset = 0
        var chunkIndex = 0
        while (offset < frameBuffer.size) {
            val len = minOf(maxChunkData, frameBuffer.size - offset)
            val pkt = ByteArray(4 + len)
            pkt[0] = PKT_FRAME_CHUNK
            pkt[1] = (chunkIndex and 0xFF).toByte()
            pkt[2] = (frameId and 0xFF).toByte()
            pkt[3] = ((frameId ushr 8) and 0xFF).toByte()
            System.arraycopy(frameBuffer, offset, pkt, 4, len)
            packets.add(pkt)
            offset += len
            chunkIndex++
        }

        // 3. FRAME_COMMIT (7 bytes)
        packets.add(
            byteArrayOf(
                PKT_FRAME_COMMIT,
                (frameId and 0xFF).toByte(),
                ((frameId ushr 8) and 0xFF).toByte(),
                (crc and 0xFF).toByte(),
                ((crc ushr 8) and 0xFF).toByte(),
                ((crc ushr 16) and 0xFF).toByte(),
                ((crc ushr 24) and 0xFF).toByte()
            )
        )

        return packets
    }

    data class CapabilityInfo(
        val protocolVersion: Int,
        val width: Int,
        val height: Int,
        val flags: Int,
        val maxPayload: Int,
        val displayType: Int = 0, // 0=SSD1306, 1=GC9A01
        val expressionCount: Int = 16,
        val themeCount: Int = 1,
        val conceptCount: Int = 1,
        val sequenceCount: Int = 0,
        val audioCapFlags: Int = 0,
        val fwMajor: Int = 2,
        val fwMinor: Int = 0,
        val fwPatch: Int = 0
    ) {
        val isColor565: Boolean get() = (flags and 0x04) != 0
        val supportsVectorNavV3: Boolean get() = (flags and 0x08) != 0
        val supportsSentient75: Boolean get() = (flags and 0x10) != 0
        val micPinReserved: Boolean get() = (audioCapFlags and 0x01) != 0
        val spkPinReserved: Boolean get() = (audioCapFlags and 0x02) != 0
        val micReady: Boolean get() = (audioCapFlags and 0x04) != 0
        val spkReady: Boolean get() = (audioCapFlags and 0x08) != 0
        val firmwareVersionString: String get() = "$fwMajor.$fwMinor.$fwPatch"
    }

    data class FrameAckInfo(
        val frameId: Int,
        val status: Int
    )

    fun parseResponse(data: ByteArray): Any? {
        if (data.isEmpty()) return null
        return when (data[0]) {
            RESP_CAP -> {
                if (data.size < 7) null
                else if (data.size >= 16) CapabilityInfo(
                    protocolVersion = data[1].toInt() and 0xFF,
                    width = data[2].toInt() and 0xFF,
                    height = data[3].toInt() and 0xFF,
                    flags = data[4].toInt() and 0xFF,
                    maxPayload = (data[5].toInt() and 0xFF) or ((data[6].toInt() and 0xFF) shl 8),
                    displayType = data[7].toInt() and 0xFF,
                    expressionCount = data[8].toInt() and 0xFF,
                    themeCount = data[9].toInt() and 0xFF,
                    conceptCount = data[10].toInt() and 0xFF,
                    sequenceCount = data[11].toInt() and 0xFF,
                    audioCapFlags = data[12].toInt() and 0xFF,
                    fwMajor = data[13].toInt() and 0xFF,
                    fwMinor = data[14].toInt() and 0xFF,
                    fwPatch = data[15].toInt() and 0xFF
                )
                else CapabilityInfo(
                    protocolVersion = data[1].toInt() and 0xFF,
                    width = data[2].toInt() and 0xFF,
                    height = data[3].toInt() and 0xFF,
                    flags = data[4].toInt() and 0xFF,
                    maxPayload = (data[5].toInt() and 0xFF) or ((data[6].toInt() and 0xFF) shl 8)
                )
            }
            RESP_ACK -> {
                if (data.size < 4) null
                else FrameAckInfo(
                    frameId = (data[1].toInt() and 0xFF) or ((data[2].toInt() and 0xFF) shl 8),
                    status = data[3].toInt() and 0xFF
                )
            }
            else -> null
        }
    }

    /**
     * Encodes a compact V3 circular vector navigation packet (`0x10 PKT_NAV_VECTOR`)
     * for 240x240 GC9A01 ESP32-C3 rendering in 1-2 BLE packets.
     */
    fun encodeVectorNavV3(
        seqId: Int,
        navActive: Boolean,
        routeAvailable: Boolean,
        offRoute: Boolean,
        gpsLost: Boolean,
        arrived: Boolean,
        rerouting: Boolean,
        isDemoFixture: Boolean,
        maneuverCode: Int,
        headingDeg: Int,
        speedKmh: Int,
        distanceM: Long,
        roads: List<List<Pair<Int, Int>>>,
        routePoints: List<Pair<Int, Int>>,
        maneuverLabel: String
    ): ByteArray {
        val flags = (if (navActive) 0x01 else 0) or
            (if (routeAvailable) 0x02 else 0) or
            (if (offRoute) 0x04 else 0) or
            (if (gpsLost) 0x08 else 0) or
            (if (arrived) 0x10 else 0) or
            (if (rerouting) 0x20 else 0) or
            (if (isDemoFixture) 0x40 else 0)
        val out = ArrayList<Byte>(96)
        out.add(0x10.toByte())
        out.add(3.toByte())
        out.add((seqId and 0xFF).toByte())
        out.add(((seqId ushr 8) and 0xFF).toByte())
        out.add(flags.toByte())
        out.add(maneuverCode.coerceIn(0, 255).toByte())
        val hd = headingDeg.coerceIn(0, 359)
        out.add((hd and 0xFF).toByte())
        out.add(((hd ushr 8) and 0xFF).toByte())
        val sp = speedKmh.coerceIn(-1, 300)
        out.add((sp and 0xFF).toByte())
        out.add(((sp ushr 8) and 0xFF).toByte())
        val dist = distanceM.coerceIn(0L, 0xFFFFFFFFL)
        out.add((dist and 0xFF).toByte())
        out.add(((dist ushr 8) and 0xFF).toByte())
        out.add(((dist ushr 16) and 0xFF).toByte())
        out.add(((dist ushr 24) and 0xFF).toByte())

        val clippedRoads = roads.take(12)
        out.add(clippedRoads.size.toByte())
        for (road in clippedRoads) {
            val pts = road.take(16)
            out.add(pts.size.toByte())
            for ((x, y) in pts) {
                out.add(x.coerceIn(-120, 120).toByte())
                out.add(y.coerceIn(-120, 120).toByte())
            }
        }

        val clippedRoute = if (routeAvailable) routePoints.take(24) else emptyList()
        out.add(clippedRoute.size.toByte())
        for ((x, y) in clippedRoute) {
            out.add(x.coerceIn(-120, 120).toByte())
            out.add(y.coerceIn(-120, 120).toByte())
        }

        val labelBytes = maneuverLabel.take(24).toByteArray(Charsets.US_ASCII)
        out.add(labelBytes.size.toByte())
        for (b in labelBytes) out.add(b)
        return out.toByteArray()
    }
}
