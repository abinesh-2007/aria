package com.aicompanion.app.ai_companion

import com.aicompanion.app.ai_companion.companion.CompanionProtocol
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.charset.StandardCharsets

class CompanionProtocolTest {

    @Test
    fun uuidsAndDeviceNameMatchFirmwareSpec() {
        assertEquals("ARIA-Orbit", CompanionProtocol.EXPECTED_DEVICE_NAME)
        assertEquals(
            "b3a10001-7c9b-4a28-9f6b-55e5f8020001",
            CompanionProtocol.SERVICE_UUID.toString()
        )
        assertEquals(
            "b3a10002-7c9b-4a28-9f6b-55e5f8020001",
            CompanionProtocol.WRITE_CHAR_UUID.toString()
        )
    }

    @Test
    fun encodesBatteryWithClampingAndNewline() {
        assertEquals("B|82|0\n", CompanionProtocol.encodeBattery(82, false))
        assertEquals("B|82|1\n", CompanionProtocol.encodeBattery(82, true))
        assertEquals("B|0|0\n", CompanionProtocol.encodeBattery(-5, false))
        assertEquals("B|100|1\n", CompanionProtocol.encodeBattery(150, true))
    }

    @Test
    fun encodesMediaPlayingPausedAndStopped() {
        assertEquals(
            "M|P|84000|240000|Munbe Vaa|A.R. Rahman\n",
            CompanionProtocol.encodeMedia(
                CompanionProtocol.PlaybackStatus.PLAYING,
                84000L,
                240000L,
                "Munbe Vaa",
                "A.R. Rahman"
            )
        )
        assertEquals(
            "M|A|84000|240000|Munbe Vaa|A.R. Rahman\n",
            CompanionProtocol.encodeMedia(
                CompanionProtocol.PlaybackStatus.PAUSED,
                84000L,
                240000L,
                "Munbe Vaa",
                "A.R. Rahman"
            )
        )
        assertEquals(
            "M|S|0|0||\n",
            CompanionProtocol.encodeMedia(
                CompanionProtocol.PlaybackStatus.STOPPED,
                12345L,
                99999L,
                "Ignored",
                "Ignored"
            )
        )
    }

    @Test
    fun sanitizesDelimitersNewlinesAndTransliteratesUnicode() {
        val sanitized = CompanionProtocol.sanitizeAndTransliterateForOled(
            "Line1|Part2\nLine2\r\nCafé",
            48
        )
        assertEquals("Line1/Part2 Line2 Cafe", sanitized)

        val tamil = CompanionProtocol.sanitizeAndTransliterateForOled("முன்பே வா", 48)
        assertTrue(tamil.isNotBlank())
        assertTrue(tamil.all { it.code in 0x20..0x7E })

        val hindi = CompanionProtocol.sanitizeAndTransliterateForOled("तुम ही हो", 48)
        assertTrue(hindi.isNotBlank())
        assertTrue(hindi.all { it.code in 0x20..0x7E })
    }

    @Test
    fun encodesDisplayModesAndAll16Expressions() {
        assertEquals("V|A\n", CompanionProtocol.encodeDisplayMode(CompanionProtocol.DisplayMode.AUTO))
        assertEquals("V|F\n", CompanionProtocol.encodeDisplayMode(CompanionProtocol.DisplayMode.FACE))
        assertEquals("V|M\n", CompanionProtocol.encodeDisplayMode(CompanionProtocol.DisplayMode.MUSIC_DASHBOARD))
        assertEquals("V|C\n", CompanionProtocol.encodeDisplayMode(CompanionProtocol.DisplayMode.MUSIC_COMPANION))

        assertEquals(16, CompanionProtocol.SUPPORTED_EXPRESSIONS.size)
        for (expr in CompanionProtocol.SUPPORTED_EXPRESSIONS) {
            assertEquals("F|$expr\n", CompanionProtocol.encodeExpression(expr))
        }
        assertNull(CompanionProtocol.encodeExpression("unknown_expression"))
    }

    @Test
    fun chunksPayloadIntoAtMost20BytesAndReassemblesExactString() {
        val message = "M|P|84000|240000|Munbe Vaa (Unplugged)|A.R. Rahman\n"
        val bytes = message.toByteArray(StandardCharsets.UTF_8)
        val chunks = CompanionProtocol.chunkPayload(bytes, 20)

        assertTrue(chunks.size >= 3)
        assertTrue(chunks.all { it.size in 1..20 })

        val reassembled = chunks.fold(ByteArray(0)) { acc, chunk -> acc + chunk }
        assertEquals(message, String(reassembled, StandardCharsets.UTF_8))
    }
}
