package com.aicompanion.app.ai_companion

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CancellationSafetyTest {

    private class FakeNativeConversation {
        var alive = true
        var cancelled = false
        var closed = false
        val events = mutableListOf<String>()

        fun cancelProcess() {
            assertFalse("cancelProcess called after close", closed)
            cancelled = true
            events.add("cancelProcess")
        }

        fun close() {
            closed = true
            alive = false
            events.add("close")
        }
    }

    @Test
    fun cancellationRunsCancelProcessBeforeCloseUnderInferenceMutex() = runBlocking {
        val mutex = Mutex()
        var activeConv: FakeNativeConversation? = FakeNativeConversation()
        val started = CompletableDeferred<Unit>()
        var concurrentSwitchSawAliveConv = false

        val job = launch(Dispatchers.Default) {
            try {
                mutex.withLock {
                    val conv = activeConv!!
                    try {
                        started.complete(Unit)
                        delay(5000)
                    } catch (e: CancellationException) {
                        withContext(NonCancellable) {
                            if (conv.alive) {
                                conv.cancelProcess()
                            }
                            conv.close()
                            if (activeConv === conv) {
                                activeConv = null
                            }
                        }
                        throw e
                    }
                }
            } catch (_: CancellationException) {
                // expected
            }
        }

        started.await()
        val switchJob = launch(Dispatchers.Default) {
            // Must block on mutex until NonCancellable cleanup finishes
            mutex.withLock {
                concurrentSwitchSawAliveConv = (activeConv != null)
            }
        }

        job.cancel()
        job.join()
        switchJob.join()

        assertFalse("Concurrent switch observed uncleaned conversation", concurrentSwitchSawAliveConv)
        assertNull(activeConv)
    }

    @Test
    fun cancelProcessExecutesStrictlyBeforeClose() {
        val conv = FakeNativeConversation()
        if (conv.alive) {
            conv.cancelProcess()
        }
        conv.close()

        assertTrue(conv.cancelled)
        assertTrue(conv.closed)
        assertEquals(listOf("cancelProcess", "close"), conv.events)
    }
}
