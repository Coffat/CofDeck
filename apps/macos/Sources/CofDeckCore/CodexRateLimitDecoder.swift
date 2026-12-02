import Foundation

/// Normalizes the documented `account/rateLimits/read` response from Codex App Server.
/// This decoder accepts only the public response shape and never retains raw account data.
public enum CodexRateLimitDecoder {
    public static func decode(_ data: Data, observedAt: Date = Date()) throws -> ProviderObservation {
        let root = try JSONSerialization.jsonObject(with: data)
        guard let envelope = root as? [String: Any] else {
            throw CodexRateLimitError.malformedResponse
        }
        let result = (envelope["result"] as? [String: Any]) ?? envelope
        let rateLimits = (result["rateLimits"] as? [String: Any]) ?? [:]
        let groups = (result["rateLimitsByLimitId"] as? [String: Any]) ?? [:]
        var windows: [QuotaWindow] = []
        for (groupID, rawValue) in groups.sorted(by: { $0.key < $1.key }) {
            guard let group = rawValue as? [String: Any] else { continue }
            for key in ["primary", "secondary"] {
                guard let item = group[key] as? [String: Any],
                      let percent = number(item["usedPercent"]), (0...100).contains(percent) else { continue }
                let duration = number(item["windowDurationMins"])
                let reset = number(item["resetsAt"]).map { Date(timeIntervalSince1970: $0) }
                let safeGroup = String(String(groupID.prefix(40)).map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" })
                let window = try QuotaWindow(
                    windowID: "\(safeGroup)-\(key)",
                    label: duration.map { "\(Int($0)) minute window" } ?? "Codex \(key) window",
                    metricKind: .subscriptionAllowance,
                    reportedPercent: percent,
                    unit: "percent",
                    resetsAt: reset
                )
                windows.append(window)
            }
        }
        if windows.isEmpty {
            for key in ["primary", "secondary"] {
                guard let item = rateLimits[key] as? [String: Any],
                      let percent = number(item["usedPercent"]), (0...100).contains(percent) else { continue }
                let duration = number(item["windowDurationMins"])
                windows.append(try QuotaWindow(
                    windowID: "codex-\(key)",
                    label: duration.map { "\(Int($0)) minute window" } ?? "Codex \(key) window",
                    metricKind: .subscriptionAllowance,
                    reportedPercent: percent,
                    unit: "percent",
                    resetsAt: number(item["resetsAt"]).map(Date.init(timeIntervalSince1970:))
                ))
            }
        }
        guard !windows.isEmpty else { throw CodexRateLimitError.noRecognizedWindows }
        return try ProviderObservation(
            providerID: "openai", productID: "codex-app-server-rate-limits",
            sourceKind: .supportedCLI, status: .available, observedAt: observedAt,
            staleAfter: observedAt.addingTimeInterval(60), windows: windows
        )
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        let value = number.doubleValue
        return value.isFinite ? value : nil
    }
}

public enum CodexRateLimitError: Error, Equatable, Sendable {
    case malformedResponse
    case noRecognizedWindows
}
