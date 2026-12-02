import Foundation

func isValidProviderID(_ value: String) -> Bool {
    let bytes = Array(value.utf8)
    guard (1...48).contains(bytes.count), (97...122).contains(bytes[0]) else { return false }
    return bytes.dropFirst().allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
}

private func isValidSafeErrorCode(_ value: String) -> Bool {
    let bytes = Array(value.utf8)
    guard (1...64).contains(bytes.count), (65...90).contains(bytes[0]) else { return false }
    return bytes.dropFirst().allSatisfy { (65...90).contains($0) || (48...57).contains($0) || $0 == 95 }
}

public enum ObservationSourceKind: String, Codable, Sendable, Hashable {
    case officialAPI = "official_api"
    case supportedCLI = "supported_cli"
    case localSupportedInterface = "local_supported_interface"
    case manual
}

public enum ProviderObservationStatus: String, Codable, Sendable {
    case available
    case unsupported
    case deferred
    case authenticationRequired = "authentication_required"
    case unavailable
    case rateLimited = "rate_limited"
    case error
}

public enum QuotaMetricKind: String, Codable, Sendable {
    case subscriptionAllowance = "subscription_allowance"
    case apiRateLimit = "api_rate_limit"
    case apiBilling = "api_billing"
    case contextWindow = "context_window"
    case tokenUsage = "token_usage"
    case creditBalance = "credit_balance"
}

public struct QuotaWindow: Codable, Sendable, Equatable {
    public let windowID: String
    public let label: String
    public let metricKind: QuotaMetricKind
    public let used: Double?
    public let limit: Double?
    /// Percentage returned directly by an approved source (0...100).
    public let reportedPercent: Double?
    public let unit: String
    public let resetsAt: Date?

    private enum CodingKeys: String, CodingKey {
        case windowID = "windowId"
        case label, metricKind, used, limit, reportedPercent, unit, resetsAt
    }

    public init(windowID: String, label: String, metricKind: QuotaMetricKind, used: Double? = nil, limit: Double? = nil, reportedPercent: Double? = nil, unit: String, resetsAt: Date? = nil) throws {
        guard !windowID.isEmpty, windowID.utf8.count <= 96,
              !label.isEmpty, label.utf8.count <= 80,
              !unit.isEmpty, unit.utf8.count <= 32,
              used.map({ $0.isFinite && $0 >= 0 }) ?? true,
              limit.map({ $0.isFinite && $0 > 0 }) ?? true,
              reportedPercent.map({ $0.isFinite && (0...100).contains($0) }) ?? true else {
            throw AwarenessModelError.invalidQuotaWindow
        }
        self.windowID = windowID
        self.label = label
        self.metricKind = metricKind
        self.used = used
        self.limit = limit
        self.reportedPercent = reportedPercent
        self.unit = unit
        self.resetsAt = resetsAt
    }

    /// Null unless the source supplied a finite usage and a positive limit.
    public var usedPercent: Double? {
        if let reportedPercent { return reportedPercent }
        guard let used, let limit, limit > 0 else { return nil }
        let value = used / limit * 100
        return value.isFinite ? value : nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            windowID: container.decode(String.self, forKey: .windowID),
            label: container.decode(String.self, forKey: .label),
            metricKind: container.decode(QuotaMetricKind.self, forKey: .metricKind),
            used: container.decodeIfPresent(Double.self, forKey: .used),
            limit: container.decodeIfPresent(Double.self, forKey: .limit),
            reportedPercent: container.decodeIfPresent(Double.self, forKey: .reportedPercent),
            unit: container.decode(String.self, forKey: .unit),
            resetsAt: container.decodeIfPresent(Date.self, forKey: .resetsAt)
        )
    }
}

public struct ProviderObservation: Codable, Sendable, Equatable {
    public let providerID: String
    public let productID: String
    public let sourceKind: ObservationSourceKind
    public let status: ProviderObservationStatus
    public let observedAt: Date
    public let staleAfter: Date?
    public let safeErrorCode: String?
    public let windows: [QuotaWindow]

    private enum CodingKeys: String, CodingKey {
        case providerID = "providerId"
        case productID = "productId"
        case sourceKind, status, observedAt, staleAfter, safeErrorCode, windows
    }

    public init(providerID: String, productID: String, sourceKind: ObservationSourceKind, status: ProviderObservationStatus, observedAt: Date, staleAfter: Date? = nil, safeErrorCode: String? = nil, windows: [QuotaWindow] = []) throws {
        guard isValidProviderID(providerID),
              !productID.isEmpty, productID.utf8.count <= 80,
              staleAfter.map({ $0 >= observedAt }) ?? true,
              safeErrorCode.map(isValidSafeErrorCode) ?? true,
              windows.count <= 32,
              status == .available || windows.isEmpty else {
            throw AwarenessModelError.invalidProviderObservation
        }
        self.providerID = providerID
        self.productID = productID
        self.sourceKind = sourceKind
        self.status = status
        self.observedAt = observedAt
        self.staleAfter = staleAfter
        self.safeErrorCode = safeErrorCode
        self.windows = windows
    }

    public func isStale(at now: Date) -> Bool {
        guard let staleAfter else { return false }
        return now >= staleAfter
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            providerID: container.decode(String.self, forKey: .providerID),
            productID: container.decode(String.self, forKey: .productID),
            sourceKind: container.decode(ObservationSourceKind.self, forKey: .sourceKind),
            status: container.decode(ProviderObservationStatus.self, forKey: .status),
            observedAt: container.decode(Date.self, forKey: .observedAt),
            staleAfter: container.decodeIfPresent(Date.self, forKey: .staleAfter),
            safeErrorCode: container.decodeIfPresent(String.self, forKey: .safeErrorCode),
            windows: container.decode([QuotaWindow].self, forKey: .windows)
        )
    }
}

public enum AgentObservedState: String, Codable, Sendable {
    case working, waiting, completed, failed, unknown
}

public enum AgentObservationConfidence: String, Codable, Sendable {
    case sourceObserved = "source_observed"
    case bestEffort = "best_effort"
}

public enum AgentControl: String, Codable, Sendable, Hashable {
    case openTerminal = "open_terminal"
    case stop
}

public struct AgentSessionObservation: Codable, Sendable, Equatable {
    public let sessionID: String
    public let providerID: String
    public let sourceKind: ObservationSourceKind
    public let state: AgentObservedState
    public let projectLabel: String?
    public let startedAt: Date?
    public let updatedAt: Date
    public let confidence: AgentObservationConfidence
    public let supportedControls: Set<AgentControl>

    private enum CodingKeys: String, CodingKey {
        case sessionID = "sessionId"
        case providerID = "providerId"
        case sourceKind, state, projectLabel, startedAt, updatedAt, confidence, supportedControls
    }

    public init(sessionID: String, providerID: String, sourceKind: ObservationSourceKind, state: AgentObservedState, projectLabel: String? = nil, startedAt: Date? = nil, updatedAt: Date, confidence: AgentObservationConfidence, supportedControls: Set<AgentControl> = []) throws {
        guard !sessionID.isEmpty, sessionID.utf8.count <= 128,
              isValidProviderID(providerID),
              projectLabel.map({ $0.utf8.count <= 80 }) ?? true,
              startedAt.map({ $0 <= updatedAt }) ?? true else {
            throw AwarenessModelError.invalidAgentObservation
        }
        self.sessionID = sessionID
        self.providerID = providerID
        self.sourceKind = sourceKind
        self.state = state
        self.projectLabel = projectLabel
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.confidence = confidence
        self.supportedControls = supportedControls
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            sessionID: container.decode(String.self, forKey: .sessionID),
            providerID: container.decode(String.self, forKey: .providerID),
            sourceKind: container.decode(ObservationSourceKind.self, forKey: .sourceKind),
            state: container.decode(AgentObservedState.self, forKey: .state),
            projectLabel: container.decodeIfPresent(String.self, forKey: .projectLabel),
            startedAt: container.decodeIfPresent(Date.self, forKey: .startedAt),
            updatedAt: container.decode(Date.self, forKey: .updatedAt),
            confidence: container.decode(AgentObservationConfidence.self, forKey: .confidence),
            supportedControls: container.decodeIfPresent(Set<AgentControl>.self, forKey: .supportedControls) ?? []
        )
    }
}

public enum AwarenessModelError: Error, Equatable, Sendable {
    case invalidQuotaWindow
    case invalidProviderObservation
    case invalidAgentObservation
}
