package com.aicompanion.app.ai_companion

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * System platform channel for safe OS actions like opening web URLs in external browsers.
 */
class SystemPlatformChannel(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.aicompanion.app/system"
        private const val TAG = "SystemPlatformChannel"
    }

    private var channel: MethodChannel? = null

    fun register(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, CHANNEL_NAME).apply {
            setMethodCallHandler(this@SystemPlatformChannel)
        }
    }

    fun cleanUp() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openUrl" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("INVALID_URL", "URL must not be null or blank", null)
                    return
                }

                try {
                    val parsedUri = Uri.parse(url)
                    val scheme = parsedUri.scheme?.lowercase()
                    if (scheme != "http" && scheme != "https") {
                        result.error("UNSUPPORTED_SCHEME", "Only HTTP and HTTPS URLs are supported", null)
                        return
                    }

                    val intent = Intent(Intent.ACTION_VIEW, parsedUri).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to open URL: $url", e)
                    result.error("OPEN_FAILED", e.message, null)
                }
            }
            "isAppInstalled" -> {
                val packageName = call.argument<String>("packageName") ?: ""
                try {
                    context.packageManager.getPackageInfo(packageName, 0)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "launchApp" -> {
                val packageName = call.argument<String>("packageName") ?: ""
                try {
                    val intent = context.packageManager.getLaunchIntentForPackage(packageName)?.apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    if (intent != null) {
                        context.startActivity(intent)
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to launch app $packageName", e)
                    result.error("LAUNCH_FAILED", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }
}
