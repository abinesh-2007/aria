package com.aicompanion.app.ai_companion.companion

import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import com.aicompanion.app.ai_companion.navigation.GoogleMapsNavigationMonitor

/**
 * Minimal [NotificationListenerService] providing:
 * 1) A trusted [android.content.ComponentName] for [android.media.session.MediaSessionManager] playback sync.
 * 2) Active navigation notification observation filtered exclusively to `com.google.android.apps.maps`.
 *
 * Privacy guarantee: notifications from any other package (messages, OTPs, banking, social, email)
 * are immediately ignored and never read, stored, or transmitted.
 */
class CompanionNotificationListener : NotificationListenerService() {

    companion object {
        var onListenerStateChanged: ((Boolean) -> Unit)? = null
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        GoogleMapsNavigationMonitor.attachContext(applicationContext) {
            safeActiveMapsNotifications()
        }
        GoogleMapsNavigationMonitor.syncActiveNotifications(safeActiveMapsNotifications())
        onListenerStateChanged?.invoke(true)
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        GoogleMapsNavigationMonitor.onListenerDisconnected()
        onListenerStateChanged?.invoke(false)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        // Strict privacy filter: ignore every package except Google Maps navigation.
        if (sbn?.packageName != GoogleMapsNavigationMonitor.MAPS_PACKAGE) return
        GoogleMapsNavigationMonitor.onNotificationPosted(sbn)
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn?.packageName != GoogleMapsNavigationMonitor.MAPS_PACKAGE) return
        GoogleMapsNavigationMonitor.onNotificationRemoved(sbn, safeActiveMapsNotifications())
    }

    private fun safeActiveMapsNotifications(): List<StatusBarNotification> {
        return try {
            activeNotifications
                ?.filter { it.packageName == GoogleMapsNavigationMonitor.MAPS_PACKAGE }
                ?: emptyList()
        } catch (_: SecurityException) {
            emptyList()
        } catch (_: Exception) {
            emptyList()
        }
    }
}
