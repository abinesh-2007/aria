package com.aicompanion.app.ai_companion.companion

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.util.Log
import androidx.core.content.ContextCompat
import java.nio.charset.StandardCharsets
import java.util.LinkedList
import kotlin.math.min

/**
 * Reliable BLE Central / GATT Client manager for the ARIA-Orbit ESP32-C3 companion.
 *
 * Enforces:
 * - Single active GATT connection shared across battery, music, expressions, and navigation
 * - Ready state once required SERVICE_UUID and WRITE_CHAR_UUID are discovered (backwards compatible)
 * - Optional MAP_CHAR_UUID (b3a10003) and CAP_NOTIFY_CHAR_UUID (b3a10004) for P12 MiniMap frames
 * - Serialized GATT write queue (never interleaves chunks across text or binary map frames)
 * - Coalescing of outdated periodic BATTERY/MEDIA/DISPLAY_MODE/MAP_FRAME updates
 * - Connection timeout and bounded-backoff automatic reconnection
 */
@SuppressLint("MissingPermission")
class CompanionBleManager(private val context: Context) {

    companion object {
        private const val TAG = "CompanionBleManager"
        private const val SCAN_TIMEOUT_MS = 12_000L
        private const val CONNECT_TIMEOUT_MS = 15_000L
        private const val WRITE_TIMEOUT_MS = 3_500L
        private const val REQUESTED_MTU = 185
        private const val MAX_QUEUE_SIZE = 16
        private val RECONNECT_BACKOFF_MS = longArrayOf(2_000L, 4_000L, 8_000L, 16_000L, 30_000L)
    }

    enum class ConnectionState {
        DISCONNECTED,
        SCANNING,
        CONNECTING,
        CONNECTED,
        RECONNECTING,
        ERROR
    }

    enum class MessageKind {
        BATTERY,
        MEDIA,
        DISPLAY_MODE,
        EXPRESSION,
        MAP_FRAME,
        MAP_CONTROL,
        OTHER
    }

    data class DiscoveredDevice(
        val address: String,
        val name: String,
        val rssi: Int,
        val isCompatible: Boolean
    ) {
        fun toMap(): Map<String, Any> = mapOf(
            "address" to address,
            "name" to name,
            "rssi" to rssi,
            "isCompatible" to isCompatible
        )
    }

    private sealed class QueuedGattOp {
        abstract val kind: MessageKind

        data class CharWrite(
            override val kind: MessageKind,
            val characteristic: BluetoothGattCharacteristic,
            val chunks: List<ByteArray>,
            val writeType: Int = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT,
            val onComplete: ((Boolean) -> Unit)? = null
        ) : QueuedGattOp()

        data class DescriptorWrite(
            override val kind: MessageKind = MessageKind.OTHER,
            val descriptor: BluetoothGattDescriptor,
            val value: ByteArray
        ) : QueuedGattOp()
    }

    var onStateChanged: ((ConnectionState, String?) -> Unit)? = null
    var onDevicesUpdated: ((List<DiscoveredDevice>) -> Unit)? = null
    var onReady: (() -> Unit)? = null
    var onBluetoothEnabledChanged: ((Boolean) -> Unit)? = null
    var onMapNotifyReceived: ((ByteArray) -> Unit)? = null
    var onMtuNegotiated: ((Int) -> Unit)? = null
    var onMapWriteIdle: (() -> Unit)? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private val bluetoothManager: BluetoothManager? =
        context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val bluetoothAdapter: BluetoothAdapter?
        get() = bluetoothManager?.adapter

    private var state: ConnectionState = ConnectionState.DISCONNECTED
    private var lastError: String? = null
    private var isScanning = false
    private var manualDisconnect = false
    private var autoReconnectEnabled = true

    private var targetAddress: String? = null
    private var targetName: String? = null

    private var bluetoothGatt: BluetoothGatt? = null
    private var writeCharacteristic: BluetoothGattCharacteristic? = null
    private var mapCharacteristic: BluetoothGattCharacteristic? = null
    private var capNotifyCharacteristic: BluetoothGattCharacteristic? = null
    private var negotiatedMtu: Int = 23
    private var maxChunkSize: Int = CompanionProtocol.DEFAULT_CHUNK_SIZE

    private val discoveredMap = LinkedHashMap<String, DiscoveredDevice>()

    // Serialized GATT write queue state (accessed on mainHandler)
    private val gattQueue = LinkedList<QueuedGattOp>()
    private val activeChunks = LinkedList<ByteArray>()
    private var activeOp: QueuedGattOp? = null
    private var isWritingGattOp = false

    private var reconnectAttempt = 0
    private var receiverRegistered = false

    private val scanTimeoutRunnable = Runnable { stopScan() }
    private val connectTimeoutRunnable = Runnable { handleConnectTimeout() }
    private val writeTimeoutRunnable = Runnable { handleWriteTimeout() }
    private val reconnectRunnable = Runnable { performReconnect() }

    private val bluetoothStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent?.action != BluetoothAdapter.ACTION_STATE_CHANGED) return
            val btState = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
            when (btState) {
                BluetoothAdapter.STATE_OFF, BluetoothAdapter.STATE_TURNING_OFF -> {
                    onBluetoothEnabledChanged?.invoke(false)
                    stopScan()
                    cleanupGatt()
                    cancelTimers()
                    setState(ConnectionState.DISCONNECTED, "Bluetooth is turned off")
                }
                BluetoothAdapter.STATE_ON -> {
                    onBluetoothEnabledChanged?.invoke(true)
                    if (!manualDisconnect && autoReconnectEnabled && targetAddress != null && state == ConnectionState.DISCONNECTED) {
                        scheduleReconnect()
                    }
                }
            }
        }
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult?) {
            result ?: return
            handleScanResult(result)
        }

        override fun onBatchScanResults(results: MutableList<ScanResult>?) {
            results?.forEach { handleScanResult(it) }
        }

        override fun onScanFailed(errorCode: Int) {
            Log.e(TAG, "BLE scan failed with code=$errorCode")
            isScanning = false
            mainHandler.removeCallbacks(scanTimeoutRunnable)
            if (state == ConnectionState.SCANNING) {
                setState(ConnectionState.ERROR, "Bluetooth scan failed (code $errorCode)")
            }
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            mainHandler.post {
                if (gatt !== bluetoothGatt) {
                    try { gatt.close() } catch (_: Exception) {}
                    return@post
                }

                if (status != BluetoothGatt.GATT_SUCCESS && newState != BluetoothProfile.STATE_CONNECTED) {
                    Log.w(TAG, "GATT disconnected with status=$status")
                    handleUnexpectedDisconnect("Connection lost (status $status)")
                    return@post
                }

                when (newState) {
                    BluetoothProfile.STATE_CONNECTED -> {
                        Log.i(TAG, "GATT connected; discovering services...")
                        negotiatedMtu = 23
                        maxChunkSize = CompanionProtocol.DEFAULT_CHUNK_SIZE
                        writeCharacteristic = null
                        mapCharacteristic = null
                        capNotifyCharacteristic = null
                        val started = try {
                            gatt.discoverServices()
                        } catch (e: Exception) {
                            Log.e(TAG, "discoverServices threw", e)
                            false
                        }
                        if (!started) {
                            handleUnexpectedDisconnect("Failed to start service discovery")
                        }
                    }
                    BluetoothProfile.STATE_DISCONNECTED -> {
                        Log.i(TAG, "GATT disconnected (manual=$manualDisconnect)")
                        if (manualDisconnect) {
                            cleanupGatt()
                            cancelTimers()
                            setState(ConnectionState.DISCONNECTED, null)
                        } else {
                            handleUnexpectedDisconnect("Device disconnected")
                        }
                    }
                }
            }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            mainHandler.post {
                if (gatt !== bluetoothGatt) return@post
                mainHandler.removeCallbacks(connectTimeoutRunnable)

                if (status != BluetoothGatt.GATT_SUCCESS) {
                    handleUnexpectedDisconnect("Service discovery failed (status $status)")
                    return@post
                }

                val service = gatt.getService(CompanionProtocol.SERVICE_UUID)
                val characteristic = service?.getCharacteristic(CompanionProtocol.WRITE_CHAR_UUID)
                if (service == null || characteristic == null) {
                    Log.w(TAG, "Required ARIA-Orbit GATT service/characteristic not found")
                    cleanupGatt()
                    setState(
                        ConnectionState.ERROR,
                        "Device does not expose ARIA-Orbit companion GATT service"
                    )
                    return@post
                }

                val props = characteristic.properties
                val writable = (props and BluetoothGattCharacteristic.PROPERTY_WRITE) != 0 ||
                    (props and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0
                if (!writable) {
                    cleanupGatt()
                    setState(ConnectionState.ERROR, "Companion characteristic is not writable")
                    return@post
                }

                writeCharacteristic = characteristic
                mapCharacteristic = service.getCharacteristic(CompanionProtocol.MAP_CHAR_UUID)
                capNotifyCharacteristic = service.getCharacteristic(CompanionProtocol.CAP_NOTIFY_CHAR_UUID)
                reconnectAttempt = 0

                // Negotiate larger MTU if supported, otherwise stay at 20-byte chunks
                try {
                    gatt.requestMtu(REQUESTED_MTU)
                } catch (_: Exception) {
                }

                // Enable capability/ACK notifications on b3a10004 if present
                val notifyChar = capNotifyCharacteristic
                if (notifyChar != null) {
                    try {
                        gatt.setCharacteristicNotification(notifyChar, true)
                        val cccd = notifyChar.getDescriptor(CompanionProtocol.CCCD_UUID)
                        if (cccd != null) {
                            gattQueue.addFirst(
                                QueuedGattOp.DescriptorWrite(
                                    kind = MessageKind.OTHER,
                                    descriptor = cccd,
                                    value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                                )
                            )
                        }
                    } catch (e: Exception) {
                        Log.w(TAG, "Failed enabling CAP_NOTIFY CCCD: ${e.message}")
                    }
                }

                setState(ConnectionState.CONNECTED, null)
                onReady?.invoke()
                drainWriteQueue()
            }
        }

        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            mainHandler.post {
                if (gatt !== bluetoothGatt) return@post
                if (status == BluetoothGatt.GATT_SUCCESS && mtu > 23) {
                    negotiatedMtu = mtu
                    maxChunkSize = min(mtu - 3, 180).coerceAtLeast(CompanionProtocol.DEFAULT_CHUNK_SIZE)
                    Log.i(TAG, "Negotiated MTU=$mtu, maxChunkSize=$maxChunkSize")
                } else {
                    negotiatedMtu = 23
                    maxChunkSize = CompanionProtocol.DEFAULT_CHUNK_SIZE
                }
                onMtuNegotiated?.invoke(negotiatedMtu)
            }
        }

        override fun onDescriptorWrite(
            gatt: BluetoothGatt,
            descriptor: BluetoothGattDescriptor,
            status: Int
        ) {
            mainHandler.post {
                if (gatt !== bluetoothGatt) return@post
                mainHandler.removeCallbacks(writeTimeoutRunnable)
                isWritingGattOp = false
                activeOp = null
                activeChunks.clear()
                if (state == ConnectionState.CONNECTED) {
                    drainWriteQueue()
                }
            }
        }

        override fun onCharacteristicWrite(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {
            mainHandler.post {
                if (gatt !== bluetoothGatt) return@post
                mainHandler.removeCallbacks(writeTimeoutRunnable)
                isWritingGattOp = false

                val currentOp = activeOp
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    Log.w(TAG, "GATT write failed with status=$status")
                    activeChunks.clear()
                    activeOp = null
                    if (currentOp is QueuedGattOp.CharWrite) {
                        currentOp.onComplete?.invoke(false)
                        if (currentOp.kind == MessageKind.MAP_FRAME) {
                            onMapWriteIdle?.invoke()
                        }
                    }
                    if (state == ConnectionState.CONNECTED) {
                        drainWriteQueue()
                    }
                    return@post
                }

                if (activeChunks.isEmpty()) {
                    activeOp = null
                    if (currentOp is QueuedGattOp.CharWrite) {
                        currentOp.onComplete?.invoke(true)
                        if (currentOp.kind == MessageKind.MAP_FRAME) {
                            onMapWriteIdle?.invoke()
                        }
                    }
                }

                drainWriteQueue()
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return
            if (characteristic.uuid == CompanionProtocol.CAP_NOTIFY_CHAR_UUID) {
                @Suppress("DEPRECATION")
                val bytes = characteristic.value?.clone() ?: return
                mainHandler.post { onMapNotifyReceived?.invoke(bytes) }
            }
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray
        ) {
            if (characteristic.uuid == CompanionProtocol.CAP_NOTIFY_CHAR_UUID) {
                val copy = value.clone()
                mainHandler.post { onMapNotifyReceived?.invoke(copy) }
            }
        }
    }

    fun register() {
        if (!receiverRegistered) {
            val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
            context.registerReceiver(bluetoothStateReceiver, filter)
            receiverRegistered = true
        }
    }

    fun dispose() {
        manualDisconnect = true
        stopScan()
        cancelTimers()
        cleanupGatt()
        if (receiverRegistered) {
            try {
                context.unregisterReceiver(bluetoothStateReceiver)
            } catch (_: Exception) {
            }
            receiverRegistered = false
        }
    }

    fun isBluetoothSupported(): Boolean = bluetoothAdapter != null

    fun isBluetoothEnabled(): Boolean = bluetoothAdapter?.isEnabled == true

    fun hasScanPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_SCAN) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
        }
    }

    fun hasConnectPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    fun getState(): ConnectionState = state
    fun getLastError(): String? = lastError
    fun getConnectedDeviceAddress(): String? = if (state == ConnectionState.CONNECTED) targetAddress else null
    fun getConnectedDeviceName(): String? = if (state == ConnectionState.CONNECTED) targetName else null
    fun getDiscoveredDevices(): List<DiscoveredDevice> = discoveredMap.values.toList()

    fun isFirmwareMapSupported(): Boolean =
        state == ConnectionState.CONNECTED && mapCharacteristic != null

    fun getNegotiatedMtu(): Int = negotiatedMtu
    fun getNegotiatedMaxPayload(): Int = maxChunkSize

    fun isMapFrameInFlight(): Boolean {
        if (activeOp?.kind == MessageKind.MAP_FRAME) return true
        return gattQueue.any { it.kind == MessageKind.MAP_FRAME }
    }

    fun setAutoReconnect(enabled: Boolean) {
        autoReconnectEnabled = enabled
        if (!enabled) {
            mainHandler.removeCallbacks(reconnectRunnable)
            if (state == ConnectionState.RECONNECTING) {
                setState(ConnectionState.DISCONNECTED, null)
            }
        }
    }

    fun startScan(): Boolean {
        if (!isBluetoothSupported()) {
            setState(ConnectionState.ERROR, "Bluetooth is not supported on this device")
            return false
        }
        if (!isBluetoothEnabled()) {
            setState(ConnectionState.ERROR, "Please enable Bluetooth to scan for ARIA-Orbit")
            return false
        }
        if (!hasScanPermission() || !hasConnectPermission()) {
            setState(ConnectionState.ERROR, "Bluetooth permissions are required to scan")
            return false
        }

        val scanner: BluetoothLeScanner = bluetoothAdapter?.bluetoothLeScanner ?: run {
            setState(ConnectionState.ERROR, "BLE scanner unavailable")
            return false
        }

        stopScan()
        discoveredMap.clear()
        onDevicesUpdated?.invoke(emptyList())

        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()

        return try {
            scanner.startScan(null, settings, scanCallback)
            isScanning = true
            if (state != ConnectionState.CONNECTED && state != ConnectionState.CONNECTING) {
                setState(ConnectionState.SCANNING, null)
            }
            mainHandler.removeCallbacks(scanTimeoutRunnable)
            mainHandler.postDelayed(scanTimeoutRunnable, SCAN_TIMEOUT_MS)
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start BLE scan", e)
            setState(ConnectionState.ERROR, "Failed to start BLE scan: ${e.message}")
            false
        }
    }

    fun stopScan() {
        if (!isScanning) return
        isScanning = false
        mainHandler.removeCallbacks(scanTimeoutRunnable)
        try {
            if (hasScanPermission()) {
                bluetoothAdapter?.bluetoothLeScanner?.stopScan(scanCallback)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Error stopping scan: ${e.message}")
        }
        if (state == ConnectionState.SCANNING) {
            setState(ConnectionState.DISCONNECTED, null)
        }
    }

    fun connect(address: String, name: String? = null) {
        mainHandler.post {
            if (!isBluetoothEnabled()) {
                setState(ConnectionState.ERROR, "Bluetooth is disabled")
                return@post
            }
            if (!hasConnectPermission()) {
                setState(ConnectionState.ERROR, "Bluetooth Connect permission is required")
                return@post
            }

            stopScan()
            manualDisconnect = false
            reconnectAttempt = 0
            mainHandler.removeCallbacks(reconnectRunnable)

            targetAddress = address
            targetName = name ?: discoveredMap[address]?.name ?: CompanionProtocol.EXPECTED_DEVICE_NAME

            initiateGattConnection(address, isReconnect = false)
        }
    }

    fun disconnect(manual: Boolean = true) {
        mainHandler.post {
            manualDisconnect = manual
            cancelTimers()
            stopScan()
            cleanupGatt()
            setState(ConnectionState.DISCONNECTED, null)
        }
    }

    fun enqueueCommand(kind: MessageKind, command: String): Boolean {
        val char = writeCharacteristic
        if (state != ConnectionState.CONNECTED || char == null || bluetoothGatt == null) {
            return false
        }
        val bytes = command.toByteArray(StandardCharsets.UTF_8)
        mainHandler.post {
            val activeChar = writeCharacteristic
            if (state != ConnectionState.CONNECTED || activeChar == null) return@post

            // Replace outdated periodic messages of the same kind instead of growing the queue
            if (kind == MessageKind.BATTERY || kind == MessageKind.MEDIA || kind == MessageKind.DISPLAY_MODE) {
                val it = gattQueue.iterator()
                while (it.hasNext()) {
                    if (it.next().kind == kind) {
                        it.remove()
                    }
                }
            }

            if (gattQueue.size >= MAX_QUEUE_SIZE) {
                gattQueue.pollFirst()
            }
            val chunks = CompanionProtocol.chunkPayload(bytes, maxChunkSize)
            gattQueue.addLast(
                QueuedGattOp.CharWrite(
                    kind = kind,
                    characteristic = activeChar,
                    chunks = chunks
                )
            )
            drainWriteQueue()
        }
        return true
    }

    /**
     * Enqueues a binary navigation packet sequence on MAP_CHAR_UUID (b3a10003).
     * Never interleaves with text commands or other frames.
     * Pending unstarted MAP_FRAME entries are replaced by newer frames to prevent backlog.
     */
    fun enqueueMapPackets(
        kind: MessageKind,
        packets: List<ByteArray>,
        onComplete: ((Boolean) -> Unit)? = null
    ): Boolean {
        val char = mapCharacteristic
        if (state != ConnectionState.CONNECTED || char == null || bluetoothGatt == null || packets.isEmpty()) {
            return false
        }
        mainHandler.post {
            val activeMapChar = mapCharacteristic
            if (state != ConnectionState.CONNECTED || activeMapChar == null) {
                onComplete?.invoke(false)
                return@post
            }
            if (kind == MessageKind.MAP_FRAME) {
                val it = gattQueue.iterator()
                while (it.hasNext()) {
                    val op = it.next()
                    if (op.kind == MessageKind.MAP_FRAME) {
                        it.remove()
                        (op as? QueuedGattOp.CharWrite)?.onComplete?.invoke(false)
                    }
                }
            }
            if (gattQueue.size >= MAX_QUEUE_SIZE) {
                val dropped = gattQueue.pollFirst()
                (dropped as? QueuedGattOp.CharWrite)?.onComplete?.invoke(false)
            }
            gattQueue.addLast(
                QueuedGattOp.CharWrite(
                    kind = kind,
                    characteristic = activeMapChar,
                    chunks = packets,
                    writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT,
                    onComplete = onComplete
                )
            )
            drainWriteQueue()
        }
        return true
    }

    private fun handleScanResult(result: ScanResult) {
        val device: BluetoothDevice = result.device ?: return
        val address = device.address ?: return
        val record = result.scanRecord
        val rawName = record?.deviceName ?: try {
            if (hasConnectPermission()) device.name else null
        } catch (_: SecurityException) {
            null
        }
        val serviceUuids = record?.serviceUuids
        val hasTargetService = serviceUuids?.contains(ParcelUuid(CompanionProtocol.SERVICE_UUID)) == true
        val isAriaName = rawName?.contains("ARIA", ignoreCase = true) == true
        val isCompatible = hasTargetService || isAriaName

        if (!isCompatible) {
            return
        }

        val displayName = rawName?.takeIf { it.isNotBlank() } ?: CompanionProtocol.EXPECTED_DEVICE_NAME
        val entry = DiscoveredDevice(
            address = address,
            name = displayName,
            rssi = result.rssi,
            isCompatible = true
        )
        discoveredMap[address] = entry
        onDevicesUpdated?.invoke(discoveredMap.values.sortedByDescending { it.rssi })
    }

    private fun initiateGattConnection(address: String, isReconnect: Boolean) {
        cleanupGatt()
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            setState(ConnectionState.DISCONNECTED, "Bluetooth is disabled")
            return
        }

        val device = try {
            adapter.getRemoteDevice(address)
        } catch (e: IllegalArgumentException) {
            setState(ConnectionState.ERROR, "Invalid Bluetooth address: $address")
            return
        }

        setState(
            if (isReconnect) ConnectionState.RECONNECTING else ConnectionState.CONNECTING,
            null
        )

        mainHandler.removeCallbacks(connectTimeoutRunnable)
        mainHandler.postDelayed(connectTimeoutRunnable, CONNECT_TIMEOUT_MS)

        try {
            bluetoothGatt = device.connectGatt(
                context,
                false,
                gattCallback,
                BluetoothDevice.TRANSPORT_LE
            )
            if (bluetoothGatt == null) {
                mainHandler.removeCallbacks(connectTimeoutRunnable)
                handleUnexpectedDisconnect("Unable to initiate GATT connection")
            }
        } catch (e: Exception) {
            mainHandler.removeCallbacks(connectTimeoutRunnable)
            handleUnexpectedDisconnect("GATT connect error: ${e.message}")
        }
    }

    private fun handleConnectTimeout() {
        Log.w(TAG, "GATT connection/discovery timed out")
        cleanupGatt()
        if (!manualDisconnect && autoReconnectEnabled && targetAddress != null) {
            scheduleReconnect("Connection timed out")
        } else {
            setState(ConnectionState.ERROR, "Connection timed out")
        }
    }

    private fun handleUnexpectedDisconnect(reason: String) {
        mainHandler.removeCallbacks(connectTimeoutRunnable)
        mainHandler.removeCallbacks(writeTimeoutRunnable)
        cleanupGatt()
        if (!manualDisconnect && autoReconnectEnabled && targetAddress != null && isBluetoothEnabled()) {
            scheduleReconnect(reason)
        } else {
            setState(ConnectionState.DISCONNECTED, reason)
        }
    }

    private fun scheduleReconnect(reason: String? = null) {
        val delayMs = RECONNECT_BACKOFF_MS[min(reconnectAttempt, RECONNECT_BACKOFF_MS.lastIndex)]
        reconnectAttempt++
        Log.i(TAG, "Scheduling reconnect attempt #$reconnectAttempt in ${delayMs}ms ($reason)")
        setState(ConnectionState.RECONNECTING, reason)
        mainHandler.removeCallbacks(reconnectRunnable)
        mainHandler.postDelayed(reconnectRunnable, delayMs)
    }

    private fun performReconnect() {
        val address = targetAddress ?: return
        if (manualDisconnect || !autoReconnectEnabled || !isBluetoothEnabled() || !hasConnectPermission()) {
            return
        }
        initiateGattConnection(address, isReconnect = true)
    }

    private fun drainWriteQueue() {
        if (isWritingGattOp) return
        val gatt = bluetoothGatt ?: return
        if (state != ConnectionState.CONNECTED) return

        if (activeOp == null) {
            val nextOp = gattQueue.pollFirst() ?: return
            activeOp = nextOp
            activeChunks.clear()
            if (nextOp is QueuedGattOp.CharWrite) {
                activeChunks.addAll(nextOp.chunks)
            }
        }

        when (val op = activeOp) {
            is QueuedGattOp.DescriptorWrite -> {
                isWritingGattOp = true
                mainHandler.removeCallbacks(writeTimeoutRunnable)
                mainHandler.postDelayed(writeTimeoutRunnable, WRITE_TIMEOUT_MS)
                val started = writeDescriptorCompat(gatt, op.descriptor, op.value)
                if (!started) {
                    mainHandler.removeCallbacks(writeTimeoutRunnable)
                    isWritingGattOp = false
                    activeOp = null
                    drainWriteQueue()
                }
            }
            is QueuedGattOp.CharWrite -> {
                val chunk = activeChunks.pollFirst()
                if (chunk == null) {
                    activeOp = null
                    drainWriteQueue()
                    return
                }
                isWritingGattOp = true
                mainHandler.removeCallbacks(writeTimeoutRunnable)
                mainHandler.postDelayed(writeTimeoutRunnable, WRITE_TIMEOUT_MS)

                val initiated = writeCharacteristicCompat(gatt, op.characteristic, chunk, op.writeType)
                if (!initiated) {
                    mainHandler.removeCallbacks(writeTimeoutRunnable)
                    isWritingGattOp = false
                    activeChunks.clear()
                    activeOp = null
                    op.onComplete?.invoke(false)
                    if (op.kind == MessageKind.MAP_FRAME) {
                        onMapWriteIdle?.invoke()
                    }
                    Log.w(TAG, "Failed to initiate GATT writeCharacteristic")
                }
            }
            null -> {}
        }
    }

    @Suppress("DEPRECATION")
    private fun writeDescriptorCompat(
        gatt: BluetoothGatt,
        descriptor: BluetoothGattDescriptor,
        value: ByteArray
    ): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                gatt.writeDescriptor(descriptor, value) == BluetoothStatusCodes.SUCCESS
            } else {
                descriptor.value = value
                gatt.writeDescriptor(descriptor)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Exception writing descriptor: ${e.message}")
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun writeCharacteristicCompat(
        gatt: BluetoothGatt,
        characteristic: BluetoothGattCharacteristic,
        chunk: ByteArray,
        writeType: Int
    ): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val res = gatt.writeCharacteristic(characteristic, chunk, writeType)
                res == BluetoothStatusCodes.SUCCESS
            } else {
                characteristic.writeType = writeType
                characteristic.value = chunk
                gatt.writeCharacteristic(characteristic)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Exception writing characteristic", e)
            false
        }
    }

    private fun handleWriteTimeout() {
        Log.w(TAG, "GATT write callback timed out")
        isWritingGattOp = false
        val failedOp = activeOp
        activeOp = null
        activeChunks.clear()
        if (failedOp is QueuedGattOp.CharWrite) {
            failedOp.onComplete?.invoke(false)
            if (failedOp.kind == MessageKind.MAP_FRAME) {
                onMapWriteIdle?.invoke()
            }
        }
        if (state == ConnectionState.CONNECTED) {
            drainWriteQueue()
        }
    }

    private fun cleanupGatt() {
        isWritingGattOp = false
        activeOp = null
        activeChunks.clear()
        val pending = gattQueue.toList()
        gattQueue.clear()
        for (op in pending) {
            if (op is QueuedGattOp.CharWrite) {
                op.onComplete?.invoke(false)
            }
        }
        writeCharacteristic = null
        mapCharacteristic = null
        capNotifyCharacteristic = null
        val gatt = bluetoothGatt
        bluetoothGatt = null
        if (gatt != null) {
            try {
                gatt.disconnect()
            } catch (_: Exception) {
            }
            try {
                gatt.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun cancelTimers() {
        mainHandler.removeCallbacks(scanTimeoutRunnable)
        mainHandler.removeCallbacks(connectTimeoutRunnable)
        mainHandler.removeCallbacks(writeTimeoutRunnable)
        mainHandler.removeCallbacks(reconnectRunnable)
    }

    private fun setState(newState: ConnectionState, error: String?) {
        state = newState
        lastError = error
        onStateChanged?.invoke(newState, error)
    }
}
