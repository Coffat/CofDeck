#if canImport(XCTest)
import Foundation
import XCTest
@testable import CofDeckCore

final class ProviderAdapterRegistryTests: XCTestCase {
    func testRejectsAdapterWithoutMatchingSourceApproval() throws {
        let adapter = try StubProviderAdapter(providerID: "codex", reportedProviderID: "codex")
        XCTAssertThrowsError(try ProviderAdapterRegistry(adapters: [adapter], approvals: [])) { error in
            XCTAssertEqual(error as? ProviderRegistryError, .sourceNotApproved)
        }
    }

    func testAcceptsAdapterOnlyForApprovedProviderProductAndSource() throws {
        let adapter = try StubProviderAdapter(providerID: "codex", reportedProviderID: "codex")
        let approval = try ProviderSourceApproval(
            providerID: "codex",
            productID: "codex-api",
            sourceKind: .officialAPI,
            evidenceReference: "https://platform.openai.com/docs"
        )
        let registry = try ProviderAdapterRegistry(adapters: [adapter], approvals: [approval])

        XCTAssertEqual(registry.registeredProviderCount, 1)
    }

    func testRejectsObservationWhoseIdentityDoesNotMatchAdapter() async throws {
        let adapter = try StubProviderAdapter(providerID: "codex", reportedProviderID: "claude")
        let approval = try ProviderSourceApproval(
            providerID: "codex",
            productID: "codex-api",
            sourceKind: .officialAPI,
            evidenceReference: "https://platform.openai.com/docs"
        )
        let registry = try ProviderAdapterRegistry(adapters: [adapter], approvals: [approval])

        do {
            _ = try await registry.observe(providerID: "codex", productID: "codex-api", at: Date(timeIntervalSince1970: 1_795_862_400))
            XCTFail("Expected identity mismatch")
        } catch {
            XCTAssertEqual(error as? ProviderRegistryError, .observationIdentityMismatch)
        }
    }
}

private struct StubProviderAdapter: ProviderUsageAdapter {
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
#endif
