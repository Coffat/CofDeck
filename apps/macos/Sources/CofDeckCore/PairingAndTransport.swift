import CryptoKit
import Foundation
import Network
import Security

/// Ephemeral one-time pairing challenge.
public struct PairingChallenge: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let challengeID: UUID
    public let pin: String
    public let nonce: String
    public let hostFingerprint: String
    public let serviceName: String
    public let endpointLocator: String?
    public let createdAt: Date
    public let expiresAt: Date

    public init(
        challengeID: UUID = UUID(),
        pin: String? = nil,
        nonce: String? = nil,
        hostFingerprint: String,
        serviceName: String = "_cofdeck._tcp",
        endpointLocator: String? = nil,
        ttlSeconds: TimeInterval = 120,
        now: Date = Date()
    ) throws {
        let clampedTTL = min(max(ttlSeconds, 10), 300)
        guard !hostFingerprint.isEmpty, hostFingerprint.utf8.count <= 128,
              !serviceName.isEmpty, serviceName.utf8.count <= 64 else {
            throw PairingError.invalidChallengeParameters
        }
        let resolvedPIN = try pin ?? Self.generateSixDigitPIN()
        guard resolvedPIN.range(of: "^[0-9]{6}$", options: .regularExpression) != nil else {
            throw PairingError.invalidPINFormat
        }
        let resolvedNonce = try nonce ?? Self.generateNonceHex128()
        guard resolvedNonce.utf8.count >= 16, resolvedNonce.utf8.count <= 128 else {
            throw PairingError.invalidChallengeParameters
        }

        self.challengeID = challengeID
        self.pin = resolvedPIN
        self.nonce = resolvedNonce
        self.hostFingerprint = hostFingerprint
        self.serviceName = serviceName
        self.endpointLocator = endpointLocator
        self.createdAt = now
        self.expiresAt = now.addingTimeInterval(clampedTTL)
    }

    public func isExpired(at now: Date) -> Bool {
        now >= expiresAt
    }

    public var description: String {
        "PairingChallenge(id=\(challengeID.uuidString), expiresAt=\(expiresAt), pin=[REDACTED])"
    }

    public var debugDescription: String { description }

    private static func generateSixDigitPIN() throws -> String {
        var value: UInt32 = 0
        let status = withUnsafeMutableBytes(of: &value) { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw PairingError.randomGenerationFailed }
        return String(format: "%06u", value % 1_000_000)
    }

    private static func generateNonceHex128() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw PairingError.randomGenerationFailed }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

public struct PairedDeviceRecord: Codable, Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let deviceID: String
    public let deviceName: String
    public let keyDigest: String
    public let approvedAt: Date
    public var lastSeenAt: Date
    public var revoked: Bool
    public let permissions: Set<String>

    public init(
        deviceID: String,
        deviceName: String,
        keyDigest: String,
        approvedAt: Date,
        lastSeenAt: Date,
        revoked: Bool = false,
        permissions: Set<String>
    ) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.keyDigest = keyDigest
        self.approvedAt = approvedAt
        self.lastSeenAt = lastSeenAt
        self.revoked = revoked
        self.permissions = permissions
    }

    public var description: String {
        "PairedDeviceRecord(deviceID=\(deviceID), deviceName=\(deviceName), keyDigest=\(keyDigest.prefix(12))..., revoked=\(revoked))"
    }

    public var debugDescription: String { description }
}

public struct PairingApprovalResult: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let record: PairedDeviceRecord
    public let sharedKey: SymmetricKey

    public init(record: PairedDeviceRecord, sharedKey: SymmetricKey) {
        self.record = record
        self.sharedKey = sharedKey
    }

    public var description: String {
        "PairingApprovalResult(record=\(record), sharedKey=[REDACTED])"
    }

    public var debugDescription: String { description }
}

public enum PairingAuthSigner {
    public static func canonicalMessage(deviceID: String, timestamp: Date, nonce: String) -> Data {
        let epoch = Int64(timestamp.timeIntervalSince1970)
        return Data("\(deviceID):\(epoch):\(nonce)".utf8)
    }

    public static func sign(deviceID: String, key: SymmetricKey, timestamp: Date, nonce: String) -> String {
        let message = canonicalMessage(deviceID: deviceID, timestamp: timestamp, nonce: nonce)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: key)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    public static func keyDigestHex(for key: SymmetricKey) -> String {
        let data = key.withUnsafeBytes { Data($0) }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

public enum PairingError: Error, Equatable, Sendable {
    case invalidChallengeParameters
    case invalidPINFormat
    case randomGenerationFailed
    case encodingFailed
    case challengeNotFound
    case challengeExpired
    case wrongPIN
    case wrongNonce
    case tooManyAttempts
    case invalidDeviceIdentity
    case unknownDevice
    case revokedDevice
    case invalidSignature
    case expiredAuthTimestamp
    case replayedNonce
}

/// Persists trusted paired devices and HMAC-SHA256 shared keys using 0600 file permissions.
/// Key material never appears in `PairedDeviceRecord`, logs, or descriptions.
public actor DeviceTrustStore {
    private struct StoredDeviceEntry: Codable {
        let record: PairedDeviceRecord
        let keyMaterialBase64: String
    }

    private struct PersistedStore: Codable {
        let version: Int
        let devices: [StoredDeviceEntry]
    }

    private struct ActiveChallengeState {
        let challenge: PairingChallenge
        var failedAttempts: Int
    }

    private let storageURL: URL?
    private let maxPINAttempts: Int
    private let authSkewSeconds: TimeInterval
    private let lastSeenPersistInterval: TimeInterval
    private let jsonEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    private var activeChallenges: [UUID: ActiveChallengeState] = [:]
    private var devices: [String: StoredDeviceEntry] = [:]
    private var lastPersistedLastSeenByDevice: [String: Date] = [:]
    private var seenNonces: [String: Date] = [:]

    public init(
        storageURL: URL? = nil,
        maxPINAttempts: Int = 5,
        authSkewSeconds: TimeInterval = 60,
        lastSeenPersistInterval: TimeInterval = 300
    ) throws {
        self.storageURL = storageURL
        self.maxPINAttempts = max(1, maxPINAttempts)
        self.authSkewSeconds = max(5, authSkewSeconds)
        self.lastSeenPersistInterval = max(0, lastSeenPersistInterval)

        if let storageURL, FileManager.default.fileExists(atPath: storageURL.path) {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let persisted = try decoder.decode(PersistedStore.self, from: data)
            for entry in persisted.devices {
                devices[entry.record.deviceID] = entry
                lastPersistedLastSeenByDevice[entry.record.deviceID] = entry.record.lastSeenAt
            }
        }
    }

    public func beginChallenge(
        hostFingerprint: String? = nil,
        serviceName: String = "_cofdeck._tcp",
        endpointLocator: String? = nil,
        ttlSeconds: TimeInterval = 120,
        now: Date = Date()
    ) throws -> PairingChallenge {
        pruneExpiredChallenges(at: now)
        let challenge = try PairingChallenge(
            hostFingerprint: hostFingerprint ?? Self.defaultHostFingerprint(),
            serviceName: serviceName,
            endpointLocator: endpointLocator,
            ttlSeconds: ttlSeconds,
            now: now
        )
        activeChallenges[challenge.challengeID] = ActiveChallengeState(challenge: challenge, failedAttempts: 0)
        return challenge
    }

    public func approvePairing(
        challengeID: UUID,
        pin: String,
        nonce: String,
        deviceID: String,
        deviceName: String,
        permissions: Set<String> = ["actions.core", "observations.read"],
        now: Date = Date()
    ) throws -> PairingApprovalResult {
        guard Self.isValidDeviceID(deviceID), Self.isValidDeviceName(deviceName) else {
            throw PairingError.invalidDeviceIdentity
        }
        guard var state = activeChallenges[challengeID] else {
            throw PairingError.challengeNotFound
        }
        guard !state.challenge.isExpired(at: now) else {
            activeChallenges.removeValue(forKey: challengeID)
            throw PairingError.challengeExpired
        }
        guard constantTimeEqual(state.challenge.nonce, nonce) else {
            throw PairingError.wrongNonce
        }
        guard constantTimeEqual(state.challenge.pin, pin) else {
            state.failedAttempts += 1
            if state.failedAttempts >= maxPINAttempts {
                activeChallenges.removeValue(forKey: challengeID)
                throw PairingError.tooManyAttempts
            }
            activeChallenges[challengeID] = state
            throw PairingError.wrongPIN
        }

        // One-time challenge consumed upon approval.
        activeChallenges.removeValue(forKey: challengeID)

        let key = SymmetricKey(size: .bits256)
        let keyDigest = PairingAuthSigner.keyDigestHex(for: key)
        let keyData = key.withUnsafeBytes { Data($0) }
        let record = PairedDeviceRecord(
            deviceID: deviceID,
            deviceName: deviceName.trimmingCharacters(in: .whitespacesAndNewlines),
            keyDigest: keyDigest,
            approvedAt: now,
            lastSeenAt: now,
            revoked: false,
            permissions: permissions
        )
        devices[deviceID] = StoredDeviceEntry(
            record: record,
            keyMaterialBase64: keyData.base64EncodedString()
        )
        try persist()
        return PairingApprovalResult(record: record, sharedKey: key)
    }

    public func authenticate(
        deviceID: String,
        signature: String,
        timestamp: Date,
        nonce: String,
        now: Date = Date()
    ) throws -> PairedDeviceRecord {
        pruneSeenNonces(at: now)
        guard !nonce.isEmpty, nonce.utf8.count <= 128 else {
            throw PairingError.invalidSignature
        }
        guard abs(now.timeIntervalSince(timestamp)) <= authSkewSeconds else {
            throw PairingError.expiredAuthTimestamp
        }
        guard let entry = devices[deviceID] else {
            throw PairingError.unknownDevice
        }
        guard !entry.record.revoked else {
            throw PairingError.revokedDevice
        }
        let replayKey = "\(deviceID):\(nonce)"
        guard seenNonces[replayKey] == nil else {
            throw PairingError.replayedNonce
        }
        guard let keyData = Data(base64Encoded: entry.keyMaterialBase64),
              let sigData = Data(hexString: signature) else {
            throw PairingError.invalidSignature
        }
        let key = SymmetricKey(data: keyData)
        let message = PairingAuthSigner.canonicalMessage(deviceID: deviceID, timestamp: timestamp, nonce: nonce)
        guard HMAC<SHA256>.isValidAuthenticationCode(sigData, authenticating: message, using: key) else {
            throw PairingError.invalidSignature
        }

        seenNonces[replayKey] = now
        var updated = entry.record
        updated.lastSeenAt = now
        devices[deviceID] = StoredDeviceEntry(record: updated, keyMaterialBase64: entry.keyMaterialBase64)
        if shouldPersistLastSeen(for: deviceID, at: now) {
            try persist()
        }
        return updated
    }

    public func authenticateToken(
        deviceID: String,
        token: String,
        now: Date = Date()
    ) throws -> PairedDeviceRecord {
        guard !token.isEmpty, token.utf8.count <= 512 else {
            throw PairingError.invalidSignature
        }
        guard let entry = devices[deviceID] else {
            throw PairingError.unknownDevice
        }
        guard !entry.record.revoked else {
            throw PairingError.revokedDevice
        }
        guard constantTimeEqual(entry.keyMaterialBase64, token) else {
            throw PairingError.invalidSignature
        }
        var updated = entry.record
        updated.lastSeenAt = now
        devices[deviceID] = StoredDeviceEntry(record: updated, keyMaterialBase64: entry.keyMaterialBase64)
        if shouldPersistLastSeen(for: deviceID, at: now) {
            try persist()
        }
        return updated
    }

    public func latestActiveChallenge(at now: Date = Date()) -> PairingChallenge? {
        pruneExpiredChallenges(at: now)
        return activeChallenges.values.map(\.challenge).sorted { $0.createdAt > $1.createdAt }.first
    }

    public func challengeID(forNonce nonce: String, at now: Date = Date()) -> UUID? {
        pruneExpiredChallenges(at: now)
        return activeChallenges.values.first(where: { constantTimeEqual($0.challenge.nonce, nonce) })?.challenge.challengeID
    }

    public func isDeviceAuthorized(_ deviceID: String) -> Bool {
        guard let entry = devices[deviceID] else { return false }
        return !entry.record.revoked
    }

    public func revoke(deviceID: String) throws {
        guard let entry = devices[deviceID] else {
            throw PairingError.unknownDevice
        }
        var updated = entry.record
        updated.revoked = true
        devices[deviceID] = StoredDeviceEntry(record: updated, keyMaterialBase64: entry.keyMaterialBase64)
        try persist()
    }

    public func revokeAll() throws {
        for (id, entry) in devices {
            var updated = entry.record
            updated.revoked = true
            devices[id] = StoredDeviceEntry(record: updated, keyMaterialBase64: entry.keyMaterialBase64)
        }
        activeChallenges.removeAll()
        try persist()
    }

    public func listDevices() -> [PairedDeviceRecord] {
        devices.values.map(\.record).sorted { $0.approvedAt < $1.approvedAt }
    }

    public func record(for deviceID: String) -> PairedDeviceRecord? {
        devices[deviceID]?.record
    }

    public static func defaultHostFingerprint() -> String {
        let host = ProcessInfo.processInfo.hostName
        let digest = SHA256.hash(data: Data("cofdeck:\(host)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func pruneExpiredChallenges(at now: Date) {
        activeChallenges = activeChallenges.filter { !$0.value.challenge.isExpired(at: now) }
    }

    private func pruneSeenNonces(at now: Date) {
        let cutoff = now.addingTimeInterval(-authSkewSeconds * 2)
        seenNonces = seenNonces.filter { $0.value > cutoff }
    }

    private func shouldPersistLastSeen(for deviceID: String, at now: Date) -> Bool {
        guard let lastPersisted = lastPersistedLastSeenByDevice[deviceID] else {
            return true
        }
        return now.timeIntervalSince(lastPersisted) >= lastSeenPersistInterval
    }

    private func persist() throws {
        guard let storageURL else { return }
        let directory = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let payload = PersistedStore(version: 1, devices: Array(devices.values))
        let data = try jsonEncoder.encode(payload)
        try data.write(to: storageURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
        for (id, entry) in devices {
            lastPersistedLastSeenByDevice[id] = entry.record.lastSeenAt
        }
    }

    private func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[i] ^ b[i]
        }
        return diff == 0
    }

    private static func isValidDeviceID(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9._-]{1,64}$", options: .regularExpression) != nil
    }

    private static func isValidDeviceName(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 64 else { return false }
        return !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }
}

private extension Data {
    init?(hexString: String) {
        let chars = Array(hexString)
        guard chars.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(chars.count / 2)
        for idx in stride(from: 0, to: chars.count, by: 2) {
            let pair = String(chars[idx...idx + 1])
            guard let byte = UInt8(pair, radix: 16) else { return nil }
            bytes.append(byte)
        }
        self.init(bytes)
    }
}

// MARK: - Rate Limiting & Gateway Protocol Routing

public actor DeviceRateLimiter {
    private let maxRequests: Int
    private let windowSeconds: TimeInterval
    private var timestampsByKey: [String: [Date]] = [:]

    public init(maxRequests: Int = 30, windowSeconds: TimeInterval = 10) {
        self.maxRequests = max(1, maxRequests)
        self.windowSeconds = max(1, windowSeconds)
    }

    public func allow(key: String, at now: Date = Date()) -> Bool {
        let cutoff = now.addingTimeInterval(-windowSeconds)
        var list = (timestampsByKey[key] ?? []).filter { $0 > cutoff }
        guard list.count < maxRequests else {
            timestampsByKey[key] = list
            return false
        }
        list.append(now)
        timestampsByKey[key] = list
        return true
    }
}

public enum GatewayFrameLimits {
    public static let maxFrameBytes: Int = 16_384
}

public struct PairingHelloPayload: Codable, Sendable, Equatable {
    public let deviceID: String
    public let deviceName: String
    public let platform: String
    public let appVersion: String
    public let pairingCode: String?
    public let nonce: String?

    private enum CodingKeys: String, CodingKey {
        case deviceID = "deviceId"
        case deviceName
        case platform
        case appVersion
        case pairingCode
        case nonce
    }

    public init(
        deviceID: String,
        deviceName: String,
        platform: String = "android",
        appVersion: String = "0.1.0",
        pairingCode: String? = nil,
        nonce: String? = nil
    ) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.platform = platform
        self.appVersion = appVersion
        self.pairingCode = pairingCode
        self.nonce = nonce
    }
}

public struct PairingChallengeWirePayload: Codable, Sendable, Equatable {
    public let challengeID: UUID
    public let serverID: String
    public let serverName: String
    public let nonce: String
    public let tlsFingerprintSha256: String
    public let expiresAt: Date

    private enum CodingKeys: String, CodingKey {
        case challengeID = "challengeId"
        case serverID = "serverId"
        case serverName
        case nonce
        case tlsFingerprintSha256
        case expiresAt
    }

    public init(
        challengeID: UUID,
        serverID: String,
        serverName: String,
        nonce: String,
        tlsFingerprintSha256: String,
        expiresAt: Date
    ) {
        self.challengeID = challengeID
        self.serverID = serverID
        self.serverName = serverName
        self.nonce = nonce
        self.tlsFingerprintSha256 = tlsFingerprintSha256
        self.expiresAt = expiresAt
    }
}

public struct PairingApprovedWirePayload: Codable, Sendable, Equatable {
    public let deviceID: String
    public let sessionID: String
    public let deviceToken: String
    public let serverID: String
    public let serverName: String
    public let tlsFingerprintSha256: String
    public let approvedAt: Date
    public let grantedScopes: [String]

    private enum CodingKeys: String, CodingKey {
        case deviceID = "deviceId"
        case sessionID = "sessionId"
        case deviceToken
        case serverID = "serverId"
        case serverName
        case tlsFingerprintSha256
        case approvedAt
        case grantedScopes
    }

    public init(
        deviceID: String,
        sessionID: String,
        deviceToken: String,
        serverID: String,
        serverName: String,
        tlsFingerprintSha256: String,
        approvedAt: Date,
        grantedScopes: [String]
    ) {
        self.deviceID = deviceID
        self.sessionID = sessionID
        self.deviceToken = deviceToken
        self.serverID = serverID
        self.serverName = serverName
        self.tlsFingerprintSha256 = tlsFingerprintSha256
        self.approvedAt = approvedAt
        self.grantedScopes = grantedScopes
    }
}

public struct CapabilitiesSnapshotPayload: Codable, Sendable, Equatable {
    public let observedAt: Date
    public let supportedActionIDs: [String]
    public let providerObservations: [ProviderObservation]
    public let agentSessions: [AgentSessionObservation]

    private enum CodingKeys: String, CodingKey {
        case observedAt
        case supportedActionIDs = "supportedActionIds"
        case providerObservations
        case agentSessions
    }

    public init(
        observedAt: Date,
        supportedActionIDs: [String],
        providerObservations: [ProviderObservation] = [],
        agentSessions: [AgentSessionObservation] = []
    ) {
        self.observedAt = observedAt
        self.supportedActionIDs = supportedActionIDs
        self.providerObservations = providerObservations
        self.agentSessions = agentSessions
    }
}

public struct HeartbeatPayload: Codable, Sendable, Equatable {
    public let observedAt: Date
    public let connectionState: ConnectionState
    public let uptimeSeconds: UInt64?

    public init(observedAt: Date, connectionState: ConnectionState = .connected, uptimeSeconds: UInt64? = nil) {
        self.observedAt = observedAt
        self.connectionState = connectionState
        self.uptimeSeconds = uptimeSeconds
    }
}

public struct AgentSessionsWirePayload: Codable, Sendable, Equatable {
    public let observedAt: Date
    public let sessions: [AgentSessionObservation]

    public init(observedAt: Date, sessions: [AgentSessionObservation]) {
        self.observedAt = observedAt
        self.sessions = sessions
    }
}

public struct GatewayErrorPayload: Codable, Sendable, Equatable {
    public let observedAt: Date
    public let code: String
    public let message: String

    public init(observedAt: Date, code: String, message: String) {
        self.observedAt = observedAt
        self.code = code
        self.message = message
    }
}

public struct GatewayAuthenticatePayload: Codable, Sendable, Equatable {
    public let deviceID: String
    public let signature: String?
    public let token: String?
    public let timestamp: Date
    public let nonce: String

    private enum CodingKeys: String, CodingKey {
        case deviceID = "deviceId"
        case signature
        case token
        case timestamp
        case nonce
    }

    public init(deviceID: String, signature: String? = nil, token: String? = nil, timestamp: Date = Date(), nonce: String = "token-auth") {
        self.deviceID = deviceID
        self.signature = signature
        self.token = token
        self.timestamp = timestamp
        self.nonce = nonce
    }
}

public struct GatewayEmptyPayload: Codable, Sendable, Equatable {
    public init() {}
}

public struct GatewayConnectionSession: Sendable {
    public let sessionID: String
    public var authenticatedDeviceID: String?

    public init(sessionID: String = UUID().uuidString, authenticatedDeviceID: String? = nil) {
        self.sessionID = sessionID
        self.authenticatedDeviceID = authenticatedDeviceID
    }
}

public struct GatewayRouteOutcome: Sendable {
    public let outboundFrames: [Data]
    public let updatedSession: GatewayConnectionSession
    public let shouldClose: Bool

    public init(outboundFrames: [Data], updatedSession: GatewayConnectionSession, shouldClose: Bool) {
        self.outboundFrames = outboundFrames
        self.updatedSession = updatedSession
        self.shouldClose = shouldClose
    }
}

/// Pure, testable router enforcing frame limits, device authentication, revocation,
/// per-device sliding-window rate limiting, monotonic sequence numbers, and no-replay snapshots.
/// Wire format aligns with `protocol/dashboard-messages.schema.json`.
public actor GatewayMessageRouter {
    private struct InboundHeader: Decodable {
        let protocolVersion: String?
        let schemaVersion: Int?
        let type: String
        let sessionId: String?
    }

    private let trustStore: DeviceTrustStore
    private let actionExecutor: ActionExecutor
    private let rateLimiter: DeviceRateLimiter
    private let serverID: String
    private let serverName: String
    private let tlsFingerprintProvider: @Sendable () -> String
    private let systemSnapshotProvider: @Sendable (Date) async -> SystemSnapshot
    private let awarenessProvider: @Sendable (Date) async -> ([ProviderObservation], [AgentSessionObservation])
    private let appsCatalogProvider: @Sendable () async -> [MacAppCatalogEntry]
    private let appIconProvider: @Sendable (String) async -> MacAppIconPayload?
    private let deckConfigProvider: @Sendable (Date) async -> DeckConfigPayload
    private let deckUpdateHandler: @Sendable ([DeckTileWire], Date) async throws -> DeckConfigPayload
    private let maxFrameBytes: Int
    private let startedAt: Date
    private var sequence: UInt64 = 0
    private let jsonDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
    private let jsonEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    public let replaysQueuedActionsOnReconnect: Bool = false

    public init(
        trustStore: DeviceTrustStore,
        actionExecutor: ActionExecutor = ActionExecutor(),
        rateLimiter: DeviceRateLimiter = DeviceRateLimiter(),
        serverID: String = DeviceTrustStore.defaultHostFingerprint(),
        serverName: String = Host.current().localizedName ?? "CofDeck Mac",
        tlsFingerprintProvider: @escaping @Sendable () -> String = { DeviceTrustStore.defaultHostFingerprint() },
        maxFrameBytes: Int = GatewayFrameLimits.maxFrameBytes,
        startedAt: Date = Date(),
        systemSnapshotProvider: (@Sendable (Date) async -> SystemSnapshot)? = nil,
        awarenessProvider: (@Sendable (Date) async -> ([ProviderObservation], [AgentSessionObservation]))? = nil,
        appsCatalogProvider: (@Sendable () async -> [MacAppCatalogEntry])? = nil,
        appIconProvider: (@Sendable (String) async -> MacAppIconPayload?)? = nil,
        deckConfigProvider: (@Sendable (Date) async -> DeckConfigPayload)? = nil,
        deckUpdateHandler: (@Sendable ([DeckTileWire], Date) async throws -> DeckConfigPayload)? = nil
    ) {
        self.trustStore = trustStore
        self.actionExecutor = actionExecutor
        self.rateLimiter = rateLimiter
        self.serverID = serverID
        self.serverName = serverName
        self.tlsFingerprintProvider = tlsFingerprintProvider
        self.maxFrameBytes = min(max(maxFrameBytes, 512), GatewayFrameLimits.maxFrameBytes)
        self.startedAt = startedAt
        self.systemSnapshotProvider = systemSnapshotProvider ?? { now in await Self.defaultSystemSnapshot(at: now) }
        self.awarenessProvider = awarenessProvider ?? { now in await Self.defaultAwareness(at: now) }
        self.appsCatalogProvider = appsCatalogProvider ?? { await Self.defaultAppsCatalog() }
        self.appIconProvider = appIconProvider ?? { bundleID in await Self.defaultAppIcon(for: bundleID) }
        self.deckConfigProvider = deckConfigProvider ?? { now in await Self.defaultDeckConfig(at: now) }
        self.deckUpdateHandler = deckUpdateHandler ?? { tiles, now in try await Self.defaultDeckUpdate(tiles: tiles, at: now) }
    }

    private static func defaultSystemSnapshot(at now: Date) async -> SystemSnapshot {
        SystemMonitor.capture(at: now)
    }

    private static func defaultAwareness(at now: Date) async -> ([ProviderObservation], [AgentSessionObservation]) {
        ([], [])
    }

    private static func defaultAppsCatalog() async -> [MacAppCatalogEntry] {
        []
    }

    private static func defaultAppIcon(for bundleID: String) async -> MacAppIconPayload? {
        nil
    }

    private static func defaultDeckConfig(at now: Date) async -> DeckConfigPayload {
        DeckConfigPayload(updatedAt: now, tiles: [])
    }

    private static func defaultDeckUpdate(tiles: [DeckTileWire], at now: Date) async throws -> DeckConfigPayload {
        DeckConfigPayload(updatedAt: now, tiles: tiles)
    }

    public func currentSequence() -> UInt64 { sequence }

    private func nextSequence() -> UInt64 {
        sequence &+= 1
        return sequence
    }

    public func handleFrame(_ data: Data, session: GatewayConnectionSession, now: Date = Date()) async -> GatewayRouteOutcome {
        var nextSession = session

        guard data.count <= maxFrameBytes else {
            let err = encodeErrorFrame(code: "FRAME_TOO_LARGE", message: "Frame exceeds maximum allowed size", sessionID: session.sessionID, now: now)
            return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
        }

        guard let header = try? jsonDecoder.decode(InboundHeader.self, from: data) else {
            let err = encodeErrorFrame(code: "MALFORMED_MESSAGE", message: "Invalid message envelope", sessionID: session.sessionID, now: now)
            return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
        }

        if let version = header.protocolVersion, version != "1.0" {
            let err = encodeErrorFrame(code: "VERSION_UNSUPPORTED", message: "Unsupported protocol version", sessionID: session.sessionID, now: now)
            return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
        }

        let rateKey = nextSession.authenticatedDeviceID ?? "unauth:\(session.sessionID)"
        guard await rateLimiter.allow(key: rateKey, at: now) else {
            let err = encodeErrorFrame(code: "RATE_LIMITED", message: "Too many requests", sessionID: session.sessionID, now: now)
            return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
        }

        if header.type == "pairing.hello" {
            guard let envelope = try? jsonDecoder.decode(MessageEnvelope<PairingHelloPayload>.self, from: data) else {
                let err = encodeErrorFrame(code: "ARGUMENT_INVALID", message: "Invalid pairing hello payload", sessionID: session.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
            }
            let hello = envelope.payload
            let fp = tlsFingerprintProvider()
            if let nonce = hello.nonce, let pin = hello.pairingCode {
                guard let challengeID = await trustStore.challengeID(forNonce: nonce, at: now) else {
                    let err = encodeErrorFrame(code: "PAIRING_CHALLENGE_NOT_FOUND", message: "No matching active pairing challenge", sessionID: session.sessionID, now: now)
                    return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
                }
                do {
                    let approval = try await trustStore.approvePairing(
                        challengeID: challengeID,
                        pin: pin,
                        nonce: nonce,
                        deviceID: hello.deviceID,
                        deviceName: hello.deviceName,
                        now: now
                    )
                    nextSession.authenticatedDeviceID = approval.record.deviceID
                    let tokenBase64 = approval.sharedKey.withUnsafeBytes { Data($0).base64EncodedString() }
                    let approvedPayload = PairingApprovedWirePayload(
                        deviceID: approval.record.deviceID,
                        sessionID: nextSession.sessionID,
                        deviceToken: tokenBase64,
                        serverID: serverID,
                        serverName: serverName,
                        tlsFingerprintSha256: fp,
                        approvedAt: now,
                        grantedScopes: approval.record.permissions.sorted()
                    )
                    let approvedFrame = encodeEnvelope(
                        type: "pairing.approved",
                        sessionID: nextSession.sessionID,
                        sequence: nextSequence(),
                        payload: approvedPayload,
                        now: now
                    )
                    return GatewayRouteOutcome(outboundFrames: [approvedFrame], updatedSession: nextSession, shouldClose: false)
                } catch {
                    let err = encodeErrorFrame(code: "PAIRING_REJECTED", message: "Pairing validation failed", sessionID: session.sessionID, now: now)
                    return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
                }
            } else {
                guard let activeChallenge = await trustStore.latestActiveChallenge(at: now) else {
                    let err = encodeErrorFrame(code: "PAIRING_NOT_ACTIVE", message: "Pairing is not currently active on Mac", sessionID: session.sessionID, now: now)
                    return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
                }
                let challengePayload = PairingChallengeWirePayload(
                    challengeID: activeChallenge.challengeID,
                    serverID: serverID,
                    serverName: serverName,
                    nonce: activeChallenge.nonce,
                    tlsFingerprintSha256: fp,
                    expiresAt: activeChallenge.expiresAt
                )
                let frame = encodeEnvelope(
                    type: "pairing.challenge",
                    sessionID: session.sessionID,
                    sequence: nextSequence(),
                    payload: challengePayload,
                    now: now
                )
                return GatewayRouteOutcome(outboundFrames: [frame], updatedSession: nextSession, shouldClose: false)
            }
        }

        if header.type == "auth.authenticate" {
            guard let envelope = try? jsonDecoder.decode(MessageEnvelope<GatewayAuthenticatePayload>.self, from: data) else {
                let err = encodeErrorFrame(type: "gateway.error", code: "ARGUMENT_INVALID", message: "Invalid authentication payload", sessionID: session.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
            }
            do {
                let record: PairedDeviceRecord
                if let token = envelope.payload.token {
                    record = try await trustStore.authenticateToken(deviceID: envelope.payload.deviceID, token: token, now: now)
                } else if let sig = envelope.payload.signature {
                    record = try await trustStore.authenticate(
                        deviceID: envelope.payload.deviceID,
                        signature: sig,
                        timestamp: envelope.payload.timestamp,
                        nonce: envelope.payload.nonce,
                        now: now
                    )
                } else {
                    throw PairingError.invalidSignature
                }
                nextSession.authenticatedDeviceID = record.deviceID
                // Explicit no-replay-on-reconnect: push fresh snapshots + deck + catalog only.
                let frames = await makeInitialSyncFrames(sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: frames, updatedSession: nextSession, shouldClose: false)
            } catch PairingError.revokedDevice {
                let err = encodeErrorFrame(type: "connection.revoked", code: "UNAUTHORIZED_DEVICE", message: "Device has been revoked", sessionID: session.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
            } catch {
                let err = encodeErrorFrame(type: "gateway.error", code: "UNAUTHORIZED_DEVICE", message: "Device authentication failed", sessionID: session.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
            }
        }

        guard let deviceID = nextSession.authenticatedDeviceID else {
            let err = encodeErrorFrame(type: "gateway.error", code: "UNAUTHORIZED_DEVICE", message: "Authentication required", sessionID: session.sessionID, now: now)
            return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
        }

        guard await trustStore.isDeviceAuthorized(deviceID) else {
            nextSession.authenticatedDeviceID = nil
            let err = encodeErrorFrame(type: "connection.revoked", code: "UNAUTHORIZED_DEVICE", message: "Device authorization revoked", sessionID: session.sessionID, now: now)
            return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: true)
        }

        switch header.type {
        case "connection.heartbeat":
            let incoming = try? jsonDecoder.decode(MessageEnvelope<HeartbeatPayload>.self, from: data)
            let hb = makeHeartbeatFrame(sessionID: nextSession.sessionID, now: now)
            if incoming?.payload.connectionState == .stale {
                let capFrame = await makeCapabilitiesSnapshotFrame(sessionID: nextSession.sessionID, now: now)
                let sysFrame = await makeSystemSnapshotFrame(sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [hb, capFrame, sysFrame], updatedSession: nextSession, shouldClose: false)
            }
            return GatewayRouteOutcome(outboundFrames: [hb], updatedSession: nextSession, shouldClose: false)

        case "snapshot.request":
            let frames = await makeInitialSyncFrames(sessionID: nextSession.sessionID, now: now)
            return GatewayRouteOutcome(outboundFrames: frames, updatedSession: nextSession, shouldClose: false)

        case "app.icon.request":
            guard let envelope = try? jsonDecoder.decode(MessageEnvelope<AppIconRequestPayload>.self, from: data) else {
                let err = encodeErrorFrame(type: "gateway.error", code: "ARGUMENT_INVALID", message: "Invalid app icon request payload", sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
            }
            let bundleID = envelope.payload.bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !bundleID.isEmpty, bundleID.utf8.count <= 255 else {
                let err = encodeErrorFrame(type: "gateway.error", code: "ARGUMENT_INVALID", message: "Invalid bundle identifier", sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
            }
            guard let iconPayload = await appIconProvider(bundleID) else {
                let err = encodeErrorFrame(type: "gateway.error", code: "TARGET_NOT_FOUND", message: "Application icon not found", sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
            }
            let frame = encodeEnvelope(
                type: "app.icon",
                sessionID: nextSession.sessionID,
                sequence: nextSequence(),
                payload: iconPayload,
                now: now
            )
            guard frame.count <= maxFrameBytes else {
                let err = encodeErrorFrame(type: "gateway.error", code: "FRAME_TOO_LARGE", message: "Encoded icon exceeds frame limit", sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
            }
            return GatewayRouteOutcome(outboundFrames: [frame], updatedSession: nextSession, shouldClose: false)

        case "deck.update":
            guard let envelope = try? jsonDecoder.decode(MessageEnvelope<DeckConfigPayload>.self, from: data) else {
                let err = encodeErrorFrame(type: "gateway.error", code: "ARGUMENT_INVALID", message: "Invalid deck update payload", sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
            }
            let incomingTiles = envelope.payload.tiles
            guard incomingTiles.count <= DeckConfigStore.maxTiles,
                  Self.areValidDeckTiles(incomingTiles) else {
                let err = encodeErrorFrame(type: "gateway.error", code: "ARGUMENT_INVALID", message: "Deck tiles failed validation", sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
            }
            do {
                let updated = try await deckUpdateHandler(incomingTiles, now)
                let frame = encodeEnvelope(
                    type: "deck.config",
                    sessionID: nextSession.sessionID,
                    sequence: nextSequence(),
                    payload: updated,
                    now: now
                )
                guard frame.count <= maxFrameBytes else {
                    let err = encodeErrorFrame(type: "gateway.error", code: "FRAME_TOO_LARGE", message: "Deck config exceeds frame limit", sessionID: nextSession.sessionID, now: now)
                    return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
                }
                return GatewayRouteOutcome(outboundFrames: [frame], updatedSession: nextSession, shouldClose: false)
            } catch {
                let err = encodeErrorFrame(type: "gateway.error", code: "ARGUMENT_INVALID", message: "Deck update rejected", sessionID: nextSession.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
            }

        case "action.request":
            guard let envelope = try? jsonDecoder.decode(MessageEnvelope<ActionRequest>.self, from: data) else {
                let err = encodeErrorFrame(code: "ARGUMENT_INVALID", message: "Invalid action request payload", sessionID: session.sessionID, now: now)
                return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
            }
            let executed = await actionExecutor.execute(envelope.payload, authorized: true, deviceID: deviceID, now: now)
            let resultWithTimestamp = ActionResult(
                requestID: executed.requestID,
                actionID: executed.actionID,
                state: executed.state,
                resultCode: executed.resultCode,
                message: executed.message,
                observedAt: now
            )
            let seq = nextSequence()
            let out = encodeEnvelope(type: "action.result", sessionID: nextSession.sessionID, sequence: seq, payload: resultWithTimestamp, now: now)
            return GatewayRouteOutcome(outboundFrames: [out], updatedSession: nextSession, shouldClose: false)

        default:
            let err = encodeErrorFrame(code: "ACTION_UNKNOWN", message: "Unsupported message type", sessionID: session.sessionID, now: now)
            return GatewayRouteOutcome(outboundFrames: [err], updatedSession: nextSession, shouldClose: false)
        }
    }

    public func makeHeartbeatFrame(sessionID: String? = nil, now: Date = Date()) -> Data {
        let seq = nextSequence()
        let uptime = UInt64(max(0, now.timeIntervalSince(startedAt)))
        return encodeEnvelope(
            type: "connection.heartbeat",
            sessionID: sessionID,
            sequence: seq,
            payload: HeartbeatPayload(observedAt: now, connectionState: .connected, uptimeSeconds: uptime),
            now: now
        )
    }

    public func makeCapabilitiesSnapshotFrame(sessionID: String? = nil, now: Date = Date()) async -> Data {
        let seq = nextSequence()
        let (providers, sessions) = await awarenessProvider(now)
        let cappedSessions = Array(sessions.sorted { $0.updatedAt > $1.updatedAt }.prefix(12))
        let payload = CapabilitiesSnapshotPayload(
            observedAt: now,
            supportedActionIDs: ["app.open", "url.open", "file.open"],
            providerObservations: providers,
            agentSessions: cappedSessions
        )
        return encodeEnvelope(type: "capabilities.snapshot", sessionID: sessionID, sequence: seq, payload: payload, now: now)
    }

    public func makeSystemSnapshotFrame(sessionID: String? = nil, now: Date = Date()) async -> Data {
        let snapshot = await systemSnapshotProvider(now)
        let seq = nextSequence()
        return encodeEnvelope(type: "system.snapshot", sessionID: sessionID, sequence: seq, payload: snapshot, now: now)
    }

    public func makeDeckConfigFrame(sessionID: String? = nil, now: Date = Date()) async -> Data {
        let seq = nextSequence()
        let config = await deckConfigProvider(now)
        return encodeEnvelope(type: "deck.config", sessionID: sessionID, sequence: seq, payload: config, now: now)
    }

    public func makeAppsCatalogFrames(sessionID: String? = nil, now: Date = Date()) async -> [Data] {
        let entries = await appsCatalogProvider()
        let wireItems = entries.map(\.wireItem)
        let chunkSize = 12
        if wireItems.isEmpty {
            let seq = nextSequence()
            let payload = AppsCatalogPayload(observedAt: now, chunkIndex: 0, totalChunks: 1, apps: [])
            return [encodeEnvelope(type: "apps.catalog", sessionID: sessionID, sequence: seq, payload: payload, now: now)]
        }
        let totalChunks = (wireItems.count + chunkSize - 1) / chunkSize
        var frames: [Data] = []
        frames.reserveCapacity(totalChunks)
        for chunkIndex in 0..<totalChunks {
            let start = chunkIndex * chunkSize
            let end = min(start + chunkSize, wireItems.count)
            let slice = Array(wireItems[start..<end])
            let seq = nextSequence()
            let payload = AppsCatalogPayload(
                observedAt: now,
                chunkIndex: chunkIndex,
                totalChunks: totalChunks,
                apps: slice
            )
            frames.append(encodeEnvelope(type: "apps.catalog", sessionID: sessionID, sequence: seq, payload: payload, now: now))
        }
        return frames
    }

    private func makeInitialSyncFrames(sessionID: String?, now: Date) async -> [Data] {
        let capFrame = await makeCapabilitiesSnapshotFrame(sessionID: sessionID, now: now)
        let sysFrame = await makeSystemSnapshotFrame(sessionID: sessionID, now: now)
        let deckFrame = await makeDeckConfigFrame(sessionID: sessionID, now: now)
        let catalogFrames = await makeAppsCatalogFrames(sessionID: sessionID, now: now)
        return [capFrame, sysFrame, deckFrame] + catalogFrames
    }

    private static func areValidDeckTiles(_ tiles: [DeckTileWire]) -> Bool {
        var seenIDs: Set<String> = []
        for tile in tiles {
            let cleanID = tile.tileID.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanLabel = tile.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanID.isEmpty, cleanID.utf8.count <= 128,
                  !cleanLabel.isEmpty, cleanLabel.utf8.count <= 80,
                  !seenIDs.contains(cleanID) else {
                return false
            }
            if let iconBundleID = tile.iconBundleID,
               (iconBundleID.isEmpty || iconBundleID.utf8.count > 255) {
                return false
            }
            let req = ActionRequest(actionID: tile.actionID, arguments: tile.arguments)
            guard ActionRegistry.core.validate(req, authorized: true) == nil else {
                return false
            }
            if tile.actionID == "url.open" {
                guard let rawURL = tile.arguments["url"],
                      ActionExecutor.validateSafeWebURL(rawURL) != nil else {
                    return false
                }
            } else if tile.actionID == "app.open" {
                guard let bundleID = tile.arguments["bundleID"],
                      ActionExecutor.isValidBundleIdentifier(bundleID) else {
                    return false
                }
            }
            seenIDs.insert(cleanID)
        }
        return true
    }

    public func makeAgentSessionsFrame(sessions: [AgentSessionObservation], sessionID: String? = nil, now: Date = Date()) -> Data {
        let seq = nextSequence()
        return encodeEnvelope(
            type: "agent.sessions",
            sessionID: sessionID,
            sequence: seq,
            payload: AgentSessionsWirePayload(observedAt: now, sessions: sessions),
            now: now
        )
    }

    private func encodeErrorFrame(type: String = "action.result", code: String, message: String, sessionID: String?, now: Date) -> Data {
        let seq = nextSequence()
        if type == "action.result" {
            let result = ActionResult(
                requestID: UUID(),
                actionID: "gateway.error",
                state: .rejected,
                resultCode: code,
                message: message,
                observedAt: now
            )
            return encodeEnvelope(type: "action.result", sessionID: sessionID, sequence: seq, payload: result, now: now)
        }
        let payload = GatewayErrorPayload(observedAt: now, code: code, message: message)
        return encodeEnvelope(type: type, sessionID: sessionID, sequence: seq, payload: payload, now: now)
    }

    private func encodeEnvelope<Payload: Codable & Sendable>(type: String, sessionID: String?, sequence: UInt64, payload: Payload, now: Date) -> Data {
        let envelope = MessageEnvelope(type: type, sentAt: now, sessionID: sessionID, sequence: sequence, payload: payload)
        return (try? jsonEncoder.encode(envelope)) ?? Data("{\"type\":\"error\"}".utf8)
    }
}

// MARK: - Local Self-Signed TLS Identity & LAN Address Discovery

public enum LocalTLSIdentityError: Error, Equatable, Sendable {
    case missingStorageLocation
    case certificateGenerationFailed
    case pkcs12ImportFailed(OSStatus)
    case missingCertificate
}

public struct LocalTLSIdentity: @unchecked Sendable {
    public let identity: SecIdentity
    public let fingerprintSha256: String

    public init(identity: SecIdentity, fingerprintSha256: String) {
        self.identity = identity
        self.fingerprintSha256 = fingerprintSha256
    }
}

/// Manages a persistent self-signed X.509 certificate + private key stored in
/// `Application Support/CofDeck/tls-identity.p12` with `0600` POSIX permissions.
public struct LocalTLSIdentityManager: Sendable {
    private static let defaultPassphrase = "cofdeck-local-tls-v1"
    private let storageURL: URL?
    private let opensslURL: URL
    private let commonName: String

    public init(
        storageURL: URL? = LocalTLSIdentityManager.defaultStorageURL(),
        opensslURL: URL = URL(fileURLWithPath: "/usr/bin/openssl"),
        commonName: String = Host.current().localizedName ?? "CofDeck Mac"
    ) {
        self.storageURL = storageURL
        self.opensslURL = opensslURL
        self.commonName = Self.sanitizeCommonName(commonName)
    }

    public static func defaultStorageURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CofDeck", isDirectory: true)
            .appendingPathComponent("tls-identity.p12", isDirectory: false)
    }

    public func loadOrCreateIdentity() throws -> LocalTLSIdentity {
        guard let storageURL else {
            throw LocalTLSIdentityError.missingStorageLocation
        }
        if FileManager.default.fileExists(atPath: storageURL.path) {
            let p12Data = try Data(contentsOf: storageURL)
            if !p12Data.isEmpty {
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
                return try Self.importIdentity(from: p12Data, passphrase: Self.defaultPassphrase)
            }
        }

        let directory = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cofdeck-tls-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: tempDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let keyURL = tempDir.appendingPathComponent("key.pem")
        let certURL = tempDir.appendingPathComponent("cert.pem")
        let tempP12URL = tempDir.appendingPathComponent("identity.p12")

        try runOpenSSL([
            "req", "-x509",
            "-newkey", "rsa:2048",
            "-nodes",
            "-days", "3650",
            "-subj", "/CN=\(commonName)",
            "-addext", "subjectAltName=DNS:cofdeck.local,DNS:localhost,IP:127.0.0.1",
            "-keyout", keyURL.path,
            "-out", certURL.path,
        ])

        try runOpenSSL([
            "pkcs12", "-export",
            "-in", certURL.path,
            "-inkey", keyURL.path,
            "-out", tempP12URL.path,
            "-passout", "pass:\(Self.defaultPassphrase)",
        ])

        let p12Data = try Data(contentsOf: tempP12URL)
        guard !p12Data.isEmpty else {
            throw LocalTLSIdentityError.certificateGenerationFailed
        }
        try p12Data.write(to: storageURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
        return try Self.importIdentity(from: p12Data, passphrase: Self.defaultPassphrase)
    }

    public static func fingerprintSha256(for identity: SecIdentity) throws -> String {
        var cert: SecCertificate?
        let status = SecIdentityCopyCertificate(identity, &cert)
        guard status == errSecSuccess, let cert else {
            throw LocalTLSIdentityError.missingCertificate
        }
        return fingerprintSha256(for: cert)
    }

    public static func fingerprintSha256(for certificate: SecCertificate) -> String {
        let derData = SecCertificateCopyData(certificate) as Data
        let digest = SHA256.hash(data: derData)
        return digest.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    private static func importIdentity(from p12Data: Data, passphrase: String) throws -> LocalTLSIdentity {
        let options: [String: Any] = [kSecImportExportPassphrase as String: passphrase]
        var rawItems: CFArray?
        let status = SecPKCS12Import(p12Data as CFData, options as CFDictionary, &rawItems)
        guard status == errSecSuccess,
              let items = rawItems as? [[String: Any]] else {
            throw LocalTLSIdentityError.pkcs12ImportFailed(status)
        }
        for item in items {
            if let rawIdentity = item[kSecImportItemIdentity as String] {
                let identity = rawIdentity as! SecIdentity
                let fingerprint = try fingerprintSha256(for: identity)
                return LocalTLSIdentity(identity: identity, fingerprintSha256: fingerprint)
            }
        }
        throw LocalTLSIdentityError.missingCertificate
    }

    private func runOpenSSL(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = opensslURL
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LocalTLSIdentityError.certificateGenerationFailed
        }
    }

    private static func sanitizeCommonName(_ raw: String) -> String {
        let filtered = raw.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) && scalar != "/" && scalar != "\\"
        }
        let cleaned = String(String.UnicodeScalarView(filtered)).trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "CofDeck Mac" : String(cleaned.prefix(64))
    }
}

public enum LANAddressResolver {
    public static func primaryIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = cursor {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp, !isLoopback, let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let res = getnameinfo(
                    addr,
                    socklen_t(addr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if res == 0 {
                    let end = hostname.firstIndex(of: 0) ?? hostname.endIndex
                    let ip = String(decoding: hostname[..<end].map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    if !ip.hasPrefix("169.254.") {
                        if name == "en0" || name == "en1" {
                            return ip
                        }
                        if fallback == nil {
                            fallback = ip
                        }
                    }
                }
            }
            cursor = interface.ifa_next
        }
        return fallback
    }
}

// MARK: - Network.framework WebSocket + Bonjour LAN Server

public enum LANTransportError: Error, Equatable, Sendable {
    case alreadyRunning
    case listenerFailed
}

/// WebSocket + Bonjour (`_cofdeck._tcp`) LAN server backed by `Network.NWListener`.
/// Bonjour advertises service locator metadata only; zero secrets are included.
public actor LANTransportServer {
    public static let defaultPort: UInt16 = 8765
    public static let defaultConnectionIdleTimeoutSeconds: TimeInterval = 90

    private struct SendableSecIdentityBox: @unchecked Sendable {
        let value: SecIdentity
    }

    private final class ConnectionBox: @unchecked Sendable {
        let id: UUID = UUID()
        let connection: NWConnection
        var session: GatewayConnectionSession
        var lastActivityAt: Date

        init(connection: NWConnection, now: Date = Date()) {
            self.connection = connection
            self.session = GatewayConnectionSession(sessionID: id.uuidString)
            self.lastActivityAt = now
        }
    }

    private let router: GatewayMessageRouter
    private let serviceName: String
    private let serviceType: String
    private let tlsIdentityBox: SendableSecIdentityBox?
    private let preferredPort: UInt16?
    private let connectionIdleTimeoutSeconds: TimeInterval
    private let queue = DispatchQueue(label: "com.cofdeck.lan-transport")
    private var listener: NWListener?
    private var activeListenerID: UUID?
    private var isStoppingIntentionally: Bool = false
    private var connections: [UUID: ConnectionBox] = [:]
    private var idleReaperTask: Task<Void, Never>?
    private var onClientCountChanged: (@Sendable (Int) -> Void)?
    private var onListenerStopped: (@Sendable (String?) -> Void)?
    private var lastReportedAuthenticatedCount: Int = 0
    public private(set) var listeningPort: UInt16?
    public private(set) var isRunning: Bool = false

    public init(
        router: GatewayMessageRouter,
        serviceName: String = Host.current().localizedName ?? "CofDeck Mac",
        serviceType: String = "_cofdeck._tcp",
        tlsIdentity: SecIdentity? = nil,
        preferredPort: UInt16? = nil,
        connectionIdleTimeoutSeconds: TimeInterval = LANTransportServer.defaultConnectionIdleTimeoutSeconds,
        onClientCountChanged: (@Sendable (Int) -> Void)? = nil,
        onListenerStopped: (@Sendable (String?) -> Void)? = nil
    ) {
        self.router = router
        self.serviceName = serviceName
        self.serviceType = serviceType
        self.tlsIdentityBox = tlsIdentity.map(SendableSecIdentityBox.init)
        self.preferredPort = preferredPort
        self.connectionIdleTimeoutSeconds = max(0.1, connectionIdleTimeoutSeconds)
        self.onClientCountChanged = onClientCountChanged
        self.onListenerStopped = onListenerStopped
    }

    deinit {
        idleReaperTask?.cancel()
    }

    public func setOnClientCountChanged(_ handler: (@Sendable (Int) -> Void)?) {
        self.onClientCountChanged = handler
    }

    public func setOnListenerStopped(_ handler: (@Sendable (String?) -> Void)?) {
        self.onListenerStopped = handler
    }

    public var activeConnectionCount: Int { connections.count }

    public var authenticatedConnectionCount: Int {
        connections.values.filter { $0.session.authenticatedDeviceID != nil }.count
    }

    public func connectedClientCount() -> Int {
        authenticatedConnectionCount
    }

    public func start(
        port: UInt16? = nil,
        fallbackToAnyIfBusy: Bool = true,
        enableBonjour: Bool = true
    ) async throws -> UInt16 {
        guard !isRunning else { throw LANTransportError.alreadyRunning }

        let targetPort = port ?? preferredPort
        do {
            return try await startListener(on: targetPort, enableBonjour: enableBonjour)
        } catch {
            if targetPort != nil && fallbackToAnyIfBusy {
                return try await startListener(on: nil, enableBonjour: enableBonjour)
            }
            throw error
        }
    }

    private func startListener(on port: UInt16?, enableBonjour: Bool) async throws -> UInt16 {
        let parameters: NWParameters
        if let tlsIdentity = tlsIdentityBox?.value {
            let tlsOptions = NWProtocolTLS.Options()
            if let secIdentity = sec_identity_create(tlsIdentity) {
                sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)
            }
            sec_protocol_options_set_min_tls_protocol_version(tlsOptions.securityProtocolOptions, .TLSv12)
            parameters = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        } else {
            parameters = .tcp
        }

        let wsOptions = NWProtocolWebSocket.Options()
        wsOptions.autoReplyPing = true
        wsOptions.maximumMessageSize = GatewayFrameLimits.maxFrameBytes
        parameters.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

        let listenerPort: NWEndpoint.Port
        if let port, let exact = NWEndpoint.Port(rawValue: port) {
            listenerPort = exact
        } else {
            listenerPort = .any
        }

        let newListener = try NWListener(using: parameters, on: listenerPort)
        if enableBonjour {
            // Locator-only Bonjour service advertisement; never embed keys or PINs.
            newListener.service = NWListener.Service(name: serviceName, type: serviceType)
        }

        let listenerID = UUID()
        self.activeListenerID = listenerID
        self.isStoppingIntentionally = false

        let readyPort: UInt16
        do {
            readyPort = try await withCheckedThrowingContinuation { continuation in
                let resumed = ReadyGate()
                newListener.stateUpdateHandler = { [weak self] state in
                    switch state {
                    case .ready:
                        if resumed.tryResume() {
                            let actualPort = newListener.port?.rawValue ?? 0
                            continuation.resume(returning: actualPort)
                        }
                    case .waiting(let err):
                        if resumed.tryResume() {
                            newListener.cancel()
                            continuation.resume(throwing: err)
                        }
                    case .failed(let err):
                        if resumed.tryResume() {
                            newListener.cancel()
                            continuation.resume(throwing: LANTransportError.listenerFailed)
                        } else {
                            newListener.cancel()
                            let reason = err.localizedDescription
                            Task { [weak self] in
                                await self?.handleListenerUnexpectedlyStopped(listenerID: listenerID, reason: reason)
                            }
                        }
                    case .cancelled:
                        if resumed.tryResume() {
                            continuation.resume(throwing: LANTransportError.listenerFailed)
                        } else {
                            Task { [weak self] in
                                await self?.handleListenerUnexpectedlyStopped(listenerID: listenerID, reason: nil)
                            }
                        }
                    default:
                        break
                    }
                }
                newListener.newConnectionHandler = { [weak self] connection in
                    Task {
                        await self?.accept(connection)
                    }
                }
                newListener.start(queue: self.queue)
            }
        } catch {
            if self.activeListenerID == listenerID {
                self.activeListenerID = nil
            }
            throw error
        }

        guard self.activeListenerID == listenerID else {
            newListener.cancel()
            throw LANTransportError.listenerFailed
        }

        self.listener = newListener
        self.listeningPort = readyPort
        self.isRunning = true
        return readyPort
    }

    private func handleListenerUnexpectedlyStopped(listenerID: UUID, reason: String?) {
        guard !isStoppingIntentionally, activeListenerID == listenerID else { return }
        activeListenerID = nil
        listener?.cancel()
        listener = nil
        listeningPort = nil
        isRunning = false
        onListenerStopped?(reason)
    }

    public func stop() {
        isStoppingIntentionally = true
        activeListenerID = nil
        idleReaperTask?.cancel()
        idleReaperTask = nil
        for box in connections.values {
            box.connection.cancel()
        }
        connections.removeAll()
        listener?.cancel()
        listener = nil
        listeningPort = nil
        isRunning = false
        notifyClientCountIfChanged()
    }

    public func disconnectRevokedDevice(_ deviceID: String) {
        let toDisconnect = connections.values.filter { $0.session.authenticatedDeviceID == deviceID }
        for box in toDisconnect {
            connections.removeValue(forKey: box.id)
            box.connection.cancel()
        }
        updateIdleReaperLifecycle()
        notifyClientCountIfChanged()
    }

    public func broadcastSystemSnapshot() async {
        guard authenticatedConnectionCount > 0 else { return }
        let frame = await router.makeSystemSnapshotFrame(now: Date())
        sendToAuthenticatedConnections(frame)
    }

    public func broadcastCapabilitiesSnapshot() async {
        guard authenticatedConnectionCount > 0 else { return }
        let frame = await router.makeCapabilitiesSnapshotFrame(now: Date())
        sendToAuthenticatedConnections(frame)
    }

    public func broadcastAgentSessions(_ sessions: [AgentSessionObservation]) async {
        guard authenticatedConnectionCount > 0 else { return }
        let frame = await router.makeAgentSessionsFrame(sessions: sessions, now: Date())
        sendToAuthenticatedConnections(frame)
    }

    public func broadcastDeckConfig() async {
        guard authenticatedConnectionCount > 0 else { return }
        let frame = await router.makeDeckConfigFrame(now: Date())
        sendToAuthenticatedConnections(frame)
    }

    public func broadcastAppsCatalog() async {
        guard authenticatedConnectionCount > 0 else { return }
        let frames = await router.makeAppsCatalogFrames(now: Date())
        for frame in frames {
            sendToAuthenticatedConnections(frame)
        }
    }

    private func sendToAuthenticatedConnections(_ frame: Data) {
        for box in connections.values where box.session.authenticatedDeviceID != nil {
            sendWebSocketFrame(frame, on: box.connection, boxID: box.id)
        }
    }

    private func accept(_ connection: NWConnection) {
        let box = ConnectionBox(connection: connection)
        connections[box.id] = box
        updateIdleReaperLifecycle()

        connection.stateUpdateHandler = { [weak self] state in
            if case .cancelled = state {
                Task { await self?.removeConnection(id: box.id) }
            } else if case .failed = state {
                Task { await self?.removeConnection(id: box.id) }
            }
        }
        connection.start(queue: queue)
        receiveNextMessage(for: box)
    }

    private func removeConnection(id: UUID) {
        guard connections.removeValue(forKey: id) != nil else { return }
        updateIdleReaperLifecycle()
        notifyClientCountIfChanged()
    }

    private func receiveNextMessage(for box: ConnectionBox) {
        box.connection.receiveMessage { [weak self] data, context, _, error in
            guard let self else { return }
            if error != nil {
                Task { await self.closeConnection(id: box.id) }
                return
            }
            if let wsMetadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata,
               wsMetadata.opcode == .close {
                Task { await self.closeConnection(id: box.id) }
                return
            }
            if let data, !data.isEmpty {
                Task {
                    await self.processIncoming(data: data, boxID: box.id)
                }
            } else {
                Task {
                    await self.scheduleNextReceive(boxID: box.id)
                }
            }
        }
    }

    private func scheduleNextReceive(boxID: UUID) {
        guard let box = connections[boxID] else { return }
        receiveNextMessage(for: box)
    }

    private func processIncoming(data: Data, boxID: UUID) async {
        guard let box = connections[boxID] else { return }
        box.lastActivityAt = Date()
        let previousDeviceID = box.session.authenticatedDeviceID
        let outcome = await router.handleFrame(data, session: box.session, now: Date())
        guard let activeBox = connections[boxID] else { return }
        activeBox.session = outcome.updatedSession
        activeBox.lastActivityAt = Date()

        if let newDeviceID = outcome.updatedSession.authenticatedDeviceID,
           newDeviceID != previousDeviceID {
            evictStaleConnections(forDeviceID: newDeviceID, keeping: boxID)
        }

        notifyClientCountIfChanged()
        for frame in outcome.outboundFrames {
            sendWebSocketFrame(frame, on: activeBox.connection, boxID: boxID)
        }
        if outcome.shouldClose {
            closeConnection(id: boxID)
        } else {
            receiveNextMessage(for: activeBox)
        }
    }

    private func evictStaleConnections(forDeviceID deviceID: String, keeping activeBoxID: UUID) {
        let staleBoxes = connections.values.filter {
            $0.id != activeBoxID && $0.session.authenticatedDeviceID == deviceID
        }
        for stale in staleBoxes {
            connections.removeValue(forKey: stale.id)
            stale.connection.cancel()
        }
        updateIdleReaperLifecycle()
    }

    private func closeConnection(id: UUID) {
        guard let box = connections.removeValue(forKey: id) else { return }
        box.connection.cancel()
        updateIdleReaperLifecycle()
        notifyClientCountIfChanged()
    }

    private func updateIdleReaperLifecycle() {
        if connections.isEmpty {
            idleReaperTask?.cancel()
            idleReaperTask = nil
            return
        }
        guard idleReaperTask == nil else { return }
        let timeout = connectionIdleTimeoutSeconds
        let checkIntervalSeconds = min(max(timeout / 3.0, 0.05), 15.0)
        let intervalNanos = UInt64(checkIntervalSeconds * 1_000_000_000)
        idleReaperTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: intervalNanos)
                if Task.isCancelled { break }
                guard let self else { break }
                await self.reapStaleConnections(now: Date())
            }
        }
    }

    private func reapStaleConnections(now: Date) {
        let cutoff = now.addingTimeInterval(-connectionIdleTimeoutSeconds)
        let staleIDs = connections.values
            .filter { $0.lastActivityAt < cutoff }
            .map(\.id)
        for id in staleIDs {
            if let box = connections.removeValue(forKey: id) {
                box.connection.cancel()
            }
        }
        if !staleIDs.isEmpty {
            updateIdleReaperLifecycle()
            notifyClientCountIfChanged()
        }
    }

    private func notifyClientCountIfChanged() {
        let current = authenticatedConnectionCount
        guard current != lastReportedAuthenticatedCount else { return }
        lastReportedAuthenticatedCount = current
        onClientCountChanged?(current)
    }

    private func sendWebSocketFrame(_ data: Data, on connection: NWConnection, boxID: UUID) {
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "cofdeck-ws", metadata: [metadata])
        connection.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { [weak self] error in
            if error != nil {
                Task { [weak self] in
                    await self?.closeConnection(id: boxID)
                }
            }
        })
    }
}

private final class ReadyGate: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func tryResume() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !resumed else { return false }
        resumed = true
        return true
    }
}
