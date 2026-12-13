package com.aicompanion.app.ai_companion.companion

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.OutputStream
import java.io.RandomAccessFile
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.Socket
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlin.math.sqrt

/**
 * Authenticated, AES-256-GCM AEAD encrypted local TCP audio transport client
 * for ESP32-C3 VoiceLink (port 8765, protocol v2 "VL02").
 *
 * Security properties:
 * - Mutual possession proof via HMAC-SHA256 challenge-response.
 * - Separate directional AES-256-GCM keys and 4-byte nonce salts (C2S / S2C).
 * - Unique 12-byte nonce per packet (salt4 || monotonic uint64 counter).
 * - Plaintext 16-byte packet header authenticated via GCM AAD.
 * - Strict monotonic sequence check (replay protection) & 30-min session limit.
 * - Uses [Network.getSocketFactory] for Wi-Fi sockets so internet routing
 *   (SearchMob / OSRM) is never hijacked.
 */
class VoiceLinkTransportClient(private val context: Context) {

    companion object {
        private const val TAG = "VoiceLinkTransport"
        const val DEFAULT_PORT = 8765
        const val SAMPLE_RATE = 16000
        const val MAX_PAYLOAD = 1280
        const val HEADER_BYTES = 16
        const val TAG_BYTES = 16
        const val MAX_MIC_BUFFER_BYTES = SAMPLE_RATE * 2 * 65 // 65s hard cap (~2.08 MB)

        const val PKT_MIC_PCM: Byte = 0x11
        const val PKT_SPK_PCM: Byte = 0x12
        const val PKT_SPK_END: Byte = 0x13
        const val PKT_SPK_ACK_START: Byte = 0x14
        const val PKT_SPK_ACK_DONE: Byte = 0x15
        const val PKT_CANCEL: Byte = 0x16
        const val PKT_PING: Byte = 0x17
        const val PKT_PONG: Byte = 0x18

        fun generateLinkKeyHex(): String {
            val bytes = ByteArray(32)
            SecureRandom().nextBytes(bytes)
            return bytes.joinToString("") { "%02x".format(it) }
        }

        fun hexToBytes(hex: String): ByteArray? {
            val clean = hex.trim()
            if (clean.length != 64) return null
            return try {
                ByteArray(32) { i ->
                    clean.substring(i * 2, i * 2 + 2).toInt(16).toByte()
                }
            } catch (_: Throwable) {
                null
            }
        }

        fun resampleMono16To16k(pcmBytes: ByteArray, srcRate: Int): ByteArray {
            if (srcRate <= 0 || srcRate == SAMPLE_RATE || pcmBytes.size < 4) return pcmBytes
            val srcSamples = pcmBytes.size / 2
            val dstSamples = ((srcSamples.toLong() * SAMPLE_RATE) / srcRate).toInt().coerceAtLeast(1)
            val srcBuf = ByteBuffer.wrap(pcmBytes).order(ByteOrder.LITTLE_ENDIAN)
            val dst = ByteArray(dstSamples * 2)
            val dstBuf = ByteBuffer.wrap(dst).order(ByteOrder.LITTLE_ENDIAN)
            val ratio = srcSamples.toDouble() / dstSamples.toDouble()
            for (i in 0 until dstSamples) {
                val pos = i * ratio
                val idx0 = pos.toInt().coerceIn(0, srcSamples - 1)
                val idx1 = (idx0 + 1).coerceIn(0, srcSamples - 1)
                val frac = pos - idx0
                val s0 = srcBuf.getShort(idx0 * 2).toDouble()
                val s1 = srcBuf.getShort(idx1 * 2).toDouble()
                val interp = (s0 + (s1 - s0) * frac).toInt().coerceIn(-32768, 32767)
                dstBuf.putShort(interp.toShort())
            }
            return dst
        }

        fun extractPcm16kMonoFromWav(wavFile: File): ByteArray? {
            if (!wavFile.exists() || wavFile.length() < 44) return null
            val all = wavFile.readBytes()
            if (all.size < 44 || String(all, 0, 4) != "RIFF" || String(all, 8, 4) != "WAVE") {
                return null
            }
            val bb = ByteBuffer.wrap(all).order(ByteOrder.LITTLE_ENDIAN)
            val channels = bb.getShort(22).toInt().coerceAtLeast(1)
            val sampleRate = bb.getInt(24)
            var offset = 12
            while (offset + 8 <= all.size) {
                val chunkId = String(all, offset, 4)
                val chunkSize = bb.getInt(offset + 4).coerceAtLeast(0)
                if (chunkId == "data") {
                    val start = offset + 8
                    val end = (start + chunkSize).coerceAtMost(all.size)
                    val raw = all.copyOfRange(start, end)
                    val mono = if (channels == 2) stereoToMono16(raw) else raw
                    return resampleMono16To16k(mono, sampleRate)
                }
                offset += 8 + chunkSize
            }
            return null
        }

        fun stereoToMono16(stereoBytes: ByteArray): ByteArray {
            val frames = stereoBytes.size / 4
            val src = ByteBuffer.wrap(stereoBytes).order(ByteOrder.LITTLE_ENDIAN)
            val out = ByteArray(frames * 2)
            val dst = ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN)
            for (i in 0 until frames) {
                val l = src.getShort(i * 4).toInt()
                val r = src.getShort(i * 4 + 2).toInt()
                dst.putShort(((l + r) / 2).toShort())
            }
            return out
        }

        fun computeRms(pcm16Le: ByteArray): Double {
            val count = pcm16Le.size / 2
            if (count == 0) return 0.0
            val bb = ByteBuffer.wrap(pcm16Le).order(ByteOrder.LITTLE_ENDIAN)
            var sumSq = 0.0
            for (i in 0 until count) {
                val norm = bb.getShort(i * 2).toDouble() / 32768.0
                sumSq += norm * norm
            }
            return sqrt(sumSq / count)
        }

        internal fun buildGcmNonce12(salt4: ByteArray, counter: Long): ByteArray {
            val nonce = ByteArray(12)
            salt4.copyInto(nonce, 0, 0, 4)
            for (i in 0 until 8) {
                nonce[4 + i] = ((counter ushr (i * 8)) and 0xFF).toByte()
            }
            return nonce
        }
    }

    var onConnectionChanged: ((connected: Boolean, error: String?) -> Unit)? = null
    var onMicProgress: ((sessionId: Int, durationMs: Long, rms: Double, speechDetected: Boolean) -> Unit)? = null
    var onMicRecordingCompleted: ((sessionId: Int, wavFilePath: String, durationMs: Long, fileSizeBytes: Long) -> Unit)? = null
    var onSpeakerAckStart: ((sessionId: Int) -> Unit)? = null
    var onSpeakerAckDone: ((sessionId: Int) -> Unit)? = null
    var onLatencyMeasured: ((rttMs: Long) -> Unit)? = null

    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    private val sendLock = Any()

    @Volatile private var socket: Socket? = null
    @Volatile private var outStream: OutputStream? = null
    @Volatile private var txKeySpec: SecretKeySpec? = null
    @Volatile private var rxKeySpec: SecretKeySpec? = null
    private var txSalt4: ByteArray = ByteArray(4)
    private var rxSalt4: ByteArray = ByteArray(4)
    private var txCounter: Long = 0L
    private var rxExpectedCounter: Long = 0L

    @Volatile var isConnected: Boolean = false
        private set
    @Volatile var bytesSent: Long = 0L
        private set
    @Volatile var bytesReceived: Long = 0L
        private set

    private var readerJob: Job? = null
    private val connecting = AtomicBoolean(false)

    @Volatile private var activeMicSessionId: Int = 0
    @Volatile private var micStartMs: Long = 0L
    @Volatile private var micSpeechDetected: Boolean = false
    private var micPcmBuffer = ByteArrayOutputStream()
    private var lastPingSentMs: Long = 0L

    fun connect(
        host: String,
        port: Int = DEFAULT_PORT,
        linkKeyHex: String,
        targetNetwork: Network? = null,
    ) {
        val keyBytes = hexToBytes(linkKeyHex)
        if (host.isBlank() || keyBytes == null) {
            onConnectionChanged?.invoke(false, "Invalid host IP or VoiceLink key")
            return
        }
        if (!connecting.compareAndSet(false, true)) return

        disconnect()

        scope.launch {
            try {
                val sock = createWifiScopedSocket(targetNetwork, host.trim())
                sock.tcpNoDelay = true
                sock.soTimeout = 5000
                sock.connect(InetSocketAddress(host.trim(), port), 5000)

                val input = BufferedInputStream(sock.getInputStream())
                val output = sock.getOutputStream()

                // 1. Read AUTH_CHALLENGE ("VL02" + 0x01 + 16B serverNonce)
                val challenge = readExact(input, 21)
                    ?: throw IllegalStateException("Challenge timeout")
                if (String(challenge, 0, 4) != "VL02" || challenge[4] != 0x01.toByte()) {
                    throw IllegalStateException("Unsupported VoiceLink protocol (expected VL02 AEAD)")
                }
                val serverNonce = challenge.copyOfRange(5, 21)
                val clientNonce = ByteArray(16).also { SecureRandom().nextBytes(it) }

                val mac = Mac.getInstance("HmacSHA256")
                mac.init(SecretKeySpec(keyBytes, "HmacSHA256"))
                val hmac = mac.doFinal(serverNonce)

                // 2. Send AUTH_RESPONSE ("VL02" + 0x02 + 32B hmac + 16B clientNonce)
                val resp = ByteArray(53)
                "VL02".toByteArray().copyInto(resp, 0)
                resp[4] = 0x02
                hmac.copyInto(resp, 5)
                clientNonce.copyInto(resp, 37)
                output.write(resp)
                output.flush()

                // 3. Read AUTH_OK ("VL02" + 0x03 + capFlags)
                val ok = readExact(input, 6)
                    ?: throw IllegalStateException("Authentication rejected by robot")
                if (String(ok, 0, 4) != "VL02" || ok[4] != 0x03.toByte()) {
                    throw IllegalStateException("Authentication failed")
                }

                // 4. Derive separate directional AES-256-GCM keys and 4-byte salts
                fun deriveDir(label: String): Pair<SecretKeySpec, ByteArray> {
                    val labelBytes = label.toByteArray()
                    val key = MessageDigest.getInstance("SHA-256").apply {
                        update(labelBytes)
                        update(keyBytes)
                        update(serverNonce)
                        update(clientNonce)
                    }.digest()
                    val salt = MessageDigest.getInstance("SHA-256").apply {
                        update(labelBytes)
                        update(serverNonce)
                        update(clientNonce)
                    }.digest().copyOfRange(0, 4)
                    return SecretKeySpec(key, "AES") to salt
                }

                val (c2sKey, c2sSalt) = deriveDir("VL02-C2S")
                val (s2cKey, s2cSalt) = deriveDir("VL02-S2C")

                txKeySpec = c2sKey
                txSalt4 = c2sSalt
                rxKeySpec = s2cKey
                rxSalt4 = s2cSalt
                txCounter = 0L
                rxExpectedCounter = 0L

                sock.soTimeout = 0
                socket = sock
                outStream = output
                isConnected = true
                connecting.set(false)
                onConnectionChanged?.invoke(true, null)

                readerJob = scope.launch { runReaderLoop(input) }
            } catch (t: Throwable) {
                Log.w(TAG, "VoiceLink TCP connect failed: ${t.message}")
                connecting.set(false)
                disconnectInternal(t.message ?: "Connection failed")
            }
        }
    }

    private fun findLocalSameSubnetAddress(targetHost: String): InetAddress? {
        return try {
            val targetBytes = InetAddress.getByName(targetHost).address
            if (targetBytes.size != 4) return null
            var prefix16Match: InetAddress? = null
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return null
            while (interfaces.hasMoreElements()) {
                val nif = interfaces.nextElement()
                if (!nif.isUp || nif.isLoopback) continue
                val addrs = nif.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val b = addr.address
                        if (b[0] == targetBytes[0] && b[1] == targetBytes[1] && b[2] == targetBytes[2]) {
                            return addr
                        }
                        if (prefix16Match == null && b[0] == targetBytes[0] && b[1] == targetBytes[1]) {
                            prefix16Match = addr
                        }
                    }
                }
            }
            prefix16Match
        } catch (_: Throwable) {
            null
        }
    }

    private fun createWifiScopedSocket(targetNetwork: Network? = null, targetHost: String? = null): Socket {
        if (targetNetwork != null) {
            try {
                return targetNetwork.socketFactory.createSocket()
            } catch (t: Throwable) {
                Log.w(TAG, "targetNetwork.socketFactory failed: ${t.message}")
            }
        }
        val cleanHost = targetHost?.trim()
        val hostBytes = try {
            if (!cleanHost.isNullOrEmpty()) InetAddress.getByName(cleanHost).address else null
        } catch (_: Throwable) {
            null
        }
        try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            if (cm != null) {
                var fallbackWifiNet: Network? = null
                @Suppress("DEPRECATION")
                for (net in cm.allNetworks) {
                    val caps = cm.getNetworkCapabilities(net)
                    if (caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                        if (fallbackWifiNet == null) fallbackWifiNet = net
                        if (hostBytes != null && hostBytes.size == 4) {
                            val lp = cm.getLinkProperties(net)
                            val sameSubnet = lp?.linkAddresses?.any { la ->
                                val a = la.address
                                a is Inet4Address &&
                                    a.address[0] == hostBytes[0] &&
                                    a.address[1] == hostBytes[1] &&
                                    a.address[2] == hostBytes[2]
                            } == true
                            if (sameSubnet) {
                                return net.socketFactory.createSocket()
                            }
                        }
                    }
                }
                if (cleanHost != null) {
                    // Phone Hotspot mode: no TRANSPORT_WIFI client network; bind to local hotspot interface IP
                    val localAddr = findLocalSameSubnetAddress(cleanHost)
                    if (localAddr != null) {
                        return Socket().apply {
                            bind(InetSocketAddress(localAddr, 0))
                        }
                    }
                }
                if (fallbackWifiNet != null) {
                    return fallbackWifiNet.socketFactory.createSocket()
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "createWifiScopedSocket fallback: ${t.message}")
        }
        if (cleanHost != null) {
            val localAddr = findLocalSameSubnetAddress(cleanHost)
            if (localAddr != null) {
                return try {
                    Socket().apply { bind(InetSocketAddress(localAddr, 0)) }
                } catch (_: Throwable) {
                    Socket()
                }
            }
        }
        return Socket()
    }

    private fun readExact(input: BufferedInputStream, len: Int): ByteArray? {
        val out = ByteArray(len)
        var off = 0
        while (off < len) {
            val n = input.read(out, off, len - off)
            if (n < 0) return null
            off += n
        }
        return out
    }

    private fun runReaderLoop(input: BufferedInputStream) {
        try {
            while (scope.isActive && isConnected) {
                val hdr = readExact(input, HEADER_BYTES) ?: break
                if (hdr[0] != 'V'.code.toByte() || hdr[1] != 'L'.code.toByte() || hdr[2] != 0x02.toByte()) {
                    throw SecurityException("Invalid VoiceLink AEAD header")
                }
                val bb = ByteBuffer.wrap(hdr).order(ByteOrder.LITTLE_ENDIAN)
                val type = hdr[3]
                val sessionId = bb.getInt(4)
                var seq = 0L
                for (i in 0 until 6) {
                    seq = seq or ((hdr[8 + i].toLong() and 0xFF) shl (i * 8))
                }
                val payloadLen = bb.getShort(14).toInt() and 0xFFFF
                if (payloadLen > MAX_PAYLOAD) {
                    throw SecurityException("Oversized VoiceLink payload: $payloadLen")
                }
                if (seq < rxExpectedCounter) {
                    throw SecurityException("Replay or out-of-order AEAD sequence: $seq < $rxExpectedCounter")
                }

                val cipherAndTag = readExact(input, payloadLen + TAG_BYTES) ?: break
                val keySpec = rxKeySpec ?: break
                val nonce12 = buildGcmNonce12(rxSalt4, seq)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
                    init(Cipher.DECRYPT_MODE, keySpec, GCMParameterSpec(128, nonce12))
                    updateAAD(hdr)
                }
                val plain = cipher.doFinal(cipherAndTag) // Throws AEADBadTagException on tamper
                rxExpectedCounter = seq + 1

                handlePacket(type, sessionId, plain)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "VoiceLink AEAD reader stopped: ${t.message}")
        } finally {
            disconnectInternal("Audio stream disconnected")
        }
    }

    private fun handlePacket(type: Byte, sessionId: Int, payload: ByteArray) {
        when (type) {
            PKT_MIC_PCM -> {
                if (activeMicSessionId == 0 || sessionId != activeMicSessionId) return
                synchronized(micPcmBuffer) {
                    if (micPcmBuffer.size() + payload.size <= MAX_MIC_BUFFER_BYTES) {
                        micPcmBuffer.write(payload)
                    }
                }
                val rms = computeRms(payload)
                val now = System.currentTimeMillis()
                if (rms >= 0.025) {
                    micSpeechDetected = true
                }
                onMicProgress?.invoke(sessionId, now - micStartMs, rms, micSpeechDetected)
            }
            PKT_SPK_ACK_START -> onSpeakerAckStart?.invoke(sessionId)
            PKT_SPK_ACK_DONE -> onSpeakerAckDone?.invoke(sessionId)
            PKT_PONG -> {
                if (lastPingSentMs > 0L) {
                    onLatencyMeasured?.invoke(System.currentTimeMillis() - lastPingSentMs)
                }
            }
        }
    }

    fun beginMicSession(sessionId: Int) {
        synchronized(micPcmBuffer) {
            micPcmBuffer.reset()
        }
        activeMicSessionId = sessionId
        micStartMs = System.currentTimeMillis()
        micSpeechDetected = false
    }

    fun finishMicSessionToWav(): String? {
        val sid = activeMicSessionId
        activeMicSessionId = 0
        val pcmBytes: ByteArray
        synchronized(micPcmBuffer) {
            pcmBytes = micPcmBuffer.toByteArray()
            micPcmBuffer.reset()
        }
        if (pcmBytes.isEmpty()) return null

        val dir = File(context.cacheDir, "audio_recordings").apply { if (!exists()) mkdirs() }
        val wavFile = File(dir, "robot_mic_${sid}_${System.currentTimeMillis()}.wav")
        writeWav16kMono(wavFile, pcmBytes)
        val durMs = ((pcmBytes.size / 2).toDouble() / SAMPLE_RATE * 1000.0).toLong()
        onMicRecordingCompleted?.invoke(sid, wavFile.absolutePath, durMs, wavFile.length())
        return wavFile.absolutePath
    }

    fun cancelMicSession() {
        val sid = activeMicSessionId
        activeMicSessionId = 0
        synchronized(micPcmBuffer) { micPcmBuffer.reset() }
        if (sid != 0) sendPacket(PKT_CANCEL, sid, ByteArray(0))
    }

    fun sendSpeakerPcm16k(sessionId: Int, pcm16kMono: ByteArray): Boolean {
        if (!isConnected) return false
        var offset = 0
        while (offset < pcm16kMono.size) {
            val len = minOf(640, pcm16kMono.size - offset)
            val chunk = pcm16kMono.copyOfRange(offset, offset + len)
            if (!sendPacket(PKT_SPK_PCM, sessionId, chunk)) return false
            offset += len
        }
        return sendPacket(PKT_SPK_END, sessionId, ByteArray(0))
    }

    fun sendCancel(sessionId: Int = 0) {
        sendPacket(PKT_CANCEL, sessionId, ByteArray(0))
    }

    fun sendPing() {
        lastPingSentMs = System.currentTimeMillis()
        sendPacket(PKT_PING, 0, ByteArray(0))
    }

    fun sendPacket(type: Byte, sessionId: Int, payload: ByteArray): Boolean {
        val keySpec = txKeySpec ?: return false
        if (!isConnected || payload.size > MAX_PAYLOAD) return false

        return try {
            synchronized(sendLock) {
                val seq = txCounter++
                val hdr = ByteArray(HEADER_BYTES)
                val bb = ByteBuffer.wrap(hdr).order(ByteOrder.LITTLE_ENDIAN)
                hdr[0] = 'V'.code.toByte()
                hdr[1] = 'L'.code.toByte()
                hdr[2] = 0x02
                hdr[3] = type
                bb.putInt(4, sessionId)
                for (i in 0 until 6) {
                    hdr[8 + i] = ((seq ushr (i * 8)) and 0xFF).toByte()
                }
                bb.putShort(14, payload.size.toShort())

                val nonce12 = buildGcmNonce12(txSalt4, seq)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
                    init(Cipher.ENCRYPT_MODE, keySpec, GCMParameterSpec(128, nonce12))
                    updateAAD(hdr)
                }
                val cipherAndTag = cipher.doFinal(payload)
                val out = outStream ?: return false
                out.write(hdr)
                out.write(cipherAndTag)
                out.flush()
            }
            true
        } catch (t: Throwable) {
            Log.w(TAG, "VoiceLink AEAD send failed: ${t.message}")
            disconnectInternal("Send failed: ${t.message}")
            false
        }
    }

    fun disconnect() {
        connecting.set(false)
        disconnectInternal(null)
    }

    private fun disconnectInternal(error: String?) {
        val wasConnected = isConnected
        isConnected = false
        readerJob?.cancel()
        readerJob = null
        try { socket?.close() } catch (_: Throwable) {}
        socket = null
        outStream = null
        txKeySpec = null
        rxKeySpec = null
        if (wasConnected || error != null) {
            onConnectionChanged?.invoke(false, error)
        }
    }

    private fun writeWav16kMono(file: File, pcmBytes: ByteArray) {
        val totalAudioLen = pcmBytes.size.toLong()
        val totalDataLen = totalAudioLen + 36
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray())
        header.putInt(totalDataLen.toInt())
        header.put("WAVE".toByteArray())
        header.put("fmt ".toByteArray())
        header.putInt(16)
        header.putShort(1)
        header.putShort(1)
        header.putInt(SAMPLE_RATE)
        header.putInt(SAMPLE_RATE * 2)
        header.putShort(2)
        header.putShort(16)
        header.put("data".toByteArray())
        header.putInt(totalAudioLen.toInt())
        RandomAccessFile(file, "rw").use { raf ->
            raf.setLength(0)
            raf.write(header.array())
            raf.write(pcmBytes)
        }
    }
}
