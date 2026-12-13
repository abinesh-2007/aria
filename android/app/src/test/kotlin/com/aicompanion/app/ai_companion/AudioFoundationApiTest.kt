package com.aicompanion.app.ai_companion

import com.aicompanion.app.ai_companion.voice.AudioPlatformChannel
import com.aicompanion.app.ai_companion.voice.NativeAudioPlayer
import com.aicompanion.app.ai_companion.voice.NativeAudioRecorder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioFoundationApiTest {

    @Test
    fun testAudioPlatformChannelConstants() {
        assertEquals("com.aicompanion.app/audio_foundation", AudioPlatformChannel.CHANNEL_NAME)
        assertEquals("com.aicompanion.app/audio_events", AudioPlatformChannel.EVENT_CHANNEL_NAME)
        assertEquals(5101, AudioPlatformChannel.REQUEST_CODE_RECORD_AUDIO)
    }

    @Test
    fun testAudioRecorderConstants() {
        assertEquals(16000, NativeAudioRecorder.SAMPLE_RATE)
        assertEquals(2, NativeAudioRecorder.BYTES_PER_SAMPLE)
        assertEquals(1, NativeAudioRecorder.CHANNELS)
        assertEquals(60, NativeAudioRecorder.DEFAULT_MAX_DURATION_SECONDS)
    }

    @Test
    fun testAudioPlayerConstants() {
        assertEquals(16000, NativeAudioPlayer.DEFAULT_SAMPLE_RATE)
    }

    @Test
    fun testAudioPlatformChannelClassReflection() {
        val channelClass = AudioPlatformChannel::class.java
        val methodNames = channelClass.methods.map { it.name }

        assertTrue("register must exist", methodNames.contains("register"))
        assertTrue("onMethodCall must exist", methodNames.contains("onMethodCall"))
        assertTrue("handleRequestPermissionsResult must exist", methodNames.contains("handleRequestPermissionsResult"))
        assertTrue("cleanUp must exist", methodNames.contains("cleanUp"))
        assertTrue("getPermissionStatus must exist", methodNames.contains("getPermissionStatus"))
    }

    @Test
    fun testNativeAudioRecorderStateTransitions() {
        val recorderStates = NativeAudioRecorder.State.values().map { it.name }
        assertTrue(recorderStates.contains("IDLE"))
        assertTrue(recorderStates.contains("RECORDING"))
        assertTrue(recorderStates.contains("STOPPING"))
        assertTrue(recorderStates.contains("ERROR"))
    }

    @Test
    fun testNativeAudioPlayerStateTransitions() {
        val playerStates = NativeAudioPlayer.PlaybackState.values().map { it.name }
        assertTrue(playerStates.contains("IDLE"))
        assertTrue(playerStates.contains("BUFFERING"))
        assertTrue(playerStates.contains("PLAYING"))
        assertTrue(playerStates.contains("PAUSED"))
        assertTrue(playerStates.contains("STOPPED"))
        assertTrue(playerStates.contains("COMPLETED"))
        assertTrue(playerStates.contains("ERROR"))
    }
}
