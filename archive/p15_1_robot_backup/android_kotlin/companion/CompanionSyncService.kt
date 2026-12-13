package com.aicompanion.app.ai_companion.companion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import com.aicompanion.app.ai_companion.BuildConfig
import com.aicompanion.app.ai_companion.MainActivity
import com.aicompanion.app.ai_companion.navigation.BleMapLink
import com.aicompanion.app.ai_companion.navigation.CompanionMapTransport
import com.aicompanion.app.ai_companion.navigation.NavigationSessionManager

/**
 * Foreground service managing ARIA-Orbit BLE connection, phone battery synchronization,
 * and system-wide media session synchronization independently of the Gemma AI engine.
 */
class CompanionSyncService : Service() {

    companion object {
        private const val TAG = "CompanionSyncService"
        const val CHANNEL_ID = "aria_companion_sync_channel"
        const val NOTIFICATION_ID = 4101
        private const val RESYNC_INTERVAL_MS = 5_000L

        const val ACTION_START = "com.aicompanion.app.companion.START"
        const val ACTION_CONNECT = "com.aicompanion.app.companion.CONNECT"
        const val ACTION_DISCONNECT = "com.aicompanion.app.companion.DISCONNECT"
        const val ACTION_SCAN = "com.aicompanion.app.companion.SCAN"
        const val ACTION_STOP_SERVICE = "com.aicompanion.app.companion.STOP"

        const val EXTRA_DEVICE_ADDRESS = "extra_device_address"
        const val EXTRA_DEVICE_NAME = "extra_device_name"

        @Volatile
        var instance: CompanionSyncService? = null
            private set

        var onStateEventListener: ((Map<String, Any?>) -> Unit)? = null
        var onVoiceLinkEventListener: ((Map<String, Any?>) -> Unit)? = null

        fun startService(context: Context) {
            val intent = Intent(context, CompanionSyncService::class.java).apply {
                action = ACTION_START
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun connectDevice(context: Context, address: String, name: String?) {
            val intent = Intent(context, CompanionSyncService::class.java).apply {
                action = ACTION_CONNECT
                putExtra(EXTRA_DEVICE_ADDRESS, address)
                putExtra(EXTRA_DEVICE_NAME, name)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun disconnectDevice(context: Context) {
            val intent = Intent(context, CompanionSyncService::class.java).apply {
                action = ACTION_DISCONNECT
            }
            context.startService(intent)
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var preferences: CompanionPreferences
    private lateinit var bleManager: CompanionBleManager
    private lateinit var batteryMonitor: PhoneBatteryMonitor
    private lateinit var mediaMonitor: MediaSessionMonitor
    private lateinit var mapTransport: CompanionMapTransport
    private lateinit var voiceLinkClient: VoiceLinkTransportClient
    private lateinit var directWifiConnector: RobotDirectWifiConnector

    private var latestBattery: PhoneBatteryMonitor.BatterySnapshot? = null
    private var latestMedia: MediaSessionMonitor.MediaSnapshot = MediaSessionMonitor.MediaSnapshot.STOPPED
    private var latestVoiceLinkStatus: CompanionProtocol.VoiceLinkStatus? = null
    private var softApInfo: CompanionProtocol.SoftApInfo? = null
    private var latestDiagStats: CompanionProtocol.FirmwareDiagStats? = null
    private var audioWifiError: String? = null
    private var rawAudioWifiError: String? = null
    private var wifiConnectionMethod: String = "direct"
    private var directWifiModeActive: Boolean = false
    private var bleAuthenticated: Boolean = false
    private var audioLatencyMs: Long = 0L
    private var lastMicRms: Double = 0.0
    private var lastMicSpeechDetected: Boolean = false
    private var activeVoiceSessionId: Int = 0
    private var lastSyncMs: Long = 0L
    private var isForegroundActive = false
    private var pendingWifiProvision: Pair<String, String>? = null
    private var pendingSoftApRequest: Boolean = false
    private var wifiStatusPollRemaining: Int = 0
    private var audioTcpRetryRemaining: Int = 0

    private val audioTcpRetryRunnable = object : Runnable {
        override fun run() {
            if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED ||
                voiceLinkClient.isConnected ||
                !preferences.voiceLinkEnabled
            ) {
                audioTcpRetryRemaining = 0
                return
            }
            val st = latestVoiceLinkStatus
            val canSta = st != null && st.netState == 2 && st.ipAddress != "0.0.0.0"
            val canAp = st != null && st.netState == 3 && st.ipAddress != "0.0.0.0" &&
                (directWifiConnector.boundNetwork != null || !directWifiModeActive)
            if ((canSta || canAp) && audioTcpRetryRemaining > 0) {
                audioTcpRetryRemaining--
                voiceLinkClient.connect(
                    st!!.ipAddress,
                    st.tcpPort,
                    preferences.getOrCreateVoiceLinkKeyHex(),
                    directWifiConnector.boundNetwork
                )
                mainHandler.postDelayed(this, 2000L)
            } else {
                audioTcpRetryRemaining = 0
            }
        }
    }

    private val wifiStatusPollRunnable = object : Runnable {
        override fun run() {
            if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) {
                wifiStatusPollRemaining = 0
                return
            }
            val st = latestVoiceLinkStatus
            val ready = st != null && (st.netState == 2 || st.netState == 3) && st.ipAddress != "0.0.0.0"
            if (!ready && wifiStatusPollRemaining > 0) {
                wifiStatusPollRemaining--
                bleManager.enqueueCommand(
                    CompanionBleManager.MessageKind.OTHER,
                    CompanionProtocol.encodeVoiceLinkNetStatus()
                )
                mainHandler.postDelayed(this, 1500L)
            } else {
                wifiStatusPollRemaining = 0
            }
        }
    }

    private val periodicResyncRunnable = object : Runnable {
        override fun run() {
            if (bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED) {
                sendFullSnapshot()
                mainHandler.postDelayed(this, RESYNC_INTERVAL_MS)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        preferences = CompanionPreferences(this)
        lastSyncMs = preferences.lastSyncTimestampMs

        bleManager = CompanionBleManager(this).apply {
            setAutoReconnect(preferences.autoReconnect)
            register()
            onStateChanged = { state, error ->
                handleBleStateChanged(state, error)
            }
            onDevicesUpdated = {
                broadcastState()
            }
            onBluetoothEnabledChanged = {
                broadcastState()
            }
            onReady = {
                handleBleReady()
            }
            onMapNotifyReceived = { bytes ->
                if (bytes.isNotEmpty() && bytes[0] == CompanionProtocol.RESP_BLE_CHALLENGE && bytes.size >= 17) {
                    val nonce = bytes.copyOfRange(1, 17)
                    val keyHex = preferences.getOrCreateVoiceLinkKeyHex()
                    CompanionProtocol.encodeVoiceLinkBleAuth(keyHex, nonce)?.let { authCmd ->
                        bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, authCmd)
                        bleAuthenticated = true
                        pendingWifiProvision?.let { (ssid, pass) ->
                            bleManager.enqueueCommand(
                                CompanionBleManager.MessageKind.OTHER,
                                CompanionProtocol.encodeVoiceLinkWifi(ssid, pass)
                            )
                            pendingWifiProvision = null
                        }
                        if (pendingSoftApRequest) {
                            bleManager.enqueueCommand(
                                CompanionBleManager.MessageKind.OTHER,
                                CompanionProtocol.encodeVoiceLinkAp()
                            )
                            pendingSoftApRequest = false
                        }
                    }
                } else if (bytes.isNotEmpty() && bytes[0] == CompanionProtocol.RESP_SOFTAP_INFO) {
                    val keyHex = preferences.getOrCreateVoiceLinkKeyHex()
                    CompanionProtocol.parseSoftApInfo(bytes, keyHex)?.let { info ->
                        softApInfo = info
                        bleAuthenticated = true
                        preferences.robotIp = info.ipAddress
                        preferences.audioPort = info.tcpPort
                        if (directWifiModeActive && directWifiConnector.boundNetwork == null) {
                            directWifiConnector.requestRobotNetwork(info.ssid, info.passphrase)
                        }
                        broadcastState()
                    }
                } else if (bytes.isNotEmpty() && bytes[0] == CompanionProtocol.RESP_DIAG_STATS) {
                    CompanionProtocol.parseFirmwareDiagStats(bytes)?.let { stats ->
                        latestDiagStats = stats
                        broadcastState()
                    }
                } else if (bytes.isNotEmpty() && bytes[0] == CompanionProtocol.RESP_VOICELINK_STATUS) {
                    CompanionProtocol.parseVoiceLinkStatus(bytes)?.let { st ->
                        latestVoiceLinkStatus = st
                        if (st.hasKey) bleAuthenticated = true
                        if (st.netState == 4) {
                            audioWifiError = "VoiceLink key mismatch (run audio_reset_key on robot)"
                            rawAudioWifiError = "AUTH_ERROR"
                        } else if ((st.netState == 2 || st.netState == 3) && st.ipAddress != "0.0.0.0") {
                            if (voiceLinkClient.isConnected) {
                                audioWifiError = null
                                rawAudioWifiError = null
                            }
                            pendingWifiProvision = null
                            pendingSoftApRequest = false
                            wifiStatusPollRemaining = 0
                            mainHandler.removeCallbacks(wifiStatusPollRunnable)
                        }
                        if (st.ipAddress != "0.0.0.0" && st.ipAddress != preferences.robotIp) {
                            preferences.robotIp = st.ipAddress
                        }
                        val canAutoConnectSta = st.netState == 2 && st.ipAddress != "0.0.0.0"
                        val canAutoConnectSoftAp = st.netState == 3 && st.ipAddress != "0.0.0.0" &&
                            (directWifiConnector.boundNetwork != null || !directWifiModeActive)
                        if (preferences.voiceLinkEnabled &&
                            (canAutoConnectSta || canAutoConnectSoftAp) &&
                            !voiceLinkClient.isConnected
                        ) {
                            voiceLinkClient.connect(
                                st.ipAddress,
                                st.tcpPort,
                                preferences.getOrCreateVoiceLinkKeyHex(),
                                directWifiConnector.boundNetwork
                            )
                            mainHandler.removeCallbacks(audioTcpRetryRunnable)
                            audioTcpRetryRemaining = 3
                            mainHandler.postDelayed(audioTcpRetryRunnable, 2000L)
                        }
                        broadcastState()
                    }
                } else {
                    mapTransport.onNotifyPacket(bytes)
                }
            }
            onMapWriteIdle = {
                mapTransport.onWriteIdle()
            }
            onMtuNegotiated = {
                broadcastState()
            }
        }

        mapTransport = CompanionMapTransport(
            object : BleMapLink {
                override fun isConnected(): Boolean =
                    bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED

                override fun isFirmwareMapSupported(): Boolean =
                    bleManager.isFirmwareMapSupported()

                override fun getNegotiatedMtu(): Int = bleManager.getNegotiatedMtu()

                override fun getNegotiatedMaxPayload(): Int = bleManager.getNegotiatedMaxPayload()

                override fun isMapFrameInFlight(): Boolean = bleManager.isMapFrameInFlight()

                override fun enqueueMapPackets(
                    kind: CompanionBleManager.MessageKind,
                    packets: List<ByteArray>,
                    onComplete: ((Boolean) -> Unit)?
                ): Boolean = bleManager.enqueueMapPackets(kind, packets, onComplete)
            }
        ).apply {
            onStatusUpdated = {
                broadcastState()
                NavigationSessionManager.onBatteryOrTransportChanged()
            }
        }

        batteryMonitor = PhoneBatteryMonitor(this).apply {
            onBatteryChanged = { snapshot ->
                latestBattery = snapshot
                if (preferences.batterySyncEnabled &&
                    bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED
                ) {
                    sendBatterySnapshot(snapshot)
                }
                NavigationSessionManager.onBatteryOrTransportChanged()
                broadcastState()
            }
        }

        mediaMonitor = MediaSessionMonitor(this).apply {
            onMediaChanged = { snapshot ->
                latestMedia = snapshot
                if (preferences.musicSyncEnabled &&
                    bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED
                ) {
                    sendMediaSnapshot(snapshot)
                }
                updateNotification()
                broadcastState()
            }
        }

        directWifiConnector = RobotDirectWifiConnector(this).apply {
            onStateChanged = { dwState, network, err ->
                if (dwState == RobotDirectWifiConnector.DirectWifiState.CONNECTED && network != null) {
                    audioWifiError = null
                    rawAudioWifiError = null
                    val ip = softApInfo?.ipAddress ?: latestVoiceLinkStatus?.ipAddress?.takeIf { it != "0.0.0.0" } ?: "192.168.4.1"
                    val port = softApInfo?.tcpPort ?: latestVoiceLinkStatus?.tcpPort ?: preferences.audioPort
                    voiceLinkClient.connect(ip, port, preferences.getOrCreateVoiceLinkKeyHex(), network)
                } else if (err != null) {
                    rawAudioWifiError = err
                    audioWifiError = RobotDirectWifiConnector.translateNetworkError(err)
                }
                broadcastState()
            }
        }

        voiceLinkClient = VoiceLinkTransportClient(this).apply {
            onConnectionChanged = { connected, error ->
                rawAudioWifiError = if (connected) null else error
                audioWifiError = if (connected) null else RobotDirectWifiConnector.translateNetworkError(error)
                broadcastState()
            }
            onMicProgress = { sessionId, durationMs, rms, speechDetected ->
                lastMicRms = rms
                lastMicSpeechDetected = speechDetected
                onVoiceLinkEventListener?.invoke(
                    mapOf(
                        "type" to "vlMicProgress",
                        "sessionId" to sessionId,
                        "durationMs" to durationMs,
                        "rms" to rms,
                        "speechDetected" to speechDetected,
                    )
                )
            }
            onMicRecordingCompleted = { sessionId, wavFilePath, durationMs, fileSizeBytes ->
                onVoiceLinkEventListener?.invoke(
                    mapOf(
                        "type" to "vlMicCompleted",
                        "sessionId" to sessionId,
                        "filePath" to wavFilePath,
                        "durationMs" to durationMs,
                        "fileSizeBytes" to fileSizeBytes,
                    )
                )
            }
            onSpeakerAckStart = { sessionId ->
                onVoiceLinkEventListener?.invoke(
                    mapOf("type" to "vlSpkAckStart", "sessionId" to sessionId)
                )
            }
            onSpeakerAckDone = { sessionId ->
                onVoiceLinkEventListener?.invoke(
                    mapOf("type" to "vlSpkAckDone", "sessionId" to sessionId)
                )
            }
            onLatencyMeasured = { rttMs ->
                audioLatencyMs = rttMs
                broadcastState()
            }
        }

        CompanionNotificationListener.onListenerStateChanged = { granted ->
            mainHandler.post {
                if (granted) {
                    mediaMonitor.start()
                } else {
                    mediaMonitor.stop()
                    com.aicompanion.app.ai_companion.navigation.GoogleMapsNavigationMonitor.onListenerDisconnected()
                }
                broadcastState()
            }
        }

        createNotificationChannel()
        NavigationSessionManager.initialize(this)
        batteryMonitor.start()
        latestBattery = batteryMonitor.readCurrentSnapshot()
        mediaMonitor.start()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureForeground()
        when (intent?.action) {
            ACTION_CONNECT -> {
                val address = intent.getStringExtra(EXTRA_DEVICE_ADDRESS)
                val name = intent.getStringExtra(EXTRA_DEVICE_NAME)
                if (!address.isNullOrBlank()) {
                    preferences.saveLastDevice(address, name)
                    bleManager.connect(address, name)
                }
            }
            ACTION_DISCONNECT -> {
                mainHandler.removeCallbacks(periodicResyncRunnable)
                bleManager.disconnect(manual = true)
                stopForegroundCompat()
                stopSelf()
            }
            ACTION_SCAN -> {
                bleManager.startScan()
            }
            ACTION_STOP_SERVICE -> {
                mainHandler.removeCallbacks(periodicResyncRunnable)
                bleManager.disconnect(manual = true)
                stopForegroundCompat()
                stopSelf()
            }
            ACTION_START, null -> {
                // If auto-reconnect is enabled and we have a saved device while disconnected, try connecting
                val savedAddr = preferences.lastDeviceAddress
                if (preferences.autoReconnect &&
                    !savedAddr.isNullOrBlank() &&
                    bleManager.getState() == CompanionBleManager.ConnectionState.DISCONNECTED &&
                    bleManager.isBluetoothEnabled() &&
                    bleManager.hasConnectPermission()
                ) {
                    bleManager.connect(savedAddr, preferences.lastDeviceName)
                }
            }
        }
        broadcastState()
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        mainHandler.removeCallbacks(periodicResyncRunnable)
        CompanionNotificationListener.onListenerStateChanged = null
        batteryMonitor.stop()
        mediaMonitor.stop()
        bleManager.dispose()
        if (instance === this) {
            instance = null
        }
        super.onDestroy()
    }

    // --- Public API for CompanionPlatformChannel ---

    fun startScan(): Boolean {
        ensureForeground()
        return bleManager.startScan()
    }

    fun stopScan() {
        bleManager.stopScan()
    }

    fun connect(address: String, name: String?) {
        ensureForeground()
        preferences.saveLastDevice(address, name)
        bleManager.connect(address, name)
    }

    fun disconnect() {
        mainHandler.removeCallbacks(periodicResyncRunnable)
        bleManager.disconnect(manual = true)
        updateNotification()
        broadcastState()
    }

    fun setAutoReconnect(enabled: Boolean) {
        preferences.autoReconnect = enabled
        bleManager.setAutoReconnect(enabled)
        broadcastState()
    }

    fun setBatterySyncEnabled(enabled: Boolean) {
        preferences.batterySyncEnabled = enabled
        if (enabled && bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED) {
            latestBattery?.let { sendBatterySnapshot(it) }
        }
        broadcastState()
    }

    fun setMusicSyncEnabled(enabled: Boolean) {
        preferences.musicSyncEnabled = enabled
        if (bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED) {
            if (enabled) {
                mediaMonitor.refresh()
                sendMediaSnapshot(mediaMonitor.getCurrentSnapshot())
            } else {
                sendMediaSnapshot(MediaSessionMonitor.MediaSnapshot.STOPPED)
            }
        }
        broadcastState()
    }

    fun setDisplayMode(modeCode: String): Boolean {
        val mode = CompanionProtocol.DisplayMode.fromCode(modeCode)
        preferences.displayMode = mode
        val sent = if (bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED) {
            bleManager.enqueueCommand(
                CompanionBleManager.MessageKind.DISPLAY_MODE,
                CompanionProtocol.encodeDisplayMode(mode)
            )
        } else {
            false
        }
        broadcastState()
        return sent
    }

    fun sendExpression(expression: String): Boolean {
        val cmd = CompanionProtocol.encodeExpression(expression) ?: return false
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.EXPRESSION, cmd)
    }

    fun sendExpressionWithIntensity(expression: String, intensityPct: Int): Boolean {
        preferences.expressionIntensity = intensityPct
        val cmd = CompanionProtocol.encodeExpressionWithIntensity(expression, intensityPct) ?: return false
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.EXPRESSION, cmd)
    }

    fun setTheme(themeId: String): Boolean {
        val cmd = CompanionProtocol.encodeTheme(themeId) ?: return false
        preferences.themeId = themeId
        val sent = if (isBleConnected()) bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, cmd) else false
        broadcastState()
        return sent
    }

    fun setConcept(conceptId: String): Boolean {
        val cmd = CompanionProtocol.encodeConcept(conceptId) ?: return false
        preferences.conceptId = conceptId
        val sent = if (isBleConnected()) bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, cmd) else false
        broadcastState()
        return sent
    }

    fun playSequence(sequenceId: String): Boolean {
        val cmd = CompanionProtocol.encodeSequence(sequenceId) ?: return false
        return if (isBleConnected()) bleManager.enqueueCommand(CompanionBleManager.MessageKind.EXPRESSION, cmd) else false
    }

    fun setActivity(activityId: String): Boolean {
        val cmd = CompanionProtocol.encodeActivity(activityId)
        return if (isBleConnected()) bleManager.enqueueCommand(CompanionBleManager.MessageKind.EXPRESSION, cmd) else false
    }

    fun setGaze(gxPct: Int, gyPct: Int): Boolean {
        return if (isBleConnected()) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeGaze(gxPct, gyPct))
        } else false
    }

    fun setHaloIntensity(pct: Int): Boolean {
        preferences.haloIntensity = pct
        val sent = if (isBleConnected()) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeHalo(pct))
        } else false
        broadcastState()
        return sent
    }

    fun setBrightness(pct: Int): Boolean {
        preferences.brightnessPct = pct
        val sent = if (isBleConnected()) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeBrightness(pct))
        } else false
        broadcastState()
        return sent
    }

    fun setReducedMotion(enabled: Boolean): Boolean {
        preferences.reducedMotion = enabled
        val sent = if (isBleConnected()) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeReducedMotion(enabled))
        } else false
        broadcastState()
        return sent
    }

    fun sendAmplitude(pct: Int): Boolean {
        return if (isBleConnected()) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeAmplitude(pct))
        } else false
    }

    fun runDemo(cmdName: String): Boolean {
        return if (isBleConnected()) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeDemoCommand(cmdName))
        } else false
    }

    fun sendClockSync() {
        if (!isBleConnected()) return
        val nowMs = System.currentTimeMillis()
        val tzMin = java.util.TimeZone.getDefault().getOffset(nowMs) / 60000
        bleManager.enqueueCommand(
            CompanionBleManager.MessageKind.OTHER,
            CompanionProtocol.encodeClockSync(nowMs / 1000L, tzMin)
        )
    }

    fun refreshSnapshots() {
        latestBattery = batteryMonitor.readCurrentSnapshot()
        mediaMonitor.refresh()
        latestMedia = mediaMonitor.getCurrentSnapshot()
        broadcastState()
    }

    fun isBleConnected(): Boolean =
        bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED

    fun getMapTransport(): CompanionMapTransport = mapTransport

    fun notifyStateChanged() {
        mainHandler.post {
            updateNotification()
            broadcastState()
        }
    }

    fun buildStateMap(): Map<String, Any?> {
        val battery = latestBattery ?: batteryMonitor.readCurrentSnapshot()?.also { latestBattery = it }
        val media = mediaMonitor.getCurrentSnapshot()
        return mapOf(
            "connectionState" to bleManager.getState().name.lowercase(),
            "errorMessage" to bleManager.getLastError(),
            "bluetoothSupported" to bleManager.isBluetoothSupported(),
            "bluetoothEnabled" to bleManager.isBluetoothEnabled(),
            "hasBluetoothPermissions" to (bleManager.hasScanPermission() && bleManager.hasConnectPermission()),
            "hasNotificationAccess" to MediaSessionMonitor.isNotificationAccessGranted(this),
            "mediaSyncAvailable" to BuildConfig.SYSTEM_MEDIA_SYNC_ENABLED,
            "connectedDeviceAddress" to bleManager.getConnectedDeviceAddress(),
            "connectedDeviceName" to bleManager.getConnectedDeviceName(),
            "lastDeviceAddress" to preferences.lastDeviceAddress,
            "lastDeviceName" to preferences.lastDeviceName,
            "autoReconnect" to preferences.autoReconnect,
            "batterySyncEnabled" to preferences.batterySyncEnabled,
            "musicSyncEnabled" to preferences.musicSyncEnabled,
            "displayMode" to preferences.displayMode.code,
            "lastSyncTimestampMs" to lastSyncMs,
            "discoveredDevices" to bleManager.getDiscoveredDevices().map { it.toMap() },
            "battery" to battery?.toMap(),
            "media" to media.toMap(),
            "mapTransport" to mapTransport.snapshot().toMap(),
            "navigationSource" to preferences.navigationSource,
            "autoDetectGoogleMaps" to preferences.autoDetectGoogleMaps,
            "themeId" to preferences.themeId,
            "conceptId" to preferences.conceptId,
            "haloIntensity" to preferences.haloIntensity,
            "brightnessPct" to preferences.brightnessPct,
            "reducedMotion" to preferences.reducedMotion,
            "expressionIntensity" to preferences.expressionIntensity,
            "voiceLink" to buildVoiceLinkMap()
        )
    }

    private fun buildVoiceLinkMap(): Map<String, Any?> {
        val st = latestVoiceLinkStatus
        return mapOf(
            "enabled" to preferences.voiceLinkEnabled,
            "micSource" to preferences.micSource,
            "speakerSource" to preferences.speakerSource,
            "robotVolumePct" to (st?.volumePct ?: preferences.robotVolumePct),
            "micMuted" to (st?.micMuted ?: preferences.micMuted),
            "spkMuted" to (st?.spkMuted ?: preferences.spkMuted),
            "autoFallback" to preferences.autoFallback,
            "wifiSsid" to preferences.wifiSsid,
            "robotIp" to (st?.ipAddress ?: preferences.robotIp),
            "audioPort" to (st?.tcpPort ?: preferences.audioPort),
            "netState" to (st?.netState ?: 0),
            "audioWifiConnected" to voiceLinkClient.isConnected,
            "audioAuthenticated" to (st?.audioAuthenticated ?: voiceLinkClient.isConnected),
            "micPinReserved" to (st?.micPinReserved ?: false),
            "spkPinReserved" to (st?.spkPinReserved ?: false),
            "micInitialized" to (st?.micInitialized ?: false),
            "spkInitialized" to (st?.spkInitialized ?: false),
            "lastMicRms" to lastMicRms,
            "micSpeechDetected" to lastMicSpeechDetected,
            "audioLatencyMs" to audioLatencyMs,
            "audioWifiError" to audioWifiError,
            "rawAudioWifiError" to rawAudioWifiError,
            "wifiConnectionMethod" to wifiConnectionMethod,
            "directWifiState" to directWifiConnector.state.name.lowercase(),
            "directWifiRoute" to directWifiConnector.lastRouteInfo,
            "softApSsid" to (softApInfo?.ssid ?: ""),
            "bleAuthenticated" to bleAuthenticated,
            "phoneHotspotActive" to directWifiConnector.isPhoneHotspotLikelyActive(),
            "voiceBytesSent" to voiceLinkClient.bytesSent,
            "voiceBytesReceived" to voiceLinkClient.bytesReceived,
            "diagFreeHeap" to (latestDiagStats?.freeHeapBytes ?: 0L),
            "diagLargestBlock" to (latestDiagStats?.largestBlockBytes ?: 0L),
            "diagMicSamples" to (latestDiagStats?.micSampleCount ?: 0L),
            "diagSpkSamples" to (latestDiagStats?.spkSamplesPlayed ?: 0L),
            "diagSpkUnderruns" to (latestDiagStats?.spkUnderruns ?: 0L),
            "diagMicOverruns" to (latestDiagStats?.micOverruns ?: 0L),
            "diagDroppedPackets" to (latestDiagStats?.droppedPackets ?: 0L),
            "diagAuthFailures" to (latestDiagStats?.authFailures ?: 0L),
            "activeSessionId" to activeVoiceSessionId,
        )
    }

    // --- Internal Helpers ---

    private fun handleBleStateChanged(state: CompanionBleManager.ConnectionState, error: String?) {
        if (state != CompanionBleManager.ConnectionState.CONNECTED) {
            mainHandler.removeCallbacks(periodicResyncRunnable)
            mainHandler.removeCallbacks(wifiStatusPollRunnable)
            mapTransport.onBleDisconnected()
            NavigationSessionManager.onBluetoothDisconnected()
            voiceLinkClient.cancelMicSession()
            voiceLinkClient.disconnect()
            directWifiConnector.release()
            directWifiModeActive = false
            bleAuthenticated = false
            softApInfo = null
            latestVoiceLinkStatus = null
        }
        updateNotification()
        broadcastState()
    }

    private fun handleBleReady() {
        val addr = bleManager.getConnectedDeviceAddress()
        val name = bleManager.getConnectedDeviceName()
        if (!addr.isNullOrBlank()) {
            preferences.saveLastDevice(addr, name)
        }

        // Send initial display mode, SENTIENT settings, clock sync, and complete battery + media snapshot
        bleManager.enqueueCommand(
            CompanionBleManager.MessageKind.DISPLAY_MODE,
            CompanionProtocol.encodeDisplayMode(preferences.displayMode)
        )
        CompanionProtocol.encodeTheme(preferences.themeId)?.let {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, it)
        }
        CompanionProtocol.encodeConcept(preferences.conceptId)?.let {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, it)
        }
        bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeHalo(preferences.haloIntensity))
        bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeBrightness(preferences.brightnessPct))
        bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeReducedMotion(preferences.reducedMotion))
        if (preferences.voiceLinkEnabled) {
            val keyHex = preferences.getOrCreateVoiceLinkKeyHex()
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkKey(keyHex))
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkVolume(preferences.robotVolumePct))
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkMicMute(preferences.micMuted))
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkSpkMute(preferences.spkMuted))
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkNetStatus())
        }
        sendClockSync()
        sendFullSnapshot()
        mapTransport.onBleConnected()
        NavigationSessionManager.onBluetoothReadyForNavigation()

        mainHandler.removeCallbacks(periodicResyncRunnable)
        mainHandler.postDelayed(periodicResyncRunnable, RESYNC_INTERVAL_MS)
        updateNotification()
        broadcastState()
    }

    private fun sendFullSnapshot() {
        if (preferences.batterySyncEnabled) {
            val battery = batteryMonitor.readCurrentSnapshot() ?: latestBattery
            if (battery != null) {
                latestBattery = battery
                sendBatterySnapshot(battery)
            }
        }
        if (preferences.musicSyncEnabled) {
            val media = mediaMonitor.getCurrentSnapshot()
            latestMedia = media
            sendMediaSnapshot(media)
        } else {
            sendMediaSnapshot(MediaSessionMonitor.MediaSnapshot.STOPPED)
        }
    }

    private fun sendBatterySnapshot(snapshot: PhoneBatteryMonitor.BatterySnapshot) {
        val cmd = CompanionProtocol.encodeBattery(snapshot.percentage, snapshot.isCharging)
        if (bleManager.enqueueCommand(CompanionBleManager.MessageKind.BATTERY, cmd)) {
            markSynced()
        }
    }

    private fun sendMediaSnapshot(snapshot: MediaSessionMonitor.MediaSnapshot) {
        val cmd = CompanionProtocol.encodeMedia(
            status = snapshot.status,
            positionMs = snapshot.currentPositionMs(),
            durationMs = snapshot.durationMs,
            title = snapshot.title,
            artist = snapshot.artist
        )
        if (bleManager.enqueueCommand(CompanionBleManager.MessageKind.MEDIA, cmd)) {
            markSynced()
        }
    }

    private fun markSynced() {
        lastSyncMs = System.currentTimeMillis()
        preferences.lastSyncTimestampMs = lastSyncMs
    }

    private fun broadcastState() {
        onStateEventListener?.invoke(buildStateMap())
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "ARIA Companion Sync",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Persistent notification for ARIA-Orbit Bluetooth companion sync"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun ensureForeground() {
        if (isForegroundActive) return
        val notification = buildNotification()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isForegroundActive = true
        } catch (se: SecurityException) {
            Log.w(TAG, "Missing permission for connectedDevice foreground service: ${se.message}")
        } catch (e: Exception) {
            Log.e(TAG, "Failed starting foreground service", e)
        }
    }

    private fun stopForegroundCompat() {
        isForegroundActive = false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
    }

    private fun updateNotification() {
        if (!isForegroundActive) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val disconnectIntent = Intent(this, CompanionSyncService::class.java).apply {
            action = ACTION_DISCONNECT
        }
        val disconnectPending = PendingIntent.getService(
            this,
            1,
            disconnectIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stateText = when (bleManager.getState()) {
            CompanionBleManager.ConnectionState.CONNECTED -> {
                val devName = bleManager.getConnectedDeviceName() ?: CompanionProtocol.EXPECTED_DEVICE_NAME
                when {
                    NavigationSessionManager.isBackgroundLocationBlocked() ->
                        "Google Maps detected • Tap to activate live GPS map"
                    NavigationSessionManager.isGoogleMapsCompanionActive() ->
                        "Connected to $devName • Google Maps Companion active"
                    NavigationSessionManager.isSessionActive() ->
                        "Connected to $devName • MiniMap Navigation active"
                    latestMedia.status == CompanionProtocol.PlaybackStatus.PLAYING && latestMedia.title.isNotBlank() ->
                        "Connected to $devName • Playing ${latestMedia.title}"
                    else ->
                        "Connected to $devName • Syncing battery & media"
                }
            }
            CompanionBleManager.ConnectionState.CONNECTING -> "Connecting to ARIA-Orbit..."
            CompanionBleManager.ConnectionState.RECONNECTING -> "Reconnecting to ARIA-Orbit..."
            CompanionBleManager.ConnectionState.SCANNING -> "Scanning for ARIA-Orbit..."
            CompanionBleManager.ConnectionState.ERROR -> bleManager.getLastError() ?: "Connection error"
            CompanionBleManager.ConnectionState.DISCONNECTED -> "ARIA Companion ready"
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("ARIA Companion")
            .setContentText(stateText)
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPending)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Disconnect",
                disconnectPending
            )
            .build()
    }

    // --- VoiceLink Audio Control API ---

    fun configureRobotWifi(ssid: String, password: String): Boolean {
        preferences.wifiSsid = ssid
        directWifiModeActive = false
        directWifiConnector.release()
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        audioWifiError = null
        rawAudioWifiError = null
        pendingWifiProvision = ssid to password
        pendingSoftApRequest = false
        val keyHex = preferences.getOrCreateVoiceLinkKeyHex()
        bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkKey(keyHex))
        val ok = bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkWifi(ssid, password))
        if (ok) {
            mainHandler.removeCallbacks(wifiStatusPollRunnable)
            wifiStatusPollRemaining = 10
            mainHandler.postDelayed(wifiStatusPollRunnable, 1500L)
        }
        broadcastState()
        return ok
    }

    fun startRobotSoftAp(): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        audioWifiError = null
        rawAudioWifiError = null
        pendingSoftApRequest = true
        pendingWifiProvision = null
        val keyHex = preferences.getOrCreateVoiceLinkKeyHex()
        bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkKey(keyHex))
        val ok = bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkAp())
        if (ok) {
            mainHandler.removeCallbacks(wifiStatusPollRunnable)
            wifiStatusPollRemaining = 6
            mainHandler.postDelayed(wifiStatusPollRunnable, 1000L)
        }
        broadcastState()
        return ok
    }

    fun connectRobotDirectWifi(): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        wifiConnectionMethod = "direct"
        directWifiModeActive = true
        audioWifiError = null
        rawAudioWifiError = null
        val cached = softApInfo
        if (cached != null && latestVoiceLinkStatus?.netState == 3) {
            directWifiConnector.requestRobotNetwork(cached.ssid, cached.passphrase)
            broadcastState()
            return true
        }
        return startRobotSoftAp()
    }

    fun disconnectRobotDirectWifi() {
        directWifiModeActive = false
        voiceLinkClient.disconnect()
        directWifiConnector.release()
        if (bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkOff())
        }
        broadcastState()
    }

    fun setWifiConnectionMethod(method: String) {
        wifiConnectionMethod = method
        if (method != "direct") {
            directWifiModeActive = false
            directWifiConnector.release()
        }
        broadcastState()
    }

    fun requestDiagStats(): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkDiagGet())
    }

    fun runTftDiagnostic(mode: String): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkTftTest(mode))
    }

    fun stopRobotMicTest(): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkTestMicStop())
    }

    fun connectAudioWifi(ipOverride: String? = null, portOverride: Int? = null): Boolean {
        val host = ipOverride?.trim()?.takeIf { it.isNotEmpty() }
            ?: latestVoiceLinkStatus?.ipAddress?.takeIf { it != "0.0.0.0" }
            ?: preferences.robotIp
        if (host.isBlank() || host == "0.0.0.0") return false
        val port = portOverride ?: latestVoiceLinkStatus?.tcpPort ?: preferences.audioPort
        preferences.robotIp = host
        preferences.audioPort = port
        voiceLinkClient.connect(
            host,
            port,
            preferences.getOrCreateVoiceLinkKeyHex(),
            directWifiConnector.boundNetwork
        )
        return true
    }

    fun disconnectAudioWifi() {
        directWifiModeActive = false
        voiceLinkClient.disconnect()
        directWifiConnector.release()
        broadcastState()
    }

    fun requestVoiceLinkStatus(): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkNetStatus())
    }

    fun startRobotMicSession(sessionId: Int): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        activeVoiceSessionId = sessionId
        voiceLinkClient.beginMicSession(sessionId)
        val ok = bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkMicStart(sessionId))
        broadcastState()
        return ok
    }

    fun stopRobotMicSession(sessionId: Int): String? {
        if (bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkMicStop(sessionId))
        }
        val wavPath = voiceLinkClient.finishMicSessionToWav()
        activeVoiceSessionId = 0
        broadcastState()
        return wavPath
    }

    fun cancelRobotAudio(sessionId: Int = 0): Boolean {
        activeVoiceSessionId = 0
        voiceLinkClient.cancelMicSession()
        voiceLinkClient.sendCancel(sessionId)
        if (bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED) {
            return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkCancel(sessionId))
        }
        return true
    }

    fun sendRobotSpeakerPcm16k(sessionId: Int, pcm16kMono: ByteArray): Boolean {
        if (!voiceLinkClient.isConnected) return false
        activeVoiceSessionId = sessionId
        if (bleManager.getState() == CompanionBleManager.ConnectionState.CONNECTED) {
            bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkSpkStart(sessionId))
        }
        return voiceLinkClient.sendSpeakerPcm16k(sessionId, pcm16kMono)
    }

    fun sendRobotSpeakerWavFile(sessionId: Int, wavPath: String): Boolean {
        val pcm16k = VoiceLinkTransportClient.extractPcm16kMonoFromWav(java.io.File(wavPath)) ?: return false
        return sendRobotSpeakerPcm16k(sessionId, pcm16k)
    }

    fun setRobotVolume(pct: Int): Boolean {
        preferences.robotVolumePct = pct
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) {
            broadcastState()
            return false
        }
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkVolume(pct))
    }

    fun setRobotMicMuted(muted: Boolean): Boolean {
        preferences.micMuted = muted
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) {
            broadcastState()
            return false
        }
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkMicMute(muted))
    }

    fun setRobotSpkMuted(muted: Boolean): Boolean {
        preferences.spkMuted = muted
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) {
            broadcastState()
            return false
        }
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkSpkMute(muted))
    }

    fun testRobotMic(): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkTestMic())
    }

    fun testRobotSpeaker(): Boolean {
        if (bleManager.getState() != CompanionBleManager.ConnectionState.CONNECTED) return false
        return bleManager.enqueueCommand(CompanionBleManager.MessageKind.OTHER, CompanionProtocol.encodeVoiceLinkTestSpk())
    }

    fun pingRobotAudio(): Boolean {
        if (!voiceLinkClient.isConnected) return false
        voiceLinkClient.sendPing()
        return true
    }

    fun isAudioWifiConnected(): Boolean = voiceLinkClient.isConnected
}
