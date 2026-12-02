package com.cofdeck.android.awareness

import java.time.Instant

enum class ObservationSourceKind(val wireValue: String) {
    OFFICIAL_API("official_api"),
    SUPPORTED_CLI("supported_cli"),
    LOCAL_SUPPORTED_INTERFACE("local_supported_interface"),
    MANUAL("manual"),
}

enum class ProviderObservationStatus(val wireValue: String) {
    AVAILABLE("available"),
    UNSUPPORTED("unsupported"),
    DEFERRED("deferred"),
    AUTHENTICATION_REQUIRED("authentication_required"),
    UNAVAILABLE("unavailable"),
    RATE_LIMITED("rate_limited"),
    ERROR("error"),
}

enum class QuotaMetricKind(val wireValue: String) {
    SUBSCRIPTION_ALLOWANCE("subscription_allowance"),
    API_RATE_LIMIT("api_rate_limit"),
    API_BILLING("api_billing"),
    CONTEXT_WINDOW("context_window"),
    TOKEN_USAGE("token_usage"),
    CREDIT_BALANCE("credit_balance"),
}

data class QuotaWindow(
    val windowId: String,
    val label: String,
    val metricKind: QuotaMetricKind,
    val used: Double? = null,
    val limit: Double? = null,
    val reportedPercent: Double? = null,
    val unit: String,
    val resetsAt: Instant? = null,
) {
    init {
        require(windowId.isNotBlank() && windowId.length <= 96)
        require(label.isNotBlank() && label.length <= 80)
        require(unit.isNotBlank() && unit.length <= 32)
        require(used == null || (used.isFinite() && used >= 0.0))
        require(limit == null || (limit.isFinite() && limit > 0.0))
        require(reportedPercent == null || (reportedPercent.isFinite() && reportedPercent in 0.0..100.0))
    }

    /** Null unless the provider supplied a valid used value and positive limit. */
    val usedPercent: Double?
        get() = reportedPercent ?: if (used != null && limit != null && limit > 0.0) {
            (used / limit * 100.0).takeIf(Double::isFinite)
        } else null
}

data class ProviderObservation(
    val providerId: String,
    val productId: String,
    val sourceKind: ObservationSourceKind,
    val status: ProviderObservationStatus,
    val observedAt: Instant,
    val staleAfter: Instant? = null,
    val safeErrorCode: String? = null,
    val windows: List<QuotaWindow> = emptyList(),
) {
    init {
        require(providerId.matches(Regex("^[a-z][a-z0-9-]{0,47}$")))
        require(productId.isNotBlank() && productId.length <= 80)
        require(staleAfter == null || !staleAfter.isBefore(observedAt))
        require(safeErrorCode == null || safeErrorCode.matches(Regex("^[A-Z][A-Z0-9_]{0,63}$")))
        require(windows.size <= 32)
        require(status == ProviderObservationStatus.AVAILABLE || windows.isEmpty())
    }

    fun isStale(now: Instant): Boolean = staleAfter?.let { !now.isBefore(it) } ?: false
}

enum class AgentObservedState(val wireValue: String) {
    WORKING("working"),
    WAITING("waiting"),
    COMPLETED("completed"),
    FAILED("failed"),
    UNKNOWN("unknown"),
}

enum class AgentObservationConfidence(val wireValue: String) {
    SOURCE_OBSERVED("source_observed"),
    BEST_EFFORT("best_effort"),
}

enum class AgentControl(val wireValue: String) {
    OPEN_TERMINAL("open_terminal"),
    STOP("stop"),
}

data class AgentSessionObservation(
    val sessionId: String,
    val providerId: String,
    val sourceKind: ObservationSourceKind,
    val state: AgentObservedState,
    val projectLabel: String? = null,
    val startedAt: Instant? = null,
    val updatedAt: Instant,
    val confidence: AgentObservationConfidence,
    val supportedControls: Set<AgentControl> = emptySet(),
) {
    init {
        require(sessionId.isNotBlank() && sessionId.length <= 128)
        require(providerId.matches(Regex("^[a-z][a-z0-9-]{0,47}$")))
        require(projectLabel == null || projectLabel.length <= 80)
        require(startedAt == null || !startedAt.isAfter(updatedAt))
    }
}
