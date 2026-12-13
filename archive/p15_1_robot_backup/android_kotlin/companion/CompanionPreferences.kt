package com.aicompanion.app.ai_companion.companion

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Persistent preferences for the ARIA Bluetooth Companion.
 * Shared between the native foreground service and Flutter UI so background
 * reconnection works even when the UI is not active.
 */
class CompanionPreferences(context: Context) {

    companion object {
        private const val PREFS_NAME = "aria_companion_prefs"
        private const val KEY_LAST_DEVICE_ADDRESS = "last_device_address"
        private const val KEY_LAST_DEVICE_NAME = "last_device_name"
        private const val KEY_AUTO_RECONNECT = "auto_reconnect"
        private const val KEY_BATTERY_SYNC = "battery_sync_enabled"
        private const val KEY_MUSIC_SYNC = "music_sync_enabled"
        private const val KEY_DISPLAY_MODE = "display_mode"
        private const val KEY_LAST_SYNC_MS = "last_sync_timestamp_ms"
        private const val KEY_NAV_SOURCE = "nav_source_mode"
        private const val KEY_AUTO_DETECT_GMAPS = "auto_detect_google_maps"
        private const val KEY_OVERPASS_URL = "nav_overpass_url"
        private const val KEY_STRICT_ON_DEVICE = "strict_on_device_only"
        private const val KEY_THEME_ID = "sentient_theme_id"
        private const val KEY_CONCEPT_ID = "sentient_concept_id"
        private const val KEY_HALO_INTENSITY = "sentient_halo_intensity"
        private const val KEY_BRIGHTNESS_PCT = "sentient_brightness_pct"
        private const val KEY_REDUCED_MOTION = "sentient_reduced_motion"
        private const val KEY_EXPRESSION_INTENSITY = "sentient_expr_intensity"
        private const val KEY_VOICELINK_ENABLED = "voicelink_enabled"
        private const val KEY_MIC_SOURCE = "voicelink_mic_source"
        private const val KEY_SPK_SOURCE = "voicelink_spk_source"
        private const val KEY_ROBOT_VOL = "voicelink_robot_vol"
        private const val KEY_MIC_MUTED = "voicelink_mic_muted"
        private const val KEY_SPK_MUTED = "voicelink_spk_muted"
        private const val KEY_AUTO_FALLBACK = "voicelink_auto_fallback"
        private const val KEY_VOICELINK_KEY = "voicelink_key_hex"
        private const val KEY_WIFI_SSID = "voicelink_wifi_ssid"
        private const val KEY_ROBOT_IP = "voicelink_robot_ip"
        private const val KEY_AUDIO_PORT = "voicelink_audio_port"
        const val AUDIO_SOURCE_AUTO = "auto"
        const val AUDIO_SOURCE_PHONE = "phone"
        const val AUDIO_SOURCE_ROBOT = "robot"
        const val NAV_SOURCE_AUTO_GMAPS = "auto_gmaps"
        const val NAV_SOURCE_ARIA_OSM = "aria_osm"
        const val NAV_SOURCE_DISABLED = "disabled"
        const val DEFAULT_OVERPASS_URL = "https://overpass-api.de/api/interpreter"
    }

    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    var lastDeviceAddress: String?
        get() = prefs.getString(KEY_LAST_DEVICE_ADDRESS, null)
        set(value) = prefs.edit().putString(KEY_LAST_DEVICE_ADDRESS, value).apply()

    var lastDeviceName: String?
        get() = prefs.getString(KEY_LAST_DEVICE_NAME, null)
        set(value) = prefs.edit().putString(KEY_LAST_DEVICE_NAME, value).apply()

    var autoReconnect: Boolean
        get() = prefs.getBoolean(KEY_AUTO_RECONNECT, true)
        set(value) = prefs.edit().putBoolean(KEY_AUTO_RECONNECT, value).apply()

    var batterySyncEnabled: Boolean
        get() = prefs.getBoolean(KEY_BATTERY_SYNC, true)
        set(value) = prefs.edit().putBoolean(KEY_BATTERY_SYNC, value).apply()

    var musicSyncEnabled: Boolean
        get() = prefs.getBoolean(KEY_MUSIC_SYNC, true)
        set(value) = prefs.edit().putBoolean(KEY_MUSIC_SYNC, value).apply()

    var displayMode: CompanionProtocol.DisplayMode
        get() = CompanionProtocol.DisplayMode.fromCode(prefs.getString(KEY_DISPLAY_MODE, "A"))
        set(value) = prefs.edit().putString(KEY_DISPLAY_MODE, value.code).apply()

    var lastSyncTimestampMs: Long
        get() = prefs.getLong(KEY_LAST_SYNC_MS, 0L)
        set(value) = prefs.edit().putLong(KEY_LAST_SYNC_MS, value).apply()

    var navigationSource: String
        get() = normalizeNavigationSource(prefs.getString(KEY_NAV_SOURCE, NAV_SOURCE_AUTO_GMAPS))
        set(value) = prefs.edit().putString(KEY_NAV_SOURCE, normalizeNavigationSource(value)).apply()

    var autoDetectGoogleMaps: Boolean
        get() = prefs.getBoolean(KEY_AUTO_DETECT_GMAPS, true)
        set(value) = prefs.edit().putBoolean(KEY_AUTO_DETECT_GMAPS, value).apply()

    var overpassBaseUrl: String
        get() = prefs.getString(KEY_OVERPASS_URL, DEFAULT_OVERPASS_URL) ?: DEFAULT_OVERPASS_URL
        set(value) = prefs.edit().putString(
            KEY_OVERPASS_URL,
            value.trim().ifEmpty { DEFAULT_OVERPASS_URL }
        ).apply()

    var strictOnDeviceOnly: Boolean
        get() = prefs.getBoolean(KEY_STRICT_ON_DEVICE, false)
        set(value) = prefs.edit().putBoolean(KEY_STRICT_ON_DEVICE, value).apply()

    var themeId: String
        get() = prefs.getString(KEY_THEME_ID, "arctic_cyan") ?: "arctic_cyan"
        set(value) = prefs.edit().putString(KEY_THEME_ID, value).apply()

    var conceptId: String
        get() = prefs.getString(KEY_CONCEPT_ID, "pure_orbit") ?: "pure_orbit"
        set(value) = prefs.edit().putString(KEY_CONCEPT_ID, value).apply()

    var haloIntensity: Int
        get() = prefs.getInt(KEY_HALO_INTENSITY, 65).coerceIn(0, 100)
        set(value) = prefs.edit().putInt(KEY_HALO_INTENSITY, value.coerceIn(0, 100)).apply()

    var brightnessPct: Int
        get() = prefs.getInt(KEY_BRIGHTNESS_PCT, 100).coerceIn(5, 100)
        set(value) = prefs.edit().putInt(KEY_BRIGHTNESS_PCT, value.coerceIn(5, 100)).apply()

    var reducedMotion: Boolean
        get() = prefs.getBoolean(KEY_REDUCED_MOTION, false)
        set(value) = prefs.edit().putBoolean(KEY_REDUCED_MOTION, value).apply()

    var expressionIntensity: Int
        get() = prefs.getInt(KEY_EXPRESSION_INTENSITY, 78).coerceIn(10, 125)
        set(value) = prefs.edit().putInt(KEY_EXPRESSION_INTENSITY, value.coerceIn(10, 125)).apply()

    var voiceLinkEnabled: Boolean
        get() = prefs.getBoolean(KEY_VOICELINK_ENABLED, true)
        set(value) = prefs.edit().putBoolean(KEY_VOICELINK_ENABLED, value).apply()

    var micSource: String
        get() = prefs.getString(KEY_MIC_SOURCE, AUDIO_SOURCE_AUTO) ?: AUDIO_SOURCE_AUTO
        set(value) = prefs.edit().putString(KEY_MIC_SOURCE, value).apply()

    var speakerSource: String
        get() = prefs.getString(KEY_SPK_SOURCE, AUDIO_SOURCE_AUTO) ?: AUDIO_SOURCE_AUTO
        set(value) = prefs.edit().putString(KEY_SPK_SOURCE, value).apply()

    var robotVolumePct: Int
        get() = prefs.getInt(KEY_ROBOT_VOL, 25).coerceIn(0, 100)
        set(value) = prefs.edit().putInt(KEY_ROBOT_VOL, value.coerceIn(0, 100)).apply()

    var micMuted: Boolean
        get() = prefs.getBoolean(KEY_MIC_MUTED, false)
        set(value) = prefs.edit().putBoolean(KEY_MIC_MUTED, value).apply()

    var spkMuted: Boolean
        get() = prefs.getBoolean(KEY_SPK_MUTED, false)
        set(value) = prefs.edit().putBoolean(KEY_SPK_MUTED, value).apply()

    var autoFallback: Boolean
        get() = prefs.getBoolean(KEY_AUTO_FALLBACK, true)
        set(value) = prefs.edit().putBoolean(KEY_AUTO_FALLBACK, value).apply()

    var wifiSsid: String
        get() = prefs.getString(KEY_WIFI_SSID, "") ?: ""
        set(value) = prefs.edit().putString(KEY_WIFI_SSID, value.trim()).apply()

    var robotIp: String
        get() = prefs.getString(KEY_ROBOT_IP, "") ?: ""
        set(value) = prefs.edit().putString(KEY_ROBOT_IP, value.trim()).apply()

    var audioPort: Int
        get() = prefs.getInt(KEY_AUDIO_PORT, 8765)
        set(value) = prefs.edit().putInt(KEY_AUDIO_PORT, value).apply()

    fun getOrCreateVoiceLinkKeyHex(): String {
        val wrapped = prefs.getString(KEY_VOICELINK_KEY, null)
        if (!wrapped.isNullOrBlank()) {
            val unwrapped = decryptWithKeystore(wrapped)
            if (unwrapped != null && unwrapped.length == 64) return unwrapped
            if (wrapped.length == 64) {
                // Migrate legacy plaintext key into Keystore-encrypted storage
                encryptWithKeystore(wrapped)?.let { enc ->
                    prefs.edit().putString(KEY_VOICELINK_KEY, enc).apply()
                }
                return wrapped
            }
        }
        val created = VoiceLinkTransportClient.generateLinkKeyHex()
        val stored = encryptWithKeystore(created) ?: created
        prefs.edit().putString(KEY_VOICELINK_KEY, stored).apply()
        return created
    }

    private fun getOrCreateKeystoreKey(): SecretKey? {
        return try {
            val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            val alias = "aria_voicelink_key_wrap"
            (ks.getKey(alias, null) as? SecretKey) ?: run {
                val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
                gen.init(
                    KeyGenParameterSpec.Builder(
                        alias,
                        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
                    )
                        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                        .setKeySize(256)
                        .build()
                )
                gen.generateKey()
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun encryptWithKeystore(plain: String): String? {
        return try {
            val key = getOrCreateKeystoreKey() ?: return null
            val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.ENCRYPT_MODE, key)
            }
            val iv = cipher.iv
            val ct = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
            "ks1:${Base64.encodeToString(iv, Base64.NO_WRAP)}:${Base64.encodeToString(ct, Base64.NO_WRAP)}"
        } catch (_: Throwable) {
            null
        }
    }

    private fun decryptWithKeystore(stored: String): String? {
        if (!stored.startsWith("ks1:")) return null
        return try {
            val parts = stored.split(":")
            if (parts.size != 3) return null
            val iv = Base64.decode(parts[1], Base64.NO_WRAP)
            val ct = Base64.decode(parts[2], Base64.NO_WRAP)
            val key = getOrCreateKeystoreKey() ?: return null
            val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
            }
            String(cipher.doFinal(ct), Charsets.UTF_8)
        } catch (_: Throwable) {
            null
        }
    }

    private fun normalizeNavigationSource(raw: String?): String {
        return when (raw?.lowercase()) {
            NAV_SOURCE_ARIA_OSM -> NAV_SOURCE_ARIA_OSM
            NAV_SOURCE_DISABLED -> NAV_SOURCE_DISABLED
            else -> NAV_SOURCE_AUTO_GMAPS
        }
    }

    fun saveLastDevice(address: String, name: String?) {
        prefs.edit()
            .putString(KEY_LAST_DEVICE_ADDRESS, address)
            .putString(KEY_LAST_DEVICE_NAME, name ?: CompanionProtocol.EXPECTED_DEVICE_NAME)
            .apply()
    }

    fun clearLastDevice() {
        prefs.edit()
            .remove(KEY_LAST_DEVICE_ADDRESS)
            .remove(KEY_LAST_DEVICE_NAME)
            .apply()
    }
}
