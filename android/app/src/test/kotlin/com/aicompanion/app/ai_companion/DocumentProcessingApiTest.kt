package com.aicompanion.app.ai_companion

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DocumentProcessingApiTest {

    @Test
    fun testDocumentPlatformChannelConstants() {
        assertEquals("com.aicompanion.app/document_engine", DocumentPlatformChannel.CHANNEL_NAME)
        assertEquals(4101, DocumentPlatformChannel.REQUEST_CODE_PICK_PDF)
    }

    @Test
    fun testDocumentPlatformChannelInstantiation() {
        val channelClass = DocumentPlatformChannel::class.java
        val methodNames = channelClass.methods.map { it.name }

        assertTrue("register method must exist", methodNames.contains("register"))
        assertTrue("handleActivityResult method must exist", methodNames.contains("handleActivityResult"))
        assertTrue("onMethodCall method must exist", methodNames.contains("onMethodCall"))
    }
}
