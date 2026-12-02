package com.cofdeck.android.network

import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToLong
import kotlin.random.Random

/**
 * Exponential reconnect backoff with bounded jitter, capped at [maxDelayMs].
 */
class ReconnectBackoff(
    val initialDelayMs: Long = 1_000L,
    val maxDelayMs: Long = 30_000L,
    val multiplier: Double = 2.0,
    val jitterRatio: Double = 0.2,
) {
    init {
        require(initialDelayMs > 0L)
        require(maxDelayMs >= initialDelayMs)
        require(multiplier >= 1.0)
        require(jitterRatio in 0.0..0.5)
    }

    var attemptCount: Int = 0
        private set

    fun nextDelayMs(jitterUnit: Double = Random.nextDouble(-1.0, 1.0)): Long {
        require(jitterUnit.isFinite() && jitterUnit in -1.0..1.0)
        val exponent = attemptCount.coerceAtMost(20)
        val rawBase = initialDelayMs.toDouble() * multiplier.pow(exponent.toDouble())
        val cappedBase = min(maxDelayMs.toDouble(), rawBase)
        val jittered = (cappedBase * (1.0 + jitterUnit * jitterRatio)).roundToLong()
        attemptCount += 1
        return jittered.coerceIn(initialDelayMs, maxDelayMs)
    }

    fun reset() {
        attemptCount = 0
    }
}
