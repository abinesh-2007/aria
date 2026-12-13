package com.aicompanion.app.ai_companion

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TokenStreamCoalescerTest {

    @Test
    fun firstTokenIsDeliveredImmediatelyWithoutBatching() {
        val coalescer = TokenStreamCoalescer(maxBatchChars = 24, maxBatchWindowMs = 24L)
        assertNull(coalescer.onToken("", 100L))
        assertEquals("H", coalescer.onToken("H", 100L))
        assertFalse(coalescer.hasPending)
    }

    @Test
    fun smallTokensBatchUntilCharThresholdOrTimeWindowAndFlushFinal() {
        val coalescer = TokenStreamCoalescer(maxBatchChars = 10, maxBatchWindowMs = 24L)
        assertEquals("Hi", coalescer.onToken("Hi", 100L))

        // Within 24ms and < 10 chars -> buffered
        assertNull(coalescer.onToken(" there", 105L))
        assertTrue(coalescer.hasPending)

        // Reaching >= 10 chars (" there" + " frie" = 11 chars) flushes immediately
        assertEquals(" there frie", coalescer.onToken(" frie", 110L))
        assertFalse(coalescer.hasPending)

        // Next small token buffered, then time window >= 24ms flushes it
        assertNull(coalescer.onToken("nd", 112L))
        assertEquals("nd!", coalescer.onToken("!", 136L))

        // Remaining token drained via flush
        assertNull(coalescer.onToken(" Bye", 140L))
        assertEquals(" Bye", coalescer.flush(145L))
        assertNull(coalescer.flush(150L))
    }

    @Test
    fun rapidTokensPreserveExactConcatenationAndOrder() {
        val coalescer = TokenStreamCoalescer(maxBatchChars = 24, maxBatchWindowMs = 24L)
        val inputTokens = (1..200).map { "t$it " }
        val emitted = mutableListOf<String>()

        var nowMs = 1000L
        for (t in inputTokens) {
            coalescer.onToken(t, nowMs)?.let { emitted.add(it) }
            nowMs += 1L
        }
        coalescer.flush(nowMs)?.let { emitted.add(it) }

        assertEquals(inputTokens.joinToString(""), emitted.joinToString(""))
        assertTrue("Expected coalescing to reduce emit count", emitted.size < inputTokens.size)
        assertEquals("t1 ", emitted.first())
    }

    @Test
    fun clearDiscardsBufferedTokensOnCancellationAndEmptyResponseReturnsNull() {
        val coalescer = TokenStreamCoalescer()
        assertNull(coalescer.flush(100L))
        assertEquals("First", coalescer.onToken("First", 100L))
        assertNull(coalescer.onToken(" partial", 102L))
        assertTrue(coalescer.hasPending)

        coalescer.clear()
        assertFalse(coalescer.hasPending)
        assertNull(coalescer.flush(105L))
    }
}
