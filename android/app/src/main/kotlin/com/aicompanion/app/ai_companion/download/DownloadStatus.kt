package com.aicompanion.app.ai_companion.download

/**
 * Standard lifecycle states for model downloads.
 */
enum class DownloadStatus(val id: String) {
    NOT_STARTED("not_started"),
    QUEUED("queued"),
    DOWNLOADING("downloading"),
    PAUSED("paused"),
    WAITING_FOR_NETWORK("waiting_for_network"),
    RETRYING("retrying"),
    COMPLETED("completed"),
    FAILED("failed"),
    CANCELLED("cancelled"),
    VALIDATING("validating");

    companion object {
        fun fromId(id: String?): DownloadStatus {
            return values().firstOrNull { it.id == id } ?: NOT_STARTED
        }
    }
}
