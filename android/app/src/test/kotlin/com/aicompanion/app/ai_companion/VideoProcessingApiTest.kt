package com.aicompanion.app.ai_companion

import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.EngineConfig
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test

class VideoProcessingApiTest {

    @Test
    fun verifyVideoPlatformChannelConstants() {
        assertEquals(
            "com.aicompanion.app/video_engine",
            VideoPlatformChannel.CHANNEL_NAME
        )
        assertEquals(4201, VideoPlatformChannel.REQUEST_CODE_PICK_VIDEO)
    }

    @Test
    fun verifyVideoPlatformChannelMethodsExist() {
        val methods = VideoPlatformChannel::class.java.declaredMethods.map { it.name }
        assert(methods.contains("onMethodCall"))
        assert(methods.contains("handleActivityResult"))
        assert(methods.contains("register"))
    }

    @Test
    fun verifyEngineConfigSupportsFourKeyframes() {
        val config = EngineConfig(
            modelPath = "/tmp/gemma4.litertlm",
            backend = Backend.CPU(),
            visionBackend = Backend.CPU(),
            maxNumImages = 4,
            cacheDir = "/tmp/litertlm_cache"
        )
        assertNotNull(config)
        assertEquals(4, config.maxNumImages)
    }
}
