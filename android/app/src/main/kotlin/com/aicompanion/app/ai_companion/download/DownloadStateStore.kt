package com.aicompanion.app.ai_companion.download

import android.content.Context
import android.content.SharedPreferences

/**
 * SharedPreferences-backed persistent store for model download state.
 * Survives activity destruction, process termination, and app restarts.
 */
class DownloadStateStore(context: Context) {

    companion object {
        private const val PREFS_NAME = "model_download_state_prefs"

        private const val KEY_MODEL_ID = "model_id"
        private const val KEY_DOWNLOAD_URL = "download_url"
        private const val KEY_DESTINATION_FILE = "destination_file"
        private const val KEY_DOWNLOADED_BYTES = "downloaded_bytes"
        private const val KEY_TOTAL_BYTES = "total_bytes"
        private const val KEY_STATUS = "status"
        private const val KEY_LAST_ERROR = "last_error"
        private const val KEY_LAST_UPDATE_TIMESTAMP = "last_update_timestamp"
        private const val KEY_WIFI_ONLY = "wifi_only"
        private const val KEY_SPEED_BYTES_PER_SEC = "speed_bytes_per_sec"
        private const val KEY_ETA_SECONDS = "eta_seconds"
    }

    private val prefs: SharedPreferences =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    var modelId: String
        get() = prefs.getString(KEY_MODEL_ID, "") ?: ""
        set(value) = prefs.edit().putString(KEY_MODEL_ID, value).apply()

    var downloadUrl: String
        get() = prefs.getString(KEY_DOWNLOAD_URL, "") ?: ""
        set(value) = prefs.edit().putString(KEY_DOWNLOAD_URL, value).apply()

    var destinationFile: String
        get() = prefs.getString(KEY_DESTINATION_FILE, "") ?: ""
        set(value) = prefs.edit().putString(KEY_DESTINATION_FILE, value).apply()

    var downloadedBytes: Long
        get() = prefs.getLong(KEY_DOWNLOADED_BYTES, 0L)
        set(value) = prefs.edit().putLong(KEY_DOWNLOADED_BYTES, value).apply()

    var totalBytes: Long
        get() = prefs.getLong(KEY_TOTAL_BYTES, 0L)
        set(value) = prefs.edit().putLong(KEY_TOTAL_BYTES, value).apply()

    var status: DownloadStatus
        get() = DownloadStatus.fromId(prefs.getString(KEY_STATUS, DownloadStatus.NOT_STARTED.id))
        set(value) = prefs.edit().putString(KEY_STATUS, value.id).apply()

    var lastError: String?
        get() = prefs.getString(KEY_LAST_ERROR, null)
        set(value) = prefs.edit().putString(KEY_LAST_ERROR, value).apply()

    var lastUpdateTimestamp: Long
        get() = prefs.getLong(KEY_LAST_UPDATE_TIMESTAMP, 0L)
        set(value) = prefs.edit().putLong(KEY_LAST_UPDATE_TIMESTAMP, value).apply()

    var wifiOnly: Boolean
        get() = prefs.getBoolean(KEY_WIFI_ONLY, true) // Default to true per requirements
        set(value) = prefs.edit().putBoolean(KEY_WIFI_ONLY, value).apply()

    var speedBytesPerSec: Long
        get() = prefs.getLong(KEY_SPEED_BYTES_PER_SEC, 0L)
        set(value) = prefs.edit().putLong(KEY_SPEED_BYTES_PER_SEC, value).apply()

    var etaSeconds: Long
        get() = prefs.getLong(KEY_ETA_SECONDS, 0L)
        set(value) = prefs.edit().putLong(KEY_ETA_SECONDS, value).apply()

    fun updateProgress(
        downloaded: Long,
        total: Long,
        speed: Long,
        eta: Long
    ) {
        prefs.edit()
            .putLong(KEY_DOWNLOADED_BYTES, downloaded)
            .putLong(KEY_TOTAL_BYTES, total)
            .putLong(KEY_SPEED_BYTES_PER_SEC, speed)
            .putLong(KEY_ETA_SECONDS, eta)
            .putLong(KEY_LAST_UPDATE_TIMESTAMP, System.currentTimeMillis())
            .apply()
    }

    fun updateStatus(
        newStatus: DownloadStatus,
        error: String? = null
    ) {
        val editor = prefs.edit()
            .putString(KEY_STATUS, newStatus.id)
            .putLong(KEY_LAST_UPDATE_TIMESTAMP, System.currentTimeMillis())

        if (error != null) {
            editor.putString(KEY_LAST_ERROR, error)
        } else if (newStatus == DownloadStatus.DOWNLOADING || newStatus == DownloadStatus.COMPLETED) {
            editor.remove(KEY_LAST_ERROR)
        }
        editor.apply()
    }

    fun clear() {
        prefs.edit().clear().apply()
    }

    fun toMap(): Map<String, Any?> {
        return mapOf(
            "modelId" to modelId,
            "downloadUrl" to downloadUrl,
            "destinationFile" to destinationFile,
            "downloadedBytes" to downloadedBytes,
            "totalBytes" to totalBytes,
            "status" to status.id,
            "lastError" to lastError,
            "lastUpdateTimestamp" to lastUpdateTimestamp,
            "wifiOnly" to wifiOnly,
            "speedBytesPerSec" to speedBytesPerSec,
            "etaSeconds" to etaSeconds
        )
    }
}
