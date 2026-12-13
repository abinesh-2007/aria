package com.aicompanion.app.ai_companion.companion

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

class AriaLinkProtocolTest {

    @Test
    fun `ENETUNREACH is translated to user-friendly message`() {
        val raw = "failed to connect to /192.168.4.1 (port 8765) from /:: (port 0) after 5000ms: connect failed: ENETUNREACH (Network is unreachable)"
        val friendly = RobotDirectWifiConnector.translateNetworkError(raw)
        assertNotNull(friendly)
        assertTrue(friendly!!.contains("not connected to the robot's audio network"))
    }

    @Test
    fun `parseSoftApInfo decrypts AES-256-GCM AEAD passphrase and rejects tampering`() {
        val keyHex = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
        val keyBytes = VoiceLinkTransportClient.hexToBytes(keyHex)!!
        val softApKey = MessageDigest.getInstance("SHA-256").apply {
            update(keyBytes)
            update("ARIA-SOFTAP-AEAD-V1".toByteArray(Charsets.UTF_8))
        }.digest()

        val ssid = "ARIA-Orbit-Audio".toByteArray(Charsets.UTF_8)
        val pass = "ARIA1234ABCD".toByteArray(Charsets.UTF_8)
        val nonce12 = ByteArray(12) { (it + 1).toByte() }
        val headerLen = 8 + ssid.size
        val header = ByteArray(headerLen)
        header[0] = CompanionProtocol.RESP_SOFTAP_INFO
        header[1] = 192.toByte(); header[2] = 168.toByte(); header[3] = 4; header[4] = 1
        header[5] = (8765 and 0xFF).toByte(); header[6] = (8765 shr 8).toByte()
        header[7] = ssid.size.toByte()
        ssid.copyInto(header, 8)

        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(softApKey, "AES"), GCMParameterSpec(128, nonce12))
        cipher.updateAAD(header)
        val cipherPlusTag = cipher.doFinal(pass)

        val pkt = ByteArray(headerLen + 12 + 1 + cipherPlusTag.size)
        header.copyInto(pkt, 0)
        nonce12.copyInto(pkt, headerLen)
        pkt[headerLen + 12] = pass.size.toByte()
        cipherPlusTag.copyInto(pkt, headerLen + 13)

        val info = CompanionProtocol.parseSoftApInfo(pkt, keyHex)
        assertNotNull(info)
        assertEquals("192.168.4.1", info!!.ipAddress)
        assertEquals(8765, info.tcpPort)
        assertEquals("ARIA-Orbit-Audio", info.ssid)
        assertEquals("ARIA1234ABCD", info.passphrase)

        // Tampering with GCM tag or AAD must fail authentication
        val tampered = pkt.copyOf()
        tampered[tampered.lastIndex] = (tampered.last().toInt() xor 0xFF).toByte()
        assertNull(CompanionProtocol.parseSoftApInfo(tampered, keyHex))
    }

    @Test
    fun `parseFirmwareDiagStats decodes heap and packet counters`() {
        val pkt = ByteArray(41)
        pkt[0] = CompanionProtocol.RESP_DIAG_STATS
        // freeHeap = 140000 (0x000222E0)
        pkt[1] = 0xE0.toByte(); pkt[2] = 0x22; pkt[3] = 0x02; pkt[4] = 0x00
        // droppedPackets = 3 at offset 33
        pkt[33] = 3

        val stats = CompanionProtocol.parseFirmwareDiagStats(pkt)
        assertNotNull(stats)
        assertEquals(140000L, stats!!.freeHeapBytes)
        assertEquals(3L, stats.droppedPackets)
    }
}
