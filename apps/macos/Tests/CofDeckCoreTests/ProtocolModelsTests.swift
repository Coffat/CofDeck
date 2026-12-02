#if canImport(XCTest)
import XCTest
@testable import CofDeckCore

final class ProtocolModelsTests: XCTestCase {
    func testEnvelopeUsesProtocolFieldNamesAndISO8601Dates() throws {
        let request = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])
        let envelope = MessageEnvelope(type: "action.request", payload: request)
        let data = try ProtocolCodec.encode(envelope)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertNotNil(object["messageId"])
        XCTAssertNil(object["messageID"])
        XCTAssertTrue((object["sentAt"] as? String)?.contains("T") == true)

        let decoded = try ProtocolCodec.decode(MessageEnvelope<ActionRequest>.self, from: data)
        XCTAssertEqual(decoded.payload.actionID, "app.open")
        XCTAssertEqual(decoded.messageID, envelope.messageID)
    }
}
#endif
