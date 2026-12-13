package com.aicompanion.app.ai_companion.voice

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt

/**
 * Native Android audio recorder using [AudioRecord] for high-fidelity,
 * 16 kHz mono 16-bit PCM audio capture suitable for on-device speech processing.
 *
 * Emits audio into standard WAV containers with valid 44-byte RIFF headers.
 */
class NativeAudioRecorder(private val context: Context) {

    companion object {
        const val TAG = "NativeAudioRecorder"
        const val SAMPLE_RATE = 16000
        const val CHANNEL_CONFIG = AudioFormat.CHANNEL_IN_MONO
        const val AUDIO_ENCODING = AudioFormat.ENCODING_PCM_16BIT
        const val BYTES_PER_SAMPLE = 2
        const val CHANNELS = 1
        const val DEFAULT_MAX_DURATION_SECONDS = 60
    }

    enum class State {
        IDLE,
        RECORDING,
        STOPPING,
        ERROR
    }

    private var audioRecord: AudioRecord? = null
    private var recordingJob: Job? = null
    private val scope = CoroutineScope(Dispatchers.Default)

    @Volatile
    private var currentState: State = State.IDLE

    private var currentOutputFile: File? = null
    private var currentStartTimeMs: Long = 0L

    var onProgress: ((durationMs: Long, amplitude: Double) -> Unit)? = null
    var onAutoMaxDurationReached: ((filePath: String, durationMs: Long, fileSizeBytes: Long) -> Unit)? = null
    var onError: ((errorMessage: String) -> Unit)? = null

    val isRecording: Boolean
        get() = currentState == State.RECORDING

    /**
     * Starts audio capture into a new WAV file in the cache directory.
     *
     * @param maxDurationSeconds Maximum recording limit before auto-stopping (default 60s).
     * @return Path to the newly created target WAV file.
     */
    @SuppressLint("MissingPermission")
    @Synchronized
    fun startRecording(maxDurationSeconds: Int = DEFAULT_MAX_DURATION_SECONDS): String {
        if (currentState == State.RECORDING) {
            Log.w(TAG, "Already recording. Ignoring start request.")
            return currentOutputFile?.absolutePath ?: ""
        }

        val minBufSize = AudioRecord.getMinBufferSize(SAMPLE_RATE, CHANNEL_CONFIG, AUDIO_ENCODING)
        if (minBufSize == AudioRecord.ERROR || minBufSize == AudioRecord.ERROR_BAD_VALUE) {
            val err = "AudioRecord minBufferSize error: $minBufSize"
            Log.e(TAG, err)
            currentState = State.ERROR
            onError?.invoke(err)
            throw IllegalStateException(err)
        }

        val bufferSize = maxOf(minBufSize * 2, 4096)

        val recordInstance: AudioRecord
        try {
            // Attempt VOICE_RECOGNITION audio source for beamforming/noise reduction; fall back to MIC
            recordInstance = try {
                AudioRecord(
                    MediaRecorder.AudioSource.VOICE_RECOGNITION,
                    SAMPLE_RATE,
                    CHANNEL_CONFIG,
                    AUDIO_ENCODING,
                    bufferSize
                )
            } catch (t: Throwable) {
                Log.w(TAG, "VOICE_RECOGNITION source unavailable, falling back to MIC: ${t.message}")
                AudioRecord(
                    MediaRecorder.AudioSource.MIC,
                    SAMPLE_RATE,
                    CHANNEL_CONFIG,
                    AUDIO_ENCODING,
                    bufferSize
                )
            }
        } catch (e: Exception) {
            val err = "Failed to initialize AudioRecord: ${e.message}"
            Log.e(TAG, err, e)
            currentState = State.ERROR
            onError?.invoke(err)
            throw e
        }

        if (recordInstance.state != AudioRecord.STATE_INITIALIZED) {
            recordInstance.release()
            val err = "AudioRecord failed to initialize (hardware busy or permission issue)"
            Log.e(TAG, err)
            currentState = State.ERROR
            onError?.invoke(err)
            throw IllegalStateException(err)
        }

        val cacheDir = File(context.cacheDir, "audio_recordings")
        if (!cacheDir.exists()) {
            cacheDir.mkdirs()
        }
        val outputFile = File(cacheDir, "rec_${System.currentTimeMillis()}.wav")
        currentOutputFile = outputFile
        audioRecord = recordInstance

        try {
            recordInstance.startRecording()
        } catch (e: Exception) {
            recordInstance.release()
            audioRecord = null
            currentState = State.ERROR
            val err = "Failed to start AudioRecord: ${e.message}"
            Log.e(TAG, err, e)
            onError?.invoke(err)
            throw e
        }

        currentState = State.RECORDING
        currentStartTimeMs = System.currentTimeMillis()

        recordingJob = scope.launch(Dispatchers.IO) {
            runRecordingLoop(recordInstance, outputFile, bufferSize, maxDurationSeconds * 1000L)
        }

        return outputFile.absolutePath
    }

    private suspend fun runRecordingLoop(
        record: AudioRecord,
        outputFile: File,
        bufferSize: Int,
        maxDurationMs: Long
    ) = withContext(Dispatchers.IO) {
        val fos = FileOutputStream(outputFile)
        var totalAudioBytes = 0L

        try {
            // Write placeholder 44-byte WAV header
            val placeholderHeader = ByteArray(44)
            fos.write(placeholderHeader)

            val audioBuffer = ByteArray(bufferSize)
            var lastProgressEmitMs = 0L

            while (isActive && currentState == State.RECORDING) {
                val bytesRead = record.read(audioBuffer, 0, audioBuffer.size)
                if (bytesRead > 0) {
                    fos.write(audioBuffer, 0, bytesRead)
                    totalAudioBytes += bytesRead

                    val elapsedMs = System.currentTimeMillis() - currentStartTimeMs

                    // Calculate RMS amplitude normalized between 0.0 and 1.0
                    val now = System.currentTimeMillis()
                    if (now - lastProgressEmitMs >= 100L) {
                        lastProgressEmitMs = now
                        val amplitude = calculateRmsAmplitude(audioBuffer, bytesRead)
                        onProgress?.invoke(elapsedMs, amplitude)
                    }

                    // Check max duration cap
                    if (elapsedMs >= maxDurationMs) {
                        Log.i(TAG, "Max recording duration cap reached ($elapsedMs ms). Auto-stopping.")
                        withContext(Dispatchers.Main) {
                            val result = stopRecordingInternal(record, outputFile, fos, totalAudioBytes)
                            onAutoMaxDurationReached?.invoke(
                                result.first,
                                result.second,
                                result.third
                            )
                        }
                        return@withContext
                    }
                } else if (bytesRead == AudioRecord.ERROR_INVALID_OPERATION || bytesRead == AudioRecord.ERROR_BAD_VALUE) {
                    Log.e(TAG, "AudioRecord read error: $bytesRead")
                    break
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Exception in recording loop: ${e.message}", e)
            onError?.invoke("Audio recording loop failed: ${e.message}")
        } finally {
            try {
                fos.flush()
                fos.close()
            } catch (t: Throwable) {
                Log.w(TAG, "Failed to close FileOutputStream cleanly: ${t.message}")
            }
            writeWavHeader(outputFile, totalAudioBytes)
        }
    }

    /**
     * Stops the active recording session and updates the WAV header.
     *
     * @return Triple of (filePath, durationMs, fileSizeBytes)
     */
    @Synchronized
    fun stopRecording(): Triple<String, Long, Long> {
        if (currentState != State.RECORDING && currentState != State.STOPPING) {
            Log.w(TAG, "Not currently recording. stopRecording called in state: $currentState")
            val path = currentOutputFile?.absolutePath ?: ""
            val size = currentOutputFile?.length() ?: 0L
            return Triple(path, 0L, size)
        }

        currentState = State.STOPPING
        recordingJob?.cancel()
        recordingJob = null

        val record = audioRecord
        val file = currentOutputFile ?: throw IllegalStateException("Output file is null")

        try {
            record?.stop()
        } catch (e: Exception) {
            Log.w(TAG, "Error stopping AudioRecord: ${e.message}")
        } finally {
            record?.release()
            audioRecord = null
        }

        val elapsedMs = System.currentTimeMillis() - currentStartTimeMs
        val fileSizeBytes = if (file.exists()) file.length() else 0L
        val audioBytes = maxOf(0L, fileSizeBytes - 44L)

        writeWavHeader(file, audioBytes)

        currentState = State.IDLE
        Log.i(TAG, "Recording stopped: ${file.absolutePath}, duration: ${elapsedMs}ms, size: ${fileSizeBytes}B")
        return Triple(file.absolutePath, elapsedMs, fileSizeBytes)
    }

    private fun stopRecordingInternal(
        record: AudioRecord,
        file: File,
        fos: FileOutputStream,
        audioBytes: Long
    ): Triple<String, Long, Long> {
        currentState = State.STOPPING
        recordingJob?.cancel()
        recordingJob = null

        try {
            record.stop()
        } catch (t: Throwable) {
            Log.w(TAG, "Error stopping record internal: ${t.message}")
        } finally {
            record.release()
            audioRecord = null
        }

        try {
            fos.flush()
            fos.close()
        } catch (t: Throwable) {
            Log.w(TAG, "Error closing stream internal: ${t.message}")
        }

        writeWavHeader(file, audioBytes)
        val elapsedMs = System.currentTimeMillis() - currentStartTimeMs
        val fileSizeBytes = if (file.exists()) file.length() else 0L

        currentState = State.IDLE
        return Triple(file.absolutePath, elapsedMs, fileSizeBytes)
    }

    /**
     * Cancels recording and immediately deletes the temporary audio file.
     */
    @Synchronized
    fun cancelRecording(): Boolean {
        if (currentState == State.IDLE) return true

        currentState = State.STOPPING
        recordingJob?.cancel()
        recordingJob = null

        try {
            audioRecord?.stop()
        } catch (t: Throwable) {
            Log.w(TAG, "Error stopping AudioRecord on cancel: ${t.message}")
        } finally {
            audioRecord?.release()
            audioRecord = null
        }

        val file = currentOutputFile
        var deleted = false
        if (file != null && file.exists()) {
            deleted = file.delete()
            Log.i(TAG, "Cancelled recording and deleted temp file: ${file.absolutePath} (deleted=$deleted)")
        }

        currentOutputFile = null
        currentState = State.IDLE
        return deleted
    }

    /**
     * Cleans up all orphaned temporary recordings in the cache.
     */
    fun cleanTemporaryFiles(): Int {
        val cacheDir = File(context.cacheDir, "audio_recordings")
        if (!cacheDir.exists() || !cacheDir.isDirectory) return 0
        var count = 0
        cacheDir.listFiles()?.forEach { f ->
            if (f.isFile && f.name.endsWith(".wav") && f != currentOutputFile) {
                if (f.delete()) count++
            }
        }
        return count
    }

    /**
     * Releases all native resources.
     */
    @Synchronized
    fun release() {
        cancelRecording()
    }

    private fun calculateRmsAmplitude(buffer: ByteArray, bytesRead: Int): Double {
        if (bytesRead < 2) return 0.0
        var sum = 0.0
        val sampleCount = bytesRead / 2
        for (i in 0 until sampleCount) {
            val sample = (buffer[i * 2 + 1].toInt() shl 8) or (buffer[i * 2].toInt() and 0xFF)
            sum += sample.toLong() * sample.toLong()
        }
        val rms = sqrt(sum / sampleCount)
        // Normalize RMS from 0..32767 to 0.0..1.0
        return (rms / 32767.0).coerceIn(0.0, 1.0)
    }

    private fun writeWavHeader(wavFile: File, totalAudioBytes: Long) {
        if (!wavFile.exists() || totalAudioBytes <= 0) return
        try {
            val raf = RandomAccessFile(wavFile, "rw")
            raf.seek(0)

            val totalDataLen = totalAudioBytes + 36
            val byteRate = SAMPLE_RATE * CHANNELS * BYTES_PER_SAMPLE
            val blockAlign = CHANNELS * BYTES_PER_SAMPLE

            val header = ByteBuffer.allocate(44).apply {
                order(ByteOrder.LITTLE_ENDIAN)
                put("RIFF".toByteArray())
                putInt(totalDataLen.toInt())
                put("WAVE".toByteArray())
                put("fmt ".toByteArray())
                putInt(16) // Subchunk1Size for PCM
                putShort(1.toShort()) // AudioFormat = 1 (PCM)
                putShort(CHANNELS.toShort())
                putInt(SAMPLE_RATE)
                putInt(byteRate)
                putShort(blockAlign.toShort())
                putShort((BYTES_PER_SAMPLE * 8).toShort())
                put("data".toByteArray())
                putInt(totalAudioBytes.toInt())
            }

            raf.write(header.array())
            raf.close()
        } catch (e: Exception) {
            Log.e(TAG, "Failed to write WAV header to ${wavFile.name}: ${e.message}", e)
        }
    }
}
