package com.aicompanion.app.ai_companion

import com.aicompanion.app.ai_companion.voice.IndicTinyTamilTtsEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class IndicTinyTamilTtsEngineTest {

    @Test
    fun `normalizeTamilText preserves Tamil Unicode and cleans whitespace`() {
        val engine = IndicTinyTamilTtsEngine()
        val normalized = engine.normalizeTamilText("  வணக்கம்!   நான்   ஆரியா. ")
        assertEquals("வணக்கம்! நான் ஆரியா.", normalized)
    }

    @Test
    fun `tokenize intersperses blank id zero around Tamil characters`() {
        val engine = IndicTinyTamilTtsEngine()
        val ids = engine.tokenize("நீ")
        // 2 code units ('ந', 'ீ') -> 2*2 + 1 = 5 tokens with blanks at even indices
        assertEquals(5, ids.size)
        assertEquals(0L, ids[0])
        assertTrue(ids[1] > 1L)
        assertEquals(0L, ids[2])
        assertTrue(ids[3] > 1L)
        assertEquals(0L, ids[4])
    }

    @Test
    fun `splitIntoChunks splits long Tamil text at sentence boundaries`() {
        val engine = IndicTinyTamilTtsEngine()
        val longText = "வணக்கம்! " + "நான் ஆரியா. ".repeat(30)
        val chunks = engine.splitIntoChunks(longText, 250)
        assertTrue(chunks.size > 1)
        assertTrue(chunks.all { it.length <= 250 })
    }

    @Test
    fun `unload on uninitialized engine is safe`() {
        val engine = IndicTinyTamilTtsEngine()
        assertFalse(engine.isLoaded)
        engine.unload()
        assertFalse(engine.isLoaded)
    }
}
