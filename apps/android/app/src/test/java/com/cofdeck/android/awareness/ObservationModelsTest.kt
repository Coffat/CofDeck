package com.cofdeck.android.awareness

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ObservationModelsTest {
    @Test
    fun quotaPercentRequiresBothUpstreamValues() {
        val missingUsage = QuotaWindow("week", "Weekly", QuotaMetricKind.SUBSCRIPTION_ALLOWANCE, limit = 100.0, unit = "requests")
        val missingLimit = QuotaWindow("week", "Weekly", QuotaMetricKind.SUBSCRIPTION_ALLOWANCE, used = 40.0, unit = "requests")
        val valid = QuotaWindow("week", "Weekly", QuotaMetricKind.SUBSCRIPTION_ALLOWANCE, used = 40.0, limit = 100.0, unit = "requests")

        assertNull(missingUsage.usedPercent)
        assertNull(missingLimit.usedPercent)
        assertEquals(40.0, valid.usedPercent!!, 0.0001)
    }

    @Test
    fun invalidQuotaValuesAreRejected() {
        assertThrows(IllegalArgumentException::class.java) {
            QuotaWindow("week", "Weekly", QuotaMetricKind.SUBSCRIPTION_ALLOWANCE, used = -1.0, limit = 100.0, unit = "requests")
        }
        assertThrows(IllegalArgumentException::class.java) {
            QuotaWindow("week", "Weekly", QuotaMetricKind.SUBSCRIPTION_ALLOWANCE, used = 1.0, limit = 0.0, unit = "requests")
        }
    }

    @Test
    fun failureObservationCannotCarryQuotaWindows() {
        val window = QuotaWindow("week", "Weekly", QuotaMetricKind.SUBSCRIPTION_ALLOWANCE, used = 4.0, limit = 10.0, unit = "requests")
        assertThrows(IllegalArgumentException::class.java) {
            ProviderObservation(
                providerId = "claude",
                productId = "claude-code-plan",
                sourceKind = ObservationSourceKind.SUPPORTED_CLI,
                status = ProviderObservationStatus.AUTHENTICATION_REQUIRED,
                observedAt = Instant.parse("2026-11-28T10:00:00Z"),
                windows = listOf(window),
            )
        }
    }

    @Test
    fun freshnessUsesExplicitStaleAfter() {
        val observedAt = Instant.parse("2026-11-28T10:00:00Z")
        val observation = ProviderObservation(
            providerId = "codex",
            productId = "codex-subscription",
            sourceKind = ObservationSourceKind.MANUAL,
            status = ProviderObservationStatus.DEFERRED,
            observedAt = observedAt,
            staleAfter = observedAt.plusSeconds(60),
        )

        assertFalse(observation.isStale(observedAt.plusSeconds(59)))
        assertTrue(observation.isStale(observedAt.plusSeconds(60)))
    }

    @Test
    fun agentObservationHasNoInventedProgressField() {
        val observation = AgentSessionObservation(
            sessionId = "session-1",
            providerId = "codex",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            state = AgentObservedState.WORKING,
            updatedAt = Instant.parse("2026-11-28T10:00:00Z"),
            confidence = AgentObservationConfidence.SOURCE_OBSERVED,
        )
        assertTrue(observation.supportedControls.isEmpty())
    }
}
