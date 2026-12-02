import Foundation

public protocol AgentSessionAdapter: Sendable {
    var providerID: String { get }
    func observeSessions(at now: Date) async throws -> [AgentSessionObservation]
}

public struct UnsupportedAgentSessionDescriptor: Sendable, Equatable {
    public let providerID: String
    public let productID: String
    public let reason: String

    public init(providerID: String, productID: String, reason: String) {
        self.providerID = providerID
        self.productID = productID
        self.reason = reason
    }
}

public enum AgentSessionSupportCatalog {
    public static let unsupportedProviders: [UnsupportedAgentSessionDescriptor] = [
        UnsupportedAgentSessionDescriptor(
            providerID: "antigravity",
            productID: "antigravity-sessions",
            reason: "No documented machine-readable agent session contract is available"
        ),
        UnsupportedAgentSessionDescriptor(
            providerID: "gemini-consumer",
            productID: "gemini-code-assist-consumer",
            reason: "Deprecated Gemini Code Assist / Gemini CLI consumer session path is unsupported"
        ),
    ]
}

/// Decodes Codex App Server `thread/list` JSON-RPC responses with strict redaction.
/// Never reads `preview` or `turns`, and reduces `cwd` to its last path component.
public enum CodexThreadListDecoder {
    public static func decode(
        _ data: Data,
        observedAt: Date = Date(),
        supportedControls: Set<AgentControl> = []
    ) throws -> [AgentSessionObservation] {
        let root = try JSONSerialization.jsonObject(with: data)
        guard let envelope = root as? [String: Any] else {
            throw AgentSessionAdapterError.malformedResponse
        }
        let result = (envelope["result"] as? [String: Any]) ?? envelope
        guard let items = result["data"] as? [Any] else {
            throw AgentSessionAdapterError.malformedResponse
        }

        var observations: [AgentSessionObservation] = []
        for raw in items {
            guard let item = raw as? [String: Any],
                  let rawID = item["id"] as? String,
                  !rawID.isEmpty else {
                continue
            }
            let sessionID = String(rawID.prefix(128))
            let projectLabel: String? = (item["cwd"] as? String).flatMap { sanitizeProjectLabel(fromPath: $0) }
            let state = parseState(item["status"])
            let updatedAt = parseTimestamp(item["updatedAt"]) ?? observedAt
            let rawStartedAt = parseTimestamp(item["createdAt"]) ?? parseTimestamp(item["startedAt"])
            let startedAt = rawStartedAt.map { min($0, updatedAt) }

            let observation = try AgentSessionObservation(
                sessionID: sessionID,
                providerID: "codex",
                sourceKind: .supportedCLI,
                state: state,
                projectLabel: projectLabel,
                startedAt: startedAt,
                updatedAt: updatedAt,
                confidence: .sourceObserved,
                supportedControls: supportedControls
            )
            observations.append(observation)
        }
        return observations
    }

    private static func sanitizeProjectLabel(fromPath path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let base = URL(fileURLWithPath: trimmed).lastPathComponent
        guard !base.isEmpty, base != "/" else { return nil }
        return String(base.prefix(80))
    }

    private static func parseState(_ raw: Any?) -> AgentObservedState {
        let rawString: String?
        if let str = raw as? String {
            rawString = str
        } else if let dict = raw as? [String: Any] {
            rawString = (dict["type"] as? String) ?? (dict["status"] as? String) ?? (dict["state"] as? String)
        } else {
            rawString = nil
        }
        switch rawString?.lowercased() {
        case "running", "active", "working", "inprogress", "in_progress":
            return .working
        case "waiting", "idle", "paused", "awaitinginput", "awaiting_input":
            return .waiting
        case "completed", "done", "succeeded":
            return .completed
        case "failed", "error", "errored":
            return .failed
        default:
            return .unknown
        }
    }

    private static func parseTimestamp(_ raw: Any?) -> Date? {
        if let num = raw as? NSNumber {
            let value = num.doubleValue
            guard value.isFinite, value > 0 else { return nil }
            let seconds = value > 10_000_000_000 ? value / 1000.0 : value
            return Date(timeIntervalSince1970: seconds)
        }
        if let str = raw as? String, !str.isEmpty {
            return SafeISO8601DateParser.shared.parse(str)
        }
        return nil
    }
}

/// Read-only Codex session adapter calling `codex app-server` `thread/list`.
public struct CodexSessionAdapter: AgentSessionAdapter {
    public let providerID: String = "codex"
    private let executableURL: URL?
    private let timeout: TimeInterval
    private let supportedControls: Set<AgentControl>

    public init(
        executableURL: URL? = nil,
        timeout: TimeInterval = 8,
        supportsOpenTerminal: Bool = false
    ) {
        self.executableURL = executableURL ?? Self.findExecutable(named: "codex")
        self.timeout = min(max(timeout, 1), 30)
        self.supportedControls = supportsOpenTerminal ? [.openTerminal] : []
    }

    public func observeSessions(at now: Date = Date()) async throws -> [AgentSessionObservation] {
        guard let executableURL else {
            throw AgentSessionAdapterError.cliUnavailable
        }
        let timeout = self.timeout
        let controls = self.supportedControls
        let data = try await Task.detached(priority: .utility) {
            try Self.callThreadList(executableURL: executableURL, timeout: timeout)
        }.value
        return try CodexThreadListDecoder.decode(data, observedAt: now, supportedControls: controls)
    }

    private static func callThreadList(executableURL: URL, timeout: TimeInterval) throws -> Data {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = ["app-server"]
        let input = Pipe(), output = Pipe(), errors = Pipe()
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        errors.fileHandleForReading.readabilityHandler = { handle in
            _ = handle.availableData
        }
        try process.run()

        let deadline = Date().addingTimeInterval(timeout)
        let timedOutFlag = SessionTimeoutFlag()
        let killer = DispatchWorkItem {
            timedOutFlag.markTimedOut()
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        defer {
            killer.cancel()
            errors.fileHandleForReading.readabilityHandler = nil
            if process.isRunning { process.terminate() }
        }

        var readBuffer = Data()
        try write(["method": "initialize", "id": 0, "params": ["clientInfo": ["name": "cofdeck", "title": "CofDeck", "version": "0.1"]]], to: input.fileHandleForWriting)
        let initResponse = try readResponse(id: 0, from: output.fileHandleForReading, buffer: &readBuffer, deadline: deadline, timedOutFlag: timedOutFlag)
        if hasRPCError(initResponse) {
            throw AgentSessionAdapterError.malformedResponse
        }
        try write(["method": "initialized", "params": [:]], to: input.fileHandleForWriting)
        try write(["method": "thread/list", "id": 1, "params": [:]], to: input.fileHandleForWriting)
        let response = try readResponse(id: 1, from: output.fileHandleForReading, buffer: &readBuffer, deadline: deadline, timedOutFlag: timedOutFlag)
        if hasRPCError(response) {
            throw AgentSessionAdapterError.malformedResponse
        }
        guard let data = response.data(using: .utf8) else {
            throw AgentSessionAdapterError.malformedResponse
        }
        return data
    }

    private static func write(_ object: [String: Any], to handle: FileHandle) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        try handle.write(contentsOf: data + Data([10]))
    }

    private static func hasRPCError(_ response: String) -> Bool {
        guard let data = response.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return true }
        return object["error"] != nil
    }

    private static func readResponse(
        id: Int,
        from handle: FileHandle,
        buffer: inout Data,
        deadline: Date,
        timedOutFlag: SessionTimeoutFlag
    ) throws -> String {
        let maxBufferBytes = 1_048_576
        let fd = handle.fileDescriptor
        var chunk = [UInt8](repeating: 0, count: 4096)

        while Date() < deadline && !timedOutFlag.isTimedOut {
            while let newlineIndex = buffer.firstIndex(of: 10) {
                let lineData = buffer[..<newlineIndex]
                buffer.removeSubrange(...newlineIndex)
                guard let line = String(data: lineData, encoding: .utf8),
                      let jsonData = line.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                    continue
                }
                if (object["id"] as? Int) == id {
                    return line
                }
            }
            let bytesRead = chunk.withUnsafeMutableBytes { rawBuf -> Int in
                guard let base = rawBuf.baseAddress else { return -1 }
                while true {
                    let n = Darwin.read(fd, base, rawBuf.count)
                    if n < 0 && errno == EINTR { continue }
                    return n
                }
            }
            if timedOutFlag.isTimedOut || Date() >= deadline {
                throw AgentSessionAdapterError.timeout
            }
            if bytesRead <= 0 {
                throw AgentSessionAdapterError.malformedResponse
            }
            if buffer.count + bytesRead > maxBufferBytes {
                throw AgentSessionAdapterError.malformedResponse
            }
            buffer.append(contentsOf: chunk[..<bytesRead])
        }
        throw AgentSessionAdapterError.timeout
    }

    private static func findExecutable(named name: String) -> URL? {
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let candidates = paths.map { URL(fileURLWithPath: $0).appendingPathComponent(name) } + [
            URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"),
            URL(fileURLWithPath: "/usr/local/bin/\(name)"),
            URL(fileURLWithPath: "/Users/\(NSUserName())/.local/bin/\(name)"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

/// Passive reader for user-configured Claude Code hook JSON status files.
/// Never ingests prompt/transcript content and reduces any path to basename only.
public struct ClaudeHookSessionAdapter: AgentSessionAdapter {
    private struct HookStatusFile: Decodable {
        let sessionId: String
        let state: String
        let cwd: String?
        let projectLabel: String?
        let startedAt: Date?
        let updatedAt: Date
    }

    public let providerID: String = "claude"
    private let directoryURL: URL
    private let staleAfterSeconds: TimeInterval

    public init(
        directoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cofdeck/agent-hooks/claude", isDirectory: true),
        staleAfterSeconds: TimeInterval = 300
    ) {
        self.directoryURL = directoryURL
        self.staleAfterSeconds = max(10, staleAfterSeconds)
    }

    public func observeSessions(at now: Date = Date()) async throws -> [AgentSessionObservation] {
        guard FileManager.default.fileExists(atPath: directoryURL.path) else {
            return []
        }
        let files = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension.lowercased() == "json" }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var results: [AgentSessionObservation] = []
        for fileURL in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let data = try? Data(contentsOf: fileURL),
                  data.count <= 32_768,
                  let record = try? decoder.decode(HookStatusFile.self, from: data),
                  !record.sessionId.isEmpty else {
                continue
            }

            let isStale = now.timeIntervalSince(record.updatedAt) >= staleAfterSeconds
            let mappedState: AgentObservedState = isStale ? .unknown : mapState(record.state)
            let label = sanitizeLabel(projectLabel: record.projectLabel, cwd: record.cwd)
            let startedAt = record.startedAt.map { min($0, record.updatedAt) }

            if let observation = try? AgentSessionObservation(
                sessionID: String(record.sessionId.prefix(128)),
                providerID: "claude",
                sourceKind: .localSupportedInterface,
                state: mappedState,
                projectLabel: label,
                startedAt: startedAt,
                updatedAt: record.updatedAt,
                confidence: .bestEffort,
                supportedControls: []
            ) {
                results.append(observation)
            }
        }
        return results
    }

    private func mapState(_ raw: String) -> AgentObservedState {
        switch raw.lowercased() {
        case "working", "running", "active": return .working
        case "waiting", "idle", "notification": return .waiting
        case "completed", "stopped", "done": return .completed
        case "failed", "error": return .failed
        default: return .unknown
        }
    }

    private func sanitizeLabel(projectLabel: String?, cwd: String?) -> String? {
        let candidate = projectLabel ?? cwd
        guard let candidate else { return nil }
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let base = URL(fileURLWithPath: trimmed).lastPathComponent
        guard !base.isEmpty, base != "/" else { return nil }
        return String(base.prefix(80))
    }
}

public enum AgentSessionAdapterError: Error, Equatable, Sendable {
    case cliUnavailable
    case timeout
    case malformedResponse
}

private final class SessionTimeoutFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var timedOut = false

    func markTimedOut() {
        lock.lock()
        timedOut = true
        lock.unlock()
    }

    var isTimedOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return timedOut
    }
}
