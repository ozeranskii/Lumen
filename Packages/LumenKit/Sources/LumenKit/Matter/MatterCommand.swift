import Foundation
import Matter

/// A cluster command for one endpoint, in the form in which `MTRDevice` invokes any
/// command: its fields as a data-value structure, with the attribute values it's expected
/// to set.
///
/// Expected values update the device cache, and with it the interface, at once; Matter.framework
/// rolls them back if the command fails or the device doesn't report them in time.
/// ``DeviceConnection`` sends a command through Matter.framework, and the demo's
/// simulated nodes apply its expected values as a device would report them.
struct MatterCommand {
    /// How long expected values stay in the cache without a report, in milliseconds.
    static let defaultExpectedValueInterval = 5_000

    let endpoint: UInt16
    let cluster: MTRClusterIDType
    let command: MTRCommandIDType
    /// The command's fields: data values by field ID.
    var fields: [UInt8: [String: Any]] = [:]
    /// The attribute values the command sets, each made with ``DataValue/expected(endpoint:cluster:attribute:value:)``.
    var expectedValues: [[String: Any]] = []
    /// How long the expected values hold, in milliseconds.
    var expectedValueInterval = defaultExpectedValueInterval

    /// The fields as the data-value structure that `MTRDevice` takes.
    var commandFields: [String: Any] { DataValue.structure(fields) }

}

// MARK: - Commands

extension MatterCommand {
    /// The Identify cluster's `Identify` command, which makes an endpoint blink.
    ///
    /// The expected `IdentifyTime` lasts as long as the blinking, so it also ends for a
    /// device that doesn't report the attribute.
    static func identify(endpoint: UInt16, seconds: UInt16) -> MatterCommand {
        MatterCommand(
            endpoint: endpoint, cluster: .identifyID, command: .clusterIdentifyCommandIdentifyID,
            fields: [0: DataValue.unsigned(seconds)],
            expectedValues: [
                DataValue.expected(
                    endpoint: endpoint, cluster: .identifyID, attribute: .clusterIdentifyAttributeIdentifyTimeID,
                    value: DataValue.unsigned(seconds))
            ],
            expectedValueInterval: Int(seconds) * 1_000)
    }

    /// The Operational Credentials cluster's `RemoveFabric` command for a fabric index.
    static func removeFabric(index: UInt8) -> MatterCommand {
        MatterCommand(
            endpoint: MatterNode.rootEndpoint, cluster: .operationalCredentialsID,
            command: .clusterOperationalCredentialsCommandRemoveFabricID,
            fields: [0: DataValue.unsigned(index)])
    }

    /// The OTA Software Update Requestor cluster's `AnnounceOTAProvider` command, with the
    /// reason "update available", naming the provider on endpoint 0 of its node.
    static func announceOTAProvider(providerNodeID: UInt64, vendorID: UInt16, requestorEndpoint: UInt16)
        -> MatterCommand
    {
        MatterCommand(
            endpoint: requestorEndpoint, cluster: .otaSoftwareUpdateRequestorID,
            command: .clusterOTASoftwareUpdateRequestorCommandAnnounceOTAProviderID,
            fields: [
                0: DataValue.unsigned(providerNodeID),
                1: DataValue.unsigned(vendorID),
                2: DataValue.unsigned(MTROTASoftwareUpdateRequestorAnnouncementReason.updateAvailable.rawValue),
                4: DataValue.unsigned(MatterNode.rootEndpoint),
            ])
    }
}

extension MTRDevice {
    /// Invokes a command and returns the device's response, an item with an
    /// `MTRCommandPathKey` and, if the response has fields, an `MTRDataKey`.
    func invoke(_ command: MatterCommand) async throws -> [[String: Any]] {
        let expectsValues = !command.expectedValues.isEmpty
        return try await invokeCommand(
            withEndpointID: NSNumber(value: command.endpoint),
            clusterID: NSNumber(value: command.cluster.rawValue),
            commandID: NSNumber(value: command.command.rawValue),
            commandFields: command.commandFields,
            expectedValues: expectsValues ? command.expectedValues : nil,
            expectedValueInterval: expectsValues ? NSNumber(value: command.expectedValueInterval) : nil,
            queue: .main)
    }
}
