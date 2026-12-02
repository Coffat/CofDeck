package com.cofdeck.android.awareness

import java.time.Instant

enum class MascotState {
    IDLE,
    HAPPY,
    TIRED,
    EXHAUSTED,
    THINKING,
    WORKING,
    CELEBRATING,
    CONFUSED,
    AUTHENTICATION_REQUIRED,
    STALE,
}

enum class MascotMotion {
    OFF,
    MINIMAL,
    STANDARD,
}

data class MascotPresentation(
    val state: MascotState,
    val accessibleStatus: String,
    val animated: Boolean,
)

data class UnifiedMascotResult(
    val presentation: MascotPresentation,
    val drivingProviderLabel: String,
)

/** Exact Kotlin mirror of Swift MascotStateMachine plus unified Kofi resolver. */
object MascotStateMapper {
    private val labels: Map<MascotState, String> = mapOf(
        MascotState.IDLE to "Provider status is current",
        MascotState.HAPPY to "Provider quota is healthy",
        MascotState.TIRED to "Provider reports low remaining quota",
        MascotState.EXHAUSTED to "Provider reports quota exhausted",
        MascotState.THINKING to "Agent is waiting",
        MascotState.WORKING to "Agent session is active",
        MascotState.CELEBRATING to "Provider quota reset observed",
        MascotState.CONFUSED to "Provider source reported an error",
        MascotState.AUTHENTICATION_REQUIRED to "Provider authentication is required",
        MascotState.STALE to "Provider data is unavailable or stale",
    )

    fun groupLabel(providerId: String): String = when (providerId.lowercase()) {
        "openai", "codex" -> "Codex"
        "claude" -> "Claude"
        "gemini", "antigravity" -> "Gemini / Antigravity"
        else -> providerId.replaceFirstChar { it.uppercase() }
    }

    fun resolveUnified(
        observations: List<ProviderObservation>,
        sessions: List<AgentSessionObservation>,
        lowRemainingThreshold: Double = 15.0,
        motion: MascotMotion = MascotMotion.STANDARD,
        reducedMotion: Boolean = false,
        celebrating: Boolean = false,
        now: Instant = Instant.now(),
    ): UnifiedMascotResult {
        val animated = motion != MascotMotion.OFF && !reducedMotion

        fun result(state: MascotState, label: String) = UnifiedMascotResult(
            presentation = MascotPresentation(
                state = state,
                accessibleStatus = labels.getValue(state),
                animated = animated,
            ),
            drivingProviderLabel = label,
        )

        val workingAgent = sessions.firstOrNull { it.state == AgentObservedState.WORKING }
        if (workingAgent != null) {
            return result(MascotState.WORKING, groupLabel(workingAgent.providerId))
        }

        val waitingAgent = sessions.firstOrNull { it.state == AgentObservedState.WAITING }
        if (waitingAgent != null) {
            return result(MascotState.THINKING, groupLabel(waitingAgent.providerId))
        }

        val freshAvailable = observations.filter {
            it.status == ProviderObservationStatus.AVAILABLE && !it.isStale(now)
        }

        if (celebrating) {
            val driver = freshAvailable.firstOrNull()?.let { groupLabel(it.providerId) } ?: "Quota Reset"
            return result(MascotState.CELEBRATING, driver)
        }

        if (freshAvailable.isNotEmpty()) {
            val withRemaining = freshAvailable.map { obs ->
                val minRem = obs.windows
                    .mapNotNull { w -> w.usedPercent?.let { (100.0 - it) } }
                    .minOrNull()
                obs to minRem
            }

            val exhausted = withRemaining
                .filter { (_, rem) -> rem != null && rem <= 0.0 }
                .minByOrNull { (_, rem) -> rem!! }
            if (exhausted != null) {
                return result(MascotState.EXHAUSTED, groupLabel(exhausted.first.providerId))
            }

            val tired = withRemaining
                .filter { (_, rem) -> rem != null && rem <= lowRemainingThreshold }
                .minByOrNull { (_, rem) -> rem!! }
            if (tired != null) {
                return result(MascotState.TIRED, groupLabel(tired.first.providerId))
            }

            val healthy = withRemaining
                .filter { (_, rem) -> rem != null && rem >= 50.0 }
                .maxByOrNull { (_, rem) -> rem!! }
            if (healthy != null) {
                return result(MascotState.HAPPY, groupLabel(healthy.first.providerId))
            }

            val fallbackAvailable = freshAvailable.first()
            return result(MascotState.IDLE, groupLabel(fallbackAvailable.providerId))
        }

        val errored = observations.firstOrNull {
            it.status == ProviderObservationStatus.ERROR || it.status == ProviderObservationStatus.RATE_LIMITED
        }
        if (errored != null) {
            return result(MascotState.CONFUSED, groupLabel(errored.providerId))
        }

        val authRequired = observations.firstOrNull {
            it.status == ProviderObservationStatus.AUTHENTICATION_REQUIRED
        }
        if (authRequired != null) {
            return result(MascotState.AUTHENTICATION_REQUIRED, groupLabel(authRequired.providerId))
        }

        return result(MascotState.STALE, "No live feed")
    }

    fun resetSignature(provider: ProviderObservation?): String? {
        if (provider == null || provider.status != ProviderObservationStatus.AVAILABLE || provider.windows.isEmpty()) {
            return null
        }
        val windowParts = provider.windows
            .sortedBy { it.windowId }
            .mapNotNull { window -> window.resetsAt?.let { "${window.windowId}@$it" } }
        return if (windowParts.isEmpty()) null else "${provider.providerId}:${windowParts.joinToString("|")}"
    }

    fun didObserveResetTransition(
        previousResetSignature: String?,
        currentProvider: ProviderObservation?,
        now: Instant = Instant.now(),
    ): Boolean {
        if (previousResetSignature == null || currentProvider == null) return false
        if (currentProvider.isStale(now) || currentProvider.status != ProviderObservationStatus.AVAILABLE) {
            return false
        }
        val currentSig = resetSignature(currentProvider) ?: return false
        return currentSig != previousResetSignature &&
            currentSig.substringBefore(':') == previousResetSignature.substringBefore(':')
    }

    fun resolve(
        provider: ProviderObservation?,
        agent: AgentSessionObservation?,
        lowRemainingThreshold: Double = 15.0,
        motion: MascotMotion = MascotMotion.STANDARD,
        reducedMotion: Boolean = false,
        now: Instant = Instant.now(),
        celebrating: Boolean = false,
        previousResetSignature: String? = null,
    ): MascotPresentation {
        val isCelebrating = celebrating || didObserveResetTransition(previousResetSignature, provider, now)
        val state = when {
            provider == null || provider.isStale(now) || provider.status == ProviderObservationStatus.UNAVAILABLE ->
                MascotState.STALE
            provider.status == ProviderObservationStatus.AUTHENTICATION_REQUIRED ->
                MascotState.AUTHENTICATION_REQUIRED
            provider.status == ProviderObservationStatus.ERROR || provider.status == ProviderObservationStatus.RATE_LIMITED ->
                MascotState.CONFUSED
            agent?.state == AgentObservedState.WORKING ->
                MascotState.WORKING
            agent?.state == AgentObservedState.WAITING ->
                MascotState.THINKING
            isCelebrating ->
                MascotState.CELEBRATING
            provider.status == ProviderObservationStatus.AVAILABLE &&
                provider.windows.isNotEmpty() &&
                provider.windows.any { window ->
                    window.usedPercent?.let { it >= 100.0 } == true
                } ->
                MascotState.EXHAUSTED
            provider.status == ProviderObservationStatus.AVAILABLE &&
                provider.windows.isNotEmpty() &&
                provider.windows.any { window ->
                    window.usedPercent?.let { 100.0 - it <= lowRemainingThreshold } == true
                } ->
                MascotState.TIRED
            provider.status == ProviderObservationStatus.AVAILABLE ->
                MascotState.IDLE
            else ->
                MascotState.STALE
        }
        return MascotPresentation(
            state = state,
            accessibleStatus = labels.getValue(state),
            animated = motion != MascotMotion.OFF && !reducedMotion,
        )
    }
}
