package com.aicompanion.app.ai_companion.download

import android.content.Context
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Handles communication between Flutter and the native ModelDownloadService.
 */
class ModelDownloadPlatformChannel(
    private val context: Context
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL_NAME = "com.aicompanion.app/model_download"
        const val EVENT_CHANNEL_NAME = "com.aicompanion.app/model_download_stream"
        private const val TAG = "ModelDownloadChannel"
    }

    private val stateStore = DownloadStateStore(context)
    private var eventSink: EventChannel.EventSink? = null

    fun register(messenger: BinaryMessenger) {
        val methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME)
        methodChannel.setMethodCallHandler(this)

        val eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME)
        eventChannel.setStreamHandler(this)

        // Wire service listener to Flutter event stream
        ModelDownloadService.onProgressUpdateListener = { stateMap ->
            eventSink?.success(stateMap)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startDownload" -> {
                val modelId = call.argument<String>("modelId") ?: "gemma-4-e2b"
                val url = call.argument<String>("downloadUrl") ?: ""
                val destination = call.argument<String>("destinationFile") ?: ""
                val wifiOnly = call.argument<Boolean>("wifiOnly") ?: true

                if (url.isEmpty() || destination.isEmpty()) {
                    result.error("INVALID_ARGS", "URL and destination cannot be empty", null)
                    return
                }

                ModelDownloadService.startDownload(
                    context = context,
                    modelId = modelId,
                    downloadUrl = url,
                    destinationFile = destination,
                    wifiOnly = wifiOnly
                )
                result.success(true)
            }

            "pauseDownload" -> {
                ModelDownloadService.pauseDownload(context)
                result.success(true)
            }

            "resumeDownload" -> {
                ModelDownloadService.resumeDownload(context)
                result.success(true)
            }

            "cancelDownload" -> {
                ModelDownloadService.cancelDownload(context)
                result.success(true)
            }

            "setWifiOnly" -> {
                val wifiOnly = call.argument<Boolean>("wifiOnly") ?: true
                ModelDownloadService.setWifiOnly(context, wifiOnly)
                result.success(true)
            }

            "getDownloadStatus" -> {
                result.success(stateStore.toMap())
            }

            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        // Immediately send current saved state upon attaching
        events?.success(stateStore.toMap())
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    fun cleanUp() {
        ModelDownloadService.onProgressUpdateListener = null
        eventSink = null
    }
}
