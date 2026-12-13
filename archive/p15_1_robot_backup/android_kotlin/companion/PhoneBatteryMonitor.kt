package com.aicompanion.app.ai_companion.companion

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.util.Log

/**
 * Monitors real phone battery percentage, charging state, and full-charge state
 * using Android [BatteryManager] and [Intent.ACTION_BATTERY_CHANGED].
 * Never fabricates readings.
 */
class PhoneBatteryMonitor(private val context: Context) {

    companion object {
        private const val TAG = "PhoneBatteryMonitor"
    }

    data class BatterySnapshot(
        val percentage: Int,
        val isCharging: Boolean,
        val isFull: Boolean,
        val timestampMs: Long
    ) {
        fun toMap(): Map<String, Any> = mapOf(
            "percentage" to percentage,
            "isCharging" to isCharging,
            "isFull" to isFull,
            "timestampMs" to timestampMs
        )
    }

    var onBatteryChanged: ((BatterySnapshot) -> Unit)? = null

    private var isRegistered = false
    private var lastSnapshot: BatterySnapshot? = null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent?.action != Intent.ACTION_BATTERY_CHANGED) return
            val snapshot = parseBatteryIntent(intent) ?: return
            val prev = lastSnapshot
            if (prev == null ||
                prev.percentage != snapshot.percentage ||
                prev.isCharging != snapshot.isCharging ||
                prev.isFull != snapshot.isFull
            ) {
                lastSnapshot = snapshot
                onBatteryChanged?.invoke(snapshot)
            }
        }
    }

    fun start() {
        if (isRegistered) return
        try {
            val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
            val sticky = context.registerReceiver(receiver, filter)
            isRegistered = true
            if (sticky != null) {
                parseBatteryIntent(sticky)?.let { snapshot ->
                    lastSnapshot = snapshot
                    onBatteryChanged?.invoke(snapshot)
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to register battery receiver", e)
        }
    }

    fun stop() {
        if (!isRegistered) return
        try {
            context.unregisterReceiver(receiver)
        } catch (e: Exception) {
            Log.w(TAG, "Error unregistering battery receiver: ${e.message}")
        } finally {
            isRegistered = false
        }
    }

    fun readCurrentSnapshot(): BatterySnapshot? {
        val sticky = try {
            context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        } catch (e: Exception) {
            null
        }
        val parsed = if (sticky != null) parseBatteryIntent(sticky) else null
        if (parsed != null) {
            lastSnapshot = parsed
            return parsed
        }

        // Fallback to BatteryManager property if sticky intent was unavailable
        return try {
            val bm = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager ?: return null
            val cap = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            if (cap !in 0..100) return null
            val charging = bm.isCharging
            BatterySnapshot(
                percentage = cap,
                isCharging = charging,
                isFull = cap == 100 && charging,
                timestampMs = System.currentTimeMillis()
            ).also { lastSnapshot = it }
        } catch (e: Exception) {
            Log.w(TAG, "Failed reading BatteryManager capacity", e)
            null
        }
    }

    internal fun parseBatteryIntent(intent: Intent): BatterySnapshot? {
        val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        if (level < 0 || scale <= 0) return null

        val percentage = ((level * 100f) / scale).toInt().coerceIn(0, 100)
        val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, BatteryManager.BATTERY_STATUS_UNKNOWN)
        val plugged = intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)

        val isFull = status == BatteryManager.BATTERY_STATUS_FULL
        val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            (isFull && plugged > 0) ||
            plugged > 0

        return BatterySnapshot(
            percentage = percentage,
            isCharging = isCharging,
            isFull = isFull,
            timestampMs = System.currentTimeMillis()
        )
    }
}
