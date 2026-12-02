import AppKit
import Foundation

public protocol ApplicationLaunching: Sendable {
    func applicationURL(forBundleIdentifier bundleID: String) async -> URL?
    func openApplication(at applicationURL: URL) async throws
    func openURL(_ url: URL) async -> Bool
}

public struct SystemWorkspaceApplicationLauncher: ApplicationLaunching {
    public init() {}

    public func applicationURL(forBundleIdentifier bundleID: String) async -> URL? {
        await MainActor.run {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        }
    }

    public func openApplication(at applicationURL: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: applicationURL, configuration: config)
    }

    public func openURL(_ url: URL) async -> Bool {
        await MainActor.run {
            NSWorkspace.shared.open(url)
        }
    }
}

public protocol FileBookmarkResolving: Sendable {
    func resolveBookmark(id bookmarkID: String) async -> URL?
    func openFile(at url: URL) async -> Bool
}

/// Fail-closed allowlist registry for pre-approved file bookmarks.
public actor InMemoryFileBookmarkRegistry: FileBookmarkResolving {
    private var entries: [String: URL] = [:]
    private let opener: @Sendable (URL) async -> Bool

    public init(
        entries: [String: URL] = [:],
        opener: (@Sendable (URL) async -> Bool)? = nil
    ) {
        self.entries = entries.mapValues(\.standardizedFileURL)
        self.opener = opener ?? { url in
            await MainActor.run { NSWorkspace.shared.open(url) }
        }
    }

    public func register(bookmarkID: String, fileURL: URL) throws {
        guard bookmarkID.range(of: "^[A-Za-z0-9._-]{1,128}$", options: .regularExpression) != nil,
              fileURL.isFileURL else {
            throw ActionExecutorError.invalidBookmark
        }
        entries[bookmarkID] = fileURL.standardizedFileURL
    }

    public func remove(bookmarkID: String) {
        entries.removeValue(forKey: bookmarkID)
    }

    public func resolveBookmark(id bookmarkID: String) -> URL? {
        entries[bookmarkID]
    }

    public func openFile(at url: URL) async -> Bool {
        await opener(url)
    }
}

public struct FileBookmarkEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { bookmarkID }
    public let bookmarkID: String
    public let path: String
    public let createdAt: Date

    public init(bookmarkID: String, path: String, createdAt: Date = Date()) {
        self.bookmarkID = bookmarkID
        self.path = path
        self.createdAt = createdAt
    }

    public var fileURL: URL {
        URL(fileURLWithPath: path).standardizedFileURL
    }
}

/// Persistent fail-closed allowlist registry for explicitly registered file bookmarks.
/// Stored with 0600 POSIX permissions.
public actor PersistentFileBookmarkRegistry: FileBookmarkResolving {
    private struct PersistedStore: Codable {
        let version: Int
        let bookmarks: [FileBookmarkEntry]
    }

    private let storageURL: URL?
    private let opener: @Sendable (URL) async -> Bool
    private var entries: [String: FileBookmarkEntry] = [:]

    public init(
        storageURL: URL? = nil,
        opener: (@Sendable (URL) async -> Bool)? = nil
    ) throws {
        self.storageURL = storageURL
        self.opener = opener ?? { url in
            await MainActor.run { NSWorkspace.shared.open(url) }
        }

        if let storageURL, FileManager.default.fileExists(atPath: storageURL.path) {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let persisted = try decoder.decode(PersistedStore.self, from: data)
            for item in persisted.bookmarks {
                entries[item.bookmarkID] = item
            }
        }
    }

    public func listBookmarks() -> [FileBookmarkEntry] {
        entries.values.sorted { $0.bookmarkID.localizedCaseInsensitiveCompare($1.bookmarkID) == .orderedAscending }
    }

    public func register(bookmarkID: String, fileURL: URL, now: Date = Date()) throws {
        guard bookmarkID.range(of: "^[A-Za-z0-9._-]{1,128}$", options: .regularExpression) != nil,
              fileURL.isFileURL else {
            throw ActionExecutorError.invalidBookmark
        }
        let standardized = fileURL.standardizedFileURL
        entries[bookmarkID] = FileBookmarkEntry(
            bookmarkID: bookmarkID,
            path: standardized.path,
            createdAt: now
        )
        try persist()
    }

    public func remove(bookmarkID: String) throws {
        entries.removeValue(forKey: bookmarkID)
        try persist()
    }

    public func resolveBookmark(id bookmarkID: String) -> URL? {
        entries[bookmarkID]?.fileURL
    }

    public func openFile(at url: URL) async -> Bool {
        await opener(url)
    }

    private func persist() throws {
        guard let storageURL else { return }
        let directory = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let payload = PersistedStore(version: 1, bookmarks: listBookmarks())
        let data = try encoder.encode(payload)
        try data.write(to: storageURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
    }
}

public enum ActionExecutorError: Error, Equatable, Sendable {
    case invalidBookmark
    case executionFailed
}

/// Bounded TTL ledger preventing duplicate idempotency keys from re-running.
public actor IdempotencyLedger {
    private struct Entry {
        let result: ActionResult
        let recordedAt: Date
    }

    private let maxEntries: Int
    private let ttlSeconds: TimeInterval
    private var entries: [UUID: Entry] = [:]
    private var insertionOrder: [UUID] = []

    public init(maxEntries: Int = 500, ttlSeconds: TimeInterval = 300) {
        self.maxEntries = max(1, min(maxEntries, 10_000))
        self.ttlSeconds = max(1, ttlSeconds)
    }

    public func existingResult(for key: UUID, now: Date = Date()) -> ActionResult? {
        pruneExpired(now: now)
        return entries[key]?.result
    }

    public func record(_ result: ActionResult, for key: UUID, now: Date = Date()) {
        pruneExpired(now: now)
        if entries[key] == nil {
            insertionOrder.append(key)
        }
        entries[key] = Entry(result: result, recordedAt: now)
        while insertionOrder.count > maxEntries {
            let evicted = insertionOrder.removeFirst()
            entries.removeValue(forKey: evicted)
        }
    }

    public var count: Int { entries.count }

    private func pruneExpired(now: Date) {
        let cutoff = now.addingTimeInterval(-ttlSeconds)
        let expiredKeys = entries.compactMap { key, entry in
            entry.recordedAt <= cutoff ? key : nil
        }
        for key in expiredKeys {
            entries.removeValue(forKey: key)
        }
        if !expiredKeys.isEmpty {
            let expiredSet = Set(expiredKeys)
            insertionOrder.removeAll { expiredSet.contains($0) }
        }
    }
}

/// Redacted audit record. Intentionally omits raw argument values, paths, URLs, and tokens.
public struct ActionAuditEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let requestID: UUID
    public let actionID: String
    public let state: ActionState
    public let resultCode: String
    public let timestamp: Date
    public let deviceID: String?
    public let deduplicated: Bool

    public init(
        id: UUID = UUID(),
        requestID: UUID,
        actionID: String,
        state: ActionState,
        resultCode: String,
        timestamp: Date,
        deviceID: String?,
        deduplicated: Bool
    ) {
        self.id = id
        self.requestID = requestID
        self.actionID = actionID
        self.state = state
        self.resultCode = resultCode
        self.timestamp = timestamp
        self.deviceID = deviceID
        self.deduplicated = deduplicated
    }
}

public enum ActionExecutionState: Sendable, Equatable {
    case idle
    case running(requestID: UUID)
    case completed(ActionState)
}

/// Safe, shell-free executor for `ActionRegistry.core` actions.
public actor ActionExecutor {
    private let registry: ActionRegistry
    private let launcher: any ApplicationLaunching
    private let bookmarkResolver: any FileBookmarkResolving
    private let idempotencyLedger: IdempotencyLedger
    private let defaultTimeoutSeconds: TimeInterval
    private let maxAuditEntries: Int
    private var auditLog: [ActionAuditEntry] = []
    private var inFlightTasks: [UUID: Task<ActionResult, Never>] = [:]
    private var executionStates: [UUID: ActionExecutionState] = [:]

    public init(
        registry: ActionRegistry = .core,
        launcher: any ApplicationLaunching = SystemWorkspaceApplicationLauncher(),
        bookmarkResolver: any FileBookmarkResolving = InMemoryFileBookmarkRegistry(),
        idempotencyLedger: IdempotencyLedger = IdempotencyLedger(),
        defaultTimeoutSeconds: TimeInterval = 10,
        maxAuditEntries: Int = 200
    ) {
        self.registry = registry
        self.launcher = launcher
        self.bookmarkResolver = bookmarkResolver
        self.idempotencyLedger = idempotencyLedger
        self.defaultTimeoutSeconds = max(0.05, min(defaultTimeoutSeconds, 60))
        self.maxAuditEntries = max(1, min(maxAuditEntries, 2_000))
    }

    public func execute(
        _ request: ActionRequest,
        authorized: Bool,
        deviceID: String? = nil,
        timeoutSeconds: TimeInterval? = nil,
        now: Date = Date()
    ) async -> ActionResult {
        if let failure = registry.validate(request, authorized: authorized) {
            let result: ActionResult
            switch failure {
            case .unauthorizedDevice:
                result = ActionResult(requestID: request.requestID, actionID: request.actionID, state: .rejected, resultCode: "UNAUTHORIZED_DEVICE", message: "Device is not authorized")
            case .unknownAction:
                result = ActionResult(requestID: request.requestID, actionID: request.actionID, state: .rejected, resultCode: "ACTION_UNKNOWN", message: "Action is not registered")
            case .invalidArguments:
                result = ActionResult(requestID: request.requestID, actionID: request.actionID, state: .rejected, resultCode: "ARGUMENT_INVALID", message: "Action arguments are invalid")
            }
            recordAudit(result, deviceID: deviceID, deduplicated: false, at: now)
            executionStates[request.requestID] = .completed(.rejected)
            return result
        }

        if let existing = await idempotencyLedger.existingResult(for: request.idempotencyKey, now: now) {
            recordAudit(existing, deviceID: deviceID, deduplicated: true, at: now)
            executionStates[request.requestID] = .completed(existing.state)
            return existing
        }

        let effectiveTimeout = max(0.05, min(timeoutSeconds ?? defaultTimeoutSeconds, 60))
        executionStates[request.requestID] = .running(requestID: request.requestID)

        let task = Task<ActionResult, Never> {
            await self.runActionWithTimeout(request: request, timeoutSeconds: effectiveTimeout)
        }
        inFlightTasks[request.requestID] = task
        let result = await task.value
        inFlightTasks.removeValue(forKey: request.requestID)
        executionStates[request.requestID] = .completed(result.state)

        await idempotencyLedger.record(result, for: request.idempotencyKey, now: now)
        recordAudit(result, deviceID: deviceID, deduplicated: false, at: now)
        return result
    }

    public func cancel(requestID: UUID) {
        inFlightTasks[requestID]?.cancel()
    }

    public func state(for requestID: UUID) -> ActionExecutionState {
        executionStates[requestID] ?? .idle
    }

    public func recentAuditEntries(limit: Int = 50) -> [ActionAuditEntry] {
        Array(auditLog.suffix(max(0, min(limit, maxAuditEntries))))
    }

    private func runActionWithTimeout(request: ActionRequest, timeoutSeconds: TimeInterval) async -> ActionResult {
        let launcher = self.launcher
        let bookmarkResolver = self.bookmarkResolver

        return await withTaskGroup(of: ActionResult.self) { group in
            group.addTask {
                await Self.performValidatedAction(request: request, launcher: launcher, bookmarkResolver: bookmarkResolver)
            }
            group.addTask {
                let nanos = UInt64(timeoutSeconds * 1_000_000_000)
                do {
                    try await Task.sleep(nanoseconds: nanos)
                    return ActionResult(
                        requestID: request.requestID,
                        actionID: request.actionID,
                        state: .timedOut,
                        resultCode: "TIMEOUT",
                        message: "Action timed out"
                    )
                } catch {
                    return ActionResult(
                        requestID: request.requestID,
                        actionID: request.actionID,
                        state: .cancelled,
                        resultCode: "CANCELLED",
                        message: "Action cancelled"
                    )
                }
            }
            let first = await group.next() ?? ActionResult(
                requestID: request.requestID,
                actionID: request.actionID,
                state: .failed,
                resultCode: "EXECUTION_FAILED",
                message: "Action failed"
            )
            group.cancelAll()
            return first
        }
    }

    private static func performValidatedAction(
        request: ActionRequest,
        launcher: any ApplicationLaunching,
        bookmarkResolver: any FileBookmarkResolving
    ) async -> ActionResult {
        if Task.isCancelled {
            return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .cancelled, resultCode: "CANCELLED", message: "Action cancelled")
        }

        switch request.actionID {
        case "app.open":
            guard let bundleID = request.arguments["bundleID"],
                  isValidBundleIdentifier(bundleID) else {
                return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .rejected, resultCode: "ARGUMENT_INVALID", message: "Invalid bundle identifier")
            }
            guard let appURL = await launcher.applicationURL(forBundleIdentifier: bundleID) else {
                return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .failed, resultCode: "TARGET_NOT_FOUND", message: "Application not found")
            }
            do {
                try await launcher.openApplication(at: appURL)
                return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .succeeded, resultCode: "OK", message: "Application opened")
            } catch is CancellationError {
                return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .cancelled, resultCode: "CANCELLED", message: "Action cancelled")
            } catch {
                return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .failed, resultCode: "EXECUTION_FAILED", message: "Failed to open application")
            }

        case "url.open":
            guard let rawURL = request.arguments["url"],
                  let url = validateSafeWebURL(rawURL) else {
                return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .rejected, resultCode: "ARGUMENT_INVALID", message: "Only http and https URLs are allowed")
            }
            let opened = await launcher.openURL(url)
            return opened
                ? ActionResult(requestID: request.requestID, actionID: request.actionID, state: .succeeded, resultCode: "OK", message: "URL opened")
                : ActionResult(requestID: request.requestID, actionID: request.actionID, state: .failed, resultCode: "EXECUTION_FAILED", message: "Failed to open URL")

        case "file.open":
            guard let bookmarkID = request.arguments["bookmarkID"],
                  bookmarkID.range(of: "^[A-Za-z0-9._-]{1,128}$", options: .regularExpression) != nil else {
                return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .rejected, resultCode: "ARGUMENT_INVALID", message: "Invalid file bookmark identifier")
            }
            guard let resolvedURL = await bookmarkResolver.resolveBookmark(id: bookmarkID) else {
                return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .failed, resultCode: "TARGET_NOT_FOUND", message: "File bookmark is not registered")
            }
            let opened = await bookmarkResolver.openFile(at: resolvedURL)
            return opened
                ? ActionResult(requestID: request.requestID, actionID: request.actionID, state: .succeeded, resultCode: "OK", message: "File opened")
                : ActionResult(requestID: request.requestID, actionID: request.actionID, state: .failed, resultCode: "EXECUTION_FAILED", message: "Failed to open file")

        default:
            return ActionResult(requestID: request.requestID, actionID: request.actionID, state: .rejected, resultCode: "ACTION_UNKNOWN", message: "Action is not registered")
        }
    }

    public static func isValidBundleIdentifier(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+$", options: .regularExpression) != nil
    }

    public static func validateSafeWebURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private func recordAudit(_ result: ActionResult, deviceID: String?, deduplicated: Bool, at now: Date) {
        auditLog.append(ActionAuditEntry(
            requestID: result.requestID,
            actionID: result.actionID,
            state: result.state,
            resultCode: result.resultCode,
            timestamp: now,
            deviceID: deviceID,
            deduplicated: deduplicated
        ))
        if auditLog.count > maxAuditEntries {
            auditLog.removeFirst(auditLog.count - maxAuditEntries)
        }
    }
}
