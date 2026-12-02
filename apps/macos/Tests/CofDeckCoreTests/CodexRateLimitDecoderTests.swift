#if canImport(XCTest)
import Foundation
import XCTest
@testable import CofDeckCore

final class CodexRateLimitDecoderTests: XCTestCase {
    func testDecodesOnlyProviderReportedPercentAndReset() throws {
        let payload = #"{"result":{"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":35,"windowDurationMins":300,"resetsAt":1795862400},"secondary":{"usedPercent":81,"windowDurationMins":10080}}}}}"#.data(using: .utf8)!
        let observation = try CodexRateLimitDecoder.decode(payload, observedAt: Date(timeIntervalSince1970: 1_795_000_000))
        XCTAssertEqual(observation.providerID, "openai")
        XCTAssertEqual(observation.status, .available)
        XCTAssertEqual(observation.windows.count, 2)
        XCTAssertEqual(observation.windows.first?.windowID, "codex-primary")
        XCTAssertEqual(observation.windows.last?.windowID, "codex-secondary")
        XCTAssertEqual(observation.windows.first?.usedPercent, 35)
        XCTAssertNil(observation.windows.first?.used)
        XCTAssertNotNil(observation.windows.first?.resetsAt)
    }

    func testRejectsUnknownResponseShape() {
        XCTAssertThrowsError(try CodexRateLimitDecoder.decode(#"{"result":{}}"#.data(using: .utf8)!))
    }
}
#endif
