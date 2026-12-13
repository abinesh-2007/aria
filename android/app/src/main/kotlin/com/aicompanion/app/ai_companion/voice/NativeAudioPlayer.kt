package com.aicompanion.app.ai_companion.voice

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.sin

/**
 * Native Android audio player using [AudioTrack] in streaming mode (`MODE_STREAM`).
 *
 * Supports playing complete WAV/PCM audio files and streaming real-time PCM audio chunks
 * (foundational for future low-latency speech synthesis). Manages audio focus cleanly
 * via [AudioManager].
 */
class NativeAudioPlayer(private val context: Context) : AudioManager.OnAudioFocusChangeListener {

    companion object {
        const val TAG = "NativeAudioPlayer"
        const val DEFAULT_SAMPLE_RATE = 16000
    }

    enum class PlaybackState {
        IDLE,
        BUFFERING,
        PLAYING,
        PAUSED,
        STOPPED,
        COMPLETED,
        ERROR
    }

    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var audioTrack: AudioTrack? = null
    private var playbackJob: Job? = null
    private val scope = CoroutineScope(Dispatchers.Default)

    @Volatile
    var currentState: PlaybackState = PlaybackState.IDLE
        private set

    private var audioFocusRequest: AudioFocusRequest? = null
    private var isDucked = false
    private var wasPlayingBeforeFocusLoss = false

    var onStateChanged: ((state: PlaybackState) -> Unit)? = null
    var onError: ((errorMessage: String) -> Unit)? = null

    /**
     * Plays a WAV or raw PCM audio file from storage through [AudioTrack].
     */
    @Synchronized
    fun playFile(filePath: String) {
        val file = File(filePath)
        if (!file.exists() || !file.canRead()) {
            val err = "Audio file does not exist or cannot be read: $filePath"
            Log.e(TAG, err)
            updateState(PlaybackState.ERROR)
            onError?.invoke(err)
            return
        }

        stop()

        if (!requestAudioFocus()) {
            val err = "Failed to gain audio focus for playback"
            Log.e(TAG, err)
            updateState(PlaybackState.ERROR)
            onError?.invoke(err)
            return
        }

        playbackJob = scope.launch(Dispatchers.IO) {
            runFilePlayback(file)
        }
    }

    private suspend fun runFilePlayback(file: File) = withContext(Dispatchers.IO) {
        var fis: FileInputStream? = null
        try {
            updateState(PlaybackState.BUFFERING)

            fis = FileInputStream(file)
            var sampleRate = DEFAULT_SAMPLE_RATE
            var channels = AudioFormat.CHANNEL_OUT_MONO
            var dataOffset = 0L

            // Parse WAV header if present
            if (file.name.endsWith(".wav", ignoreCase = true) && file.length() >= 44) {
                val header = ByteArray(44)
                fis.read(header)
                val buffer = ByteBuffer.wrap(header).order(ByteOrder.LITTLE_ENDIAN)
                val chunkId = String(header, 0, 4)
                val format = String(header, 8, 4)
                if (chunkId == "RIFF" && format == "WAVE") {
                    val numChannels = buffer.getShort(22).toInt()
                    sampleRate = buffer.getInt(24)
                    channels = if (numChannels == 2) AudioFormat.CHANNEL_OUT_STEREO else AudioFormat.CHANNEL_OUT_MONO
                    dataOffset = 44L
                } else {
                    // Not standard RIFF, reset to start
                    fis.close()
                    fis = FileInputStream(file)
                }
            }

            val minBufSize = AudioTrack.getMinBufferSize(
                sampleRate,
                channels,
                AudioFormat.ENCODING_PCM_16BIT
            )
            val bufferSize = maxOf(minBufSize * 2, 4096)

            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(sampleRate)
                        .setChannelMask(channels)
                        .build()
                )
                .setBufferSizeInBytes(bufferSize)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()

            synchronized(this@NativeAudioPlayer) {
                audioTrack = track
            }

            track.play()
            updateState(PlaybackState.PLAYING)

            val chunk = ByteArray(bufferSize)
            var bytesRead: Int

            while (isActive && currentState == PlaybackState.PLAYING || currentState == PlaybackState.PAUSED) {
                if (currentState == PlaybackState.PAUSED) {
                    Thread.sleep(50)
                    continue
                }

                bytesRead = fis.read(chunk)
                if (bytesRead <= 0) break

                var offset = 0
                while (offset < bytesRead && isActive && currentState == PlaybackState.PLAYING) {
                    val written = track.write(chunk, offset, bytesRead - offset)
                    if (written > 0) {
                        offset += written
                    } else {
                        Log.w(TAG, "AudioTrack write returned: $written")
                        break
                    }
                }
            }

            if (isActive && currentState == PlaybackState.PLAYING) {
                // Wait for the track to finish playing buffered frames
                track.stop()
                updateState(PlaybackState.COMPLETED)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error playing audio file: ${e.message}", e)
            updateState(PlaybackState.ERROR)
            onError?.invoke("Playback failed: ${e.message}")
        } finally {
            try {
                fis?.close()
            } catch (t: Throwable) {
                Log.w(TAG, "Failed to close input stream: ${t.message}")
            }
            abandonAudioFocus()
            synchronized(this@NativeAudioPlayer) {
                audioTrack?.release()
                audioTrack = null
            }
        }
    }

    /**
     * Initializes streaming mode for incoming PCM chunks (foundational for streaming TTS).
     */
    @Synchronized
    fun prepareStream(sampleRate: Int = DEFAULT_SAMPLE_RATE): Boolean {
        stop()

        if (!requestAudioFocus()) {
            val err = "Failed to gain audio focus for streaming playback"
            Log.e(TAG, err)
            updateState(PlaybackState.ERROR)
            onError?.invoke(err)
            return false
        }

        try {
            val minBufSize = AudioTrack.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            val bufferSize = maxOf(minBufSize * 2, 4096)

            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(sampleRate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setBufferSizeInBytes(bufferSize)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()

            audioTrack = track
            track.play()
            updateState(PlaybackState.PLAYING)
            return true
        } catch (e: Exception) {
            val err = "Failed to initialize AudioTrack stream: ${e.message}"
            Log.e(TAG, err, e)
            updateState(PlaybackState.ERROR)
            onError?.invoke(err)
            abandonAudioFocus()
            return false
        }
    }

    /**
     * Writes raw 16-bit PCM chunk to the active streaming [AudioTrack].
     */
    @Synchronized
    fun writeChunk(pcmBytes: ByteArray): Int {
        val track = audioTrack ?: return -1
        if (currentState != PlaybackState.PLAYING) return -1
        return track.write(pcmBytes, 0, pcmBytes.size)
    }

    /**
     * Gracefully completes a streaming [AudioTrack] session without flushing
     * buffered tail audio, releases native resources, and abandons audio focus.
     */
    @Synchronized
    fun finishStream() {
        val track = audioTrack
        try {
            if (track != null && track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                // Calling stop() without pause()/flush() lets MODE_STREAM drain buffered audio
                track.stop()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Error finishing AudioTrack stream: ${t.message}")
        } finally {
            try {
                track?.release()
            } catch (t: Throwable) {
                Log.w(TAG, "Error releasing finished AudioTrack: ${t.message}")
            }
            audioTrack = null
        }

        abandonAudioFocus()
        if (currentState == PlaybackState.PLAYING || currentState == PlaybackState.BUFFERING) {
            updateState(PlaybackState.COMPLETED)
        }
    }

    /**
     * Pauses audio playback.
     */
    @Synchronized
    fun pause() {
        if (currentState == PlaybackState.PLAYING) {
            audioTrack?.pause()
            updateState(PlaybackState.PAUSED)
        }
    }

    /**
     * Resumes paused audio playback.
     */
    @Synchronized
    fun resume() {
        if (currentState == PlaybackState.PAUSED) {
            audioTrack?.play()
            updateState(PlaybackState.PLAYING)
        }
    }

    /**
     * Stops and cancels audio playback immediately.
     */
    @Synchronized
    fun stop() {
        playbackJob?.cancel()
        playbackJob = null

        try {
            audioTrack?.pause()
            audioTrack?.flush()
            audioTrack?.stop()
        } catch (t: Throwable) {
            Log.w(TAG, "Error stopping AudioTrack: ${t.message}")
        } finally {
            audioTrack?.release()
            audioTrack = null
        }

        abandonAudioFocus()
        if (currentState != PlaybackState.IDLE) {
            updateState(PlaybackState.STOPPED)
        }
    }

    /**
     * Generates a 440 Hz test sine wave WAV file in cache to verify speaker output
     * completely offline without needing TTS or STT engines.
     */
    fun generateTestToneWav(durationMs: Int = 1000, frequencyHz: Int = 440): String {
        val cacheDir = File(context.cacheDir, "audio_recordings")
        if (!cacheDir.exists()) cacheDir.mkdirs()
        val testFile = File(cacheDir, "test_tone_${System.currentTimeMillis()}.wav")

        val sampleRate = DEFAULT_SAMPLE_RATE
        val totalSamples = (sampleRate * (durationMs / 1000.0)).toInt()
        val totalAudioBytes = totalSamples * 2

        val raf = RandomAccessFile(testFile, "rw")
        try {
            // Write 44-byte WAV header
            val header = ByteBuffer.allocate(44).apply {
                order(ByteOrder.LITTLE_ENDIAN)
                put("RIFF".toByteArray())
                putInt(totalAudioBytes + 36)
                put("WAVE".toByteArray())
                put("fmt ".toByteArray())
                putInt(16) // Subchunk1Size
                putShort(1.toShort()) // PCM format
                putShort(1.toShort()) // Mono
                putInt(sampleRate)
                putInt(sampleRate * 2) // ByteRate
                putShort(2.toShort()) // BlockAlign
                putShort(16.toShort()) // BitsPerSample
                put("data".toByteArray())
                putInt(totalAudioBytes)
            }
            raf.write(header.array())

            // Generate sine wave samples
            val pcmData = ByteBuffer.allocate(totalAudioBytes).order(ByteOrder.LITTLE_ENDIAN)
            val amplitude = 28000 // near full-scale 16-bit
            for (i in 0 until totalSamples) {
                val angle = 2.0 * PI * i * frequencyHz / sampleRate
                val sample = (sin(angle) * amplitude).toInt().coerceIn(-32768, 32767).toShort()
                pcmData.putShort(sample)
            }
            raf.write(pcmData.array())
        } finally {
            raf.close()
        }

        Log.i(TAG, "Generated test tone WAV: ${testFile.absolutePath} (${testFile.length()} bytes)")
        return testFile.absolutePath
    }

    @Synchronized
    fun release() {
        stop()
    }

    private fun updateState(newState: PlaybackState) {
        currentState = newState
        scope.launch(Dispatchers.Main) {
            onStateChanged?.invoke(newState)
        }
    }

    private fun requestAudioFocus(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                .setOnAudioFocusChangeListener(this)
                .build()
            audioFocusRequest = request
            val result = audioManager.requestAudioFocus(request)
            return result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            val result = audioManager.requestAudioFocus(
                this,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
            )
            return result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let {
                audioManager.abandonAudioFocusRequest(it)
                audioFocusRequest = null
            }
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(this)
        }
    }

    override fun onAudioFocusChange(focusChange: Int) {
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                Log.w(TAG, "Audio focus lost permanently. Stopping playback.")
                stop()
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                Log.w(TAG, "Audio focus lost transiently. Pausing playback.")
                if (currentState == PlaybackState.PLAYING) {
                    wasPlayingBeforeFocusLoss = true
                    pause()
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                Log.i(TAG, "Audio focus loss transient can duck. Lowering volume.")
                isDucked = true
                audioTrack?.setVolume(0.2f)
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                Log.i(TAG, "Audio focus regained.")
                if (isDucked) {
                    isDucked = false
                    audioTrack?.setVolume(1.0f)
                }
                if (wasPlayingBeforeFocusLoss) {
                    wasPlayingBeforeFocusLoss = false
                    resume()
                }
            }
        }
    }
}
