#if canImport(XCTest)
import XCTest
@testable import CofDeckCore

final class ActionRegistryTests: XCTestCase {
    func testRejectsUnknownAction() {
        let request = ActionRequest(actionID: "shell.execute", arguments: ["command": "open -a Finder"])
        XCTAssertEqual(ActionRegistry.core.validate(request, authorized: true), .unknownAction)
    }

    func testRejectsUnpairedDeviceBeforeActionLookup() {
        let request = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])
        XCTAssertEqual(ActionRegistry.core.validate(request, authorized: false), .unauthorizedDevice)
    }

    func testRejectsUnexpectedArguments() {
        let request = ActionRequest(actionID: "app.open", arguments: [
            "bundleID": "com.apple.finder",
            "shell": "; rm -rf ~",
        ])
        XCTAssertEqual(ActionRegistry.core.validate(request, authorized: true), .invalidArguments)
    }

    func testAcceptsRegisteredTypedApplicationAction() {
        let request = ActionRequest(actionID: "app.open", arguments: ["bundleID": "com.apple.finder"])
        XCTAssertNil(ActionRegistry.core.validate(request, authorized: true))

        let terminalWithSession = ActionRequest(actionID: "app.open", arguments: [
            "bundleID": "com.apple.Terminal",
            "sessionId": "thr_123",
        ])
        XCTAssertNil(ActionRegistry.core.validate(terminalWithSession, authorized: true))
    }

    func testRejectsControlCharactersInArguments() {
        let request = ActionRequest(actionID: "url.open", arguments: ["url": "https://example.com\nmalicious"])
        XCTAssertEqual(ActionRegistry.core.validate(request, authorized: true), .invalidArguments)
    }
}
#endif
