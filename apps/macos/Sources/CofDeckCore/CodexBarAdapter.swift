import Foundation

/// Safe, read-only `ProviderUsageAdapter` invoking `/opt/homebrew/bin/codexbar`
/// via `Process` with zero shell interpolation.
/// Never reads or retains `accountEmail` or `identity` fields.
public struct CodexBarAdapter: ProviderUsageAdapter {
    public static let supportedProviders: Set<String> = ["claude", "gemini", "antigravity"]
    public static let defaultProductID = "codexbar-usage"

    public static func sourceApproval(
        for providerID: String,
        productID: String = CodexBarAdapter.defaultProductID
    ) throws -> ProviderSourceApproval {
        try ProviderSourceApproval(
            providerID: providerID,
            productID: productID,
            sourceKind: .supportedCLI,
            evidenceReference: "codexbar-cli#usage-json"
        )
    }

    public static let codexBarSourceApproval: Set<ProviderSourceApproval> = {
        let approvals = supportedProviders.sorted().compactMap {
            try? sourceApproval(for: $0, productID: defaultProductID)
        }
        return Set(approvals)
    }()

    public let descriptor: ProviderAdapterDescriptor
    public let sourceApprovalRecord: ProviderSourceApproval
    private let providerArg: String
    private let executableURL: URL?
    private let timeout: TimeInterval

    public init(
        providerID: String,
        productID: String = CodexBarAdapter.defaultProductID,
        executableURL: URL? = nil,
        timeout: TimeInterval = 12
    ) throws {
        let normalized = providerID.lowercased()
        guard Self.supportedProviders.contains(normalized) else {
            throw ProviderRegistryError.invalidDescriptor
        }
        self.descriptor = try ProviderAdapterDescriptor(
            providerID: normalized,
            productID: productID,
            sourceKind: .supportedCLI
        )
        self.sourceApprovalRecord = try Self.sourceApproval(for: normalized, productID: productID)
        self.providerArg = normalized
        self.executableURL = executableURL ?? Self.findExecutable()
        self.timeout = min(max(timeout, 1), 30)
    }

    public func observe(at now: Date = Date()) async throws -> ProviderObservation {
        guard let executableURL,
              FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            return try ProviderObservation(
                providerID: descriptor.providerID,
                productID: descriptor.productID,
                sourceKind: descriptor.sourceKind,
                status: .unavailable,
                observedAt: now,
                safeErrorCode: "CLI_MISSING"
            )
        }

        let providerArg = self.providerArg
        let providerID = descriptor.providerID
        let productID = descriptor.productID
        let timeout = self.timeout

        do {
            let output = try await Self.invokeCodexBar(
                executableURL: executableURL,
                providerArg: providerArg,
                timeout: timeout
            )

            return try Self.decode(
                stdoutData: output.stdout,
                stderrData: output.stderr,
                exitCode: output.exitCode,
                providerID: providerID,
                productID: productID,
                observedAt: now
            )
        } catch CodexBarCallError.timeout {
            return try ProviderObservation(
                providerID: providerID,
                productID: productID,
                sourceKind: .supportedCLI,
                status: .unavailable,
                observedAt: now,
                safeErrorCode: "CLI_TIMEOUT"
            )
        } catch {
            return try ProviderObservation(
                providerID: providerID,
                productID: productID,
                sourceKind: .supportedCLI,
                status: .error,
                observedAt: now,
                safeErrorCode: "CLI_SOURCE_ERROR"
            )
        }
    }

    public static func decode(
        stdoutData: Data,
        stderrData: Data = Data(),
        exitCode: Int32 = 0,
        providerID: String,
        productID: String = CodexBarAdapter.defaultProductID,
        observedAt: Date = Date()
    ) throws -> ProviderObservation {
        if let json = try? JSONSerialization.jsonObject(with: stdoutData) {
            let items: [[String: Any]]
            if let array = json as? [[String: Any]] {
                items = array
            } else if let dict = json as? [String: Any] {
                items = [dict]
            } else {
                items = []
            }

            let targetItem = items.first {
                ($0["provider"] as? String)?.caseInsensitiveCompare(providerID) == .orderedSame
            } ?? (items.count == 1 ? items.first : nil)

            if let item = targetItem {
                if let errorObj = item["error"] {
                    let message: String
                    if let dict = errorObj as? [String: Any] {
                        message = (dict["message"] as? String) ?? ""
                    } else if let str = errorObj as? String {
                        message = str
                    } else {
                        message = ""
                    }
                    return try classifyError(
                        message: message,
                        providerID: providerID,
                        productID: productID,
                        observedAt: observedAt
                    )
                }

                if let usage = item["usage"] as? [String: Any] {
                    // Explicitly ignore accountEmail, identity, and any user-identifying metadata.
                    var windows: [QuotaWindow] = []
                    for key in ["primary", "secondary", "tertiary"] {
                        guard let rawWindow = usage[key] as? [String: Any],
                              let usedPercent = finiteNumber(rawWindow["usedPercent"]),
                              (0...100).contains(usedPercent) else {
                            continue
                        }
                        let windowMinutes = finiteNumber(rawWindow["windowMinutes"])
                        let resetsAt = parseDate(rawWindow["resetsAt"])
                        let window = try QuotaWindow(
                            windowID: "\(providerID)-\(key)",
                            label: formatWindowLabel(key: key, minutes: windowMinutes),
                            metricKind: .subscriptionAllowance,
                            reportedPercent: usedPercent,
                            unit: "percent",
                            resetsAt: resetsAt
                        )
                        windows.append(window)
                    }

                    if !windows.isEmpty {
                        return try ProviderObservation(
                            providerID: providerID,
                            productID: productID,
                            sourceKind: .supportedCLI,
                            status: .available,
                            observedAt: observedAt,
                            staleAfter: observedAt.addingTimeInterval(120),
                            windows: windows
                        )
                    }
                }
            }
        }

        let stderrText = String(data: stderrData, encoding: .utf8) ?? ""
        let stdoutText = String(data: stdoutData, encoding: .utf8) ?? ""
        let combined = [stderrText, stdoutText]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        if !combined.isEmpty || exitCode != 0 {
            return try classifyError(
                message: combined,
                providerID: providerID,
                productID: productID,
                observedAt: observedAt
            )
        }

        return try ProviderObservation(
            providerID: providerID,
            productID: productID,
            sourceKind: .supportedCLI,
            status: .error,
            observedAt: observedAt,
            safeErrorCode: "CLI_SOURCE_ERROR"
        )
    }

    public static func classifyError(
        message: String,
        providerID: String,
        productID: String = CodexBarAdapter.defaultProductID,
        observedAt: Date = Date()
    ) throws -> ProviderObservation {
        let authPatterns = [
            "not found",
            "authenticate",
            "oauth",
            "sign in",
            "unauthorized",
            "login",
        ]
        let notRunningPatterns = [
            "not detected",
            "launch",
            "not running",
        ]

        if notRunningPatterns.contains(where: { message.localizedCaseInsensitiveContains($0) }) {
            return try ProviderObservation(
                providerID: providerID,
                productID: productID,
                sourceKind: .supportedCLI,
                status: .unavailable,
                observedAt: observedAt,
                safeErrorCode: "APP_NOT_RUNNING"
            )
        }

        if authPatterns.contains(where: { message.localizedCaseInsensitiveContains($0) }) {
            return try ProviderObservation(
                providerID: providerID,
                productID: productID,
                sourceKind: .supportedCLI,
                status: .authenticationRequired,
                observedAt: observedAt,
                safeErrorCode: "CLI_AUTH_REQUIRED"
            )
        }

        return try ProviderObservation(
            providerID: providerID,
            productID: productID,
            sourceKind: .supportedCLI,
            status: .error,
            observedAt: observedAt,
            safeErrorCode: "CLI_SOURCE_ERROR"
        )
    }

    private struct ProcessOutput: Sendable {
        let exitCode: Int32
        let stdout: Data
        let stderr: Data
    }

    private static func invokeCodexBar(
        executableURL: URL,
        providerArg: String,
        timeout: TimeInterval
    ) async throws -> ProcessOutput {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = [
            "usage",
            "--provider", providerArg,
            "--format", "json",
            "--json-only",
            "--source", "auto",
        ]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe

        let stdoutBox = DataBox()
        let stderrBox = DataBox()
        let gate = ProcessCompletionGate()

        let outHandle = outPipe.fileHandleForReading
        let errHandle = errPipe.fileHandleForReading

        outHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                stdoutBox.append(chunk)
            }
        }
        errHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                stderrBox.append(chunk)
            }
        }

        let finishHandles: @Sendable () -> Void = {
            outHandle.readabilityHandler = nil
            errHandle.readabilityHandler = nil
            if let remOut = try? outHandle.readToEnd(), !remOut.isEmpty {
                stdoutBox.append(remOut)
            }
            if let remErr = try? errHandle.readToEnd(), !remErr.isEmpty {
                stderrBox.append(remErr)
            }
        }

        let timeoutNanos = UInt64(max(0.1, timeout) * 1_000_000_000)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let timeoutTask = Task {
                    try? await Task.sleep(nanoseconds: timeoutNanos)
                    if gate.tryComplete() {
                        if process.isRunning {
                            process.terminate()
                        }
                        outHandle.readabilityHandler = nil
                        errHandle.readabilityHandler = nil
                        continuation.resume(throwing: CodexBarCallError.timeout)
                    }
                }

                process.terminationHandler = { proc in
                    timeoutTask.cancel()
                    if gate.tryComplete() {
                        finishHandles()
                        let result = ProcessOutput(
                            exitCode: proc.terminationStatus,
                            stdout: stdoutBox.get(),
                            stderr: stderrBox.get()
                        )
                        continuation.resume(returning: result)
                    }
                }

                do {
                    try process.run()
                } catch {
                    timeoutTask.cancel()
                    if gate.tryComplete() {
                        outHandle.readabilityHandler = nil
                        errHandle.readabilityHandler = nil
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    private static func formatWindowLabel(key: String, minutes: Double?) -> String {
        if let minutes, minutes > 0 {
            let mins = Int(minutes.rounded())
            if mins >= 1440 && mins % 1440 == 0 {
                return "\(mins / 1440)d window"
            }
            if mins >= 60 && mins % 60 == 0 {
                return "\(mins / 60)h window"
            }
            return "\(mins)m window"
        }
        switch key {
        case "primary": return "Primary window"
        case "secondary": return "Secondary window"
        case "tertiary": return "Tertiary window"
        default: return "\(key.capitalized) window"
        }
    }

    private static func finiteNumber(_ raw: Any?) -> Double? {
        guard let num = raw as? NSNumber else { return nil }
        let value = num.doubleValue
        return value.isFinite ? value : nil
    }

    private static func parseDate(_ raw: Any?) -> Date? {
        if let num = raw as? NSNumber {
            let value = num.doubleValue
            guard value.isFinite, value > 0 else { return nil }
            let seconds = value > 10_000_000_000 ? value / 1000.0 : value
            return Date(timeIntervalSince1970: seconds)
        }
        guard let str = raw as? String, !str.isEmpty else { return nil }
        return SafeISO8601DateParser.shared.parse(str)
    }

    private static func findExecutable() -> URL? {
        let fixedCandidates = [
            URL(fileURLWithPath: "/opt/homebrew/bin/codexbar"),
            URL(fileURLWithPath: "/usr/local/bin/codexbar"),
        ]
        if let found = fixedCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) {
            return found
        }
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        for dir in paths {
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent("codexbar")
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }
}

private enum CodexBarCallError: Error {
    case timeout
}

private final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

private final class ProcessCompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    func tryComplete() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !completed else { return false }
        completed = true
        return true
    }
}

internal final class SafeISO8601DateParser: @unchecked Sendable {
    static let shared = SafeISO8601DateParser()

    private let lock = NSLock()
    private let fractional: ISO8601DateFormatter
    private let standard: ISO8601DateFormatter

    private init() {
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        self.fractional = frac

        let std = ISO8601DateFormatter()
        std.formatOptions = [.withInternetDateTime]
        self.standard = std
    }

    func parse(_ string: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        if let date = fractional.date(from: string) {
            return date
        }
        return standard.date(from: string)
    }
}
