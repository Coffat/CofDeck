#if canImport(XCTest)
import Foundation
import XCTest
@testable import CofDeckCore

final class AwarenessModelsTests: XCTestCase {
    func testQuotaPercentageRequiresUpstreamUsageAndLimit() throws {
        let missingUsage = try QuotaWindow(windowID: "week", label: "Weekly", metricKind: .subscriptionAllowance, limit: 100, unit: "requests")
        let valid = try QuotaWindow(windowID: "week", label: "Weekly", metricKind: .subscriptionAllowance, used: 40, limit: 100, unit: "requests")

        XCTAssertNil(missingUsage.usedPercent)
        XCTAssertEqual(valid.usedPercent, 40)
    }

    func testInvalidQuotaValuesAreRejected() {
        XCTAssertThrowsError(try QuotaWindow(windowID: "week", label: "Weekly", metricKind: .subscriptionAllowance, used: -1, limit: 100, unit: "requests"))
        XCTAssertThrowsError(try QuotaWindow(windowID: "week", label: "Weekly", metricKind: .subscriptionAllowance, used: 1, limit: 0, unit: "requests"))
    }

    func testReportedPercentIsPreservedWithoutInventingUsedAndLimit() throws {
        let window = try QuotaWindow(windowID: "primary", label: "Five hour window", metricKind: .subscriptionAllowance, reportedPercent: 62, unit: "percent")
        XCTAssertNil(window.used)
        XCTAssertNil(window.limit)
        XCTAssertEqual(window.usedPercent, 62)
    }

    func testFailedProviderObservationCannotCarryQuotaWindows() throws {
        let window = try QuotaWindow(windowID: "week", label: "Weekly", metricKind: .subscriptionAllowance, used: 4, limit: 10, unit: "requests")
        XCTAssertThrowsError(try ProviderObservation(
            providerID: "claude",
            productID: "claude-code-plan",
            sourceKind: .supportedCLI,
            status: .authenticationRequired,
            observedAt: Date(timeIntervalSince1970: 1_795_862_400),
            windows: [window]
        ))
    }

    func testFreshnessUsesExplicitStaleAfter() throws {
        let observedAt = Date(timeIntervalSince1970: 1_795_862_400)
        let observation = try ProviderObservation(
            providerID: "codex",
            productID: "codex-subscription",
            sourceKind: .manual,
            status: .deferred,
            observedAt: observedAt,
            staleAfter: observedAt.addingTimeInterval(60)
        )

        XCTAssertFalse(observation.isStale(at: observedAt.addingTimeInterval(59)))
        XCTAssertTrue(observation.isStale(at: observedAt.addingTimeInterval(60)))
    }

    func testDecoderRunsModelValidation() throws {
        let invalidJSON = #"{"windowId":"week","label":"Weekly","metricKind":"subscription_allowance","used":-1,"limit":100,"unit":"requests"}"#.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertThrowsError(try decoder.decode(QuotaWindow.self, from: invalidJSON))
    }

    func testAgentObservationDoesNotExposeProgressPercentage() throws {
        let observation = try AgentSessionObservation(
            sessionID: "session-1",
            providerID: "codex",
            sourceKind: .supportedCLI,
            state: .working,
            updatedAt: Date(timeIntervalSince1970: 1_795_862_400),
            confidence: .sourceObserved
        )

        XCTAssertTrue(observation.supportedControls.isEmpty)
    }

    func testCapabilitiesSnapshotPayloadWireCompatibility() throws {
        let observedAt = Date(timeIntervalSince1970: 1_795_862_400)
        let window = try QuotaWindow(
            windowID: "primary",
            label: "5h window",
            metricKind: .subscriptionAllowance,
            reportedPercent: 42,
            unit: "percent"
        )
        let provider = try ProviderObservation(
            providerID: "openai",
            productID: "codex-app-server-rate-limits",
            sourceKind: .supportedCLI,
            status: .available,
            observedAt: observedAt,
            windows: [window]
        )
        let session = try AgentSessionObservation(
            sessionID: "session-1",
            providerID: "codex",
            sourceKind: .supportedCLI,
            state: .working,
            projectLabel: "CofDeck",
            updatedAt: observedAt,
            confidence: .sourceObserved
        )
        let payload = CapabilitiesSnapshotPayload(
            observedAt: observedAt,
            supportedActionIDs: ["app.open", "url.open", "file.open"],
            providerObservations: [provider],
            agentSessions: [session]
        )
        let envelope = MessageEnvelope(type: "capabilities.snapshot", sentAt: observedAt, sequence: 1, payload: payload)
        let data = try ProtocolCodec.encode(envelope)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let encodedPayload = try XCTUnwrap(root["payload"] as? [String: Any])
        let allowedKeys: Set<String> = [
            "observedAt",
            "supportedActionIds",
            "providerObservations",
            "agentSessions",
            "workspaces",
            "promptSnippets",
        ]
        XCTAssertTrue(Set(encodedPayload.keys).isSubset(of: allowedKeys))
        XCTAssertEqual(
            Set(encodedPayload.keys),
            Set(["observedAt", "supportedActionIds", "providerObservations", "agentSessions"])
        )
        let decoded = try ProtocolCodec.decode(MessageEnvelope<CapabilitiesSnapshotPayload>.self, from: data)
        XCTAssertEqual(decoded.payload, payload)
    }
}
#endif
