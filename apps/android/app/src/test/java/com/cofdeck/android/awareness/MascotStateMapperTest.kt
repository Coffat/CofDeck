package com.cofdeck.android.awareness

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class MascotStateMapperTest {
    private val now = Instant.parse("2026-11-28T12:00:00Z")

    private fun availableProvider(
        usedPercent: Double = 25.0,
        staleAfter: Instant? = now.plusSeconds(120),
    ) = ProviderObservation(
        providerId = "codex",
        productId = "codex-cli",
        sourceKind = ObservationSourceKind.SUPPORTED_CLI,
        status = ProviderObservationStatus.AVAILABLE,
        observedAt = now.minusSeconds(10),
        staleAfter = staleAfter,
        windows = listOf(
            QuotaWindow(
                windowId = "5h",
                label = "5-hour",
                metricKind = QuotaMetricKind.SUBSCRIPTION_ALLOWANCE,
                reportedPercent = usedPercent,
                unit = "percent",
            ),
        ),
    )

    private fun agent(state: AgentObservedState) = AgentSessionObservation(
        sessionId = "s-1",
        providerId = "codex",
        sourceKind = ObservationSourceKind.SUPPORTED_CLI,
        state = state,
        updatedAt = now.minusSeconds(2),
        confidence = AgentObservationConfidence.SOURCE_OBSERVED,
    )

    @Test
    fun staleAndUnavailableTakeHighestPriority() {
        val workingAgent = agent(AgentObservedState.WORKING)
        assertEquals(MascotState.STALE, MascotStateMapper.resolve(null, workingAgent, now = now).state)

        val expired = availableProvider(staleAfter = now.minusSeconds(1))
        assertEquals(MascotState.STALE, MascotStateMapper.resolve(expired, workingAgent, now = now).state)
    }

    @Test
    fun authenticationRequiredOverridesAgentAndQuota() {
        val authProvider = ProviderObservation(
            providerId = "codex",
            productId = "codex-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.AUTHENTICATION_REQUIRED,
            observedAt = now,
        )
        val result = MascotStateMapper.resolve(authProvider, agent(AgentObservedState.WORKING), now = now)
        assertEquals(MascotState.AUTHENTICATION_REQUIRED, result.state)
        assertEquals("Provider authentication is required", result.accessibleStatus)
    }

    @Test
    fun errorAndRateLimitedMapToConfused() {
        val errProvider = ProviderObservation(
            providerId = "codex",
            productId = "codex-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.RATE_LIMITED,
            observedAt = now,
        )
        assertEquals(MascotState.CONFUSED, MascotStateMapper.resolve(errProvider, agent(AgentObservedState.WORKING), now = now).state)
    }

    @Test
    fun agentWorkingAndWaitingAndLowQuotaAndIdleFollowPriority() {
        val healthy = availableProvider(usedPercent = 40.0)
        assertEquals(MascotState.WORKING, MascotStateMapper.resolve(healthy, agent(AgentObservedState.WORKING), now = now).state)
        assertEquals(MascotState.THINKING, MascotStateMapper.resolve(healthy, agent(AgentObservedState.WAITING), now = now).state)

        val lowQuota = availableProvider(usedPercent = 90.0)
        assertEquals(MascotState.TIRED, MascotStateMapper.resolve(lowQuota, agent(AgentObservedState.COMPLETED), now = now).state)
        assertEquals(MascotState.IDLE, MascotStateMapper.resolve(healthy, agent(AgentObservedState.COMPLETED), now = now).state)
    }

    @Test
    fun reducedMotionOrMotionOffDisablesAnimation() {
        val healthy = availableProvider()
        assertTrue(MascotStateMapper.resolve(healthy, null, motion = MascotMotion.STANDARD, reducedMotion = false, now = now).animated)
        assertFalse(MascotStateMapper.resolve(healthy, null, motion = MascotMotion.OFF, reducedMotion = false, now = now).animated)
        assertFalse(MascotStateMapper.resolve(healthy, null, motion = MascotMotion.STANDARD, reducedMotion = true, now = now).animated)
    }

    @Test
    fun celebratingStateTriggersOnResetTransitionAndNeverOverridesErrorsOrStale() {
        val reset1 = Instant.parse("2026-11-28T15:00:00Z")
        val reset2 = Instant.parse("2026-11-28T20:00:00Z")
        val beforeReset = ProviderObservation(
            providerId = "codex",
            productId = "codex-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.AVAILABLE,
            observedAt = now.minusSeconds(10),
            staleAfter = now.plusSeconds(120),
            windows = listOf(
                QuotaWindow(
                    windowId = "5h",
                    label = "5-hour",
                    metricKind = QuotaMetricKind.SUBSCRIPTION_ALLOWANCE,
                    reportedPercent = 88.0,
                    unit = "percent",
                    resetsAt = reset1,
                ),
            ),
        )
        val afterReset = beforeReset.copy(
            windows = listOf(
                beforeReset.windows.single().copy(reportedPercent = 5.0, resetsAt = reset2),
            ),
        )
        val prevSig = MascotStateMapper.resetSignature(beforeReset)
        assertTrue(MascotStateMapper.didObserveResetTransition(prevSig, afterReset, now))
        assertFalse(MascotStateMapper.didObserveResetTransition(prevSig, beforeReset, now))

        val celebrating = MascotStateMapper.resolve(
            provider = afterReset,
            agent = null,
            now = now,
            previousResetSignature = prevSig,
        )
        assertEquals(MascotState.CELEBRATING, celebrating.state)

        // Stale, auth-required, and error states must still override celebrating=true
        assertEquals(
            MascotState.STALE,
            MascotStateMapper.resolve(null, null, now = now, celebrating = true).state,
        )
        val authProvider = ProviderObservation(
            providerId = "codex",
            productId = "codex-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.AUTHENTICATION_REQUIRED,
            observedAt = now,
        )
        assertEquals(
            MascotState.AUTHENTICATION_REQUIRED,
            MascotStateMapper.resolve(authProvider, null, now = now, celebrating = true).state,
        )
        val errProvider = ProviderObservation(
            providerId = "codex",
            productId = "codex-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.ERROR,
            observedAt = now,
        )
        assertEquals(
            MascotState.CONFUSED,
            MascotStateMapper.resolve(errProvider, null, now = now, celebrating = true).state,
        )
    }

    @Test
    fun unifiedResolverAggregatesThreeAiGroupsAndIgnoresUnsupportedWhileCodexLive() {
        val codexLive = ProviderObservation(
            providerId = "openai",
            productId = "codex-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.AVAILABLE,
            observedAt = now.minusSeconds(5),
            staleAfter = now.plusSeconds(120),
            windows = listOf(
                QuotaWindow(
                    windowId = "5h",
                    label = "5-hour",
                    metricKind = QuotaMetricKind.SUBSCRIPTION_ALLOWANCE,
                    reportedPercent = 20.0, // 80% remaining -> HAPPY
                    unit = "percent",
                ),
            ),
        )
        val claudeUnsupported = ProviderObservation(
            providerId = "claude",
            productId = "claude-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.UNSUPPORTED,
            observedAt = now.minusSeconds(5),
        )
        val geminiUnavailable = ProviderObservation(
            providerId = "gemini",
            productId = "gemini-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.UNAVAILABLE,
            observedAt = now.minusSeconds(5),
            safeErrorCode = "CLI_MISSING",
        )

        val happy = MascotStateMapper.resolveUnified(
            observations = listOf(claudeUnsupported, geminiUnavailable, codexLive),
            sessions = emptyList(),
            now = now,
        )
        assertEquals(MascotState.HAPPY, happy.presentation.state)
        assertEquals("Codex", happy.drivingProviderLabel)

        // Working agent overrides healthy quota
        val workingSession = AgentSessionObservation(
            sessionId = "s-claude",
            providerId = "claude",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            state = AgentObservedState.WORKING,
            updatedAt = now.minusSeconds(1),
            confidence = AgentObservationConfidence.SOURCE_OBSERVED,
        )
        val working = MascotStateMapper.resolveUnified(
            observations = listOf(claudeUnsupported, codexLive),
            sessions = listOf(workingSession),
            now = now,
        )
        assertEquals(MascotState.WORKING, working.presentation.state)
        assertEquals("Claude", working.drivingProviderLabel)

        // Waiting agent -> THINKING
        val waitingSession = workingSession.copy(providerId = "antigravity", state = AgentObservedState.WAITING)
        val thinking = MascotStateMapper.resolveUnified(
            observations = listOf(codexLive),
            sessions = listOf(waitingSession),
            now = now,
        )
        assertEquals(MascotState.THINKING, thinking.presentation.state)
        assertEquals("Gemini / Antigravity", thinking.drivingProviderLabel)

        // Celebrating beats quota state
        val celebrating = MascotStateMapper.resolveUnified(
            observations = listOf(codexLive),
            sessions = emptyList(),
            celebrating = true,
            now = now,
        )
        assertEquals(MascotState.CELEBRATING, celebrating.presentation.state)
        assertEquals("Codex", celebrating.drivingProviderLabel)
    }

    @Test
    fun unifiedResolverQuotaAndFallbackPriorityOrder() {
        val exhaustedCodex = availableProvider(usedPercent = 100.0)
        val tiredClaude = ProviderObservation(
            providerId = "claude",
            productId = "claude-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.AVAILABLE,
            observedAt = now.minusSeconds(5),
            staleAfter = now.plusSeconds(120),
            windows = listOf(
                QuotaWindow(
                    windowId = "5h",
                    label = "5-hour",
                    metricKind = QuotaMetricKind.SUBSCRIPTION_ALLOWANCE,
                    reportedPercent = 90.0,
                    unit = "percent",
                ),
            ),
        )
        val idleGemini = ProviderObservation(
            providerId = "gemini",
            productId = "gemini-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.AVAILABLE,
            observedAt = now.minusSeconds(5),
            staleAfter = now.plusSeconds(120),
            windows = listOf(
                QuotaWindow(
                    windowId = "daily",
                    label = "Daily",
                    metricKind = QuotaMetricKind.SUBSCRIPTION_ALLOWANCE,
                    reportedPercent = 65.0, // 35% left -> IDLE
                    unit = "percent",
                ),
            ),
        )

        assertEquals(
            MascotState.EXHAUSTED,
            MascotStateMapper.resolveUnified(listOf(tiredClaude, exhaustedCodex), emptyList(), now = now).presentation.state,
        )
        assertEquals(
            MascotState.TIRED,
            MascotStateMapper.resolveUnified(listOf(idleGemini, tiredClaude), emptyList(), now = now).presentation.state,
        )
        assertEquals(
            MascotState.IDLE,
            MascotStateMapper.resolveUnified(listOf(idleGemini), emptyList(), now = now).presentation.state,
        )

        // When NONE is available: error/rateLimited -> CONFUSED; auth -> AUTHENTICATION_REQUIRED; else STALE
        val errObs = ProviderObservation(
            providerId = "codex",
            productId = "codex-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.ERROR,
            observedAt = now,
        )
        val authObs = ProviderObservation(
            providerId = "claude",
            productId = "claude-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.AUTHENTICATION_REQUIRED,
            observedAt = now,
        )
        val confused = MascotStateMapper.resolveUnified(listOf(authObs, errObs), emptyList(), now = now)
        assertEquals(MascotState.CONFUSED, confused.presentation.state)
        assertEquals("Codex", confused.drivingProviderLabel)

        val auth = MascotStateMapper.resolveUnified(listOf(authObs), emptyList(), now = now)
        assertEquals(MascotState.AUTHENTICATION_REQUIRED, auth.presentation.state)
        assertEquals("Claude", auth.drivingProviderLabel)

        val stale = MascotStateMapper.resolveUnified(
            listOf(availableProvider(staleAfter = now.minusSeconds(1))),
            emptyList(),
            now = now,
        )
        assertEquals(MascotState.STALE, stale.presentation.state)
    }
}
