#if canImport(XCTest)
import Foundation
import XCTest
@testable import CofDeckCore

final class CofDeckV2Tests: XCTestCase {
    func testCodexBarAdapterDecodesMultiWindowAndStripsEmail() throws {
        let json = """
        [
          {
            "provider": "claude",
            "source": "oauth",
            "accountEmail": "secret-user@example.com",
            "identity": { "email": "secret-user@example.com" },
            "usage": {
              "updatedAt": "2026-11-28T18:00:00Z",
              "accountEmail": "secret-user@example.com",
              "primary": { "usedPercent": 24.5, "windowMinutes": 300, "resetsAt": "2026-11-28T23:00:00Z" },
              "secondary": { "usedPercent": 61, "windowMinutes": 10080, "resetsAt": "2026-12-05T00:00:00Z" }
            }
          }
        ]
        """.data(using: .utf8)!

        let obs = try CodexBarAdapter.decode(json, providerID: "claude", observedAt: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(obs.providerID, "claude")
        XCTAssertEqual(obs.productID, "codexbar-usage")
        XCTAssertEqual(obs.status, .available)
        XCTAssertEqual(obs.windows.count, 2)
        XCTAssertEqual(obs.windows[0].windowID, "claude-primary")
        XCTAssertEqual(obs.windows[0].usedPercent, 24.5)
        XCTAssertEqual(obs.windows[1].windowID, "claude-secondary")

        let encoded = String(data: try JSONEncoder().encode(obs), encoding: .utf8) ?? ""
        XCTAssertFalse(encoded.contains("secret-user@example.com"))
    }

    func testCodexBarAdapterErrorMapping() throws {
        let authJSON = #"[{"provider":"gemini","error":{"code":1,"message":"OAuth credentials not found. Please sign in.","kind":"provider"}}]"#.data(using: .utf8)!
        let authObs = try CodexBarAdapter.decode(authJSON, providerID: "gemini")
        XCTAssertEqual(authObs.status, .authenticationRequired)
        XCTAssertEqual(authObs.safeErrorCode, "CLI_AUTH_REQUIRED")

        let appJSON = #"[{"provider":"antigravity","error":{"code":1,"message":"Antigravity not detected. Launch Antigravity first.","kind":"provider"}}]"#.data(using: .utf8)!
        let appObs = try CodexBarAdapter.decode(appJSON, providerID: "antigravity")
        XCTAssertEqual(appObs.status, .unavailable)
        XCTAssertEqual(appObs.safeErrorCode, "APP_NOT_RUNNING")
    }

    func testDeckConfigStorePersistenceAndValidation() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cofdeck-v2-xctest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("deck-config.json")
        let apps = [
            MacAppCatalogEntry(bundleID: "com.apple.finder", displayName: "Finder", appPath: "/System/Library/CoreServices/Finder.app", iconHash: "abc"),
            MacAppCatalogEntry(bundleID: "com.apple.Terminal", displayName: "Terminal", appPath: "/System/Applications/Utilities/Terminal.app", iconHash: "def"),
        ]
        let store = try DeckConfigStore(storageURL: storeURL, installedApps: apps)
        let initial = await store.currentConfig()
        XCTAssertTrue(initial.tiles.contains(where: { $0.arguments["bundleID"] == "com.apple.finder" }))
        XCTAssertTrue(initial.tiles.contains(where: { $0.arguments["bundleID"] == "com.apple.Terminal" }))

        let reloaded = try DeckConfigStore(storageURL: storeURL)
        let reloadedConfig = await reloaded.currentConfig()
        XCTAssertEqual(reloadedConfig.tiles, initial.tiles)
    }

    func testUnauthorizedDeviceUsesGatewayErrorEnvelope() async throws {
        let trustStore = try DeviceTrustStore()
        let router = GatewayMessageRouter(trustStore: trustStore)
        let now = Date(timeIntervalSince1970: 1_800_000_200)

        let challenge = try await trustStore.beginChallenge(now: now)
        _ = try await trustStore.approvePairing(
            challengeID: challenge.challengeID,
            pin: challenge.pin,
            nonce: challenge.nonce,
            deviceID: "known-phone",
            deviceName: "Pixel",
            now: now
        )

        // 1. Unknown device -> gateway.error + UNAUTHORIZED_DEVICE
        let unknownAuth = try ProtocolCodec.encode(MessageEnvelope(
            type: "auth.authenticate",
            sentAt: now,
            payload: GatewayAuthenticatePayload(deviceID: "unknown-phone", token: "bad-token", timestamp: now, nonce: "n-1")
        ))
        let unknownOutcome = await router.handleFrame(unknownAuth, session: GatewayConnectionSession(), now: now)
        XCTAssertTrue(unknownOutcome.shouldClose)
        let unknownDecoded = try ProtocolCodec.decode(MessageEnvelope<GatewayErrorPayload>.self, from: unknownOutcome.outboundFrames[0])
        XCTAssertEqual(unknownDecoded.type, "gateway.error")
        XCTAssertEqual(unknownDecoded.payload.code, "UNAUTHORIZED_DEVICE")

        // 2. Invalid signature/token for known device -> gateway.error + UNAUTHORIZED_DEVICE
        let badTokenAuth = try ProtocolCodec.encode(MessageEnvelope(
            type: "auth.authenticate",
            sentAt: now,
            payload: GatewayAuthenticatePayload(deviceID: "known-phone", token: "wrong-token", timestamp: now, nonce: "n-2")
        ))
        let badTokenOutcome = await router.handleFrame(badTokenAuth, session: GatewayConnectionSession(), now: now)
        XCTAssertTrue(badTokenOutcome.shouldClose)
        let badTokenDecoded = try ProtocolCodec.decode(MessageEnvelope<GatewayErrorPayload>.self, from: badTokenOutcome.outboundFrames[0])
        XCTAssertEqual(badTokenDecoded.type, "gateway.error")
        XCTAssertEqual(badTokenDecoded.payload.code, "UNAUTHORIZED_DEVICE")

        // 3. Unauthenticated request -> gateway.error + UNAUTHORIZED_DEVICE
        let unauthReq = try ProtocolCodec.encode(MessageEnvelope(
            type: "snapshot.request",
            sentAt: now,
            payload: GatewayEmptyPayload()
        ))
        let unauthOutcome = await router.handleFrame(unauthReq, session: GatewayConnectionSession(), now: now)
        XCTAssertTrue(unauthOutcome.shouldClose)
        let unauthDecoded = try ProtocolCodec.decode(MessageEnvelope<GatewayErrorPayload>.self, from: unauthOutcome.outboundFrames[0])
        XCTAssertEqual(unauthDecoded.type, "gateway.error")
        XCTAssertEqual(unauthDecoded.payload.code, "UNAUTHORIZED_DEVICE")
    }
}
#endif
