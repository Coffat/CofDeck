import Foundation

/// Read-only adapter for the documented Codex App Server rate-limit method.
/// The CLI owns authentication. CofDeck neither reads nor stores its credentials.
public struct CodexAppServerAdapter: ProviderUsageAdapter {
    public static let sourceApproval: ProviderSourceApproval = {
        try! ProviderSourceApproval(
            providerID: "openai",
            productID: "codex-app-server-rate-limits",
            sourceKind: .supportedCLI,
            evidenceReference: "mt-02-preflight.md#codex-subscription"
        )
    }()

    public let descriptor: ProviderAdapterDescriptor
    private let executableURL: URL?
    private let timeout: TimeInterval

    public init(executableURL: URL? = nil, timeout: TimeInterval = 8) throws {
        self.descriptor = try ProviderAdapterDescriptor(providerID: "openai", productID: "codex-app-server-rate-limits", sourceKind: .supportedCLI)
        self.executableURL = executableURL ?? Self.findExecutable(named: "codex")
        self.timeout = min(max(timeout, 1), 30)
    }

    public func observe(at now: Date) async throws -> ProviderObservation {
        guard let executableURL else {
            return try ProviderObservation(providerID: descriptor.providerID, productID: descriptor.productID, sourceKind: descriptor.sourceKind, status: .unavailable, observedAt: now, safeErrorCode: "CLI_NOT_FOUND")
        }
        do {
            let response = try await Task.detached(priority: .utility) {
                try Self.callRateLimits(executableURL: executableURL, timeout: timeout)
            }.value
            return try CodexRateLimitDecoder.decode(response, observedAt: now)
        } catch CodexAppServerCallError.authenticationRequired {
            return try ProviderObservation(providerID: descriptor.providerID, productID: descriptor.productID, sourceKind: descriptor.sourceKind, status: .authenticationRequired, observedAt: now, safeErrorCode: "AUTH_REQUIRED")
        } catch CodexAppServerCallError.timeout {
            return try ProviderObservation(providerID: descriptor.providerID, productID: descriptor.productID, sourceKind: descriptor.sourceKind, status: .unavailable, observedAt: now, safeErrorCode: "SOURCE_TIMEOUT")
        } catch {
            return try ProviderObservation(providerID: descriptor.providerID, productID: descriptor.productID, sourceKind: descriptor.sourceKind, status: .error, observedAt: now, safeErrorCode: "SOURCE_RESPONSE_INVALID")
        }
    }

    private static func callRateLimits(executableURL: URL, timeout: TimeInterval) throws -> Data {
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
        let timedOutFlag = TimeoutFlag()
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
            if isAuthenticationError(initResponse) { throw CodexAppServerCallError.authenticationRequired }
            throw CodexRateLimitError.malformedResponse
        }
        try write(["method": "initialized", "params": [:]], to: input.fileHandleForWriting)
        try write(["method": "account/rateLimits/read", "id": 1, "params": [:]], to: input.fileHandleForWriting)
        let response = try readResponse(id: 1, from: output.fileHandleForReading, buffer: &readBuffer, deadline: deadline, timedOutFlag: timedOutFlag)
        guard let data = response.data(using: .utf8) else { throw CodexRateLimitError.malformedResponse }
        if hasRPCError(response) {
            if isAuthenticationError(response) { throw CodexAppServerCallError.authenticationRequired }
            throw CodexRateLimitError.malformedResponse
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

    private static func isAuthenticationError(_ response: String) -> Bool {
        guard let data = response.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = object["error"] else { return false }
        let description: String
        if let error = error as? [String: Any] {
            description = String(describing: error["message"] ?? error["code"] ?? "")
        } else { description = String(describing: error) }
        return description.localizedCaseInsensitiveContains("auth") || description.localizedCaseInsensitiveContains("login") || description.localizedCaseInsensitiveContains("sign in")
    }

    private static func readResponse(
        id: Int,
        from handle: FileHandle,
        buffer: inout Data,
        deadline: Date,
        timedOutFlag: TimeoutFlag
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
                throw CodexAppServerCallError.timeout
            }
            if bytesRead <= 0 {
                throw CodexRateLimitError.malformedResponse
            }
            if buffer.count + bytesRead > maxBufferBytes {
                throw CodexRateLimitError.malformedResponse
            }
            buffer.append(contentsOf: chunk[..<bytesRead])
        }
        throw CodexAppServerCallError.timeout
    }

    private static func findExecutable(named name: String) -> URL? {
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let candidates = paths.map { URL(fileURLWithPath: $0).appendingPathComponent(name) } + [
            URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"), URL(fileURLWithPath: "/usr/local/bin/\(name)"),
            URL(fileURLWithPath: "/Users/\(NSUserName())/.local/bin/\(name)")
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

private final class TimeoutFlag: @unchecked Sendable {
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

private enum CodexAppServerCallError: Error { case timeout, authenticationRequired }
