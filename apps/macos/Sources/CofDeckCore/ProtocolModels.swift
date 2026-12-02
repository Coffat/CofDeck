import Foundation

public struct MessageEnvelope<Payload: Codable & Sendable>: Codable, Sendable {
    public let protocolVersion: String
    public let schemaVersion: Int
    public let messageID: UUID
    public let type: String
    public let sentAt: Date
    public let sessionID: String?
    public let sequence: UInt64?
    public let payload: Payload

    private enum CodingKeys: String, CodingKey {
        case protocolVersion
        case schemaVersion
        case messageID = "messageId"
        case type
        case sentAt
        case sessionID = "sessionId"
        case sequence
        case payload
    }

    public init(
        protocolVersion: String = "1.0",
        schemaVersion: Int = 1,
        messageID: UUID = UUID(),
        type: String,
        sentAt: Date = Date(),
        sessionID: String? = nil,
        sequence: UInt64? = nil,
        payload: Payload
    ) {
        self.protocolVersion = protocolVersion
        self.schemaVersion = schemaVersion
        self.messageID = messageID
        self.type = type
        self.sentAt = sentAt
        self.sessionID = sessionID
        self.sequence = sequence
        self.payload = payload
    }
}

public enum ConnectionState: String, Codable, Sendable {
    case disconnected
    case pairingRequired = "pairing_required"
    case connecting
    case connected
    case stale
}

public struct DeviceSnapshot: Codable, Sendable, Equatable {
    public let displayName: String
    public let connectionState: ConnectionState
    public let observedAt: Date

    public init(displayName: String, connectionState: ConnectionState, observedAt: Date) {
        self.displayName = displayName
        self.connectionState = connectionState
        self.observedAt = observedAt
    }
}

public struct ActionRequest: Codable, Sendable, Equatable {
    public let requestID: UUID
    public let actionID: String
    public let arguments: [String: String]
    public let idempotencyKey: UUID
    public let requestedAt: Date

    private enum CodingKeys: String, CodingKey {
        case requestID = "requestId"
        case actionID = "actionId"
        case arguments
        case idempotencyKey
        case requestedAt
    }

    public init(
        requestID: UUID = UUID(),
        actionID: String,
        arguments: [String: String] = [:],
        idempotencyKey: UUID = UUID(),
        requestedAt: Date = Date()
    ) {
        self.requestID = requestID
        self.actionID = actionID
        self.arguments = arguments
        self.idempotencyKey = idempotencyKey
        self.requestedAt = requestedAt
    }
}

public enum ProtocolCodec {
    public static func encode<Payload: Codable & Sendable>(_ envelope: MessageEnvelope<Payload>) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(envelope)
    }

    public static func decode<Payload: Codable & Sendable>(
        _ type: MessageEnvelope<Payload>.Type,
        from data: Data
    ) throws -> MessageEnvelope<Payload> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }
}
