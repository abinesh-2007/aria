package com.aicompanion.app.ai_companion

import com.aicompanion.app.ai_companion.voice.WhisperCppEngine
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sin

class WhisperCppEngineTest {

    private fun buildPcm16Wav(sampleRate: Int, channels: Int, samples: ShortArray): ByteArray {
        val dataSize = samples.size * 2
        val byteRate = sampleRate * channels * 2
        val blockAlign = channels * 2
        val out = ByteArrayOutputStream(44 + dataSize)
        out.write("RIFF".toByteArray(Charsets.US_ASCII))
        out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(36 + dataSize).array())
        out.write("WAVE".toByteArray(Charsets.US_ASCII))
        out.write("fmt ".toByteArray(Charsets.US_ASCII))
        out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(16).array())
        out.write(ByteBuffer.allocate(2).order(ByteOrder.LITTLE_ENDIAN).putShort(1).array())
        out.write(ByteBuffer.allocate(2).order(ByteOrder.LITTLE_ENDIAN).putShort(channels.toShort()).array())
        out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(sampleRate).array())
        out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(byteRate).array())
        out.write(ByteBuffer.allocate(2).order(ByteOrder.LITTLE_ENDIAN).putShort(blockAlign.toShort()).array())
        out.write(ByteBuffer.allocate(2).order(ByteOrder.LITTLE_ENDIAN).putShort(16).array())
        out.write("data".toByteArray(Charsets.US_ASCII))
        out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(dataSize).array())
        val bb = ByteBuffer.allocate(dataSize).order(ByteOrder.LITTLE_ENDIAN)
        for (s in samples) bb.putShort(s)
        out.write(bb.array())
        return out.toByteArray()
    }

    @Test
    fun `missing model file is rejected cleanly`() = runBlocking {
        val engine = WhisperCppEngine()
        val result = engine.initialize("/nonexistent/path/ggml-small-q5_1.bin")
        assertEquals(false, result["initialized"])
        assertNotNull(result["error"])
        assertFalse(engine.isLoaded)
    }

    @Test
    fun `undersized or invalid model file is rejected cleanly`() = runBlocking {
        val tmp = File.createTempFile("bad_whisper", ".bin")
        try {
            tmp.writeBytes(byteArrayOf(1, 2, 3, 4))
            val engine = WhisperCppEngine()
            val result = engine.initialize(tmp.absolutePath)
            assertEquals(false, result["initialized"])
            assertFalse(engine.isLoaded)
        } finally {
            tmp.delete()
        }
    }

    @Test
    fun `transcribe fails gracefully when model is not loaded`() = runBlocking {
        val engine = WhisperCppEngine()
        val res = engine.transcribeWavFile("/nonexistent/audio.wav")
        assertFalse(res.success)
        assertNotNull(res.errorMessage)
    }

    @Test
    fun `readPcm16WavAsFloat decodes 16kHz mono WAV accurately`() {
        val engine = WhisperCppEngine()
        val samples = ShortArray(16000) { i ->
            (sin(2.0 * Math.PI * 440.0 * i / 16000.0) * 16000.0).toInt().toShort()
        }
        val tmp = File.createTempFile("test_16k", ".wav")
        try {
            tmp.writeBytes(buildPcm16Wav(16000, 1, samples))
            val floats = engine.readPcm16WavAsFloat(tmp)
            assertEquals(16000, floats.size)
            assertTrue(floats.any { it > 0.4f })
            assertTrue(floats.any { it < -0.4f })
        } finally {
            tmp.delete()
        }
    }

    @Test
    fun `readPcm16WavAsFloat resamples stereo 48kHz WAV to 16kHz mono`() {
        val engine = WhisperCppEngine()
        val frames = 48000
        val stereo = ShortArray(frames * 2) { 8000 }
        val tmp = File.createTempFile("test_48k", ".wav")
        try {
            tmp.writeBytes(buildPcm16Wav(48000, 2, stereo))
            val floats = engine.readPcm16WavAsFloat(tmp)
            assertEquals(16000, floats.size)
            assertTrue(floats[100] in 0.2f..0.3f)
        } finally {
            tmp.delete()
        }
    }

    @Test(expected = IllegalArgumentException::class)
    fun `readPcm16WavAsFloat rejects non-RIFF input`() {
        val engine = WhisperCppEngine()
        val tmp = File.createTempFile("invalid_wav", ".wav")
        try {
            tmp.writeBytes("NOT_A_WAV_FILE".toByteArray())
            engine.readPcm16WavAsFloat(tmp)
        } finally {
            tmp.delete()
        }
    }

    @Test
    fun `unload and getStatus are safe when uninitialized`() {
        val engine = WhisperCppEngine()
        engine.unload()
        val status = engine.getStatus()
        assertEquals(false, status["isLoaded"])
        assertEquals(WhisperCppEngine.TARGET_SAMPLE_RATE, status["sampleRate"])
    }
}
