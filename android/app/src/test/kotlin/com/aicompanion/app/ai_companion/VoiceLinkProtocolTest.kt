package com.aicompanion.app.ai_companion

import com.aicompanion.app.ai_companion.companion.CompanionProtocol
import com.aicompanion.app.ai_companion.companion.VoiceLinkTransportClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

class VoiceLinkProtocolTest {

    @Test
    fun `VoiceLink BLE commands encode cleanly and sanitize delimiters`() {
        assertEquals("VL|MIC|START|42\n", CompanionProtocol.encodeVoiceLinkMicStart(42))
        assertEquals("VL|MIC|STOP|42\n", CompanionProtocol.encodeVoiceLinkMicStop(42))
        assertEquals("VL|SPK|START|77\n", CompanionProtocol.encodeVoiceLinkSpkStart(77))
        assertEquals("VL|VOL|25\n", CompanionProtocol.encodeVoiceLinkVolume(25))
        assertEquals("VL|VOL|100\n", CompanionProtocol.encodeVoiceLinkVolume(150))
        assertEquals("VL|MUTE|MIC|1\n", CompanionProtocol.encodeVoiceLinkMicMute(true))
        assertEquals("VL|WIFI|MySSID|MyPass\n", CompanionProtocol.encodeVoiceLinkWifi("My|SSID\n", "My|Pass\r"))
    }

    @Test
    fun `parseVoiceLinkStatus decodes 12-byte 0x83 notification`() {
        val pkt = byteArrayOf(
            CompanionProtocol.RESP_VOICELINK_STATUS,
            2, // CONNECTED_STA
            0xCF.toByte(), // micPin|spkPin|micInit|spkInit|hasKey|auth
            25, // volume 25%
            192.toByte(), 168.toByte(), 1, 55, // 192.168.1.55
            0x3D, 0x22, // 8765 LE
            120, 0 // micRmsMilli = 120
        )
        val parsed = CompanionProtocol.parseVoiceLinkStatus(pkt)
        assertNotNull(parsed)
        assertEquals(2, parsed!!.netState)
        assertTrue(parsed.micPinReserved)
        assertTrue(parsed.spkPinReserved)
        assertTrue(parsed.micInitialized)
        assertTrue(parsed.spkInitialized)
        assertTrue(parsed.hasKey)
        assertTrue(parsed.audioAuthenticated)
        assertFalse(parsed.micMuted)
        assertEquals(25, parsed.volumePct)
        assertEquals("192.168.1.55", parsed.ipAddress)
        assertEquals(8765, parsed.tcpPort)
        assertEquals(120, parsed.micRmsMilli)
    }

    @Test
    fun `VoiceLinkTransportClient resamples and computes RMS accurately`() {
        val hex = VoiceLinkTransportClient.generateLinkKeyHex()
        assertEquals(64, hex.length)
        assertNotNull(VoiceLinkTransportClient.hexToBytes(hex))

        // 22050 Hz -> 16000 Hz for 2205 samples (~100 ms) -> ~1600 samples
        val src = ByteArray(2205 * 2)
        val bb = ByteBuffer.wrap(src).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until 2205) {
            bb.putShort(10000)
        }
        val resampled = VoiceLinkTransportClient.resampleMono16To16k(src, 22050)
        assertTrue((resampled.size / 2) in 1595..1605)
        val rms = VoiceLinkTransportClient.computeRms(resampled)
        assertTrue(rms > 0.25 && rms < 0.35)
    }

    @Test(expected = AEADBadTagException::class)
    fun `VoiceLink AES-256-GCM AEAD authenticates header and rejects tampered tag`() {
        val key = SecretKeySpec(ByteArray(32) { it.toByte() }, "AES")
        val salt = byteArrayOf(0x01, 0x02, 0x03, 0x04)
        val nonce = VoiceLinkTransportClient.buildGcmNonce12(salt, 42L)
        val aad = ByteArray(16) { (it + 1).toByte() }
        val payload = "Hello ARIA".toByteArray()

        val enc = Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(128, nonce))
            updateAAD(aad)
        }.doFinal(payload)

        // Tamper 1 byte in AAD header -> must throw AEADBadTagException
        val tamperedAad = aad.copyOf().apply { this[3] = (this[3].toInt() xor 0xFF).toByte() }
        Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, nonce))
            updateAAD(tamperedAad)
        }.doFinal(enc)
    }

    @Test
    fun `encodeVoiceLinkBleAuth produces 64-hex HMAC-SHA256 command`() {
        val keyHex = "00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
        val challenge = ByteArray(16) { it.toByte() }
        val cmd = CompanionProtocol.encodeVoiceLinkBleAuth(keyHex, challenge)
        assertNotNull(cmd)
        assertTrue(cmd!!.startsWith("VL|AUTH|"))
        assertTrue(cmd.endsWith("\n"))
        assertEquals(8 + 64 + 1, cmd.length)
    }
}
