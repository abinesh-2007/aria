package com.aicompanion.app.ai_companion

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.StatFs
import android.provider.OpenableColumns
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Native platform channel handling video file selection via Android Storage Access Framework
 * and chronological keyframe extraction using MediaMetadataRetriever with duplicate suppression,
 * resizing, and deterministic memory/cache cleanup.
 */
class VideoPlatformChannel(
    private val context: Context,
    private var activityProvider: (() -> Activity?)? = null
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.aicompanion.app/video_engine"
        const val REQUEST_CODE_PICK_VIDEO = 4201
        private const val TAG = "VideoPlatformChannel"
        private const val DEFAULT_MAX_DURATION_SECONDS = 120
        private const val DEFAULT_MAX_FRAMES = 4
        private const val DEFAULT_MAX_DIMENSION_PX = 768
        private const val DUPLICATE_MAD_THRESHOLD = 6.0
    }

    private val scope = CoroutineScope(Dispatchers.Main)
    private var pendingPickResult: MethodChannel.Result? = null
    private val isCancelled = AtomicBoolean(false)

    fun register(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
    }

    fun setActivityProvider(provider: () -> Activity?) {
        activityProvider = provider
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickVideoFile" -> {
                val activity = activityProvider?.invoke()
                if (activity == null) {
                    result.error("NO_ACTIVITY", "Host activity is not available", null)
                    return
                }

                pendingPickResult = result
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "video/*"
                        putExtra(
                            Intent.EXTRA_MIME_TYPES,
                            arrayOf("video/mp4", "video/quicktime")
                        )
                    }
                    activity.startActivityForResult(intent, REQUEST_CODE_PICK_VIDEO)
                } catch (e: Exception) {
                    pendingPickResult = null
                    Log.e(TAG, "Error launching video picker: ${e.message}", e)
                    result.error("PICKER_ERROR", e.message, null)
                }
            }

            "extractVideoMetadataAndKeyframes" -> {
                val videoPath = call.argument<String>("videoPath") ?: ""
                val maxDurationSeconds =
                    call.argument<Int>("maxDurationSeconds") ?: DEFAULT_MAX_DURATION_SECONDS
                val maxFrames = call.argument<Int>("maxFrames") ?: DEFAULT_MAX_FRAMES
                val maxDimensionPx =
                    call.argument<Int>("maxDimensionPx") ?: DEFAULT_MAX_DIMENSION_PX

                isCancelled.set(false)

                scope.launch {
                    val res = extractKeyframesAsync(
                        videoPath = videoPath,
                        maxDurationSeconds = maxDurationSeconds,
                        maxFrames = maxFrames,
                        maxDimensionPx = maxDimensionPx
                    )
                    if (res.containsKey("error")) {
                        result.error(
                            res["errorCode"]?.toString() ?: "EXTRACTION_ERROR",
                            res["error"]?.toString(),
                            null
                        )
                    } else {
                        result.success(res)
                    }
                }
            }

            "cancelVideoProcessing" -> {
                isCancelled.set(true)
                result.success(true)
            }

            "cleanupVideoFrames" -> {
                val framePaths = call.argument<List<String>>("framePaths") ?: emptyList()
                val videoCachePath = call.argument<String>("videoCachePath")
                scope.launch {
                    withContext(Dispatchers.IO) {
                        cleanupPaths(framePaths, videoCachePath)
                    }
                    result.success(true)
                }
            }

            else -> result.notImplemented()
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE_PICK_VIDEO) return false

        val result = pendingPickResult
        pendingPickResult = null
        if (result == null) return true

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result.success(null) // User cancelled
            return true
        }

        val uri = data.data!!
        scope.launch {
            val copied = copyUriToCacheAsync(uri)
            if (copied.containsKey("error")) {
                result.error(
                    copied["errorCode"]?.toString() ?: "COPY_ERROR",
                    copied["error"]?.toString(),
                    null
                )
            } else {
                result.success(copied)
            }
        }
        return true
    }

    private suspend fun copyUriToCacheAsync(uri: Uri): Map<String, Any> =
        withContext(Dispatchers.IO) {
            try {
                var displayName = "video_${System.currentTimeMillis()}.mp4"
                var fileSize = -1L
                val mimeType = context.contentResolver.getType(uri) ?: ""

                context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (nameIdx != -1) {
                            cursor.getString(nameIdx)?.let { displayName = it }
                        }
                        val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                        if (sizeIdx != -1 && !cursor.isNull(sizeIdx)) {
                            fileSize = cursor.getLong(sizeIdx)
                        }
                    }
                }

                if (fileSize == 0L) {
                    return@withContext mapOf(
                        "errorCode" to "EMPTY_FILE",
                        "error" to "The selected video file is empty."
                    )
                }

                // Check available cache storage
                val videoCacheDir = File(context.cacheDir, "videos").apply {
                    if (!exists()) mkdirs()
                }
                val statFs = StatFs(videoCacheDir.absolutePath)
                val availableBytes = statFs.availableBytes
                if (fileSize > 0 && fileSize > availableBytes - (10 * 1024 * 1024)) {
                    return@withContext mapOf(
                        "errorCode" to "INSUFFICIENT_STORAGE",
                        "error" to "Not enough device storage space to process this video."
                    )
                }

                val sanitizedName = displayName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                val destFile = File(
                    videoCacheDir,
                    "${System.currentTimeMillis()}_$sanitizedName"
                )

                val inputStream = context.contentResolver.openInputStream(uri)
                    ?: return@withContext mapOf(
                        "errorCode" to "INACCESSIBLE_FILE",
                        "error" to "Could not open the selected video file."
                    )

                inputStream.use { input ->
                    FileOutputStream(destFile).use { output ->
                        val buffer = ByteArray(16 * 1024)
                        var bytesRead: Int
                        while (input.read(buffer).also { bytesRead = it } != -1) {
                            output.write(buffer, 0, bytesRead)
                        }
                        output.flush()
                    }
                }

                val actualSize = destFile.length()
                if (actualSize <= 0L) {
                    destFile.delete()
                    return@withContext mapOf(
                        "errorCode" to "EMPTY_FILE",
                        "error" to "The selected video file is empty."
                    )
                }

                mapOf(
                    "path" to destFile.absolutePath,
                    "name" to displayName,
                    "size" to actualSize,
                    "mimeType" to mimeType
                )
            } catch (e: Exception) {
                Log.e(TAG, "Failed to copy video URI to cache: ${e.message}", e)
                val isSpace = e.message?.contains("ENOSPC", ignoreCase = true) == true ||
                    e.message?.contains("space", ignoreCase = true) == true
                mapOf(
                    "errorCode" to if (isSpace) "INSUFFICIENT_STORAGE" else "COPY_ERROR",
                    "error" to if (isSpace) {
                        "Not enough storage space to import this video."
                    } else {
                        "Failed to import selected video."
                    }
                )
            }
        }

    private suspend fun extractKeyframesAsync(
        videoPath: String,
        maxDurationSeconds: Int,
        maxFrames: Int,
        maxDimensionPx: Int
    ): Map<String, Any> = withContext(Dispatchers.IO) {
        val videoFile = File(videoPath)
        if (!videoFile.exists()) {
            return@withContext mapOf(
                "errorCode" to "INACCESSIBLE_FILE",
                "error" to "Video file could not be accessed."
            )
        }
        if (videoFile.length() <= 0L) {
            return@withContext mapOf(
                "errorCode" to "EMPTY_FILE",
                "error" to "The selected video file is empty (0 bytes)."
            )
        }

        val retriever = MediaMetadataRetriever()
        val sessionId = "vid_${System.currentTimeMillis()}"
        val frameDir = File(context.cacheDir, "video_frames/$sessionId").apply {
            if (!exists()) mkdirs()
        }

        try {
            try {
                retriever.setDataSource(videoPath)
            } catch (e: Exception) {
                Log.w(TAG, "MediaMetadataRetriever failed to open video: ${e.message}")
                return@withContext mapOf(
                    "errorCode" to "CORRUPTED_VIDEO",
                    "error" to "This video file appears corrupted or uses an unsupported codec."
                )
            }

            val hasVideo = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO)
            if (!"yes".equals(hasVideo, ignoreCase = true)) {
                return@withContext mapOf(
                    "errorCode" to "UNSUPPORTED_FORMAT",
                    "error" to "No decodable video track found in this file."
                )
            }

            val durationStr = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
            val durationMs = durationStr?.toLongOrNull() ?: 0L
            if (durationMs <= 0L) {
                return@withContext mapOf(
                    "errorCode" to "CORRUPTED_VIDEO",
                    "error" to "Could not determine video duration. The file may be corrupted."
                )
            }

            if (durationMs > maxDurationSeconds * 1000L) {
                val formattedActual = formatDurationMs(durationMs)
                return@withContext mapOf(
                    "errorCode" to "DURATION_EXCEEDED",
                    "error" to "Video duration ($formattedActual) exceeds the $maxDurationSeconds-second limit."
                )
            }

            val videoWidth = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toIntOrNull() ?: 0
            val videoHeight = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toIntOrNull() ?: 0
            val mimeType = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE) ?: "video/mp4"

            val targetCount = computeTargetFrameCount(durationMs, maxFrames.coerceIn(1, 4))
            val sampleTimestampsMs = computeSampleTimestampsMs(durationMs, targetCount)

            val extractedFrames = mutableListOf<Map<String, Any>>()
            var previousSignature: IntArray? = null

            for ((idx, baseTsMs) in sampleTimestampsMs.withIndex()) {
                if (isCancelled.get()) {
                    frameDir.deleteRecursively()
                    return@withContext mapOf(
                        "errorCode" to "CANCELLED",
                        "error" to "Video processing was cancelled."
                    )
                }

                var candidateTsMs = baseTsMs
                var frameBitmap: Bitmap? = retrieveFrameSafely(retriever, candidateTsMs * 1000L)

                if (frameBitmap == null) {
                    continue
                }

                // Duplicate frame suppression: if nearly identical to previous frame, probe slightly ahead
                var currentSig = computeThumbnailSignature(frameBitmap)
                if (previousSignature != null &&
                    computeMeanAbsoluteDiff(previousSignature, currentSig) < DUPLICATE_MAD_THRESHOLD
                ) {
                    val altTsMs = min(durationMs - 100L, candidateTsMs + 1500L)
                    if (altTsMs > candidateTsMs + 300L) {
                        val altBitmap = retrieveFrameSafely(retriever, altTsMs * 1000L)
                        if (altBitmap != null) {
                            val altSig = computeThumbnailSignature(altBitmap)
                            if (computeMeanAbsoluteDiff(previousSignature, altSig) >= DUPLICATE_MAD_THRESHOLD) {
                                frameBitmap.recycle()
                                frameBitmap = altBitmap
                                currentSig = altSig
                                candidateTsMs = altTsMs
                            } else {
                                altBitmap.recycle()
                                // Still nearly identical; skip duplicate unless we have 0 frames
                                if (extractedFrames.isNotEmpty()) {
                                    frameBitmap.recycle()
                                    continue
                                }
                            }
                        }
                    } else if (extractedFrames.isNotEmpty()) {
                        frameBitmap.recycle()
                        continue
                    }
                }

                previousSignature = currentSig

                var scaledBitmap: Bitmap? = null
                try {
                    scaledBitmap = scaleBitmapProportionally(frameBitmap, maxDimensionPx)
                    val outFile = File(frameDir, "frame_${extractedFrames.size + 1}.jpg")
                    FileOutputStream(outFile).use { fos ->
                        scaledBitmap.compress(Bitmap.CompressFormat.JPEG, 85, fos)
                        fos.flush()
                    }

                    extractedFrames.add(
                        mapOf(
                            "index" to (extractedFrames.size + 1),
                            "timestampMs" to candidateTsMs,
                            "formattedTimestamp" to formatDurationMs(candidateTsMs),
                            "framePath" to outFile.absolutePath,
                            "width" to scaledBitmap.width,
                            "height" to scaledBitmap.height,
                            "fileSizeBytes" to outFile.length()
                        )
                    )
                } finally {
                    if (scaledBitmap != null && scaledBitmap != frameBitmap) {
                        scaledBitmap.recycle()
                    }
                    frameBitmap.recycle()
                }
            }

            if (extractedFrames.isEmpty()) {
                frameDir.deleteRecursively()
                return@withContext mapOf(
                    "errorCode" to "EXTRACTION_FAILED",
                    "error" to "Could not extract any decodable frames from this video."
                )
            }

            mapOf(
                "durationMs" to durationMs,
                "width" to videoWidth,
                "height" to videoHeight,
                "mimeType" to mimeType,
                "frames" to extractedFrames
            )
        } catch (e: Exception) {
            Log.e(TAG, "Keyframe extraction failed: ${e.message}", e)
            frameDir.deleteRecursively()
            mapOf(
                "errorCode" to "EXTRACTION_FAILED",
                "error" to "Failed to extract keyframes from the selected video."
            )
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {}
        }
    }

    private fun retrieveFrameSafely(retriever: MediaMetadataRetriever, timeUs: Long): Bitmap? {
        return try {
            retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
        } catch (e: Exception) {
            Log.w(TAG, "Failed retrieving frame at ${timeUs}us: ${e.message}")
            null
        }
    }

    private fun computeTargetFrameCount(durationMs: Long, maxFrames: Int): Int {
        val seconds = durationMs / 1000.0
        val desired = when {
            seconds < 2.0 -> 1
            seconds < 5.0 -> 2
            seconds < 15.0 -> 3
            else -> 4
        }
        return min(desired, maxFrames)
    }

    private fun computeSampleTimestampsMs(durationMs: Long, count: Int): List<Long> {
        if (count <= 1) return listOf(max(0L, (durationMs * 0.2).toLong()))
        val fractions = when (count) {
            2 -> listOf(0.20, 0.75)
            3 -> listOf(0.15, 0.50, 0.85)
            else -> listOf(0.10, 0.35, 0.65, 0.90)
        }
        return fractions.map { frac ->
            (durationMs * frac).toLong().coerceIn(0L, max(0L, durationMs - 50L))
        }
    }

    private fun scaleBitmapProportionally(source: Bitmap, maxDimensionPx: Int): Bitmap {
        val width = source.width
        val height = source.height
        val longest = max(width, height)
        if (longest <= maxDimensionPx) return source

        val scale = maxDimensionPx.toFloat() / longest.toFloat()
        val targetW = max(1, (width * scale).roundToInt())
        val targetH = max(1, (height * scale).roundToInt())
        return Bitmap.createScaledBitmap(source, targetW, targetH, true)
    }

    private fun computeThumbnailSignature(bitmap: Bitmap): IntArray {
        val thumb = Bitmap.createScaledBitmap(bitmap, 16, 16, true)
        val pixels = IntArray(256)
        thumb.getPixels(pixels, 0, 16, 0, 0, 16, 16)
        if (thumb != bitmap) {
            thumb.recycle()
        }
        return IntArray(256) { i ->
            val p = pixels[i]
            val r = Color.red(p)
            val g = Color.green(p)
            val b = Color.blue(p)
            (0.299 * r + 0.587 * g + 0.114 * b).roundToInt()
        }
    }

    private fun computeMeanAbsoluteDiff(a: IntArray, b: IntArray): Double {
        var sum = 0L
        val len = min(a.size, b.size)
        for (i in 0 until len) {
            sum += abs(a[i] - b[i])
        }
        return sum.toDouble() / len.toDouble()
    }

    private fun formatDurationMs(ms: Long): String {
        val totalSeconds = max(0L, ms / 1000L)
        val minutes = totalSeconds / 60L
        val seconds = totalSeconds % 60L
        return String.format(Locale.US, "%02d:%02d", minutes, seconds)
    }

    private fun cleanupPaths(framePaths: List<String>, videoCachePath: String?) {
        val parentDirs = mutableSetOf<File>()
        for (path in framePaths) {
            try {
                val f = File(path)
                if (f.exists()) {
                    f.parentFile?.let { parentDirs.add(it) }
                    f.delete()
                }
            } catch (_: Exception) {}
        }
        for (dir in parentDirs) {
            try {
                if (dir.exists() && dir.absolutePath.contains("video_frames")) {
                    dir.deleteRecursively()
                }
            } catch (_: Exception) {}
        }
        if (!videoCachePath.isNullOrBlank()) {
            try {
                val vf = File(videoCachePath)
                if (vf.exists() && vf.absolutePath.contains("${File.separator}videos${File.separator}")) {
                    vf.delete()
                }
            } catch (_: Exception) {}
        }
    }
}
