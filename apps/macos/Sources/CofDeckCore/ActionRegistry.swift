import Foundation

public enum ActionFailure: Error, Equatable, Sendable {
    case unknownAction
    case invalidArguments
    case unauthorizedDevice
}

public enum ActionState: String, Codable, Sendable {
    case rejected
    case running
    case succeeded
    case failed
    case cancelled
    case timedOut = "timed_out"
}

public struct ActionResult: Codable, Sendable, Equatable {
    public let requestID: UUID
    public let actionID: String
    public let state: ActionState
    public let resultCode: String
    public let message: String
    public let observedAt: Date?

    private enum CodingKeys: String, CodingKey {
        case requestID = "requestId"
        case actionID = "actionId"
        case state
        case resultCode
        case message
        case observedAt
    }

    public init(
        requestID: UUID,
        actionID: String,
        state: ActionState,
        resultCode: String,
        message: String,
        observedAt: Date? = nil
    ) {
        self.requestID = requestID
        self.actionID = actionID
        self.state = state
        self.resultCode = resultCode
        self.message = message
        self.observedAt = observedAt
    }
}

public struct ActionDefinition: Sendable {
    public let id: String
    public let requiredArguments: Set<String>
    public let optionalArguments: Set<String>
    public let maximumValueLength: Int
    public let requiresConfirmation: Bool

    public init(
        id: String,
        requiredArguments: Set<String>,
        optionalArguments: Set<String> = [],
        maximumValueLength: Int = 512,
        requiresConfirmation: Bool = false
    ) {
        self.id = id
        self.requiredArguments = requiredArguments
        self.optionalArguments = optionalArguments
        self.maximumValueLength = maximumValueLength
        self.requiresConfirmation = requiresConfirmation
    }

    public func validate(_ arguments: [String: String]) -> Bool {
        let keys = Set(arguments.keys)
        guard requiredArguments.isSubset(of: keys), keys.isSubset(of: requiredArguments.union(optionalArguments)) else {
            return false
        }
        return arguments.allSatisfy { key, value in
            !key.isEmpty && value.utf8.count <= maximumValueLength && !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        }
    }
}

public struct ActionRegistry: Sendable {
    private let definitions: [String: ActionDefinition]

    public init(definitions: [ActionDefinition]) {
        self.definitions = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
    }

    public func definition(for actionID: String) -> ActionDefinition? {
        definitions[actionID]
    }

    public func validate(_ request: ActionRequest, authorized: Bool) -> ActionFailure? {
        guard authorized else { return .unauthorizedDevice }
        guard let definition = definitions[request.actionID] else { return .unknownAction }
        guard definition.validate(request.arguments) else { return .invalidArguments }
        return nil
    }

    public static let core = ActionRegistry(definitions: [
        ActionDefinition(id: "app.open", requiredArguments: ["bundleID"], optionalArguments: ["sessionId"], maximumValueLength: 255),
        ActionDefinition(id: "url.open", requiredArguments: ["url"], maximumValueLength: 2_048),
        ActionDefinition(id: "file.open", requiredArguments: ["bookmarkID"], maximumValueLength: 128),
    ])
}
