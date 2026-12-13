package com.aicompanion.app.ai_companion.download

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.IBinder
import android.os.StatFs
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import com.aicompanion.app.ai_companion.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import kotlin.math.max

/**
 * Enterprise-grade Android Foreground Service managing resumable, background
 * downloads for large AI model artifacts (Gemma 4 E2B ~2.4GB).
 * Survives screen off, app switching, lock screen, and Flutter engine recreation.
 */
class ModelDownloadService : Service() {

    companion object {
        private const val TAG = "ModelDownloadService"
        const val CHANNEL_ID = "model_download_channel"
        const val NOTIFICATION_ID = 4001
        const val COMPLETE_NOTIFICATION_ID = 4002

        const val ACTION_START = "com.aicompanion.app.download.START"
        const val ACTION_PAUSE = "com.aicompanion.app.download.PAUSE"
        const val ACTION_RESUME = "com.aicompanion.app.download.RESUME"
        const val ACTION_CANCEL = "com.aicompanion.app.download.CANCEL"
        const val ACTION_SET_WIFI_ONLY = "com.aicompanion.app.download.SET_WIFI_ONLY"

        const val EXTRA_MODEL_ID = "extra_model_id"
        const val EXTRA_DOWNLOAD_URL = "extra_download_url"
        const val EXTRA_DESTINATION_FILE = "extra_destination_file"
        const val EXTRA_WIFI_ONLY = "extra_wifi_only"

        // Global listener hook for the Flutter Platform Channel
        var onProgressUpdateListener: ((Map<String, Any?>) -> Unit)? = null

        fun startDownload(
            context: Context,
            modelId: String,
            downloadUrl: String,
            destinationFile: String,
            wifiOnly: Boolean
        ) {
            val intent = Intent(context, ModelDownloadService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_MODEL_ID, modelId)
                putExtra(EXTRA_DOWNLOAD_URL, downloadUrl)
                putExtra(EXTRA_DESTINATION_FILE, destinationFile)
                putExtra(EXTRA_WIFI_ONLY, wifiOnly)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun pauseDownload(context: Context) {
            val intent = Intent(context, ModelDownloadService::class.java).apply {
                action = ACTION_PAUSE
            }
            context.startService(intent)
        }

        fun resumeDownload(context: Context) {
            val intent = Intent(context, ModelDownloadService::class.java).apply {
                action = ACTION_RESUME
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun cancelDownload(context: Context) {
            val intent = Intent(context, ModelDownloadService::class.java).apply {
                action = ACTION_CANCEL
            }
            context.startService(intent)
        }

        fun setWifiOnly(context: Context, wifiOnly: Boolean) {
            val intent = Intent(context, ModelDownloadService::class.java).apply {
                action = ACTION_SET_WIFI_ONLY
                putExtra(EXTRA_WIFI_ONLY, wifiOnly)
            }
            context.startService(intent)
        }
    }

    private val serviceScope = CoroutineScope(Dispatchers.Main + Job())
    private var downloadJob: Job? = null
    private lateinit var stateStore: DownloadStateStore
    private lateinit var notificationManager: NotificationManager
    private var connectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    private var activeConnection: HttpURLConnection? = null
    private var isUserPaused = false
    private var isCancelled = false
    private var lastNotificationUpdateTime = 0L

    override fun onCreate() {
        super.onCreate()
        stateStore = DownloadStateStore(applicationContext)
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        connectivityManager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        createNotificationChannel()
        registerNetworkCallback()
        Log.i(TAG, "ModelDownloadService created.")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: return START_NOT_STICKY
        Log.i(TAG, "onStartCommand action: $action")

        when (action) {
            ACTION_START -> {
                val modelId = intent.getStringExtra(EXTRA_MODEL_ID) ?: "gemma-4-e2b"
                val url = intent.getStringExtra(EXTRA_DOWNLOAD_URL) ?: ""
                val dest = intent.getStringExtra(EXTRA_DESTINATION_FILE) ?: ""
                val wifiOnly = intent.getBooleanExtra(EXTRA_WIFI_ONLY, stateStore.wifiOnly)

                if (url.isNotEmpty() && dest.isNotEmpty()) {
                    isUserPaused = false
                    isCancelled = false
                    stateStore.modelId = modelId
                    stateStore.downloadUrl = url
                    stateStore.destinationFile = dest
                    stateStore.wifiOnly = wifiOnly
                    startDownloadPipeline()
                }
            }

            ACTION_PAUSE -> {
                pauseDownloadInternal()
            }

            ACTION_RESUME -> {
                resumeDownloadInternal()
            }

            ACTION_CANCEL -> {
                cancelDownloadInternal()
            }

            ACTION_SET_WIFI_ONLY -> {
                val wifiOnly = intent.getBooleanExtra(EXTRA_WIFI_ONLY, true)
                stateStore.wifiOnly = wifiOnly
                checkNetworkAndAdjust()
            }
        }

        return START_STICKY
    }

    private fun startForegroundNotification(statusText: String, progress: Int = 0) {
        val notification = buildOngoingNotification(statusText, progress)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun startDownloadPipeline() {
        if (stateStore.status == DownloadStatus.DOWNLOADING && downloadJob?.isActive == true) {
            Log.w(TAG, "Download already active. Ignoring duplicate start.")
            return
        }

        startForegroundNotification("Initializing download...", 0)
        stateStore.updateStatus(DownloadStatus.QUEUED)
        notifyProgress()

        downloadJob?.cancel()
        downloadJob = serviceScope.launch(Dispatchers.IO) {
            executeDownload()
        }
    }

    private fun pauseDownloadInternal() {
        isUserPaused = true
        downloadJob?.cancel()
        try {
            activeConnection?.disconnect()
        } catch (_: Exception) {}

        stateStore.speedBytesPerSec = 0
        stateStore.etaSeconds = 0
        stateStore.updateStatus(DownloadStatus.PAUSED)
        notifyProgress()

        val notification = buildOngoingNotification("Download paused", calculateProgress())
        notificationManager.notify(NOTIFICATION_ID, notification)
        stopForeground(false)
        Log.i(TAG, "Download paused by user.")
    }

    private fun resumeDownloadInternal() {
        if (stateStore.downloadUrl.isEmpty() || stateStore.destinationFile.isEmpty()) {
            Log.e(TAG, "Cannot resume: missing URL or destination.")
            return
        }
        isUserPaused = false
        isCancelled = false
        startDownloadPipeline()
    }

    private fun cancelDownloadInternal() {
        isCancelled = true
        isUserPaused = false
        downloadJob?.cancel()
        try {
            activeConnection?.disconnect()
        } catch (_: Exception) {}

        // Delete partial file
        try {
            val partFile = File("${stateStore.destinationFile}.part")
            if (partFile.exists()) {
                partFile.delete()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Could not delete partial file on cancel: ${e.message}")
        }

        stateStore.downloadedBytes = 0
        stateStore.speedBytesPerSec = 0
        stateStore.etaSeconds = 0
        stateStore.updateStatus(DownloadStatus.CANCELLED)
        notifyProgress()

        stopForeground(true)
        notificationManager.cancel(NOTIFICATION_ID)
        stopSelf()
        Log.i(TAG, "Download cancelled and cleaned up.")
    }

    private suspend fun CoroutineScope.executeDownload() {
        val destFilePath = stateStore.destinationFile
        val downloadUrl = stateStore.downloadUrl
        val destFile = File(destFilePath)
        val partFile = File("$destFilePath.part")

        // 1. Verify parent directory exists
        destFile.parentFile?.let {
            if (!it.exists()) it.mkdirs()
        }

        // 2. Storage verification
        val stat = StatFs(destFile.parentFile?.absolutePath ?: filesDir.absolutePath)
        val availableBytes = stat.availableBlocksLong * stat.blockSizeLong
        val requiredBytes = if (stateStore.totalBytes > 0) stateStore.totalBytes else 2_600_000_000L // ~2.6 GB
        val safetyBuffer = 400_000_000L // 400 MB buffer

        if (availableBytes < (requiredBytes + safetyBuffer)) {
            val errorMsg = "Insufficient storage: ${availableBytes / (1024 * 1024)} MB available, need ${(requiredBytes + safetyBuffer) / (1024 * 1024)} MB."
            Log.e(TAG, errorMsg)
            withContext(Dispatchers.Main) {
                stateStore.updateStatus(DownloadStatus.FAILED, errorMsg)
                notifyProgress()
                stopForeground(true)
                stopSelf()
            }
            return
        }

        // 3. Network availability check
        if (!isNetworkAvailable()) {
            withContext(Dispatchers.Main) {
                stateStore.updateStatus(DownloadStatus.WAITING_FOR_NETWORK, "No suitable network connection.")
                notifyProgress()
                updateNotification("Waiting for network...", calculateProgress())
            }
            return
        }

        var retryCount = 0
        val maxRetries = 5

        while (isActive && !isUserPaused && !isCancelled && retryCount < maxRetries) {
            var input: InputStream? = null
            var output: FileOutputStream? = null

            try {
                withContext(Dispatchers.Main) {
                    stateStore.updateStatus(DownloadStatus.DOWNLOADING)
                    notifyProgress()
                }

                val existingBytes = if (partFile.exists()) partFile.length() else 0L
                Log.i(TAG, "Opening download connection for $downloadUrl (Existing bytes: $existingBytes)")

                val connection = openConnectionWithRedirects(downloadUrl, existingBytes)
                activeConnection = connection

                val responseCode = connection.responseCode
                Log.i(TAG, "HTTP response code: $responseCode")

                var append = false
                var totalBytes = stateStore.totalBytes

                when (responseCode) {
                    HttpURLConnection.HTTP_PARTIAL -> {
                        append = true
                        val contentRange = connection.getHeaderField("Content-Range")
                        val length = connection.contentLengthLong
                        if (length > 0) {
                            totalBytes = existingBytes + length
                            stateStore.totalBytes = totalBytes
                        } else if (contentRange != null && contentRange.contains("/")) {
                            val totalStr = contentRange.substringAfterLast("/")
                            totalStr.toLongOrNull()?.let {
                                totalBytes = it
                                stateStore.totalBytes = it
                            }
                        }
                    }

                    HttpURLConnection.HTTP_OK -> {
                        append = false
                        val length = connection.contentLengthLong
                        if (length > 0) {
                            totalBytes = length
                            stateStore.totalBytes = length
                        }
                    }

                    416 -> { // Requested Range Not Satisfiable
                        if (existingBytes > 0 && totalBytes > 0 && existingBytes >= totalBytes) {
                            Log.i(TAG, "Partial file is already complete size. Proceeding to validation.")
                            break
                        } else {
                            // File was invalid range; restart from 0
                            partFile.delete()
                            append = false
                        }
                    }

                    else -> {
                        throw IllegalStateException("Server returned HTTP status $responseCode")
                    }
                }

                input = connection.inputStream
                output = FileOutputStream(partFile, append)

                val buffer = ByteArray(65536) // 64 KB chunk
                var bytesRead: Int
                var downloaded = if (append) existingBytes else 0L

                var lastSpeedCalcTime = SystemClock.elapsedRealtime()
                var bytesSinceLastCalc = 0L

                while (isActive && !isUserPaused && !isCancelled) {
                    bytesRead = input.read(buffer)
                    if (bytesRead == -1) break

                    output.write(buffer, 0, bytesRead)
                    downloaded += bytesRead
                    bytesSinceLastCalc += bytesRead

                    val now = SystemClock.elapsedRealtime()
                    val timeDiff = now - lastSpeedCalcTime

                    var currentSpeed = stateStore.speedBytesPerSec
                    var currentEta = stateStore.etaSeconds

                    if (timeDiff >= 1000) {
                        currentSpeed = (bytesSinceLastCalc * 1000) / timeDiff
                        bytesSinceLastCalc = 0L
                        lastSpeedCalcTime = now

                        if (currentSpeed > 0 && totalBytes > downloaded) {
                            currentEta = (totalBytes - downloaded) / currentSpeed
                        }
                    }

                    stateStore.updateProgress(downloaded, totalBytes, currentSpeed, currentEta)

                    // Throttle notification updates (every 750ms) to avoid Android UI lag
                    if (now - lastNotificationUpdateTime >= 750) {
                        lastNotificationUpdateTime = now
                        val pct = if (totalBytes > 0) ((downloaded * 100) / totalBytes).toInt() else 0
                        val speedMb = (currentSpeed / (1024.0 * 1024.0))
                        val downloadedMb = downloaded / (1024 * 1024)
                        val totalMb = totalBytes / (1024 * 1024)

                        val etaText = if (currentEta > 0) {
                            val mins = currentEta / 60
                            val secs = currentEta % 60
                            "ETA: ${mins}m ${secs}s"
                        } else "Calculating..."

                        val speedText = "%.1f".format(speedMb)
                    val text = "$downloadedMb MB / $totalMb MB ($pct%) • $speedText MB/s • $etaText"
                        updateNotification(text, pct)
                        notifyProgress()
                    }
                }

                output.flush()

                if (isUserPaused || isCancelled || !isActive) {
                    Log.i(TAG, "Download interrupted by pause or cancel.")
                    return
                }

                // If loop finished cleanly, verify download completeness
                Log.i(TAG, "Download loop completed. Verifying downloaded bytes...")
                break

            } catch (e: Exception) {
                Log.e(TAG, "Exception during download: ${e.message}", e)
                retryCount++

                if (retryCount >= maxRetries || isUserPaused || isCancelled) {
                    withContext(Dispatchers.Main) {
                        stateStore.updateStatus(DownloadStatus.FAILED, e.message ?: "Network error")
                        notifyProgress()
                        updateNotification("Download failed: ${e.message}", calculateProgress())
                        stopForeground(false)
                    }
                    return
                }

                withContext(Dispatchers.Main) {
                    stateStore.updateStatus(DownloadStatus.RETRYING, "Retrying (${retryCount}/$maxRetries)...")
                    notifyProgress()
                    updateNotification("Retrying in ${retryCount * 2}s...", calculateProgress())
                }

                delay((retryCount * 2000L))
            } finally {
                try { input?.close() } catch (_: Exception) {}
                try { output?.close() } catch (_: Exception) {}
                try { activeConnection?.disconnect() } catch (_: Exception) {}
                activeConnection = null
            }
        }

        if (isUserPaused || isCancelled) return

        // 4. Validation and Atomic Finalization
        withContext(Dispatchers.Main) {
            stateStore.updateStatus(DownloadStatus.VALIDATING)
            notifyProgress()
            updateNotification("Validating model artifact...", 100)
        }

        val isValid = validateAndFinalizeArtifact(partFile, destFile)
        withContext(Dispatchers.Main) {
            if (isValid) {
                stateStore.downloadedBytes = destFile.length()
                stateStore.totalBytes = destFile.length()
                stateStore.speedBytesPerSec = 0
                stateStore.etaSeconds = 0
                stateStore.updateStatus(DownloadStatus.COMPLETED)
                notifyProgress()

                showCompletedNotification(destFile.name)
                stopForeground(true)
                stopSelf()
            } else {
                stateStore.updateStatus(DownloadStatus.FAILED, "Artifact validation failed. File may be incomplete.")
                notifyProgress()
                stopForeground(false)
            }
        }
    }

    private fun validateAndFinalizeArtifact(partFile: File, destFile: File): Boolean {
        if (!partFile.exists()) {
            Log.e(TAG, "Validation failed: .part file does not exist.")
            return false
        }

        // Validate minimum size: Gemma 4 E2B is ~2.4GB; anything under 1GB is corrupted or incomplete
        val minExpectedBytes = 1_000_000_000L
        if (partFile.length() < minExpectedBytes) {
            Log.e(TAG, "Validation failed: file size (${partFile.length()} bytes) is less than expected minimum.")
            return false
        }

        // Atomic file rename
        if (destFile.exists()) {
            destFile.delete()
        }
        val renamed = partFile.renameTo(destFile)
        Log.i(TAG, "Artifact atomic rename to $destFile success: $renamed (Size: ${destFile.length()} bytes)")
        return renamed
    }

    private fun openConnectionWithRedirects(urlString: String, existingBytes: Long): HttpURLConnection {
        var url = URL(urlString)
        var connection: HttpURLConnection
        var redirects = 0
        val maxRedirects = 8

        while (true) {
            connection = url.openConnection() as HttpURLConnection
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 15000
            connection.readTimeout = 30000
            connection.setRequestProperty("User-Agent", "AICompanion-Android/1.0 (GemmaDownloader)")
            connection.setRequestProperty("Accept-Encoding", "identity") // Prevent gzip chunking to preserve Content-Length

            if (existingBytes > 0) {
                connection.setRequestProperty("Range", "bytes=$existingBytes-")
            }

            connection.connect()
            val code = connection.responseCode

            if (code in 301..308 && code != 304) {
                val newLocation = connection.getHeaderField("Location")
                connection.disconnect()
                if (newLocation == null || redirects++ >= maxRedirects) {
                    throw IllegalStateException("Too many redirects or missing Location header")
                }
                url = URL(url, newLocation)
                Log.i(TAG, "Following redirect to: $url")
            } else {
                return connection
            }
        }
    }

    private fun isNetworkAvailable(): Boolean {
        val cm = connectivityManager ?: return false
        val activeNetwork = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(activeNetwork) ?: return false

        val hasInternet = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        if (!hasInternet) return false

        return if (stateStore.wifiOnly) {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
        } else {
            true
        }
    }

    private fun checkNetworkAndAdjust() {
        if (stateStore.status == DownloadStatus.DOWNLOADING) {
            if (!isNetworkAvailable()) {
                Log.w(TAG, "Active network lost constraint (e.g. Wi-Fi required). Pausing.")
                downloadJob?.cancel()
                try { activeConnection?.disconnect() } catch (_: Exception) {}
                stateStore.updateStatus(DownloadStatus.WAITING_FOR_NETWORK, "Waiting for Wi-Fi connection...")
                notifyProgress()
                updateNotification("Waiting for Wi-Fi...", calculateProgress())
            }
        } else if (stateStore.status == DownloadStatus.WAITING_FOR_NETWORK) {
            if (isNetworkAvailable() && !isUserPaused && !isCancelled) {
                Log.i(TAG, "Suitable network restored. Resuming download.")
                startDownloadPipeline()
            }
        }
    }

    private fun registerNetworkCallback() {
        val cm = connectivityManager ?: return
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()

        networkCallback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                serviceScope.launch {
                    delay(500)
                    checkNetworkAndAdjust()
                }
            }

            override fun onLost(network: Network) {
                serviceScope.launch {
                    delay(500)
                    checkNetworkAndAdjust()
                }
            }
        }

        try {
            cm.registerNetworkCallback(request, networkCallback!!)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to register network callback: ${e.message}")
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "AI Model Downloads",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows real-time progress for on-device AI model downloads"
                setShowBadge(false)
            }
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun calculateProgress(): Int {
        val total = stateStore.totalBytes
        val downloaded = stateStore.downloadedBytes
        return if (total > 0) ((downloaded * 100) / total).toInt().coerceIn(0, 100) else 0
    }

    private fun buildOngoingNotification(statusText: String, progress: Int): Notification {
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        val pauseIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, ModelDownloadService::class.java).apply { action = ACTION_PAUSE },
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        val resumeIntent = PendingIntent.getService(
            this,
            2,
            Intent(this, ModelDownloadService::class.java).apply { action = ACTION_RESUME },
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        val cancelIntent = PendingIntent.getService(
            this,
            3,
            Intent(this, ModelDownloadService::class.java).apply { action = ACTION_CANCEL },
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("AI Companion – Downloading Gemma 4 E2B")
            .setContentText(statusText)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(true)
            .setContentIntent(contentIntent)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOnlyAlertOnce(true)

        if (progress > 0) {
            builder.setProgress(100, progress, false)
        } else {
            builder.setProgress(100, 0, true)
        }

        // Add context actions based on status
        when (stateStore.status) {
            DownloadStatus.DOWNLOADING -> {
                builder.addAction(android.R.drawable.ic_media_pause, "Pause", pauseIntent)
                builder.addAction(android.R.drawable.ic_menu_close_clear_cancel, "Cancel", cancelIntent)
            }
            DownloadStatus.PAUSED, DownloadStatus.WAITING_FOR_NETWORK, DownloadStatus.FAILED -> {
                builder.addAction(android.R.drawable.ic_media_play, "Resume", resumeIntent)
                builder.addAction(android.R.drawable.ic_menu_close_clear_cancel, "Cancel", cancelIntent)
            }
            else -> {
                builder.addAction(android.R.drawable.ic_menu_close_clear_cancel, "Cancel", cancelIntent)
            }
        }

        return builder.build()
    }

    private fun updateNotification(statusText: String, progress: Int) {
        val notification = buildOngoingNotification(statusText, progress)
        notificationManager.notify(NOTIFICATION_ID, notification)
    }

    private fun showCompletedNotification(fileName: String) {
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Model Download Complete")
            .setContentText("$fileName is installed and ready to load.")
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()

        notificationManager.notify(COMPLETE_NOTIFICATION_ID, notification)
    }

    private fun notifyProgress() {
        val map = stateStore.toMap()
        serviceScope.launch(Dispatchers.Main) {
            onProgressUpdateListener?.invoke(map)
        }
    }

    override fun onDestroy() {
        downloadJob?.cancel()
        try { activeConnection?.disconnect() } catch (_: Exception) {}
        networkCallback?.let { connectivityManager?.unregisterNetworkCallback(it) }
        Log.i(TAG, "ModelDownloadService destroyed.")
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
