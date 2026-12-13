package com.aicompanion.app.ai_companion

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Release-build stub for [EmbeddedSearchBridge].
 *
 * Keeps release/production builds completely free of AGPL-3.0 SearchMob source code
 * and dependencies while preserving MethodChannel contract compatibility.
 */
class EmbeddedSearchBridge(
    @Suppress("UNUSED_PARAMETER") private val context: Context,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.aicompanion.app/embedded_search"
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL_NAME).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(false)
            "search" -> result.success(
                mapOf(
                    "status" to "unavailable",
                    "errorMessage" to "Embedded SearchMob is disabled in release builds.",
                ),
            )
            "cancel", "release", "trimMemory" -> result.success(true)
            else -> result.notImplemented()
        }
    }

    fun trimMemory() {}

    fun dispose() {}
}
