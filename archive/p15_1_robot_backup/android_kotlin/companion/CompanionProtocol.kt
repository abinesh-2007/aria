package com.aicompanion.app.ai_companion.companion

import java.text.Normalizer
import java.util.UUID

/**
 * Authoritative BLE GATT & wire protocol definitions for ARIA-Orbit ESP32-C3 companion.
 */
object CompanionProtocol {
    const val EXPECTED_DEVICE_NAME = "ARIA-Orbit"

    val SERVICE_UUID: UUID = UUID.fromString("b3a10001-7c9b-4a28-9f6b-55e5f8020001")
    val WRITE_CHAR_UUID: UUID = UUID.fromString("b3a10002-7c9b-4a28-9f6b-55e5f8020001")
    val MAP_CHAR_UUID: UUID = UUID.fromString("b3a10003-7c9b-4a28-9f6b-55e5f8020001")
    val CAP_NOTIFY_CHAR_UUID: UUID = UUID.fromString("b3a10004-7c9b-4a28-9f6b-55e5f8020001")
    val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    const val DEFAULT_CHUNK_SIZE = 20
    const val MAX_TITLE_CHARS = 48
    const val MAX_ARTIST_CHARS = 36
    const val RESP_VOICELINK_STATUS: Byte = 0x83.toByte()
    const val RESP_BLE_CHALLENGE: Byte = 0x84.toByte()
    const val RESP_SOFTAP_INFO: Byte = 0x85.toByte()
    const val RESP_DIAG_STATS: Byte = 0x86.toByte()

    data class SoftApInfo(
        val ipAddress: String,
        val tcpPort: Int,
        val ssid: String,
        val passphrase: String,
    )

    data class FirmwareDiagStats(
        val freeHeapBytes: Long,
        val largestBlockBytes: Long,
        val micSampleCount: Long,
        val spkSamplesPlayed: Long,
        val spkUnderruns: Long,
        val micOverruns: Long,
        val netBytesSent: Long,
        val netBytesReceived: Long,
        val droppedPackets: Long,
        val authFailures: Long,
    )

    data class VoiceLinkStatus(
        val netState: Int,
        val micPinReserved: Boolean,
        val spkPinReserved: Boolean,
        val micInitialized: Boolean,
        val spkInitialized: Boolean,
        val micMuted: Boolean,
        val spkMuted: Boolean,
        val hasKey: Boolean,
        val audioAuthenticated: Boolean,
        val volumePct: Int,
        val ipAddress: String,
        val tcpPort: Int,
        val micRmsMilli: Int,
    )

    val SUPPORTED_EXPRESSIONS: Set<String> = setOf(
        "angry", "confused", "crying", "excited", "happy", "listening", "love", "neutral",
        "playful", "sad", "shy", "sleeping", "sleepy", "surprised", "talking", "thinking"
    )

    val SENTIENT_EXPRESSIONS: Set<String> = setOf(
        "neutral", "happy", "joyful", "delighted", "excited", "cheerful", "proud", "satisfied", "relieved", "grateful",
        "love", "caring", "affectionate", "shy", "blushing", "romantic", "empathetic",
        "sad", "crying", "disappointed", "lonely", "heartbroken", "worried", "embarrassed", "guilty",
        "angry", "annoyed", "frustrated", "jealous", "shocked", "scared", "disgusted", "panic",
        "playful", "mischievous", "teasing", "laughing", "giggling", "winking", "silly", "smug",
        "thinking", "deep_thinking", "confused", "curious", "suspicious", "focused", "skeptical", "realizing",
        "blinking", "sleepy", "sleeping", "yawning", "waking_up", "sneezing", "stretching", "dizzy", "exhausted", "bored",
        "listening", "attentive_listening", "speech_detected", "processing", "searching", "talking", "whispering", "singing", "interrupted",
        "celebration", "birthday", "greeting", "goodbye", "heart_burst", "magical_wonder", "dancing", "surprised"
    )

    val EXPRESSION_ALIASES: Map<String, String> = mapOf(
        "normal" to "neutral", "surprise" to "surprised", "sleep" to "sleeping",
        "blink" to "blinking", "wink" to "winking", "think" to "thinking",
        "listen" to "listening", "speak" to "talking", "laugh" to "laughing",
        "cry" to "crying", "hug" to "affectionate", "miss_you" to "lonely"
    )

    val SUPPORTED_THEMES: Set<String> = setOf(
        "arctic_cyan", "aurora_mint", "cosmic_violet", "solar_gold", "ocean_blue",
        "rose_quartz", "crimson_energy", "monochrome_white", "adaptive_day_night", "lantern_ember"
    )

    val SUPPORTED_CONCEPTS: Set<String> = setOf(
        "pure_orbit", "living_orbit", "celestial_orbit", "liquid_intelligence",
        "quantum_companion", "dream_spirit", "kinetic_halo", "paper_lantern"
    )

    val SUPPORTED_SEQUENCES: Set<String> = setOf(
        "birth_of_intelligence", "neural_awakening", "discovery", "stardust_love",
        "emotional_rain", "dream_journey", "joy_explosion", "connection_ritual",
        "farewell", "birthday_celebration", "surprise_reaction", "wake_up_ritual", "firefly_encounter"
    )

    enum class DisplayMode(val code: String) {
        AUTO("A"),
        FACE("F"),
        MUSIC_DASHBOARD("M"),
        MUSIC_COMPANION("C"),
        NAVIGATION("N"),
        CLOCK("K"),
        BATTERY("B");

        companion object {
            fun fromCode(code: String?): DisplayMode {
                return entries.firstOrNull { it.code.equals(code, ignoreCase = true) } ?: AUTO
            }
        }
    }

    enum class PlaybackStatus(val wireCode: String) {
        PLAYING("P"),
        PAUSED("A"),
        STOPPED("S")
    }

    fun encodeBattery(percentage: Int, isCharging: Boolean): String {
        val clamped = percentage.coerceIn(0, 100)
        val chargingFlag = if (isCharging) 1 else 0
        return "B|$clamped|$chargingFlag\n"
    }

    fun encodeMedia(
        status: PlaybackStatus,
        positionMs: Long,
        durationMs: Long,
        title: String,
        artist: String
    ): String {
        if (status == PlaybackStatus.STOPPED) {
            return "M|S|0|0||\n"
        }
        val safeDur = durationMs.coerceAtLeast(0L)
        val safePos = if (safeDur > 0L) {
            positionMs.coerceIn(0L, safeDur)
        } else {
            positionMs.coerceAtLeast(0L)
        }
        val safeTitle = sanitizeAndTransliterateForOled(title, MAX_TITLE_CHARS)
        val safeArtist = sanitizeAndTransliterateForOled(artist, MAX_ARTIST_CHARS)
        return "M|${status.wireCode}|$safePos|$safeDur|$safeTitle|$safeArtist\n"
    }

    fun encodeDisplayMode(mode: DisplayMode): String = "V|${mode.code}\n"

    fun normalizeExpression(expression: String): String? {
        val norm = expression.trim().lowercase().replace('-', '_').replace(' ', '_')
        if (norm in SENTIENT_EXPRESSIONS) return norm
        return EXPRESSION_ALIASES[norm]
    }

    fun encodeExpression(expression: String): String? {
        val canonical = normalizeExpression(expression) ?: return null
        return "F|$canonical\n"
    }

    fun encodeExpressionWithIntensity(expression: String, intensityPct: Int): String? {
        val canonical = normalizeExpression(expression) ?: return null
        val clamped = intensityPct.coerceIn(10, 125)
        return "E|$canonical|$clamped\n"
    }

    fun encodeTheme(themeId: String): String? {
        val norm = themeId.trim().lowercase()
        if (norm !in SUPPORTED_THEMES) return null
        return "T|$norm\n"
    }

    fun encodeConcept(conceptId: String): String? {
        val norm = conceptId.trim().lowercase()
        if (norm !in SUPPORTED_CONCEPTS) return null
        return "C|$norm\n"
    }

    fun encodeSequence(sequenceId: String): String? {
        val norm = sequenceId.trim().lowercase()
        if (norm !in SUPPORTED_SEQUENCES) return null
        return "S|$norm\n"
    }

    fun encodeActivity(activityId: String): String {
        val norm = activityId.trim().lowercase()
        if (norm == "idle") return "Y|idle\n"
        val canonical = normalizeExpression(norm) ?: "neutral"
        return "Y|$canonical\n"
    }

    fun encodeGaze(gxPct: Int, gyPct: Int): String {
        return "G|${gxPct.coerceIn(-100, 100)}|${gyPct.coerceIn(-100, 100)}\n"
    }

    fun encodeHalo(pct: Int): String = "H|${pct.coerceIn(0, 100)}\n"

    fun encodeBrightness(pct: Int): String = "L|${pct.coerceIn(5, 100)}\n"

    fun encodeReducedMotion(enabled: Boolean): String = "R|${if (enabled) 1 else 0}\n"

    fun encodeAmplitude(pct: Int): String = "A|${pct.coerceIn(0, 100)}\n"

    fun encodeClockSync(epochSec: Long, tzOffsetMin: Int): String = "K|$epochSec|$tzOffsetMin\n"

    fun encodeDemoCommand(cmd: String): String = "D|${cmd.trim().lowercase()}\n"

    /**
     * Splits an encoded wire command into BLE GATT write chunks of at most [maxChunkSize] bytes.
     */
    fun chunkPayload(payload: ByteArray, maxChunkSize: Int = DEFAULT_CHUNK_SIZE): List<ByteArray> {
        if (payload.isEmpty()) return emptyList()
        val chunkLimit = maxChunkSize.coerceAtLeast(1)
        val chunks = ArrayList<ByteArray>((payload.size + chunkLimit - 1) / chunkLimit)
        var offset = 0
        while (offset < payload.size) {
            val end = minOf(offset + chunkLimit, payload.size)
            chunks.add(payload.copyOfRange(offset, end))
            offset = end
        }
        return chunks
    }

    /**
     * Sanitizes protocol delimiters/line breaks and transliterates Tamil, Hindi, and accented
     * Latin characters into printable ASCII for the SSD1306 OLED font.
     */
    fun sanitizeAndTransliterateForOled(raw: String, maxLength: Int): String {
        if (raw.isBlank() || maxLength <= 0) return ""

        val cleanedInput = raw
            .replace('\r', ' ')
            .replace('\n', ' ')
            .replace('\t', ' ')
            .replace('|', '/')

        val sb = StringBuilder(cleanedInput.length)
        val normalized = Normalizer.normalize(cleanedInput, Normalizer.Form.NFKD)
        var i = 0
        while (i < normalized.length) {
            val ch = normalized[i]
            val code = ch.code
            when {
                // Skip combining diacritical marks after NFKD
                Character.getType(ch) == Character.NON_SPACING_MARK.toInt() -> {}
                // Printable ASCII
                code in 0x20..0x7E -> sb.append(ch)
                // Tamil block (U+0B80..U+0BFF)
                code in 0x0B80..0x0BFF -> sb.append(transliterateTamilChar(ch))
                // Devanagari / Hindi block (U+0900..U+097F)
                code in 0x0900..0x097F -> sb.append(transliterateDevanagariChar(ch))
                // Common smart quotes / dashes
                ch == '’' || ch == '‘' -> sb.append('\'')
                ch == '“' || ch == '”' -> sb.append('"')
                ch == '–' || ch == '—' -> sb.append('-')
                ch == '…' -> sb.append("...")
                else -> {
                    if (ch.isWhitespace()) sb.append(' ')
                }
            }
            i++
        }

        val collapsed = sb.toString().replace(Regex("\\s+"), " ").trim()
        if (collapsed.length <= maxLength) return collapsed
        return if (maxLength > 3) {
            collapsed.substring(0, maxLength - 3).trimEnd() + "..."
        } else {
            collapsed.substring(0, maxLength)
        }
    }

    private fun transliterateTamilChar(ch: Char): String = when (ch) {
        '\u0B85' -> "a"
        '\u0B86' -> "aa"
        '\u0B87' -> "i"
        '\u0B88' -> "ee"
        '\u0B89' -> "u"
        '\u0B8A' -> "oo"
        '\u0B8E' -> "e"
        '\u0B8F' -> "ae"
        '\u0B90' -> "ai"
        '\u0B92' -> "o"
        '\u0B93' -> "oo"
        '\u0B94' -> "au"
        '\u0B95' -> "k"
        '\u0B99' -> "ng"
        '\u0B9A' -> "ch"
        '\u0B9C' -> "j"
        '\u0B9E' -> "nj"
        '\u0B9F' -> "t"
        '\u0BA3' -> "n"
        '\u0BA4' -> "th"
        '\u0BA8' -> "n"
        '\u0BA9' -> "n"
        '\u0BAA' -> "p"
        '\u0BAE' -> "m"
        '\u0BAF' -> "y"
        '\u0BB0' -> "r"
        '\u0BB1' -> "r"
        '\u0BB2' -> "l"
        '\u0BB3' -> "l"
        '\u0BB4' -> "zh"
        '\u0BB5' -> "v"
        '\u0BB6' -> "sh"
        '\u0BB7' -> "sh"
        '\u0BB8' -> "s"
        '\u0BB9' -> "h"
        '\u0BBE' -> "aa"
        '\u0BBF' -> "i"
        '\u0BC0' -> "ee"
        '\u0BC1' -> "u"
        '\u0BC2' -> "oo"
        '\u0BC6' -> "e"
        '\u0BC7' -> "ae"
        '\u0BC8' -> "ai"
        '\u0BCA' -> "o"
        '\u0BCB' -> "oo"
        '\u0BCC' -> "au"
        '\u0BCD' -> "" // Virama / pulli
        '\u0B82' -> "m"
        '\u0B83' -> "h"
        else -> ""
    }

    private fun transliterateDevanagariChar(ch: Char): String = when (ch) {
        '\u0905' -> "a"
        '\u0906' -> "aa"
        '\u0907' -> "i"
        '\u0908' -> "ee"
        '\u0909' -> "u"
        '\u090A' -> "oo"
        '\u090F' -> "e"
        '\u0910' -> "ai"
        '\u0913' -> "o"
        '\u0914' -> "au"
        '\u0915' -> "k"
        '\u0916' -> "kh"
        '\u0917' -> "g"
        '\u0918' -> "gh"
        '\u091A' -> "ch"
        '\u091B' -> "chh"
        '\u091C' -> "j"
        '\u091D' -> "jh"
        '\u091F' -> "t"
        '\u0920' -> "th"
        '\u0921' -> "d"
        '\u0922' -> "dh"
        '\u0923' -> "n"
        '\u0924' -> "t"
        '\u0925' -> "th"
        '\u0926' -> "d"
        '\u0927' -> "dh"
        '\u0928' -> "n"
        '\u092A' -> "p"
        '\u092B' -> "ph"
        '\u092C' -> "b"
        '\u092D' -> "bh"
        '\u092E' -> "m"
        '\u092F' -> "y"
        '\u0930' -> "r"
        '\u0932' -> "l"
        '\u0935' -> "v"
        '\u0936' -> "sh"
        '\u0937' -> "sh"
        '\u0938' -> "s"
        '\u0939' -> "h"
        '\u093E' -> "aa"
        '\u093F' -> "i"
        '\u0940' -> "ee"
        '\u0941' -> "u"
        '\u0942' -> "oo"
        '\u0947' -> "e"
        '\u0948' -> "ai"
        '\u094B' -> "o"
        '\u094C' -> "au"
        '\u094D' -> "" // Halant
        '\u0902' -> "n"
        '\u0901' -> "n"
        '\u0903' -> "h"
        else -> ""
    }

    fun encodeVoiceLinkKey(hex64: String): String = "VL|KEY|${hex64.trim()}\n"
    fun encodeVoiceLinkBleAuth(linkKeyHex: String, challenge16: ByteArray): String? {
        val keyBytes = VoiceLinkTransportClient.hexToBytes(linkKeyHex) ?: return null
        if (challenge16.isEmpty()) return null
        val mac = javax.crypto.Mac.getInstance("HmacSHA256").apply {
            init(javax.crypto.spec.SecretKeySpec(keyBytes, "HmacSHA256"))
        }
        val hmacHex = mac.doFinal(challenge16).joinToString("") { "%02x".format(it) }
        return "VL|AUTH|$hmacHex\n"
    }
    fun encodeVoiceLinkWifi(ssid: String, password: String): String {
        val cleanSsid = ssid.replace("|", "").replace("\n", "").replace("\r", "")
        val cleanPass = password.replace("|", "").replace("\n", "").replace("\r", "")
        return "VL|WIFI|$cleanSsid|$cleanPass\n"
    }
    fun encodeVoiceLinkAp(): String = "VL|NET|AP\n"
    fun encodeVoiceLinkApInfo(): String = "VL|AP|INFO\n"
    fun encodeVoiceLinkDiagGet(): String = "VL|DIAG|GET\n"
    fun encodeVoiceLinkTftTest(mode: String): String {
        val clean = mode.trim().replace("|", "").replace("\n", "").replace("\r", "")
        return "VL|TFT|$clean\n"
    }
    fun encodeVoiceLinkOff(): String = "VL|NET|OFF\n"
    fun encodeVoiceLinkNetStatus(): String = "VL|NET|STATUS\n"
    fun encodeVoiceLinkMicStart(sessionId: Int): String = "VL|MIC|START|${sessionId and 0x7FFFFFFF}\n"
    fun encodeVoiceLinkMicStop(sessionId: Int): String = "VL|MIC|STOP|${sessionId and 0x7FFFFFFF}\n"
    fun encodeVoiceLinkSpkStart(sessionId: Int): String = "VL|SPK|START|${sessionId and 0x7FFFFFFF}\n"
    fun encodeVoiceLinkSpkStop(sessionId: Int): String = "VL|SPK|STOP|${sessionId and 0x7FFFFFFF}\n"
    fun encodeVoiceLinkCancel(sessionId: Int = 0): String = "VL|CANCEL|${sessionId and 0x7FFFFFFF}\n"
    fun encodeVoiceLinkVolume(volumePct: Int): String = "VL|VOL|${volumePct.coerceIn(0, 100)}\n"
    fun encodeVoiceLinkMicMute(muted: Boolean): String = "VL|MUTE|MIC|${if (muted) 1 else 0}\n"
    fun encodeVoiceLinkSpkMute(muted: Boolean): String = "VL|MUTE|SPK|${if (muted) 1 else 0}\n"
    fun encodeVoiceLinkTestMic(): String = "VL|TEST|MIC\n"
    fun encodeVoiceLinkTestMicStop(): String = "VL|TEST|MIC|STOP\n"
    fun encodeVoiceLinkTestSpk(): String = "VL|TEST|SPK\n"

    fun parseVoiceLinkStatus(data: ByteArray): VoiceLinkStatus? {
        if (data.size < 12 || data[0] != RESP_VOICELINK_STATUS) return null
        val netState = data[1].toInt() and 0xFF
        val flags = data[2].toInt() and 0xFF
        val vol = data[3].toInt() and 0xFF
        val ip = "${data[4].toInt() and 0xFF}.${data[5].toInt() and 0xFF}.${data[6].toInt() and 0xFF}.${data[7].toInt() and 0xFF}"
        val port = (data[8].toInt() and 0xFF) or ((data[9].toInt() and 0xFF) shl 8)
        val micRmsMilli = (data[10].toInt() and 0xFF) or ((data[11].toInt() and 0xFF) shl 8)
        return VoiceLinkStatus(
            netState = netState,
            micPinReserved = (flags and 0x01) != 0,
            spkPinReserved = (flags and 0x02) != 0,
            micInitialized = (flags and 0x04) != 0,
            spkInitialized = (flags and 0x08) != 0,
            micMuted = (flags and 0x10) != 0,
            spkMuted = (flags and 0x20) != 0,
            hasKey = (flags and 0x40) != 0,
            audioAuthenticated = (flags and 0x80) != 0,
            volumePct = vol,
            ipAddress = ip,
            tcpPort = port,
            micRmsMilli = micRmsMilli,
        )
    }

    fun parseSoftApInfo(data: ByteArray, linkKeyHex: String): SoftApInfo? {
        if (data.size < 37 || data[0] != RESP_SOFTAP_INFO) return null
        val keyBytes = VoiceLinkTransportClient.hexToBytes(linkKeyHex) ?: return null

        val ip = "${data[1].toInt() and 0xFF}.${data[2].toInt() and 0xFF}.${data[3].toInt() and 0xFF}.${data[4].toInt() and 0xFF}"
        val port = (data[5].toInt() and 0xFF) or ((data[6].toInt() and 0xFF) shl 8)
        val ssidLen = data[7].toInt() and 0xFF
        val headerLen = 8 + ssidLen
        if (headerLen + 12 + 1 + 16 > data.size) return null
        val ssid = String(data, 8, ssidLen, Charsets.UTF_8)

        val nonce12 = data.copyOfRange(headerLen, headerLen + 12)
        val passLen = data[headerLen + 12].toInt() and 0xFF
        if (passLen == 0 || passLen > 16) return null
        val cipherStart = headerLen + 13
        val expectedTotal = cipherStart + passLen + 16
        if (data.size < expectedTotal) return null

        val softApKey = java.security.MessageDigest.getInstance("SHA-256").apply {
            update(keyBytes)
            update("ARIA-SOFTAP-AEAD-V1".toByteArray(Charsets.UTF_8))
        }.digest()

        return try {
            val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                javax.crypto.Cipher.DECRYPT_MODE,
                javax.crypto.spec.SecretKeySpec(softApKey, "AES"),
                javax.crypto.spec.GCMParameterSpec(128, nonce12)
            )
            cipher.updateAAD(data, 0, headerLen)
            val plain = cipher.doFinal(data, cipherStart, passLen + 16)
            SoftApInfo(
                ipAddress = ip,
                tcpPort = port,
                ssid = ssid,
                passphrase = String(plain, Charsets.UTF_8),
            )
        } catch (_: Throwable) {
            null
        }
    }

    fun parseFirmwareDiagStats(data: ByteArray): FirmwareDiagStats? {
        if (data.size < 41 || data[0] != RESP_DIAG_STATS) return null
        fun u32(off: Int): Long =
            (data[off].toLong() and 0xFFL) or
                ((data[off + 1].toLong() and 0xFFL) shl 8) or
                ((data[off + 2].toLong() and 0xFFL) shl 16) or
                ((data[off + 3].toLong() and 0xFFL) shl 24)
        return FirmwareDiagStats(
            freeHeapBytes = u32(1),
            largestBlockBytes = u32(5),
            micSampleCount = u32(9),
            spkSamplesPlayed = u32(13),
            spkUnderruns = u32(17),
            micOverruns = u32(21),
            netBytesSent = u32(25),
            netBytesReceived = u32(29),
            droppedPackets = u32(33),
            authFailures = u32(37),
        )
    }
}
