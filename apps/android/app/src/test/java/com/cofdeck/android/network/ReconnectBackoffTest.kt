package com.cofdeck.android.network

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ReconnectBackoffTest {
    @Test
    fun growsExponentiallyAndCapsAtThirtySeconds() {
        val backoff = ReconnectBackoff(initialDelayMs = 1_000L, maxDelayMs = 30_000L, jitterRatio = 0.2)

        assertEquals(1_000L, backoff.nextDelayMs(jitterUnit = 0.0))
        assertEquals(2_000L, backoff.nextDelayMs(jitterUnit = 0.0))
        assertEquals(4_000L, backoff.nextDelayMs(jitterUnit = 0.0))
        assertEquals(8_000L, backoff.nextDelayMs(jitterUnit = 0.0))
        assertEquals(16_000L, backoff.nextDelayMs(jitterUnit = 0.0))
        assertEquals(30_000L, backoff.nextDelayMs(jitterUnit = 0.0))
        assertEquals(30_000L, backoff.nextDelayMs(jitterUnit = 1.0))

        backoff.reset()
        assertEquals(0, backoff.attemptCount)
        val firstWithMinJitter = backoff.nextDelayMs(jitterUnit = -1.0)
        assertTrue(firstWithMinJitter in 1_000L..1_200L)
    }
}
