import CryptoKit
import Foundation
import Network
import Security
@testable import CofDeckCore

struct TestFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

func expect(_ condition: Bool, _ message: String, file: String = #fileID, line: Int = #line) throws {
    if !condition {
        throw TestFailure(message: "[\(file):\(line)] \(message)")
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", file: String = #fileID, line: Int = #line) throws {
    if actual != expected {
        throw TestFailure(message: "[\(file):\(line)] Expected \(expected), got \(actual). \(message)")
    }
}

func expectThrows(_ message: String = "Expected error", file: String = #fileID, line: Int = #line, _ body: () throws -> Void) throws {
    do {
        try body()
        throw TestFailure(message: "[\(file):\(line)] \(message)")
    } catch is TestFailure {
        throw TestFailure(message: "[\(file):\(line)] \(message)")
    } catch {
        // Expected throw
    }
}

@MainActor
func expectThrowsAsync(_ message: String = "Expected async error", file: String = #fileID, line: Int = #line, _ body: () async throws -> Void) async throws {
    do {
        try await body()
        throw TestFailure(message: "[\(file):\(line)] \(message)")
    } catch is TestFailure {
        throw TestFailure(message: "[\(file):\(line)] \(message)")
    } catch {
        // Expected throw
    }
}

// MARK: - Test Mocks

private actor MockLauncher: ApplicationLaunching {
    var installedApps: [String: URL] = [
        "com.apple.finder": URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
    ]
    var openedApps: [URL] = []
    var openedURLs: [URL] = []
    var artificialDelayNanos: UInt64 = 0

    func setDelay(nanoseconds: UInt64) {
        artificialDelayNanos = nanoseconds
    }

    func applicationURL(forBundleIdentifier bundleID: String) async -> URL? {
        installedApps[bundleID]
    }

    func openApplication(at applicationURL: URL) async throws {
        if artificialDelayNanos > 0 {
            try await Task.sleep(nanoseconds: artificialDelayNanos)
        }
        openedApps.append(applicationURL)
    }

    func openURL(_ url: URL) async -> Bool {
        if artificialDelayNanos > 0 {
            try? await Task.sleep(nanoseconds: artificialDelayNanos)
        }
        openedURLs.append(url)
        return true
    }
}

private struct StubMismatchProviderAdapter: ProviderUsageAdapter {
    let descriptor: ProviderAdapterDescriptor
    let reportedProviderID: String

    init(providerID: String, reportedProviderID: String) throws {
        self.descriptor = try ProviderAdapterDescriptor(providerID: providerID, productID: "codex-api", sourceKind: .officialAPI)
        self.reportedProviderID = reportedProviderID
    }

    func observe(at now: Date) async throws -> ProviderObservation {
        try ProviderObservation(
            providerID: reportedProviderID,
            productID: "codex-api",
            sourceKind: .officialAPI,
            status: .available,
            observedAt: now
        )
    }
}

// MARK: - Helpers

func makeTempDir(name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("cofdeck-selftest-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

func makeExecutableScript(in dir: URL, name: String, scriptBody: String) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try Data(scriptBody.utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

func posixPermissions(of url: URL) throws -> Int? {
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    return attrs[.posixPermissions] as? Int
}

private final class SelfTestOnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func tryEnter() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return false }
        done = true
        return true
    }
}

private final class ClientCountRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int] = []

    func record(_ count: Int) {
        lock.lock()
        values.append(count)
        lock.unlock()
    }

    func snapshot() -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

private func connectTLSWebSocket(
    port: UInt16,
    expectedFingerprint: String
) async throws -> NWConnection {
    let tlsOptions = NWProtocolTLS.Options()
    let verifyQueue = DispatchQueue(label: "com.cofdeck.selftest.tlsverify")
    sec_protocol_options_set_verify_block(tlsOptions.securityProtocolOptions, { _, trust, complete in
        let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
        let chain = (SecTrustCopyCertificateChain(secTrust) as? [SecCertificate]) ?? []
        guard let leaf = chain.first else {
            complete(false)
            return
        }
        let actual = LocalTLSIdentityManager.fingerprintSha256(for: leaf)
        complete(actual == expectedFingerprint)
    }, verifyQueue)

    let parameters = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
    let wsOptions = NWProtocolWebSocket.Options()
    wsOptions.maximumMessageSize = GatewayFrameLimits.maxFrameBytes
    parameters.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

    let endpoint = NWEndpoint.url(URL(string: "wss://127.0.0.1:\(port)/ws")!)
    let connection = NWConnection(to: endpoint, using: parameters)

    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        let gate = SelfTestOnceGate()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if gate.tryEnter() { continuation.resume() }
            case .waiting(let err):
                if gate.tryEnter() { continuation.resume(throwing: err) }
            case .failed(let err):
                if gate.tryEnter() { continuation.resume(throwing: err) }
            case .cancelled:
                if gate.tryEnter() { continuation.resume(throwing: TestFailure(message: "TLS client cancelled")) }
            default:
                break
            }
        }
        connection.start(queue: DispatchQueue(label: "com.cofdeck.selftest.tlsclient"))
    }
    return connection
}

private func sendWSFrame(_ data: Data, on connection: NWConnection) async throws {
    let meta = NWProtocolWebSocket.Metadata(opcode: .text)
    let ctx = NWConnection.ContentContext(identifier: "selftest-ws", metadata: [meta])
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        connection.send(content: data, contentContext: ctx, isComplete: true, completion: .contentProcessed { err in
            if let err { continuation.resume(throwing: err) }
            else { continuation.resume() }
        })
    }
}

private func receiveWSFrame(on connection: NWConnection) async throws -> Data {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
        connection.receiveMessage { data, _, _, err in
            if let err {
                continuation.resume(throwing: err)
            } else if let data {
                continuation.resume(returning: data)
            } else {
                continuation.resume(throwing: TestFailure(message: "Empty WebSocket message"))
            }
        }
    }
}

// MARK: - Test Runner

@main
struct CofDeckSelfTestRunner {
    static func main() async {
        setbuf(stdout, nil)
        signal(SIGPIPE, SIG_IGN)
        var passed = 0
        var failed = 0

        func run(_ name: String, _ block: () async throws -> Void) async {
            do {
                try await block()
                passed += 1
                print("PASS: \(name)")
            } catch {
                failed += 1
                print("FAIL: \(name) -> \(error)")
            }
        }

        // --- Existing tests ---
        await run("ActionRegistry: core validation boundaries") {
            let unknown = ActionRequest(actionID: "shell.execute", arguments: ["command": "open -a Finder"])
            try expectEqual(ActionRegistry.core.validate(unknown, authorized: true), .unknownAction)

            let openFinder = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])
            try expectEqual(ActionRegistry.core.validate(openFinder, authorized: false), .unauthorizedDevice)
            try expect(ActionRegistry.core.validate(openFinder, authorized: true) == nil, "Valid app.open should pass")

            let openTerminalSession = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.Terminal", "sessionId": "thr_abc"])
            try expect(ActionRegistry.core.validate(openTerminalSession, authorized: true) == nil, "app.open should allow optional sessionId")

            let extraArg = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder", "shell": "; rm -rf ~"])
            try expectEqual(ActionRegistry.core.validate(extraArg, authorized: true), .invalidArguments)

            let ctrlChar = ActionRequest(actionID: "url.open", arguments: ["url": "https://example.com\nmalicious"])
            try expectEqual(ActionRegistry.core.validate(ctrlChar, authorized: true), .invalidArguments)
        }

        await run("ProtocolModels: envelope field names & ISO8601") {
            let request = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])
            let envelope = MessageEnvelope(type: "action.request", payload: request)
            let data = try ProtocolCodec.encode(envelope)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            try expect(obj?["messageId"] != nil, "messageId missing")
            try expect(obj?["messageID"] == nil, "messageID should not exist")
            try expect((obj?["sentAt"] as? String)?.contains("T") == true, "sentAt should be ISO8601")
            let decoded = try ProtocolCodec.decode(MessageEnvelope<ActionRequest>.self, from: data)
            try expectEqual(decoded.payload.actionID, "app.open")
            try expectEqual(decoded.messageID, envelope.messageID)
        }

        await run("AwarenessModels: validation & freshness") {
            let missingUsage = try QuotaWindow(windowID: "week", label: "Weekly", metricKind: .subscriptionAllowance, limit: 100, unit: "requests")
            let valid = try QuotaWindow(windowID: "week", label: "Weekly", metricKind: .subscriptionAllowance, used: 40, limit: 100, unit: "requests")
            try expect(missingUsage.usedPercent == nil, "Missing usage should yield nil percent")
            try expectEqual(valid.usedPercent, 40)

            try expectThrows("Negative usage must throw") {
                _ = try QuotaWindow(windowID: "week", label: "Weekly", metricKind: .subscriptionAllowance, used: -1, limit: 100, unit: "requests")
            }

            let reported = try QuotaWindow(windowID: "primary", label: "Five hour", metricKind: .subscriptionAllowance, reportedPercent: 62, unit: "percent")
            try expect(reported.used == nil && reported.limit == nil, "Reported percent must not invent used/limit")
            try expectEqual(reported.usedPercent, 62)

            try expectThrows("Failed provider observation cannot carry windows") {
                _ = try ProviderObservation(providerID: "claude", productID: "claude-code-plan", sourceKind: .supportedCLI, status: .authenticationRequired, observedAt: Date(), windows: [valid])
            }

            let seen = Date(timeIntervalSince1970: 1_795_862_400)
            let staleObs = try ProviderObservation(providerID: "openai", productID: "codex-app-server-rate-limits", sourceKind: .supportedCLI, status: .available, observedAt: seen, staleAfter: seen.addingTimeInterval(30))
            try expect(!staleObs.isStale(at: seen.addingTimeInterval(29)), "Not stale before staleAfter")
            try expect(staleObs.isStale(at: seen.addingTimeInterval(30)), "Stale at staleAfter")
        }

        await run("CodexRateLimitDecoder: normalizes response & rejects malformed") {
            let payload = #"{"result":{"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":35,"windowDurationMins":300,"resetsAt":1795862400},"secondary":{"usedPercent":81,"windowDurationMins":10080}}}}}"#.data(using: .utf8)!
            let obs = try CodexRateLimitDecoder.decode(payload, observedAt: Date(timeIntervalSince1970: 1_795_000_000))
            try expectEqual(obs.providerID, "openai")
            try expectEqual(obs.windows.count, 2)
            try expectEqual(obs.windows.first?.windowID, "codex-primary")
            try expectEqual(obs.windows.last?.windowID, "codex-secondary")
            try expectEqual(obs.windows.first?.usedPercent, 35)
            try expectThrows("Empty result must fail") {
                _ = try CodexRateLimitDecoder.decode(#"{"result":{}}"#.data(using: .utf8)!)
            }
        }

        await run("ProviderAdapterRegistry: enforces source approval & identity match") {
            let mismatch = try StubMismatchProviderAdapter(providerID: "codex", reportedProviderID: "claude")
            try expectThrows("Unapproved adapter must fail") {
                _ = try ProviderAdapterRegistry(adapters: [mismatch], approvals: [])
            }
            let approval = try ProviderSourceApproval(providerID: "codex", productID: "codex-api", sourceKind: .officialAPI, evidenceReference: "https://platform.openai.com/docs")
            let reg = try ProviderAdapterRegistry(adapters: [mismatch], approvals: [approval])
            try expectEqual(reg.registeredProviderCount, 1)
            try await expectThrowsAsync("Identity mismatch must throw") {
                _ = try await reg.observe(providerID: "codex", productID: "codex-api")
            }
        }

        // --- MT-01 Tests ---
        await run("MT01-04: PairingChallenge, DeviceTrustStore 0600, HMAC auth, replay & revocation") {
            let dir = try makeTempDir(name: "trust")
            defer { try? FileManager.default.removeItem(at: dir) }
            let storeURL = dir.appendingPathComponent("trusted-devices.json")

            let store = try DeviceTrustStore(storageURL: storeURL, maxPINAttempts: 3)
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let challenge = try await store.beginChallenge(endpointLocator: "port:8443", ttlSeconds: 120, now: now)

            try expectEqual(challenge.pin.count, 6)
            try expect(challenge.pin.allSatisfy(\.isNumber), "PIN must be 6 digits")
            try expectEqual(challenge.nonce.count, 32)
            try expect(challenge.description.contains("[REDACTED]"), "Challenge description must redact PIN")
            try expect(!challenge.isExpired(at: now.addingTimeInterval(119)), "Valid before TTL")
            try expect(challenge.isExpired(at: now.addingTimeInterval(120)), "Expired at TTL")

            // Wrong PIN fails
            try await expectThrowsAsync("Wrong PIN must fail") {
                _ = try await store.approvePairing(challengeID: challenge.challengeID, pin: "999999", nonce: challenge.nonce, deviceID: "phone-1", deviceName: "realme 7", now: now.addingTimeInterval(5))
            }

            // Expired challenge fails
            let expiredChallenge = try await store.beginChallenge(ttlSeconds: 10, now: now)
            try await expectThrowsAsync("Expired challenge must fail") {
                _ = try await store.approvePairing(challengeID: expiredChallenge.challengeID, pin: expiredChallenge.pin, nonce: expiredChallenge.nonce, deviceID: "phone-1", deviceName: "realme 7", now: now.addingTimeInterval(11))
            }

            // Valid pairing succeeds
            let approval = try await store.approvePairing(challengeID: challenge.challengeID, pin: challenge.pin, nonce: challenge.nonce, deviceID: "phone-1", deviceName: "realme 7", now: now.addingTimeInterval(6))
            try expectEqual(approval.record.deviceID, "phone-1")
            try expect(!approval.record.revoked, "Newly paired device must not be revoked")
            try expectEqual(try posixPermissions(of: storeURL), 0o600, "Trust store file must have 0600 permissions")

            // Key material must never appear in record description or persisted raw description
            let keyHex = approval.sharedKey.withUnsafeBytes { Data($0).map { String(format: "%02x", $0) }.joined() }
            try expect(!approval.record.description.contains(keyHex), "Record description must not leak key")
            try expect(approval.description.contains("[REDACTED]"), "Approval description must redact key")

            // Authenticate with valid HMAC
            let authTime = now.addingTimeInterval(10)
            let sig = PairingAuthSigner.sign(deviceID: "phone-1", key: approval.sharedKey, timestamp: authTime, nonce: "nonce-abc-1")
            let authed = try await store.authenticate(deviceID: "phone-1", signature: sig, timestamp: authTime, nonce: "nonce-abc-1", now: authTime)
            try expectEqual(authed.deviceID, "phone-1")

            // Replay same nonce must fail
            try await expectThrowsAsync("Replayed nonce must fail closed") {
                _ = try await store.authenticate(deviceID: "phone-1", signature: sig, timestamp: authTime, nonce: "nonce-abc-1", now: authTime.addingTimeInterval(1))
            }

            // Expired timestamp must fail
            let oldTime = authTime.addingTimeInterval(-120)
            let oldSig = PairingAuthSigner.sign(deviceID: "phone-1", key: approval.sharedKey, timestamp: oldTime, nonce: "nonce-old")
            try await expectThrowsAsync("Expired timestamp must fail closed") {
                _ = try await store.authenticate(deviceID: "phone-1", signature: oldSig, timestamp: oldTime, nonce: "nonce-old", now: authTime)
            }

            // Revoke & reload from disk
            try await store.revoke(deviceID: "phone-1")
            let reloaded = try DeviceTrustStore(storageURL: storeURL)
            let newSig = PairingAuthSigner.sign(deviceID: "phone-1", key: approval.sharedKey, timestamp: authTime, nonce: "nonce-after-revoke")
            try await expectThrowsAsync("Revoked device must fail closed after reload") {
                _ = try await reloaded.authenticate(deviceID: "phone-1", signature: newSig, timestamp: authTime, nonce: "nonce-after-revoke", now: authTime)
            }
        }

        await run("MT01-05: ActionExecutor (app.open, url.open, file.open, idempotency, timeout, cancel, canary)") {
            let launcher = MockLauncher()
            let bookmarks = InMemoryFileBookmarkRegistry(entries: ["readme": URL(fileURLWithPath: "/tmp/readme.txt")], opener: { _ in true })
            let executor = ActionExecutor(launcher: launcher, bookmarkResolver: bookmarks, defaultTimeoutSeconds: 1.0)

            // 1. app.open valid + nonexistent
            let appReq = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])
            let appRes = await executor.execute(appReq, authorized: true, deviceID: "phone-1")
            try expectEqual(appRes.state, .succeeded)
            try expectEqual(await launcher.openedApps.count, 1)

            // Idempotency replay does not re-execute
            let dupRes = await executor.execute(appReq, authorized: true, deviceID: "phone-1")
            try expectEqual(dupRes.state, .succeeded)
            try expectEqual(await launcher.openedApps.count, 1)

            let missingApp = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.example.nonexistent.app"])
            let missingRes = await executor.execute(missingApp, authorized: true)
            try expectEqual(missingRes.state, .failed)
            try expectEqual(missingRes.resultCode, "TARGET_NOT_FOUND")

            // 2. url.open allow http/https, reject file:// and javascript:
            let goodURL = ActionRequest(actionID: "url.open", arguments: ["url": "https://example.com/docs"])
            let goodURLRes = await executor.execute(goodURL, authorized: true)
            try expectEqual(goodURLRes.state, .succeeded)

            for badScheme in ["file:///etc/passwd", "javascript:alert(1)", "ssh://root@host"] {
                let badReq = ActionRequest(actionID: "url.open", arguments: ["url": badScheme])
                let badRes = await executor.execute(badReq, authorized: true)
                try expectEqual(badRes.state, .rejected)
                try expectEqual(badRes.resultCode, "ARGUMENT_INVALID")
            }

            // 3. file.open registered vs unregistered
            let goodFile = ActionRequest(actionID: "file.open", arguments: ["bookmarkID": "readme"])
            try expectEqual((await executor.execute(goodFile, authorized: true)).state, .succeeded)
            let badFile = ActionRequest(actionID: "file.open", arguments: ["bookmarkID": "unregistered-secret"])
            try expectEqual((await executor.execute(badFile, authorized: true)).resultCode, "TARGET_NOT_FOUND")

            // 4. Timeout test
            await launcher.setDelay(nanoseconds: 500_000_000)
            let slowReq = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])
            let timeoutRes = await executor.execute(slowReq, authorized: true, timeoutSeconds: 0.05)
            try expectEqual(timeoutRes.state, .timedOut)
            try expectEqual(timeoutRes.resultCode, "TIMEOUT")

            // 5. Cancellation test
            await launcher.setDelay(nanoseconds: 1_000_000_000)
            let cancelReq = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])
            let task = Task { await executor.execute(cancelReq, authorized: true, timeoutSeconds: 5.0) }
            try await Task.sleep(nanoseconds: 50_000_000)
            await executor.cancel(requestID: cancelReq.requestID)
            let cancelRes = await task.value
            try expectEqual(cancelRes.state, .cancelled)
            try expectEqual(cancelRes.resultCode, "CANCELLED")
            await launcher.setDelay(nanoseconds: 0)

            // 6. Canary secret test: argument values must never appear in audit logs or result messages
            let canary = "CANARY_SECRET_TOKEN_987654"
            let canaryReq = ActionRequest(actionID: "url.open", arguments: ["url": "ftp://\(canary)"])
            let canaryRes = await executor.execute(canaryReq, authorized: true)
            try expect(!canaryRes.message.contains(canary), "Result message must never contain canary")
            let auditEntries = await executor.recentAuditEntries(limit: 50)
            let auditData = try JSONEncoder().encode(auditEntries)
            let auditJSON = String(data: auditData, encoding: .utf8) ?? ""
            try expect(!auditJSON.contains(canary), "Audit log must never contain canary argument")
        }

        await run("MT01-04/06/07: GatewayMessageRouter, rate limit, sequence, LANTransportServer & ReconnectCoordinator") {
            let trustStore = try DeviceTrustStore()
            let launcher = MockLauncher()
            let executor = ActionExecutor(launcher: launcher)
            let limiter = DeviceRateLimiter(maxRequests: 4, windowSeconds: 10)
            let router = GatewayMessageRouter(trustStore: trustStore, actionExecutor: executor, rateLimiter: limiter)

            let now = Date(timeIntervalSince1970: 1_800_000_100)
            let challenge = try await trustStore.beginChallenge(now: now)
            let approval = try await trustStore.approvePairing(challengeID: challenge.challengeID, pin: challenge.pin, nonce: challenge.nonce, deviceID: "phone-1", deviceName: "realme 7", now: now)

            var session = GatewayConnectionSession()
            try expect(!(await router.replaysQueuedActionsOnReconnect), "Must never replay actions on reconnect")

            // Oversized > 16KB frame rejected
            let bigFrame = Data(repeating: 65, count: GatewayFrameLimits.maxFrameBytes + 1)
            let bigOutcome = await router.handleFrame(bigFrame, session: session, now: now)
            try expect(bigOutcome.shouldClose, "Oversized frame should close")

            // Unauthenticated action rejected
            let unauthReq = try ProtocolCodec.encode(MessageEnvelope(type: "action.request", sentAt: now, payload: ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])))
            let unauthOutcome = await router.handleFrame(unauthReq, session: session, now: now)
            try expect(unauthOutcome.shouldClose, "Unauthenticated action must reject & close")

            // Pairing handshake over wire protocol (pairing.hello -> pairing.challenge -> pairing.approved)
            let wireChallenge = try await trustStore.beginChallenge(now: now)
            var pairingSession = GatewayConnectionSession()
            let hello1 = try ProtocolCodec.encode(MessageEnvelope(type: "pairing.hello", sentAt: now, payload: PairingHelloPayload(deviceID: "phone-2", deviceName: "realme 7")))
            let hello1Outcome = await router.handleFrame(hello1, session: pairingSession, now: now)
            let challengeDecoded = try ProtocolCodec.decode(MessageEnvelope<PairingChallengeWirePayload>.self, from: hello1Outcome.outboundFrames[0])
            try expectEqual(challengeDecoded.type, "pairing.challenge")
            try expectEqual(challengeDecoded.payload.nonce, wireChallenge.nonce)

            let hello2 = try ProtocolCodec.encode(MessageEnvelope(type: "pairing.hello", sentAt: now, payload: PairingHelloPayload(deviceID: "phone-2", deviceName: "realme 7", pairingCode: wireChallenge.pin, nonce: challengeDecoded.payload.nonce)))
            let hello2Outcome = await router.handleFrame(hello2, session: pairingSession, now: now)
            pairingSession = hello2Outcome.updatedSession
            let approvedDecoded = try ProtocolCodec.decode(MessageEnvelope<PairingApprovedWirePayload>.self, from: hello2Outcome.outboundFrames[0])
            try expectEqual(approvedDecoded.type, "pairing.approved")
            try expectEqual(approvedDecoded.payload.deviceID, "phone-2")
            try expect(!approvedDecoded.payload.deviceToken.isEmpty, "Approved pairing issues deviceToken")

            // Authenticate via HMAC (phone-1)
            let sig = PairingAuthSigner.sign(deviceID: "phone-1", key: approval.sharedKey, timestamp: now, nonce: "n-1")
            let authEnvelope = MessageEnvelope(type: "auth.authenticate", sentAt: now, payload: GatewayAuthenticatePayload(deviceID: "phone-1", signature: sig, timestamp: now, nonce: "n-1"))
            let authOutcome = await router.handleFrame(try ProtocolCodec.encode(authEnvelope), session: session, now: now)
            session = authOutcome.updatedSession
            try expectEqual(session.authenticatedDeviceID, "phone-1")
            try expectEqual(authOutcome.outboundFrames.count, 4, "Auth returns capabilities.snapshot + system.snapshot + deck.config + apps.catalog")
            let capDecoded = try ProtocolCodec.decode(MessageEnvelope<CapabilitiesSnapshotPayload>.self, from: authOutcome.outboundFrames[0])
            try expect(capDecoded.sequence != nil, "Envelope sequence must be populated")
            try expectEqual(capDecoded.payload.supportedActionIDs, ["app.open", "url.open", "file.open"])
            let sysDecoded = try ProtocolCodec.decode(MessageEnvelope<SystemSnapshot>.self, from: authOutcome.outboundFrames[1])
            try expect(sysDecoded.payload.memoryTotalBytes > 0, "System snapshot decoded directly")
            let deckDecoded = try ProtocolCodec.decode(MessageEnvelope<DeckConfigPayload>.self, from: authOutcome.outboundFrames[2])
            try expectEqual(deckDecoded.type, "deck.config")
            let catDecoded = try ProtocolCodec.decode(MessageEnvelope<AppsCatalogPayload>.self, from: authOutcome.outboundFrames[3])
            try expectEqual(catDecoded.type, "apps.catalog")

            // Heartbeat + action dispatch (action.result) + stale resync
            let hbFrame = try ProtocolCodec.encode(MessageEnvelope(type: "connection.heartbeat", sentAt: now, payload: HeartbeatPayload(observedAt: now, connectionState: .connected)))
            let hbOutcome = await router.handleFrame(hbFrame, session: session, now: now)
            let hbDecoded = try ProtocolCodec.decode(MessageEnvelope<HeartbeatPayload>.self, from: hbOutcome.outboundFrames[0])
            try expect((hbDecoded.sequence ?? 0) > (capDecoded.sequence ?? 0), "Sequence must increase monotonically")

            let actionFrame = try ProtocolCodec.encode(MessageEnvelope(type: "action.request", sentAt: now, payload: ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])))
            let actOutcome = await router.handleFrame(actionFrame, session: session, now: now)
            let actDecoded = try ProtocolCodec.decode(MessageEnvelope<ActionResult>.self, from: actOutcome.outboundFrames[0])
            try expectEqual(actDecoded.type, "action.result")
            try expectEqual(actDecoded.payload.state, .succeeded)

            // Rate limit exceeded on 5th request in window (1 hb + 1 action + 2 burst = 4 allowed, 5th rejected)
            let burst1 = await router.handleFrame(hbFrame, session: session, now: now)
            try expectEqual(burst1.outboundFrames.count, 1)
            let burst2 = await router.handleFrame(hbFrame, session: session, now: now)
            try expectEqual(burst2.outboundFrames.count, 1)
            let burst3 = await router.handleFrame(hbFrame, session: session, now: now)
            let errDecoded = try ProtocolCodec.decode(MessageEnvelope<ActionResult>.self, from: burst3.outboundFrames[0])
            try expectEqual(errDecoded.payload.resultCode, "RATE_LIMITED")

            // Stale heartbeat triggers snapshot resync without replaying actions
            let staleHbFrame = try ProtocolCodec.encode(MessageEnvelope(type: "connection.heartbeat", sentAt: now.addingTimeInterval(11), payload: HeartbeatPayload(observedAt: now.addingTimeInterval(11), connectionState: .stale)))
            let staleOutcome = await router.handleFrame(staleHbFrame, session: session, now: now.addingTimeInterval(11))
            try expectEqual(staleOutcome.outboundFrames.count, 3, "Stale heartbeat returns heartbeat + capabilities.snapshot + system.snapshot")

            // Revoke device -> next request closes with connection.revoked
            try await trustStore.revoke(deviceID: "phone-1")
            let afterRevoke = await router.handleFrame(hbFrame, session: session, now: now.addingTimeInterval(22))
            try expect(afterRevoke.shouldClose, "Revoked device must disconnect")
            let revDecoded = try ProtocolCodec.decode(MessageEnvelope<GatewayErrorPayload>.self, from: afterRevoke.outboundFrames[0])
            try expectEqual(revDecoded.type, "connection.revoked")

            // Real NWListener loopback startup & stop
            let server = LANTransportServer(router: router)
            let port = try await server.start(port: nil, enableBonjour: false)
            try expect(port > 0, "NWListener must bind an ephemeral port")
            try expect(await server.isRunning, "Server must report running")
            await server.stop()
            try expect(!(await server.isRunning), "Server must stop cleanly")

            // ReconnectCoordinator & SequenceGapDetector
            let reconnect = ReconnectCoordinator(policy: ReconnectPolicy(baseDelaySeconds: 1.0, maxDelaySeconds: 8.0, jitterRatio: 0.2))
            try expectEqual(await reconnect.nextDelay(jitterSample: 0.0), 1.0)
            try expectEqual(await reconnect.nextDelay(jitterSample: 0.0), 2.0)
            try expectEqual(await reconnect.nextDelay(jitterSample: 0.5), 4.4)
            await reconnect.reset()
            try expectEqual(await reconnect.currentAttempt, 0)

            let detector = SequenceGapDetector()
            try expect(!(await detector.replaysActionsOnReconnect), "SequenceGapDetector must never replay actions")
            try expectEqual(await detector.observe(sequence: 1), .accepted(sequence: 1))
            try expectEqual(await detector.observe(sequence: 2), .accepted(sequence: 2))
            try expectEqual(await detector.observe(sequence: 2), .duplicate(sequence: 2))
            try expectEqual(await detector.observe(sequence: 4), .resyncRequired(expected: 3, received: 4, reason: .skipped))
            try expectEqual(await detector.observe(sequence: 1), .resyncRequired(expected: 3, received: 1, reason: .reset))
        }

        await run("MT01-06: SystemMonitor captures native metrics without shell") {
            let t0 = Date()
            _ = SystemMonitor.capture(at: t0)
            let snap = SystemMonitor.capture(at: t0.addingTimeInterval(1.0))
            try expect(!snap.hostName.isEmpty, "Host name should be populated")
            try expect((0.0...100.0).contains(snap.cpuLoadPercent), "CPU load must be 0...100")
            try expect(snap.memoryTotalBytes > 0, "Physical memory must be positive")
            try expect(snap.memoryUsedBytes <= snap.memoryTotalBytes, "Used memory <= total memory")
            if let battery = snap.batteryPercent {
                try expect((0.0...100.0).contains(battery), "Battery percent must be 0...100")
            }
            guard let down = snap.networkDownBytesPerSec, let up = snap.networkUpBytesPerSec else {
                throw TestFailure(message: "Expected networkDownBytesPerSec and networkUpBytesPerSec on consecutive SystemMonitor.capture calls")
            }
            try expect(down.isFinite && down >= 0.0, "Network down throughput must be finite and non-negative, got \(down)")
            try expect(up.isFinite && up >= 0.0, "Network up throughput must be finite and non-negative, got \(up)")
        }

        // --- MT-02 Tests ---
        await run("MT02-01/02: CodexAppServerAdapter via ProviderAdapterRegistry (available, auth, timeout, malformed)") {
            let dir = try makeTempDir(name: "codex-mock")
            defer { try? FileManager.default.removeItem(at: dir) }

            let availableScript = try makeExecutableScript(in: dir, name: "codex-ok.sh", scriptBody: """
            #!/bin/sh
            while IFS= read -r line; do
              case "$line" in
                *'"method":"initialize"'*)
                  echo '{"id":0,"result":{"userAgent":"codex/0.1"}}'
                  ;;
                *'"method":"account/rateLimits/read"'*)
                  echo '{"id":1,"result":{"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":42,"windowDurationMins":300,"resetsAt":1795862400},"secondary":{"usedPercent":12,"windowDurationMins":10080}}}}}'
                  exit 0
                  ;;
              esac
            done
            """)
            let okAdapter = try CodexAppServerAdapter(executableURL: availableScript, timeout: 2)
            let registry = try ProviderAdapterRegistry(adapters: [okAdapter], approvals: [CodexAppServerAdapter.sourceApproval])
            let okObs = try await registry.observe(providerID: "openai", productID: "codex-app-server-rate-limits")
            try expectEqual(okObs.status, .available)
            try expectEqual(okObs.windows.count, 2)
            try expectEqual(okObs.windows.first?.usedPercent, 42)

            let authScript = try makeExecutableScript(in: dir, name: "codex-auth.sh", scriptBody: """
            #!/bin/sh
            while IFS= read -r line; do
              case "$line" in
                *'"method":"initialize"'*)
                  echo '{"id":0,"result":{}}'
                  ;;
                *'"method":"account/rateLimits/read"'*)
                  echo '{"id":1,"error":{"code":-32001,"message":"Authentication required: please sign in"}}'
                  exit 0
                  ;;
              esac
            done
            """)
            let authReg = try ProviderAdapterRegistry(adapters: [try CodexAppServerAdapter(executableURL: authScript, timeout: 2)], approvals: [CodexAppServerAdapter.sourceApproval])
            let authObs = try await authReg.observe(providerID: "openai", productID: "codex-app-server-rate-limits")
            try expectEqual(authObs.status, .authenticationRequired)
            try expectEqual(authObs.safeErrorCode, "AUTH_REQUIRED")

            let timeoutScript = try makeExecutableScript(in: dir, name: "codex-hang.sh", scriptBody: """
            #!/bin/sh
            sleep 5
            """)
            let timeoutReg = try ProviderAdapterRegistry(adapters: [try CodexAppServerAdapter(executableURL: timeoutScript, timeout: 1)], approvals: [CodexAppServerAdapter.sourceApproval])
            let timeoutObs = try await timeoutReg.observe(providerID: "openai", productID: "codex-app-server-rate-limits")
            try expectEqual(timeoutObs.status, .unavailable)
            try expectEqual(timeoutObs.safeErrorCode, "SOURCE_TIMEOUT")

            let badScript = try makeExecutableScript(in: dir, name: "codex-bad.sh", scriptBody: """
            #!/bin/sh
            echo '{"id":0,"result":{}}'
            echo '{"id":1,"result":{"unexpected":true}}'
            """)
            let badReg = try ProviderAdapterRegistry(adapters: [try CodexAppServerAdapter(executableURL: badScript, timeout: 2)], approvals: [CodexAppServerAdapter.sourceApproval])
            let badObs = try await badReg.observe(providerID: "openai", productID: "codex-app-server-rate-limits")
            try expectEqual(badObs.status, .error)
            try expectEqual(badObs.safeErrorCode, "SOURCE_RESPONSE_INVALID")
        }

        await run("MT02-05: AgentSessionAdapters (Codex thread/list redaction, Claude hook dir, unsupported catalog)") {
            let dir = try makeTempDir(name: "agent-sessions")
            defer { try? FileManager.default.removeItem(at: dir) }

            let fixture = #"""
            {"id":1,"result":{"data":[{"id":"thr_123","cwd":"/Users/alice/private-client/CofDeck","status":"running","preview":"DO NOT READ THIS SECRET PROMPT","turns":[{"text":"SECRET TURN"}],"createdAt":1795862000,"updatedAt":1795862400},{"id":"thr_456","cwd":"/Users/alice/other","status":{"type":"waiting"},"updatedAt":1795862450}]}}
            """#.data(using: .utf8)!
            let decoded = try CodexThreadListDecoder.decode(fixture, observedAt: Date(timeIntervalSince1970: 1_795_862_500))
            try expectEqual(decoded.count, 2)
            try expectEqual(decoded[0].sessionID, "thr_123")
            try expectEqual(decoded[0].projectLabel, "CofDeck", "cwd must be reduced to basename only")
            try expectEqual(decoded[0].state, .working)
            try expectEqual(decoded[0].confidence, .sourceObserved)
            try expectEqual(decoded[1].state, .waiting)

            let mockCodex = try makeExecutableScript(in: dir, name: "codex-threads.sh", scriptBody: """
            #!/bin/sh
            while IFS= read -r line; do
              case "$line" in
                *'"method":"initialize"'*) echo '{"id":0,"result":{}}' ;;
                *'"method":"thread/list"'*) echo '{"id":1,"result":{"data":[{"id":"thr_live","cwd":"/tmp/WorkspaceApp","status":"completed","updatedAt":1795862400}]}}' ; exit 0 ;;
              esac
            done
            """)
            let codexAdapter = CodexSessionAdapter(executableURL: mockCodex, timeout: 2)
            let codexList = try await codexAdapter.observeSessions(at: Date())
            try expectEqual(codexList.count, 1)
            try expectEqual(codexList[0].projectLabel, "WorkspaceApp")
            try expectEqual(codexList[0].state, .completed)

            // Claude passive hook directory
            let hookDir = dir.appendingPathComponent("claude-hooks", isDirectory: true)
            try FileManager.default.createDirectory(at: hookDir, withIntermediateDirectories: true)
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let formatter = ISO8601DateFormatter()
            let freshHook = """
            {"sessionId":"claude-1","state":"working","cwd":"/Users/alice/secret/RepoAlpha","updatedAt":"\(formatter.string(from: now.addingTimeInterval(-20)))","transcript":"IGNORE_ME"}
            """
            let staleHook = """
            {"sessionId":"claude-2","state":"working","cwd":"/Users/alice/secret/OldRepo","updatedAt":"\(formatter.string(from: now.addingTimeInterval(-600)))"}
            """
            try Data(freshHook.utf8).write(to: hookDir.appendingPathComponent("s1.json"))
            try Data(staleHook.utf8).write(to: hookDir.appendingPathComponent("s2.json"))

            let claudeAdapter = ClaudeHookSessionAdapter(directoryURL: hookDir, staleAfterSeconds: 300)
            let claudeSessions = try await claudeAdapter.observeSessions(at: now)
            try expectEqual(claudeSessions.count, 2)
            try expectEqual(claudeSessions[0].state, .working)
            try expectEqual(claudeSessions[0].projectLabel, "RepoAlpha")
            try expectEqual(claudeSessions[1].state, .unknown, "Stale hook entry must become .unknown")

            let unsupportedIDs = Set(AgentSessionSupportCatalog.unsupportedProviders.map(\.providerID))
            try expect(unsupportedIDs.contains("antigravity"), "Antigravity explicitly listed unsupported")
            try expect(unsupportedIDs.contains("gemini-consumer"), "Deprecated Gemini consumer explicitly listed unsupported")
        }

        await run("Prod-01: PersistentFileBookmarkRegistry 0600 persistence & validation") {
            let dir = try makeTempDir(name: "bookmarks")
            defer { try? FileManager.default.removeItem(at: dir) }
            let storeURL = dir.appendingPathComponent("file-bookmarks.json")
            let workspaceDir = dir.appendingPathComponent("CofDeck", isDirectory: true)
            try FileManager.default.createDirectory(at: workspaceDir, withIntermediateDirectories: true)

            let registry = try PersistentFileBookmarkRegistry(storageURL: storeURL, opener: { _ in true })
            try expect(await registry.resolveBookmark(id: "default-workspace") == nil, "Must start empty (fail-closed)")

            try await expectThrowsAsync("Invalid bookmark ID must fail") {
                try await registry.register(bookmarkID: "bad/id with space", fileURL: workspaceDir)
            }
            try await expectThrowsAsync("Non-file URL must fail") {
                try await registry.register(bookmarkID: "web", fileURL: URL(string: "https://example.com")!)
            }

            try await registry.register(bookmarkID: "default-workspace", fileURL: workspaceDir)
            try expectEqual(try posixPermissions(of: storeURL), 0o600)
            try expectEqual(await registry.resolveBookmark(id: "default-workspace"), workspaceDir.standardizedFileURL)

            let reloaded = try PersistentFileBookmarkRegistry(storageURL: storeURL, opener: { _ in true })
            try expectEqual(await reloaded.listBookmarks().count, 1)
            try expectEqual(await reloaded.resolveBookmark(id: "default-workspace"), workspaceDir.standardizedFileURL)

            try await reloaded.remove(bookmarkID: "default-workspace")
            let afterRemove = try PersistentFileBookmarkRegistry(storageURL: storeURL, opener: { _ in true })
            try expect(await afterRemove.resolveBookmark(id: "default-workspace") == nil, "Removed bookmark must stay removed")
        }

        await run("Prod-02: LocalTLSIdentityManager creates 0600 PKCS12 & stable SHA-256 fingerprint") {
            let dir = try makeTempDir(name: "tls-id")
            defer { try? FileManager.default.removeItem(at: dir) }
            let p12URL = dir.appendingPathComponent("tls-identity.p12")

            let manager = LocalTLSIdentityManager(storageURL: p12URL, commonName: "CofDeck Test Mac")
            let first = try manager.loadOrCreateIdentity()
            try expectEqual(try posixPermissions(of: p12URL), 0o600)

            let fpPattern = "^([0-9A-F]{2}:){31}[0-9A-F]{2}$"
            try expect(
                first.fingerprintSha256.range(of: fpPattern, options: .regularExpression) != nil,
                "Fingerprint must be uppercase colon-hex SHA-256, got \(first.fingerprintSha256)"
            )

            let second = try manager.loadOrCreateIdentity()
            try expectEqual(second.fingerprintSha256, first.fingerprintSha256, "Reloaded identity must preserve fingerprint")
        }

        await run("Prod-03: LANTransportServer TLS + auth.authenticate + snapshot.request + awareness + broadcasts + port fallback") {
            let dir = try makeTempDir(name: "tls-server")
            defer { try? FileManager.default.removeItem(at: dir) }
            let p12URL = dir.appendingPathComponent("tls-identity.p12")
            let tlsManager = LocalTLSIdentityManager(storageURL: p12URL, commonName: "CofDeck TLS Test")
            let tls = try tlsManager.loadOrCreateIdentity()

            let trustStore = try DeviceTrustStore()
            let now = Date()
            let challenge = try await trustStore.beginChallenge(hostFingerprint: tls.fingerprintSha256, now: now)
            let approval = try await trustStore.approvePairing(
                challengeID: challenge.challengeID,
                pin: challenge.pin,
                nonce: challenge.nonce,
                deviceID: "android-tls-1",
                deviceName: "Pixel Test",
                now: now
            )

            let sampleWindow = try QuotaWindow(windowID: "primary", label: "5h", metricKind: .subscriptionAllowance, reportedPercent: 25, unit: "percent")
            let codexObs = try ProviderObservation(providerID: "openai", productID: "codex-app-server-rate-limits", sourceKind: .supportedCLI, status: .available, observedAt: now, windows: [sampleWindow])
            let claudeObs = try ProviderObservation(providerID: "claude", productID: "claude-code-plan", sourceKind: .supportedCLI, status: .unsupported, observedAt: now)
            let sessionObs = try AgentSessionObservation(sessionID: "thr_tls_1", providerID: "codex", sourceKind: .supportedCLI, state: .working, projectLabel: "CofDeck", updatedAt: now, confidence: .sourceObserved, supportedControls: [.openTerminal])

            let router = GatewayMessageRouter(
                trustStore: trustStore,
                tlsFingerprintProvider: { tls.fingerprintSha256 },
                awarenessProvider: { _ in ([codexObs, claudeObs], [sessionObs]) }
            )

            let countRecorder = ClientCountRecorder()
            let server = LANTransportServer(
                router: router,
                tlsIdentity: tls.identity,
                onClientCountChanged: { count in
                    countRecorder.record(count)
                }
            )
            let port = try await server.start(port: nil, enableBonjour: false)
            defer { Task { await server.stop() } }
            try expect(port > 0, "TLS server must bind valid port")

            // Test preferredPort fallback when busy
            let busyFallbackServer = LANTransportServer(router: router, tlsIdentity: tls.identity, preferredPort: port)
            let fallbackPort = try await busyFallbackServer.start(fallbackToAnyIfBusy: true, enableBonjour: false)
            try expect(fallbackPort > 0 && fallbackPort != port, "Busy preferredPort must fall back to .any ephemeral port")
            await busyFallbackServer.stop()

            // Connect real TLS WebSocket client verifying leaf SHA-256 fingerprint
            let client = try await connectTLSWebSocket(port: port, expectedFingerprint: tls.fingerprintSha256)
            defer { client.cancel() }

            // 1. Send auth.authenticate
            let authTime = Date()
            let authNonce = "tls-nonce-\(UUID().uuidString)"
            let sig = PairingAuthSigner.sign(deviceID: "android-tls-1", key: approval.sharedKey, timestamp: authTime, nonce: authNonce)
            let authFrame = try ProtocolCodec.encode(MessageEnvelope(
                type: "auth.authenticate",
                sentAt: authTime,
                payload: GatewayAuthenticatePayload(deviceID: "android-tls-1", signature: sig, timestamp: authTime, nonce: authNonce)
            ))
            try await sendWSFrame(authFrame, on: client)

            let frame1 = try await receiveWSFrame(on: client)
            let cap1 = try ProtocolCodec.decode(MessageEnvelope<CapabilitiesSnapshotPayload>.self, from: frame1)
            try expectEqual(cap1.type, "capabilities.snapshot")
            try expectEqual(cap1.payload.providerObservations.count, 2)
            try expectEqual(cap1.payload.agentSessions.count, 1)
            try expectEqual(await server.connectedClientCount(), 1, "Authenticated client count must be 1")

            let frame2 = try await receiveWSFrame(on: client)
            let sys1 = try ProtocolCodec.decode(MessageEnvelope<SystemSnapshot>.self, from: frame2)
            try expectEqual(sys1.type, "system.snapshot")
            try expect(sys1.payload.memoryTotalBytes > 0, "System snapshot memory must be positive")

            let frame2b = try await receiveWSFrame(on: client)
            let deck1 = try ProtocolCodec.decode(MessageEnvelope<DeckConfigPayload>.self, from: frame2b)
            try expectEqual(deck1.type, "deck.config")

            let frame2c = try await receiveWSFrame(on: client)
            let cat1 = try ProtocolCodec.decode(MessageEnvelope<AppsCatalogPayload>.self, from: frame2c)
            try expectEqual(cat1.type, "apps.catalog")

            // 2. Send snapshot.request
            let reqFrame = try ProtocolCodec.encode(MessageEnvelope(type: "snapshot.request", sentAt: Date(), payload: GatewayEmptyPayload()))
            try await sendWSFrame(reqFrame, on: client)
            let frame3 = try await receiveWSFrame(on: client)
            let cap2 = try ProtocolCodec.decode(MessageEnvelope<CapabilitiesSnapshotPayload>.self, from: frame3)
            try expectEqual(cap2.type, "capabilities.snapshot")
            let frame4 = try await receiveWSFrame(on: client)
            let sys2 = try ProtocolCodec.decode(MessageEnvelope<SystemSnapshot>.self, from: frame4)
            try expectEqual(sys2.type, "system.snapshot")
            let frame4b = try await receiveWSFrame(on: client)
            let deck2 = try ProtocolCodec.decode(MessageEnvelope<DeckConfigPayload>.self, from: frame4b)
            try expectEqual(deck2.type, "deck.config")
            let frame4c = try await receiveWSFrame(on: client)
            let cat2 = try ProtocolCodec.decode(MessageEnvelope<AppsCatalogPayload>.self, from: frame4c)
            try expectEqual(cat2.type, "apps.catalog")

            // 3. Server-initiated broadcasts
            await server.broadcastCapabilitiesSnapshot()
            let bCapData = try await receiveWSFrame(on: client)
            let bCap = try ProtocolCodec.decode(MessageEnvelope<CapabilitiesSnapshotPayload>.self, from: bCapData)
            try expectEqual(bCap.type, "capabilities.snapshot")

            await server.broadcastAgentSessions([sessionObs])
            let bSessionsData = try await receiveWSFrame(on: client)
            let bSessions = try ProtocolCodec.decode(MessageEnvelope<AgentSessionsWirePayload>.self, from: bSessionsData)
            try expectEqual(bSessions.type, "agent.sessions")
            try expectEqual(bSessions.payload.sessions.count, 1)

            await server.broadcastSystemSnapshot()
            let bSysData = try await receiveWSFrame(on: client)
            let bSys = try ProtocolCodec.decode(MessageEnvelope<SystemSnapshot>.self, from: bSysData)
            try expectEqual(bSys.type, "system.snapshot")

            await server.stop()
            try expectEqual(await server.connectedClientCount(), 0, "Connected client count must return to 0 after stop")
            let finalCounts = countRecorder.snapshot()
            try expect(finalCounts.contains(1), "onClientCountChanged must report 1 on auth")
            try expectEqual(finalCounts.last, 0, "onClientCountChanged must report 0 on stop")
        }

        await run("Prod-04: DeviceTrustStore throttles lastSeenAt disk persistence (>= 300s)") {
            let dir = try makeTempDir(name: "trust-throttle")
            defer { try? FileManager.default.removeItem(at: dir) }
            let storeURL = dir.appendingPathComponent("trusted-devices.json")

            let store = try DeviceTrustStore(storageURL: storeURL, lastSeenPersistInterval: 300)
            let t0 = Date(timeIntervalSince1970: 1_800_000_000)
            let challenge = try await store.beginChallenge(now: t0)
            let approval = try await store.approvePairing(
                challengeID: challenge.challengeID,
                pin: challenge.pin,
                nonce: challenge.nonce,
                deviceID: "phone-throttle",
                deviceName: "Pixel",
                now: t0
            )
            let token = approval.sharedKey.withUnsafeBytes { Data($0).base64EncodedString() }
            let initialDisk = try Data(contentsOf: storeURL)

            // Authenticate 60s later (< 300s): in-memory lastSeenAt updates, disk file NOT rewritten
            let t60 = t0.addingTimeInterval(60)
            let authed60 = try await store.authenticateToken(deviceID: "phone-throttle", token: token, now: t60)
            try expectEqual(authed60.lastSeenAt, t60)
            let diskAfter60 = try Data(contentsOf: storeURL)
            try expectEqual(diskAfter60, initialDisk, "trusted-devices.json must not rewrite when < 300s elapsed")

            // Authenticate 300s later (>= 300s): disk file IS rewritten with updated lastSeenAt
            let t300 = t0.addingTimeInterval(300)
            let authed300 = try await store.authenticateToken(deviceID: "phone-throttle", token: token, now: t300)
            try expectEqual(authed300.lastSeenAt, t300)
            let diskAfter300 = try Data(contentsOf: storeURL)
            try expect(diskAfter300 != initialDisk, "trusted-devices.json must rewrite once >= 300s elapsed")

            let reloaded = try DeviceTrustStore(storageURL: storeURL)
            try expectEqual(await reloaded.record(for: "phone-throttle")?.lastSeenAt, t300)
        }

        // --- v2 Stream Deck & CodexBar Tests ---
        await run("v2-01: CodexBarAdapter decodes multi-window JSON, strips accountEmail, and maps errors") {
            let dir = try makeTempDir(name: "codexbar-mock")
            defer { try? FileManager.default.removeItem(at: dir) }

            let okScript = try makeExecutableScript(in: dir, name: "codexbar-ok.sh", scriptBody: """
            #!/bin/sh
            cat << 'EOF'
            [
              {
                "provider": "claude",
                "source": "oauth",
                "accountEmail": "private-email@example.com",
                "identity": { "email": "private-email@example.com" },
                "usage": {
                  "updatedAt": "2026-11-28T18:00:00Z",
                  "accountEmail": "private-email@example.com",
                  "primary": { "usedPercent": 15, "windowMinutes": 300, "resetsAt": "2026-11-28T23:00:00Z" },
                  "secondary": { "usedPercent": 45, "windowMinutes": 10080, "resetsAt": "2026-12-05T00:00:00Z" },
                  "tertiary": { "usedPercent": 5, "windowMinutes": 1440 }
                }
              }
            ]
            EOF
            """)
            let claudeAdapter = try CodexBarAdapter(providerID: "claude", executableURL: okScript, timeout: 3)
            let registry = try ProviderAdapterRegistry(adapters: [claudeAdapter], approvals: CodexBarAdapter.codexBarSourceApproval)
            let claudeObs = try await registry.observe(providerID: "claude", productID: "codexbar-usage")
            try expectEqual(claudeObs.status, .available)
            try expectEqual(claudeObs.windows.count, 3)
            try expectEqual(claudeObs.windows[0].windowID, "claude-primary")
            try expectEqual(claudeObs.windows[0].usedPercent, 15)
            try expectEqual(claudeObs.windows[1].windowID, "claude-secondary")
            try expectEqual(claudeObs.windows[2].windowID, "claude-tertiary")
            let encodedObs = String(data: try JSONEncoder().encode(claudeObs), encoding: .utf8) ?? ""
            try expect(!encodedObs.contains("private-email@example.com"), "accountEmail must never be retained")

            let authScript = try makeExecutableScript(in: dir, name: "codexbar-auth.sh", scriptBody: """
            #!/bin/sh
            echo '[{"provider":"gemini","error":{"code":1,"message":"OAuth credentials not found; please login","kind":"provider"}}]'
            """)
            let geminiAdapter = try CodexBarAdapter(providerID: "gemini", executableURL: authScript, timeout: 3)
            let geminiReg = try ProviderAdapterRegistry(adapters: [geminiAdapter], approvals: CodexBarAdapter.codexBarSourceApproval)
            let geminiObs = try await geminiReg.observe(providerID: "gemini", productID: "codexbar-usage")
            try expectEqual(geminiObs.status, .authenticationRequired)
            try expectEqual(geminiObs.safeErrorCode, "CLI_AUTH_REQUIRED")

            let appScript = try makeExecutableScript(in: dir, name: "codexbar-app.sh", scriptBody: """
            #!/bin/sh
            echo '[{"provider":"antigravity","error":{"code":1,"message":"Antigravity not detected. Launch Antigravity first.","kind":"provider"}}]'
            """)
            let agAdapter = try CodexBarAdapter(providerID: "antigravity", executableURL: appScript, timeout: 3)
            let agReg = try ProviderAdapterRegistry(adapters: [agAdapter], approvals: CodexBarAdapter.codexBarSourceApproval)
            let agObs = try await agReg.observe(providerID: "antigravity", productID: "codexbar-usage")
            try expectEqual(agObs.status, .unavailable)
            try expectEqual(agObs.safeErrorCode, "APP_NOT_RUNNING")

            let missingAdapter = try CodexBarAdapter(providerID: "claude", executableURL: dir.appendingPathComponent("missing-codexbar"), timeout: 2)
            let missingObs = try await missingAdapter.observe(at: Date())
            try expectEqual(missingObs.status, .unavailable)
            try expectEqual(missingObs.safeErrorCode, "CLI_MISSING")

            let hangScript = try makeExecutableScript(in: dir, name: "codexbar-hang.sh", scriptBody: "#!/bin/sh\nsleep 5\n")
            let hangAdapter = try CodexBarAdapter(providerID: "claude", executableURL: hangScript, timeout: 1)
            let hangObs = try await hangAdapter.observe(at: Date())
            try expectEqual(hangObs.status, .unavailable)
            try expectEqual(hangObs.safeErrorCode, "CLI_TIMEOUT")
        }

        await run("v2-02: MacInstalledAppsScanner lazy metadata scan, on-demand icon encoding, disk cache & UI thumbnail") {
            let cacheDir = try makeTempDir(name: "icon-cache")
            defer { try? FileManager.default.removeItem(at: cacheDir) }

            let scanner = MacInstalledAppsScanner(cacheDirectory: cacheDir)
            let entries = await scanner.scanMetadata()
            guard let finderEntry = entries.first(where: { $0.bundleID == "com.apple.finder" }) else {
                throw TestFailure(message: "Scanner must find Finder")
            }
            guard let terminalEntry = entries.first(where: { $0.bundleID == "com.apple.Terminal" }) else {
                throw TestFailure(message: "Scanner must find Terminal")
            }
            try expectEqual(finderEntry.iconHash.count, 64, "Metadata iconHash must be 64-char SHA-256 hex")

            // On-demand encoding for Finder
            let finderIcon = await scanner.encodeIconPayload(
                for: finderEntry.bundleID,
                appURL: finderEntry.appURL,
                iconHash: finderEntry.iconHash
            )
            try expect(finderIcon != nil, "Finder icon payload must be generated on demand")
            if let finderIcon {
                try expectEqual(finderIcon.iconHash, finderEntry.iconHash, "Encoded iconHash must match catalog metadata iconHash")
                let frame = try ProtocolCodec.encode(MessageEnvelope(type: "app.icon", payload: finderIcon))
                try expect(frame.count < GatewayFrameLimits.maxFrameBytes, "app.icon frame (\(frame.count) bytes) must be under 16KB")
                try expect(["png", "jpeg", "webp"].contains(finderIcon.format), "Icon format must be png, jpeg, or webp, got \(finderIcon.format)")
                try expect(finderIcon.width >= 128 && finderIcon.height >= 128, "Finder icon dimensions must be >= 128, got \(finderIcon.width)x\(finderIcon.height)")
                try expect(!finderIcon.base64Data.isEmpty && finderIcon.base64Data.count <= MacInstalledAppsScanner.maxIconBase64Length, "Icon base64Data must be <= \(MacInstalledAppsScanner.maxIconBase64Length) chars")

                // Verify disk cache was written and fresh scanner instance reads from disk cache
                let cacheFile = cacheDir.appendingPathComponent("\(finderEntry.iconHash).json")
                try expect(FileManager.default.fileExists(atPath: cacheFile.path), "Disk cache file must exist after encoding")
                let freshScanner = MacInstalledAppsScanner(cacheDirectory: cacheDir)
                let cachedIcon = await freshScanner.encodeIconPayload(
                    for: finderEntry.bundleID,
                    appURL: finderEntry.appURL,
                    iconHash: finderEntry.iconHash
                )
                try expectEqual(cachedIcon, finderIcon, "Fresh scanner must hit disk cache with identical payload")
            }

            // On-demand encoding for Terminal
            if let terminalIcon = await scanner.encodeIconPayload(
                for: terminalEntry.bundleID,
                appURL: terminalEntry.appURL,
                iconHash: terminalEntry.iconHash
            ) {
                let frame = try ProtocolCodec.encode(MessageEnvelope(type: "app.icon", payload: terminalIcon))
                try expect(frame.count < GatewayFrameLimits.maxFrameBytes, "Terminal app.icon frame (\(frame.count) bytes) must be under 16KB")
                try expect(terminalIcon.width >= 128 && terminalIcon.height >= 128, "Terminal icon dimensions must be >= 128, got \(terminalIcon.width)x\(terminalIcon.height)")
                try expect(terminalIcon.base64Data.count <= MacInstalledAppsScanner.maxIconBase64Length, "Terminal icon base64Data must be <= \(MacInstalledAppsScanner.maxIconBase64Length) chars")
            }

            // Fast @MainActor UI thumbnail loader
            let uiThumbSize = await MainActor.run {
                scanner.uiIcon(for: finderEntry.bundleID, appURL: finderEntry.appURL)?.size
            }
            try expectEqual(uiThumbSize, NSSize(width: 64, height: 64), "UI icon thumbnail must be 64x64")

            let catalogWireData = try ProtocolCodec.encode(MessageEnvelope(
                type: "apps.catalog",
                payload: AppsCatalogPayload(observedAt: Date(), chunkIndex: 0, totalChunks: 1, apps: Array(entries.prefix(12).map(\.wireItem)))
            ))
            let catalogJSON = String(data: catalogWireData, encoding: .utf8) ?? ""
            try expect(!catalogJSON.contains("appPath"), "apps.catalog wire DTO must exclude appPath")
        }

        await run("v2-03/04: DeckConfigStore 0600 + LANTransportServer apps.catalog, app.icon.request, deck.update & 12-session cap") {
            let dir = try makeTempDir(name: "deck-tls")
            defer { try? FileManager.default.removeItem(at: dir) }

            let deckURL = dir.appendingPathComponent("deck-config.json")
            let sampleApps: [MacAppCatalogEntry] = (0..<15).map { idx in
                let bundleID = idx == 0 ? "com.apple.finder" : (idx == 1 ? "com.apple.Terminal" : "com.example.app\(idx)")
                let name = idx == 0 ? "Finder" : (idx == 1 ? "Terminal" : "Sample App \(idx)")
                return MacAppCatalogEntry(bundleID: bundleID, displayName: name, appPath: "/Applications/App\(idx).app", iconHash: String(repeating: "a", count: 64))
            }
            let deckStore = try DeckConfigStore(storageURL: deckURL, installedApps: sampleApps)
            try expectEqual(try posixPermissions(of: deckURL), 0o600, "deck-config.json must have 0600 permissions")
            let initialDeck = await deckStore.currentConfig()
            try expect(initialDeck.tiles.contains(where: { $0.arguments["bundleID"] == "com.apple.finder" }), "Seeded deck should include Finder")

            let p12URL = dir.appendingPathComponent("tls.p12")
            let tls = try LocalTLSIdentityManager(storageURL: p12URL, commonName: "CofDeck V2 Test").loadOrCreateIdentity()
            let trustStore = try DeviceTrustStore()
            let now = Date()
            let challenge = try await trustStore.beginChallenge(hostFingerprint: tls.fingerprintSha256, now: now)
            let approval = try await trustStore.approvePairing(
                challengeID: challenge.challengeID,
                pin: challenge.pin,
                nonce: challenge.nonce,
                deviceID: "android-v2-1",
                deviceName: "Pixel Deck",
                now: now
            )

            // 25 sessions should be capped to 12 in capabilities.snapshot
            let twentyFiveSessions = try (0..<25).map { i in
                try AgentSessionObservation(
                    sessionID: "thr_\(i)",
                    providerID: "codex",
                    sourceKind: .supportedCLI,
                    state: .working,
                    projectLabel: "Proj\(i)",
                    updatedAt: now.addingTimeInterval(Double(i)),
                    confidence: .sourceObserved
                )
            }
            let finderIcon = MacAppIconPayload(
                bundleID: "com.apple.finder",
                iconHash: String(repeating: "a", count: 64),
                format: "png",
                width: 64,
                height: 64,
                base64Data: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
            )

            let router = GatewayMessageRouter(
                trustStore: trustStore,
                tlsFingerprintProvider: { tls.fingerprintSha256 },
                awarenessProvider: { _ in ([], twentyFiveSessions) },
                appsCatalogProvider: { sampleApps },
                appIconProvider: { bundleID in bundleID == "com.apple.finder" ? finderIcon : nil },
                deckConfigProvider: { _ in await deckStore.currentConfig() },
                deckUpdateHandler: { tiles, at in try await deckStore.update(tiles: tiles, now: at) }
            )

            let server = LANTransportServer(router: router, tlsIdentity: tls.identity)
            let port = try await server.start(port: nil, enableBonjour: false)
            defer { Task { await server.stop() } }

            let client = try await connectTLSWebSocket(port: port, expectedFingerprint: tls.fingerprintSha256)
            defer { client.cancel() }

            let authTime = Date()
            let authNonce = "v2-nonce-\(UUID().uuidString)"
            let sig = PairingAuthSigner.sign(deviceID: "android-v2-1", key: approval.sharedKey, timestamp: authTime, nonce: authNonce)
            let authFrame = try ProtocolCodec.encode(MessageEnvelope(
                type: "auth.authenticate",
                sentAt: authTime,
                payload: GatewayAuthenticatePayload(deviceID: "android-v2-1", signature: sig, timestamp: authTime, nonce: authNonce)
            ))
            try await sendWSFrame(authFrame, on: client)

            // 1. capabilities.snapshot (capped to 12 most recent sessions)
            let capData = try await receiveWSFrame(on: client)
            try expect(capData.count < GatewayFrameLimits.maxFrameBytes, "capabilities.snapshot must stay under 16KB")
            let cap = try ProtocolCodec.decode(MessageEnvelope<CapabilitiesSnapshotPayload>.self, from: capData)
            try expectEqual(cap.payload.agentSessions.count, 12, "capabilities.snapshot must cap agentSessions to 12")
            try expectEqual(cap.payload.agentSessions.first?.sessionID, "thr_24", "Most recent session must come first")

            // 2. system.snapshot
            _ = try await receiveWSFrame(on: client)

            // 3. deck.config
            let deckData = try await receiveWSFrame(on: client)
            let deckEnv = try ProtocolCodec.decode(MessageEnvelope<DeckConfigPayload>.self, from: deckData)
            try expectEqual(deckEnv.type, "deck.config")
            try expect(!deckEnv.payload.tiles.isEmpty, "Initial deck.config must contain seeded tiles")

            // 4. chunked apps.catalog (15 apps -> 2 chunks: 12 + 3)
            let chunk0Data = try await receiveWSFrame(on: client)
            let chunk0 = try ProtocolCodec.decode(MessageEnvelope<AppsCatalogPayload>.self, from: chunk0Data)
            try expectEqual(chunk0.type, "apps.catalog")
            try expectEqual(chunk0.payload.chunkIndex, 0)
            try expectEqual(chunk0.payload.totalChunks, 2)
            try expectEqual(chunk0.payload.apps.count, 12)

            let chunk1Data = try await receiveWSFrame(on: client)
            let chunk1 = try ProtocolCodec.decode(MessageEnvelope<AppsCatalogPayload>.self, from: chunk1Data)
            try expectEqual(chunk1.payload.chunkIndex, 1)
            try expectEqual(chunk1.payload.totalChunks, 2)
            try expectEqual(chunk1.payload.apps.count, 3)

            // 5. app.icon.request -> app.icon
            let iconReq = try ProtocolCodec.encode(MessageEnvelope(type: "app.icon.request", sentAt: Date(), payload: AppIconRequestPayload(bundleID: "com.apple.finder")))
            try await sendWSFrame(iconReq, on: client)
            let iconRespData = try await receiveWSFrame(on: client)
            let iconResp = try ProtocolCodec.decode(MessageEnvelope<MacAppIconPayload>.self, from: iconRespData)
            try expectEqual(iconResp.type, "app.icon")
            try expectEqual(iconResp.payload.bundleID, "com.apple.finder")
            try expectEqual(iconResp.payload.base64Data, finderIcon.base64Data)

            // 6. deck.update -> deck.config (and persisted on disk)
            let newTiles = [
                DeckTileWire(tileID: "t-terminal", label: "Term", actionID: "app.open", arguments: ["bundleID": "com.apple.Terminal"], iconBundleID: "com.apple.Terminal"),
                DeckTileWire(tileID: "t-docs", label: "Docs", actionID: "url.open", arguments: ["url": "https://developer.apple.com"], iconBundleID: nil),
            ]
            let updateReq = try ProtocolCodec.encode(MessageEnvelope(type: "deck.update", sentAt: Date(), payload: DeckConfigPayload(updatedAt: Date(), tiles: newTiles)))
            try await sendWSFrame(updateReq, on: client)
            let updatedDeckData = try await receiveWSFrame(on: client)
            let updatedDeck = try ProtocolCodec.decode(MessageEnvelope<DeckConfigPayload>.self, from: updatedDeckData)
            try expectEqual(updatedDeck.type, "deck.config")
            try expectEqual(updatedDeck.payload.tiles.count, 2)
            try expectEqual(updatedDeck.payload.tiles[0].label, "Term")

            let reloadedDeck = try DeckConfigStore(storageURL: deckURL)
            try expectEqual((await reloadedDeck.currentConfig()).tiles.count, 2)

            await server.stop()
        }

        await run("Prod-05: gateway.error UNAUTHORIZED_DEVICE, same-device zombie eviction & idle timeout reaper") {
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("cofdeck-prod05-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let tls = try LocalTLSIdentityManager(storageURL: tempDir.appendingPathComponent("tls.p12")).loadOrCreateIdentity()
            let trustStore = try DeviceTrustStore()
            let now = Date()
            let challenge = try await trustStore.beginChallenge(hostFingerprint: tls.fingerprintSha256, now: now)
            let approval = try await trustStore.approvePairing(
                challengeID: challenge.challengeID,
                pin: challenge.pin,
                nonce: challenge.nonce,
                deviceID: "android-zombie-1",
                deviceName: "realme 7",
                now: now
            )

            let router = GatewayMessageRouter(
                trustStore: trustStore,
                tlsFingerprintProvider: { tls.fingerprintSha256 }
            )

            // 1. Unknown device auth fails with gateway.error (not action.result)
            let unknownAuth = try ProtocolCodec.encode(MessageEnvelope(
                type: "auth.authenticate",
                sentAt: now,
                payload: GatewayAuthenticatePayload(deviceID: "ghost-phone", token: "nope", timestamp: now, nonce: "n-u1")
            ))
            let unknownOutcome = await router.handleFrame(unknownAuth, session: GatewayConnectionSession(), now: now)
            try expect(unknownOutcome.shouldClose, "Unknown device auth must close")
            let unknownDecoded = try ProtocolCodec.decode(MessageEnvelope<GatewayErrorPayload>.self, from: unknownOutcome.outboundFrames[0])
            try expectEqual(unknownDecoded.type, "gateway.error")
            try expectEqual(unknownDecoded.payload.code, "UNAUTHORIZED_DEVICE")

            // 2. Live zombie eviction + idle timeout reaper
            final class CountRecorder: @unchecked Sendable {
                private let lock = NSLock()
                private var values: [Int] = []
                func record(_ v: Int) {
                    lock.lock()
                    values.append(v)
                    lock.unlock()
                }
                func snapshot() -> [Int] {
                    lock.lock()
                    defer { lock.unlock() }
                    return values
                }
            }
            let recorder = CountRecorder()
            let server = LANTransportServer(
                router: router,
                tlsIdentity: tls.identity,
                connectionIdleTimeoutSeconds: 0.45,
                onClientCountChanged: { count in recorder.record(count) }
            )
            let port = try await server.start(port: nil, enableBonjour: false)
            defer { Task { await server.stop() } }

            let tokenBase64 = approval.sharedKey.withUnsafeBytes { Data($0).base64EncodedString() }

            // Client 1 authenticates
            let client1 = try await connectTLSWebSocket(port: port, expectedFingerprint: tls.fingerprintSha256)
            defer { client1.cancel() }
            let auth1 = try ProtocolCodec.encode(MessageEnvelope(
                type: "auth.authenticate",
                sentAt: Date(),
                payload: GatewayAuthenticatePayload(deviceID: "android-zombie-1", token: tokenBase64, timestamp: Date(), nonce: "n-c1")
            ))
            try await sendWSFrame(auth1, on: client1)
            _ = try await receiveWSFrame(on: client1) // capabilities.snapshot
            _ = try await receiveWSFrame(on: client1) // system.snapshot
            _ = try await receiveWSFrame(on: client1) // deck.config
            _ = try await receiveWSFrame(on: client1) // apps.catalog
            try expectEqual(await server.authenticatedConnectionCount, 1)

            // Client 2 authenticates with SAME deviceID -> evicts Client 1 without dropping count to 0
            let client2 = try await connectTLSWebSocket(port: port, expectedFingerprint: tls.fingerprintSha256)
            defer { client2.cancel() }
            let auth2 = try ProtocolCodec.encode(MessageEnvelope(
                type: "auth.authenticate",
                sentAt: Date(),
                payload: GatewayAuthenticatePayload(deviceID: "android-zombie-1", token: tokenBase64, timestamp: Date(), nonce: "n-c2")
            ))
            try await sendWSFrame(auth2, on: client2)
            _ = try await receiveWSFrame(on: client2) // capabilities.snapshot
            _ = try await receiveWSFrame(on: client2) // system.snapshot
            _ = try await receiveWSFrame(on: client2) // deck.config
            _ = try await receiveWSFrame(on: client2) // apps.catalog

            try expectEqual(await server.authenticatedConnectionCount, 1, "Same-device reconnect must evict zombie socket")
            try expectEqual(await server.activeConnectionCount, 1, "Only the new connection should remain active")
            try expectEqual(recorder.snapshot(), [1], "Eviction must not emit a spurious 0-client drop")

            // Stay silent past idle timeout (0.45s) -> idle reaper tears down Client 2
            try await Task.sleep(nanoseconds: 800_000_000)
            try expectEqual(await server.authenticatedConnectionCount, 0, "Idle reaper must disconnect silent zombie client")
            try expectEqual(await server.activeConnectionCount, 0, "Idle reaper must remove stale connection")
            try expectEqual(recorder.snapshot(), [1, 0], "Client count must drop to 0 after idle reap")

            await server.stop()
        }

        print("\nSelfTest Summary: \(passed) passed, \(failed) failed")
        if CommandLine.arguments.contains("--live-smoke") {
            print("\nRunning live read-only Codex CLI smoke check...")
            do {
                let adapter = try CodexAppServerAdapter(timeout: 5)
                let registry = try ProviderAdapterRegistry(adapters: [adapter], approvals: [CodexAppServerAdapter.sourceApproval])
                let obs = try await registry.observe(providerID: "openai", productID: "codex-app-server-rate-limits")
                print("Live CodexAppServerAdapter: status=\(obs.status.rawValue), safeErrorCode=\(obs.safeErrorCode ?? "none"), windows=\(obs.windows.count)")
            } catch {
                print("Live CodexAppServerAdapter error: \(error)")
            }
            do {
                let sessionAdapter = CodexSessionAdapter(timeout: 5)
                let sessions = try await sessionAdapter.observeSessions(at: Date())
                print("Live CodexSessionAdapter: sessions=\(sessions.count)")
            } catch {
                print("Live CodexSessionAdapter error: \(error)")
            }
        }
        if failed > 0 {
            Foundation.exit(1)
        }
    }
}
