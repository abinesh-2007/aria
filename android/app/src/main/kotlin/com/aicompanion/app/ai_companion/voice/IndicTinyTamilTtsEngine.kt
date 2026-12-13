package com.aicompanion.app.ai_companion.voice

import android.content.Context
import com.aicompanion.app.ai_companion.AdaptiveModelLifecycleManager
import com.aicompanion.app.ai_companion.DeviceResourceMonitor

/**
 * Backward-compatible Tamil alias/wrapper around [IndicTinyMultilingualTtsEngine].
 */
class IndicTinyTamilTtsEngine(
    context: Context? = null,
    resourceMonitor: DeviceResourceMonitor? = null,
    lifecycleManager: AdaptiveModelLifecycleManager? = null,
) : IndicTinyMultilingualTtsEngine(context, resourceMonitor, lifecycleManager) {
    companion object {
        const val SAMPLE_RATE = IndicTinyMultilingualTtsEngine.SAMPLE_RATE
    }

    internal fun normalizeTamilText(raw: String): String = normalizeTextForConfig(raw).first
}
