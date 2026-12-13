package com.aicompanion.app.ai_companion.companion

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.util.Log
import java.net.Inet4Address

/**
 * Manages local-only Robot Direct Wi-Fi association via Android 10+
 * [WifiNetworkSpecifier] and [ConnectivityManager.requestNetwork] without
 * overriding the app's default internet route.
 */
class RobotDirectWifiConnector(private val context: Context) {

    enum class DirectWifiState {
        IDLE,
        WAITING_FOR_APPROVAL,
        CONNECTED,
        UNAVAILABLE,
        UNSUPPORTED,
        LOST
    }

    companion object {
        private const val TAG = "RobotDirectWifi"

        fun translateNetworkError(raw: String?): String? {
            if (raw.isNullOrBlank()) return null
            val lower = raw.lowercase()
            return when {
                lower.contains("enetunreach") || lower.contains("network is unreachable") ->
                    "Your phone is not connected to the robot's audio network. Connect to ARIA Wi-Fi or select another connection method."
                lower.contains("ehostunreach") || lower.contains("no route to host") ->
                    "Robot audio server is unreachable on the current Wi-Fi network. Check that both devices are on the same 2.4 GHz network without client isolation."
                lower.contains("econnrefused") || lower.contains("connection refused") ->
                    "Robot audio server is not ready yet. Wait a moment and retry."
                lower.contains("timed out") || lower.contains("timeout") ->
                    "Timed out reaching robot audio server. Verify Wi-Fi signal and IP address."
                else -> raw
            }
        }
    }

    private val cm: ConnectivityManager? =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    @Volatile var boundNetwork: Network? = null
        private set

    @Volatile var state: DirectWifiState = DirectWifiState.IDLE
        private set

    @Volatile var lastRouteInfo: String = ""
        private set

    private var activeCallback: ConnectivityManager.NetworkCallback? = null

    var onStateChanged: ((DirectWifiState, Network?, String?) -> Unit)? = null

    fun isSupported(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

    fun isPhoneHotspotLikelyActive(): Boolean {
        return try {
            val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                ?: return false
            val m = wm.javaClass.getDeclaredMethod("isWifiApEnabled")
            m.isAccessible = true
            (m.invoke(wm) as? Boolean) == true
        } catch (_: Throwable) {
            false
        }
    }

    fun requestRobotNetwork(ssid: String, passphrase: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            state = DirectWifiState.UNSUPPORTED
            onStateChanged?.invoke(
                state,
                null,
                "Automatic Robot Direct Wi-Fi requires Android 10+. Connect manually in Android Wi-Fi settings."
            )
            return
        }
        val manager = cm
        if (manager == null) {
            state = DirectWifiState.UNAVAILABLE
            onStateChanged?.invoke(state, null, "Android ConnectivityManager unavailable.")
            return
        }

        release()

        val specifier = WifiNetworkSpecifier.Builder()
            .setSsid(ssid)
            .apply {
                if (passphrase.isNotEmpty()) {
                    setWpa2Passphrase(passphrase)
                }
            }
            .build()

        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifier)
            .build()

        state = DirectWifiState.WAITING_FOR_APPROVAL
        onStateChanged?.invoke(state, null, null)

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                boundNetwork = network
                val lp = manager.getLinkProperties(network)
                if (hasUsableIpv4(lp)) {
                    lastRouteInfo = formatLinkInfo(lp)
                    state = DirectWifiState.CONNECTED
                    onStateChanged?.invoke(state, network, null)
                }
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                boundNetwork = network
                if (hasUsableIpv4(linkProperties)) {
                    val info = formatLinkInfo(linkProperties)
                    val changed = info != lastRouteInfo || state != DirectWifiState.CONNECTED
                    lastRouteInfo = info
                    state = DirectWifiState.CONNECTED
                    if (changed) {
                        onStateChanged?.invoke(state, network, null)
                    }
                }
            }

            override fun onUnavailable() {
                boundNetwork = null
                lastRouteInfo = ""
                state = DirectWifiState.UNAVAILABLE
                val hint = if (isPhoneHotspotLikelyActive()) {
                    "Phone hotspot may conflict with Robot Direct Wi-Fi. Disable your hotspot manually or switch to Phone Hotspot mode."
                } else {
                    "Robot Wi-Fi connection was cancelled or unavailable. Retry or connect manually in Android Wi-Fi settings."
                }
                onStateChanged?.invoke(state, null, hint)
            }

            override fun onLost(network: Network) {
                if (boundNetwork == network) {
                    boundNetwork = null
                    lastRouteInfo = ""
                    state = DirectWifiState.LOST
                    onStateChanged?.invoke(state, null, "Robot Direct Wi-Fi connection lost.")
                }
            }
        }

        activeCallback = cb
        try {
            manager.requestNetwork(request, cb, 25000)
        } catch (t: Throwable) {
            Log.w(TAG, "requestNetwork failed: ${t.message}")
            activeCallback = null
            state = DirectWifiState.UNAVAILABLE
            onStateChanged?.invoke(state, null, t.message ?: "Failed to request robot Wi-Fi network")
        }
    }

    fun release() {
        val cb = activeCallback
        activeCallback = null
        boundNetwork = null
        lastRouteInfo = ""
        if (cb != null) {
            try {
                cm?.unregisterNetworkCallback(cb)
            } catch (_: Throwable) {}
        }
        if (state != DirectWifiState.IDLE) {
            state = DirectWifiState.IDLE
        }
    }

    private fun hasUsableIpv4(lp: LinkProperties?): Boolean {
        if (lp == null) return false
        return lp.linkAddresses.any { it.address is Inet4Address }
    }

    private fun formatLinkInfo(lp: LinkProperties?): String {
        if (lp == null) return ""
        val ipv4 = lp.linkAddresses.firstOrNull { it.address is Inet4Address }?.address?.hostAddress ?: "?"
        val iface = lp.interfaceName ?: "wlan"
        return "$iface ($ipv4)"
    }
}
