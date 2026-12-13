package com.aicompanion.app.ai_companion.companion

import android.content.ComponentName
import android.content.Context
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationManagerCompat
import com.aicompanion.app.ai_companion.BuildConfig

/**
 * System-wide media session monitor using [MediaSessionManager], [MediaController],
 * [MediaMetadata], and [PlaybackState].
 *
 * Detects music across Spotify, YouTube Music, Amazon Music, VLC, Poweramp, and
 * other standard Android media apps without capturing audio or reading notifications.
 */
class MediaSessionMonitor(private val context: Context) {

    companion object {
        private const val TAG = "MediaSessionMonitor"

        fun isNotificationAccessGranted(context: Context): Boolean {
            if (!BuildConfig.SYSTEM_MEDIA_SYNC_ENABLED) return false
            return try {
                NotificationManagerCompat
                    .getEnabledListenerPackages(context)
                    .contains(context.packageName)
            } catch (e: Exception) {
                Log.w(TAG, "Failed checking notification listener access", e)
                false
            }
        }
    }

    data class MediaSnapshot(
        val status: CompanionProtocol.PlaybackStatus,
        val title: String,
        val artist: String,
        val positionMs: Long,
        val durationMs: Long,
        val playbackSpeed: Float,
        val packageName: String,
        val updatedAtElapsedMs: Long,
        val timestampMs: Long
    ) {
        /**
         * Computes the live playback position at the current moment using
         * [PlaybackState.getLastPositionUpdateTime] semantics.
         */
        fun currentPositionMs(nowElapsedMs: Long = SystemClock.elapsedRealtime()): Long {
            if (status != CompanionProtocol.PlaybackStatus.PLAYING) {
                return if (status == CompanionProtocol.PlaybackStatus.STOPPED) 0L else positionMs.coerceAtLeast(0L)
            }
            val elapsed = (nowElapsedMs - updatedAtElapsedMs).coerceAtLeast(0L)
            val speed = if (playbackSpeed > 0f) playbackSpeed else 1.0f
            val computed = positionMs + (elapsed * speed).toLong()
            return if (durationMs > 0L) computed.coerceIn(0L, durationMs) else computed.coerceAtLeast(0L)
        }

        fun toMap(): Map<String, Any> = mapOf(
            "status" to status.name.lowercase(),
            "title" to title,
            "artist" to artist,
            "positionMs" to currentPositionMs(),
            "durationMs" to durationMs,
            "playbackSpeed" to playbackSpeed.toDouble(),
            "packageName" to packageName,
            "timestampMs" to timestampMs
        )

        companion object {
            val STOPPED = MediaSnapshot(
                status = CompanionProtocol.PlaybackStatus.STOPPED,
                title = "",
                artist = "",
                positionMs = 0L,
                durationMs = 0L,
                playbackSpeed = 0f,
                packageName = "",
                updatedAtElapsedMs = 0L,
                timestampMs = System.currentTimeMillis()
            )
        }
    }

    var onMediaChanged: ((MediaSnapshot) -> Unit)? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private val listenerComponent = ComponentName(context, CompanionNotificationListener::class.java)
    private var mediaSessionManager: MediaSessionManager? = null
    private var isStarted = false

    private val activeControllers = mutableListOf<MediaController>()
    private val controllerCallbacks = mutableMapOf<MediaController, MediaController.Callback>()
    private var currentSnapshot: MediaSnapshot = MediaSnapshot.STOPPED

    private val sessionsChangedListener = MediaSessionManager.OnActiveSessionsChangedListener { controllers ->
        mainHandler.post {
            bindControllers(controllers ?: emptyList())
            evaluateAndEmit(force = false)
        }
    }

    fun start() {
        if (isStarted || !BuildConfig.SYSTEM_MEDIA_SYNC_ENABLED) return
        if (!isNotificationAccessGranted(context)) {
            Log.i(TAG, "Notification access not granted; media monitoring idle")
            return
        }
        try {
            val manager = context.getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager ?: return
            mediaSessionManager = manager
            manager.addOnActiveSessionsChangedListener(sessionsChangedListener, listenerComponent, mainHandler)
            val initial = manager.getActiveSessions(listenerComponent)
            bindControllers(initial)
            isStarted = true
            evaluateAndEmit(force = true)
        } catch (se: SecurityException) {
            Log.w(TAG, "SecurityException starting MediaSessionMonitor: ${se.message}")
        } catch (e: Exception) {
            Log.e(TAG, "Failed starting MediaSessionMonitor", e)
        }
    }

    fun stop() {
        if (!isStarted) return
        try {
            mediaSessionManager?.removeOnActiveSessionsChangedListener(sessionsChangedListener)
        } catch (e: Exception) {
            Log.w(TAG, "Error removing active sessions listener: ${e.message}")
        }
        unbindAllControllers()
        mediaSessionManager = null
        isStarted = false
    }

    fun refresh() {
        if (!isNotificationAccessGranted(context)) {
            stop()
            emitIfChanged(MediaSnapshot.STOPPED, force = false)
            return
        }
        if (!isStarted) {
            start()
            return
        }
        try {
            val controllers = mediaSessionManager?.getActiveSessions(listenerComponent) ?: emptyList()
            bindControllers(controllers)
            evaluateAndEmit(force = false)
        } catch (e: Exception) {
            Log.w(TAG, "Error refreshing media sessions: ${e.message}")
        }
    }

    fun getCurrentSnapshot(): MediaSnapshot {
        return currentSnapshot.copy(
            positionMs = currentSnapshot.currentPositionMs(),
            updatedAtElapsedMs = SystemClock.elapsedRealtime(),
            timestampMs = System.currentTimeMillis()
        )
    }

    private fun bindControllers(controllers: List<MediaController>) {
        unbindAllControllers()
        for (controller in controllers) {
            val cb = object : MediaController.Callback() {
                override fun onPlaybackStateChanged(state: PlaybackState?) {
                    evaluateAndEmit(force = false)
                }

                override fun onMetadataChanged(metadata: MediaMetadata?) {
                    evaluateAndEmit(force = false)
                }

                override fun onSessionDestroyed() {
                    evaluateAndEmit(force = false)
                }
            }
            try {
                controller.registerCallback(cb, mainHandler)
                activeControllers.add(controller)
                controllerCallbacks[controller] = cb
            } catch (e: Exception) {
                Log.w(TAG, "Failed registering callback for ${controller.packageName}: ${e.message}")
            }
        }
    }

    private fun unbindAllControllers() {
        for (controller in activeControllers) {
            val cb = controllerCallbacks[controller] ?: continue
            try {
                controller.unregisterCallback(cb)
            } catch (_: Exception) {
            }
        }
        activeControllers.clear()
        controllerCallbacks.clear()
    }

    private fun evaluateAndEmit(force: Boolean) {
        val next = selectMostRelevantSnapshot(activeControllers)
        emitIfChanged(next, force = force)
    }

    private fun emitIfChanged(next: MediaSnapshot, force: Boolean) {
        val prev = currentSnapshot
        val changed = force ||
            prev.status != next.status ||
            prev.title != next.title ||
            prev.artist != next.artist ||
            prev.durationMs != next.durationMs ||
            prev.packageName != next.packageName ||
            kotlin.math.abs(prev.currentPositionMs() - next.positionMs) > 1500L

        currentSnapshot = next
        if (changed) {
            onMediaChanged?.invoke(next)
        }
    }

    private fun selectMostRelevantSnapshot(controllers: List<MediaController>): MediaSnapshot {
        if (controllers.isEmpty()) return MediaSnapshot.STOPPED

        val ranked = controllers
            .mapNotNull { controller ->
                val state = controller.playbackState ?: return@mapNotNull null
                val priority = sessionPriority(state.state, controller.metadata)
                if (priority <= 0) return@mapNotNull null
                Pair(priority, controller)
            }
            .sortedByDescending { it.first }

        val best = ranked.firstOrNull()?.second ?: return MediaSnapshot.STOPPED
        return extractSnapshot(best)
    }

    private fun sessionPriority(playbackState: Int, metadata: MediaMetadata?): Int {
        val hasTitle = !extractTitle(metadata).isNullOrBlank()
        return when (playbackState) {
            PlaybackState.STATE_PLAYING -> if (hasTitle) 100 else 90
            PlaybackState.STATE_BUFFERING,
            PlaybackState.STATE_FAST_FORWARDING,
            PlaybackState.STATE_REWINDING,
            PlaybackState.STATE_CONNECTING -> 70
            PlaybackState.STATE_PAUSED -> if (hasTitle) 50 else 30
            else -> 0
        }
    }

    private fun extractSnapshot(controller: MediaController): MediaSnapshot {
        val playbackState = controller.playbackState
        val metadata = controller.metadata
        val nowElapsed = SystemClock.elapsedRealtime()
        val nowWall = System.currentTimeMillis()

        val status = when (playbackState?.state) {
            PlaybackState.STATE_PLAYING,
            PlaybackState.STATE_BUFFERING,
            PlaybackState.STATE_FAST_FORWARDING,
            PlaybackState.STATE_REWINDING -> CompanionProtocol.PlaybackStatus.PLAYING
            PlaybackState.STATE_PAUSED -> CompanionProtocol.PlaybackStatus.PAUSED
            else -> CompanionProtocol.PlaybackStatus.STOPPED
        }

        if (status == CompanionProtocol.PlaybackStatus.STOPPED) {
            return MediaSnapshot.STOPPED
        }

        val title = extractTitle(metadata) ?: "Unknown Track"
        val artist = extractArtist(metadata) ?: ""
        val duration = (metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L).coerceAtLeast(0L)

        val rawPos = (playbackState?.position ?: 0L).coerceAtLeast(0L)
        val updateTime = playbackState?.lastPositionUpdateTime ?: 0L
        val speed = playbackState?.playbackSpeed ?: 1.0f

        val effectiveUpdatedElapsed = if (updateTime > 0L) updateTime else nowElapsed
        val snapshot = MediaSnapshot(
            status = status,
            title = title,
            artist = artist,
            positionMs = rawPos,
            durationMs = duration,
            playbackSpeed = speed,
            packageName = controller.packageName ?: "",
            updatedAtElapsedMs = effectiveUpdatedElapsed,
            timestampMs = nowWall
        )
        return snapshot.copy(
            positionMs = snapshot.currentPositionMs(nowElapsed),
            updatedAtElapsedMs = nowElapsed
        )
    }

    private fun extractTitle(metadata: MediaMetadata?): String? {
        if (metadata == null) return null
        return metadata.getString(MediaMetadata.METADATA_KEY_TITLE)?.takeIf { it.isNotBlank() }
            ?: metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)?.takeIf { it.isNotBlank() }
    }

    private fun extractArtist(metadata: MediaMetadata?): String? {
        if (metadata == null) return null
        return metadata.getString(MediaMetadata.METADATA_KEY_ARTIST)?.takeIf { it.isNotBlank() }
            ?: metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)?.takeIf { it.isNotBlank() }
            ?: metadata.getString(MediaMetadata.METADATA_KEY_AUTHOR)?.takeIf { it.isNotBlank() }
            ?: metadata.getString(MediaMetadata.METADATA_KEY_WRITER)?.takeIf { it.isNotBlank() }
    }
}
