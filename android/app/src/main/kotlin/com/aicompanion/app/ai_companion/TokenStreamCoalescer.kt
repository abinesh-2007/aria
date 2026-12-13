package com.aicompanion.app.ai_companion

/**
 * Bounded, first-token-immediate token coalescer for EventChannel streaming.
 *
 * Designed to run on a single dispatcher (the Android main looper in
 * [GemmaPlatformChannel]) so buffer access is lock-free and thread-safe.
 *
 * - First non-empty token is returned immediately with zero batching delay.
 * - Subsequent small tokens are coalesced up to [maxBatchChars] or
 *   [maxBatchWindowMs] to reduce EventChannel JNI/Main-thread dispatch overhead.
 * - Empty tokens are ignored.
 * - Remaining buffered tokens are drained via [flush] before completion or error.
 */
internal class TokenStreamCoalescer(
    private val maxBatchChars: Int = DEFAULT_MAX_BATCH_CHARS,
    private val maxBatchWindowMs: Long = DEFAULT_MAX_BATCH_WINDOW_MS,
) {
    companion object {
        const val DEFAULT_MAX_BATCH_CHARS = 24
        const val DEFAULT_MAX_BATCH_WINDOW_MS = 24L
    }

    private val buffer = StringBuilder(maxBatchChars * 2)
    private var firstTokenEmitted = false
    private var lastFlushMs = 0L

    val hasPending: Boolean
        get() = buffer.isNotEmpty()

    /**
     * Feeds a [token] at [nowMs] and returns a chunk to emit immediately,
     * or `null` if the token was empty or buffered awaiting a batch flush.
     */
    fun onToken(token: String, nowMs: Long): String? {
        if (token.isEmpty()) return null

        if (!firstTokenEmitted) {
            firstTokenEmitted = true
            lastFlushMs = nowMs
            return token
        }

        buffer.append(token)
        if (buffer.length >= maxBatchChars || (nowMs - lastFlushMs) >= maxBatchWindowMs) {
            return flush(nowMs)
        }
        return null
    }

    /**
     * Drains any buffered tokens and updates [lastFlushMs] to [nowMs].
     * Returns `null` when the buffer is empty.
     */
    fun flush(nowMs: Long): String? {
        if (buffer.isEmpty()) return null
        val chunk = buffer.toString()
        buffer.setLength(0)
        lastFlushMs = nowMs
        return chunk
    }

    /**
     * Clears any buffered tokens without emitting (used on cancellation/cleanup).
     */
    fun clear() {
        buffer.setLength(0)
    }
}
