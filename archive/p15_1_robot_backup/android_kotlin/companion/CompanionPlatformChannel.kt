package com.aicompanion.app.ai_companion.companion

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.aicompanion.app.ai_companion.BuildConfig
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Platform channel bridging Flutter UI with [CompanionSyncService], [CompanionBleManager],
 * [PhoneBatteryMonitor], and [MediaSessionMonitor].
 */
class CompanionPlatformChannel(
    private val context: Context,
    private var activityProvider: (() -> Activity?)? = null
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL_NAME = "com.aicompanion.app/companion"
        const val EVENT_CHANNEL_NAME = "com.aicompanion.app/companion_stream"
        const val REQUEST_CODE_COMPANION_PERMISSIONS = 5201
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val preferences = CompanionPreferences(context)
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    fun register(messenger: BinaryMessenger) {
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME).apply {
            setMethodCallHandler(this@CompanionPlatformChannel)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME).apply {
            setStreamHandler(this@CompanionPlatformChannel)
        }
        CompanionSyncService.onStateEventListener = { stateMap ->
            mainHandler.post {
                eventSink?.success(stateMap)
            }
        }
        CompanionSyncService.onVoiceLinkEventListener = { ev ->
            mainHandler.post {
                eventSink?.success(ev)
            }
        }
    }

    fun cleanUp() {
        CompanionSyncService.onStateEventListener = null
        CompanionSyncService.onVoiceLinkEventListener = null
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)
        methodChannel = null
        eventChannel = null
        eventSink = null
        activityProvider = null
        pendingPermissionResult = null
    }

    fun handleRequestPermissionsResult(
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        @Suppress("UNUSED_PARAMETER") grantResults: IntArray
    ): Boolean {
        if (requestCode != REQUEST_CODE_COMPANION_PERMISSIONS) return false
        val result = pendingPermissionResult
        pendingPermissionResult = null
        result?.success(hasBluetoothPermissions())
        eventSink?.success(currentSnapshotMap())
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getState" -> {
                CompanionSyncService.instance?.refreshSnapshots()
                result.success(currentSnapshotMap())
            }
            "requestBluetoothPermissions" -> {
                requestPermissions(result)
            }
            "openBluetoothSettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_SETTINGS_FAILED", e.message, null)
                }
            }
            "openNotificationAccessSettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_SETTINGS_FAILED", e.message, null)
                }
            }
            "openAppInfoSettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                        data = Uri.fromParts("package", context.packageName, null)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_SETTINGS_FAILED", e.message, null)
                }
            }
            "startScan" -> {
                val svc = CompanionSyncService.instance
                if (svc != null) {
                    result.success(svc.startScan())
                } else {
                    val intent = Intent(context, CompanionSyncService::class.java).apply {
                        action = CompanionSyncService.ACTION_SCAN
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(intent)
                    } else {
                        context.startService(intent)
                    }
                    result.success(true)
                }
            }
            "stopScan" -> {
                CompanionSyncService.instance?.stopScan()
                result.success(true)
            }
            "connect" -> {
                val address = call.argument<String>("address")
                val name = call.argument<String>("name")
                if (address.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Device address is required", null)
                    return
                }
                preferences.saveLastDevice(address, name)
                val svc = CompanionSyncService.instance
                if (svc != null) {
                    svc.connect(address, name)
                } else {
                    CompanionSyncService.connectDevice(context, address, name)
                }
                result.success(true)
            }
            "disconnect" -> {
                val svc = CompanionSyncService.instance
                if (svc != null) {
                    svc.disconnect()
                } else {
                    CompanionSyncService.disconnectDevice(context)
                }
                result.success(true)
            }
            "setAutoReconnect" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                preferences.autoReconnect = enabled
                CompanionSyncService.instance?.setAutoReconnect(enabled)
                eventSink?.success(currentSnapshotMap())
                result.success(true)
            }
            "setBatterySyncEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                preferences.batterySyncEnabled = enabled
                CompanionSyncService.instance?.setBatterySyncEnabled(enabled)
                eventSink?.success(currentSnapshotMap())
                result.success(true)
            }
            "setMusicSyncEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                preferences.musicSyncEnabled = enabled
                CompanionSyncService.instance?.setMusicSyncEnabled(enabled)
                eventSink?.success(currentSnapshotMap())
                result.success(true)
            }
            "setDisplayMode" -> {
                val mode = call.argument<String>("mode") ?: "A"
                preferences.displayMode = CompanionProtocol.DisplayMode.fromCode(mode)
                val sent = CompanionSyncService.instance?.setDisplayMode(mode) ?: false
                eventSink?.success(currentSnapshotMap())
                result.success(sent)
            }
            "sendExpression" -> {
                val expression = call.argument<String>("expression") ?: ""
                val sent = CompanionSyncService.instance?.sendExpression(expression) ?: false
                result.success(sent)
            }
            "sendExpressionWithIntensity" -> {
                val expression = call.argument<String>("expression") ?: ""
                val intensity = call.argument<Int>("intensity") ?: 78
                val sent = CompanionSyncService.instance?.sendExpressionWithIntensity(expression, intensity) ?: false
                result.success(sent)
            }
            "setTheme" -> {
                val themeId = call.argument<String>("themeId") ?: "arctic_cyan"
                preferences.themeId = themeId
                val sent = CompanionSyncService.instance?.setTheme(themeId) ?: false
                eventSink?.success(currentSnapshotMap())
                result.success(sent)
            }
            "setConcept" -> {
                val conceptId = call.argument<String>("conceptId") ?: "pure_orbit"
                preferences.conceptId = conceptId
                val sent = CompanionSyncService.instance?.setConcept(conceptId) ?: false
                eventSink?.success(currentSnapshotMap())
                result.success(sent)
            }
            "playSequence" -> {
                val seqId = call.argument<String>("sequenceId") ?: ""
                val sent = CompanionSyncService.instance?.playSequence(seqId) ?: false
                result.success(sent)
            }
            "setActivity" -> {
                val actId = call.argument<String>("activityId") ?: "idle"
                val sent = CompanionSyncService.instance?.setActivity(actId) ?: false
                result.success(sent)
            }
            "setGaze" -> {
                val gx = call.argument<Int>("gx") ?: 0
                val gy = call.argument<Int>("gy") ?: 0
                val sent = CompanionSyncService.instance?.setGaze(gx, gy) ?: false
                result.success(sent)
            }
            "setHaloIntensity" -> {
                val pct = call.argument<Int>("pct") ?: 65
                preferences.haloIntensity = pct
                val sent = CompanionSyncService.instance?.setHaloIntensity(pct) ?: false
                eventSink?.success(currentSnapshotMap())
                result.success(sent)
            }
            "setBrightness" -> {
                val pct = call.argument<Int>("pct") ?: 100
                preferences.brightnessPct = pct
                val sent = CompanionSyncService.instance?.setBrightness(pct) ?: false
                eventSink?.success(currentSnapshotMap())
                result.success(sent)
            }
            "setReducedMotion" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                preferences.reducedMotion = enabled
                val sent = CompanionSyncService.instance?.setReducedMotion(enabled) ?: false
                eventSink?.success(currentSnapshotMap())
                result.success(sent)
            }
            "sendAmplitude" -> {
                val pct = call.argument<Int>("pct") ?: 0
                val sent = CompanionSyncService.instance?.sendAmplitude(pct) ?: false
                result.success(sent)
            }
            "runDemo" -> {
                val cmdName = call.argument<String>("cmd") ?: "showcase"
                val sent = CompanionSyncService.instance?.runDemo(cmdName) ?: false
                result.success(sent)
            }
            "autoConnectIfSaved" -> {
                val savedAddr = preferences.lastDeviceAddress
                if (preferences.autoReconnect &&
                    !savedAddr.isNullOrBlank() &&
                    hasBluetoothPermissions() &&
                    isBluetoothEnabled()
                ) {
                    CompanionSyncService.startService(context)
                    result.success(true)
                } else {
                    result.success(false)
                }
            }
            "setVoiceLinkEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                preferences.voiceLinkEnabled = enabled
                eventSink?.success(currentSnapshotMap())
                result.success(true)
            }
            "setMicSource" -> {
                val src = call.argument<String>("source") ?: CompanionPreferences.AUDIO_SOURCE_AUTO
                preferences.micSource = src
                eventSink?.success(currentSnapshotMap())
                result.success(true)
            }
            "setSpeakerSource" -> {
                val src = call.argument<String>("source") ?: CompanionPreferences.AUDIO_SOURCE_AUTO
                preferences.speakerSource = src
                eventSink?.success(currentSnapshotMap())
                result.success(true)
            }
            "setAutoFallback" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                preferences.autoFallback = enabled
                eventSink?.success(currentSnapshotMap())
                result.success(true)
            }
            "configureRobotWifi" -> {
                val ssid = call.argument<String>("ssid") ?: ""
                val password = call.argument<String>("password") ?: ""
                val ok = CompanionSyncService.instance?.configureRobotWifi(ssid, password) ?: false
                result.success(ok)
            }
            "startRobotSoftAp" -> {
                val ok = CompanionSyncService.instance?.startRobotSoftAp() ?: false
                result.success(ok)
            }
            "connectRobotDirectWifi" -> {
                val ok = CompanionSyncService.instance?.connectRobotDirectWifi() ?: false
                result.success(ok)
            }
            "disconnectRobotDirectWifi" -> {
                CompanionSyncService.instance?.disconnectRobotDirectWifi()
                result.success(true)
            }
            "setWifiConnectionMethod" -> {
                val method = call.argument<String>("method") ?: "direct"
                CompanionSyncService.instance?.setWifiConnectionMethod(method)
                result.success(true)
            }
            "requestDiagStats" -> {
                val ok = CompanionSyncService.instance?.requestDiagStats() ?: false
                result.success(ok)
            }
            "runTftDiagnostic" -> {
                val mode = call.argument<String>("mode") ?: "eyes"
                val ok = CompanionSyncService.instance?.runTftDiagnostic(mode) ?: false
                result.success(ok)
            }
            "stopRobotMicTest" -> {
                val ok = CompanionSyncService.instance?.stopRobotMicTest() ?: false
                result.success(ok)
            }
            "openWifiSettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_WIFI_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_SETTINGS_FAILED", e.message, null)
                }
            }
            "connectAudioWifi" -> {
                val ip = call.argument<String>("ip")
                val port = call.argument<Int>("port")
                val ok = CompanionSyncService.instance?.connectAudioWifi(ip, port) ?: false
                result.success(ok)
            }
            "disconnectAudioWifi" -> {
                CompanionSyncService.instance?.disconnectAudioWifi()
                result.success(true)
            }
            "requestVoiceLinkStatus" -> {
                val ok = CompanionSyncService.instance?.requestVoiceLinkStatus() ?: false
                result.success(ok)
            }
            "startRobotMicSession" -> {
                val sessionId = call.argument<Int>("sessionId") ?: ((System.currentTimeMillis() and 0x7FFFFFFF).toInt())
                val ok = CompanionSyncService.instance?.startRobotMicSession(sessionId) ?: false
                result.success(ok)
            }
            "stopRobotMicSession" -> {
                val sessionId = call.argument<Int>("sessionId") ?: 0
                val wavPath = CompanionSyncService.instance?.stopRobotMicSession(sessionId)
                result.success(wavPath)
            }
            "cancelRobotAudio" -> {
                val sessionId = call.argument<Int>("sessionId") ?: 0
                val ok = CompanionSyncService.instance?.cancelRobotAudio(sessionId) ?: true
                result.success(ok)
            }
            "sendRobotSpeakerPcm" -> {
                val sessionId = call.argument<Int>("sessionId") ?: 1
                val bytes = call.argument<ByteArray>("pcmBytes") ?: ByteArray(0)
                val sampleRate = call.argument<Int>("sampleRate") ?: 16000
                val pcm16k = VoiceLinkTransportClient.resampleMono16To16k(bytes, sampleRate)
                val ok = CompanionSyncService.instance?.sendRobotSpeakerPcm16k(sessionId, pcm16k) ?: false
                result.success(ok)
            }
            "sendRobotSpeakerWav" -> {
                val sessionId = call.argument<Int>("sessionId") ?: 1
                val wavPath = call.argument<String>("filePath") ?: ""
                val ok = CompanionSyncService.instance?.sendRobotSpeakerWavFile(sessionId, wavPath) ?: false
                result.success(ok)
            }
            "setRobotVolume" -> {
                val pct = call.argument<Int>("pct") ?: 25
                val ok = CompanionSyncService.instance?.setRobotVolume(pct) ?: false
                result.success(ok)
            }
            "setRobotMicMuted" -> {
                val muted = call.argument<Boolean>("muted") ?: false
                val ok = CompanionSyncService.instance?.setRobotMicMuted(muted) ?: false
                result.success(ok)
            }
            "setRobotSpkMuted" -> {
                val muted = call.argument<Boolean>("muted") ?: false
                val ok = CompanionSyncService.instance?.setRobotSpkMuted(muted) ?: false
                result.success(ok)
            }
            "testRobotMic" -> {
                val ok = CompanionSyncService.instance?.testRobotMic() ?: false
                result.success(ok)
            }
            "testRobotSpeaker" -> {
                val ok = CompanionSyncService.instance?.testRobotSpeaker() ?: false
                result.success(ok)
            }
            "pingRobotAudio" -> {
                val ok = CompanionSyncService.instance?.pingRobotAudio() ?: false
                result.success(ok)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        events?.success(currentSnapshotMap())
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun requestPermissions(result: MethodChannel.Result) {
        if (hasBluetoothPermissions() && hasNotificationPostPermission()) {
            result.success(true)
            return
        }
        val activity = activityProvider?.invoke()
        if (activity == null) {
            result.error("NO_ACTIVITY", "Activity unavailable to request permissions", null)
            return
        }

        val needed = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_SCAN) != PackageManager.PERMISSION_GRANTED) {
                needed.add(Manifest.permission.BLUETOOTH_SCAN)
            }
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
                needed.add(Manifest.permission.BLUETOOTH_CONNECT)
            }
        } else {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                needed.add(Manifest.permission.ACCESS_FINE_LOCATION)
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                needed.add(Manifest.permission.POST_NOTIFICATIONS)
            }
        }

        if (needed.isEmpty()) {
            result.success(true)
            return
        }

        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            needed.toTypedArray(),
            REQUEST_CODE_COMPANION_PERMISSIONS
        )
    }

    private fun hasBluetoothPermissions(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun hasNotificationPostPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun isBluetoothEnabled(): Boolean {
        val manager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter?.isEnabled == true
    }

    private fun currentSnapshotMap(): Map<String, Any?> {
        CompanionSyncService.instance?.let { return it.buildStateMap() }

        val battery = PhoneBatteryMonitor(context).readCurrentSnapshot()
        val manager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = manager?.adapter
        return mapOf(
            "connectionState" to "disconnected",
            "errorMessage" to null,
            "bluetoothSupported" to (adapter != null),
            "bluetoothEnabled" to (adapter?.isEnabled == true),
            "hasBluetoothPermissions" to hasBluetoothPermissions(),
            "hasNotificationAccess" to MediaSessionMonitor.isNotificationAccessGranted(context),
            "mediaSyncAvailable" to BuildConfig.SYSTEM_MEDIA_SYNC_ENABLED,
            "connectedDeviceAddress" to null,
            "connectedDeviceName" to null,
            "lastDeviceAddress" to preferences.lastDeviceAddress,
            "lastDeviceName" to preferences.lastDeviceName,
            "autoReconnect" to preferences.autoReconnect,
            "batterySyncEnabled" to preferences.batterySyncEnabled,
            "musicSyncEnabled" to preferences.musicSyncEnabled,
            "displayMode" to preferences.displayMode.code,
            "lastSyncTimestampMs" to preferences.lastSyncTimestampMs,
            "discoveredDevices" to emptyList<Map<String, Any>>(),
            "battery" to battery?.toMap(),
            "media" to MediaSessionMonitor.MediaSnapshot.STOPPED.toMap(),
            "themeId" to preferences.themeId,
            "conceptId" to preferences.conceptId,
            "haloIntensity" to preferences.haloIntensity,
            "brightnessPct" to preferences.brightnessPct,
            "reducedMotion" to preferences.reducedMotion,
            "expressionIntensity" to preferences.expressionIntensity,
            "voiceLink" to mapOf(
                "enabled" to preferences.voiceLinkEnabled,
                "micSource" to preferences.micSource,
                "speakerSource" to preferences.speakerSource,
                "robotVolumePct" to preferences.robotVolumePct,
                "micMuted" to preferences.micMuted,
                "spkMuted" to preferences.spkMuted,
                "autoFallback" to preferences.autoFallback,
                "wifiSsid" to preferences.wifiSsid,
                "robotIp" to preferences.robotIp,
                "audioPort" to preferences.audioPort,
                "netState" to 0,
                "audioWifiConnected" to false,
                "audioAuthenticated" to false,
                "micPinReserved" to false,
                "spkPinReserved" to false,
                "micInitialized" to false,
                "spkInitialized" to false,
                "lastMicRms" to 0.0,
                "micSpeechDetected" to false,
                "audioLatencyMs" to 0L,
                "audioWifiError" to null,
                "activeSessionId" to 0,
            ),
            "mapTransport" to mapOf(
                "compatibility" to "disconnected",
                "firmwareProtocolVersion" to null,
                "negotiatedMtu" to 23,
                "maxAttPayload" to CompanionProtocol.DEFAULT_CHUNK_SIZE,
                "lastFrameId" to 0,
                "lastAckFrameId" to 0,
                "lastAckStatus" to null,
                "lastAckTimestampMs" to 0L,
                "lastSentTimestampMs" to 0L,
                "lastTransferDurationMs" to 0L,
                "measuredFps" to 0.0,
                "framesSent" to 0,
                "framesAcked" to 0,
                "framesRejected" to 0,
                "framesSkipped" to 0,
                "transmissionStatus" to "BLE disconnected"
            )
        )
    }
}
