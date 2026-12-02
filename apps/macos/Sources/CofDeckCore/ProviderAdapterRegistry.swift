import Foundation

public struct ProviderSourceApproval: Sendable, Hashable {
    public let providerID: String
    public let productID: String
    public let sourceKind: ObservationSourceKind
    public let evidenceReference: String

    public init(providerID: String, productID: String, sourceKind: ObservationSourceKind, evidenceReference: String) throws {
        guard !evidenceReference.isEmpty, evidenceReference.utf8.count <= 512 else {
            throw ProviderRegistryError.invalidApprovalReference
        }
        self.providerID = providerID
        self.productID = productID
        self.sourceKind = sourceKind
        self.evidenceReference = evidenceReference
    }
}

public struct ProviderAdapterDescriptor: Sendable, Equatable {
    public let providerID: String
    public let productID: String
    public let sourceKind: ObservationSourceKind

    public init(providerID: String, productID: String, sourceKind: ObservationSourceKind) throws {
        guard isValidProviderID(providerID), !productID.isEmpty, productID.utf8.count <= 80 else {
            throw ProviderRegistryError.invalidDescriptor
        }
        self.providerID = providerID
        self.productID = productID
        self.sourceKind = sourceKind
    }
}

public protocol ProviderUsageAdapter: Sendable {
    var descriptor: ProviderAdapterDescriptor { get }
    func observe(at now: Date) async throws -> ProviderObservation
}

public enum ProviderRegistryError: Error, Equatable, Sendable {
    case invalidApprovalReference
    case invalidDescriptor
    case sourceNotApproved
    case duplicateProvider
    case providerNotRegistered
    case observationIdentityMismatch
}

/// Contains only source-reviewed adapters. No browser-cookie, private-endpoint,
/// or arbitrary-command strategy is implied by registering a provider.
public struct ProviderAdapterRegistry: Sendable {
    private let adapters: [String: any ProviderUsageAdapter]

    public init(adapters: [any ProviderUsageAdapter], approvals: Set<ProviderSourceApproval>) throws {
        var registered: [String: any ProviderUsageAdapter] = [:]
        for adapter in adapters {
            let descriptor = adapter.descriptor
            let key = Self.key(providerID: descriptor.providerID, productID: descriptor.productID)
            guard approvals.contains(where: {
                $0.providerID == descriptor.providerID &&
                $0.productID == descriptor.productID &&
                $0.sourceKind == descriptor.sourceKind
            }) else {
                throw ProviderRegistryError.sourceNotApproved
            }
            guard registered[key] == nil else { throw ProviderRegistryError.duplicateProvider }
            registered[key] = adapter
        }
        self.adapters = registered
    }

    public var registeredProviderCount: Int { adapters.count }

    public func observe(providerID: String, productID: String, at now: Date = Date()) async throws -> ProviderObservation {
        guard let adapter = adapters[Self.key(providerID: providerID, productID: productID)] else {
            throw ProviderRegistryError.providerNotRegistered
        }
        let descriptor = adapter.descriptor
        let observation = try await adapter.observe(at: now)
        guard observation.providerID == descriptor.providerID,
              observation.productID == descriptor.productID,
              observation.sourceKind == descriptor.sourceKind else {
            throw ProviderRegistryError.observationIdentityMismatch
        }
        return observation
    }

    private static func key(providerID: String, productID: String) -> String {
        "\(providerID):\(productID)"
    }
}
