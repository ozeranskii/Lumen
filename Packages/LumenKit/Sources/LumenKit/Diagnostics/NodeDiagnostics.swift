import Foundation
import Matter

extension MatterNode {
    /// Every attribute in the connection's cache, which the node's subscription keeps current.
    func cachedSnapshot() -> DeviceSnapshot {
        DeviceSnapshot(report: connection.readAttributePaths([Self.everyAttribute]))
    }

    /// Reads every attribute from the device now, without the cache.
    ///
    /// The read isn't filtered by fabric, so the device can describe the other fabrics it
    /// belongs to as well as Lumen's.
    func readSnapshot() async throws -> DeviceSnapshot {
        try await connection.readSnapshot()
    }

    private static let everyAttribute = MTRAttributeRequestPath(endpointID: nil, clusterID: nil, attributeID: nil)
}

extension LightAccessory {
    /// Everything the light's device reports, as Lumen last received it.
    ///
    /// Lights that share a device, such as a bridge's lights, share its diagnostics.
    public func cachedDiagnostics() -> DeviceSnapshot {
        node.cachedSnapshot()
    }

    /// Reads everything the light's device reports now.
    /// - Throws: The error from the read, for example when the device doesn't respond.
    public func readDiagnostics() async throws -> DeviceSnapshot {
        try await node.readSnapshot()
    }
}
