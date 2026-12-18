import Foundation
import Matter
import Observation
import os

/// A Matter node on Lumen's fabric and the lights on its endpoints.
///
/// The node has one ``NodeConnection``, so a bridge with many lights costs one
/// subscription. The node routes each report to the light on the report's endpoint, and
/// finds its lights again whenever the node's Descriptor cluster changes, as when a bridge
/// adds a light.
@MainActor
@Observable
final class MatterNode {
    /// The root endpoint, which holds the node's utility clusters such as Basic Information
    /// and Operational Credentials.
    nonisolated static let rootEndpoint: UInt16 = 0
    /// The most bytes of UTF-8 that the Basic Information cluster's `NodeLabel` holds.
    nonisolated static let nodeLabelMaxBytes = 32

    let nodeID: UInt64
    private(set) var reachability: LightAccessory.Reachability = .unknown
    /// Details from the node's Basic Information cluster.
    private(set) var info = LightAccessory.Info()
    private(set) var nodeLabel: String?
    /// The node's lights, in endpoint order.
    private(set) var lights: [LightAccessory] = []
    /// A Boolean value that indicates whether the node is a bridge, whose lights each have
    /// their own name and details.
    private(set) var isBridge = false
    /// The node's product, from the Basic Information cluster, once it's known.
    private(set) var product: ProductIdentity?
    /// The endpoint of the node's OTA Software Update Requestor cluster, if it can update
    /// its firmware over Matter.
    private(set) var otaRequestorEndpoint: UInt16?
    /// Where the node's firmware update stands.
    var firmware: FirmwareStatus = .unknown

    /// A product's identity and the software version it runs, from the Basic Information
    /// cluster.
    struct ProductIdentity: Equatable {
        var vendorID: UInt16?
        var productID: UInt16?
        var softwareVersion: UInt32?
    }

    /// Called after the set of lights changes.
    @ObservationIgnored var onLightsChanged: (() -> Void)?
    /// Called after the node reports new state or its reachability changes.
    @ObservationIgnored var onUpdate: (() -> Void)?
    @ObservationIgnored let connection: any NodeConnection

    convenience init(nodeID: UInt64, controller: MTRDeviceController) {
        self.init(nodeID: nodeID, connection: DeviceConnection(nodeID: nodeID, controller: controller))
    }

    init(nodeID: UInt64, connection: any NodeConnection) {
        self.nodeID = nodeID
        self.connection = connection
        connection.setObserver(self)
        refresh()
    }

    /// Stops receiving updates from the node and lets go of its lights.
    func detach() {
        connection.setObserver(nil)
        lights = []
    }

    /// The light's position among the node's lights, counting from 1.
    func position(of light: LightAccessory) -> Int {
        (lights.firstIndex { $0 === light } ?? 0) + 1
    }

    /// Stores a name on the node, so every Matter controller shows the same name.
    ///
    /// The name goes to the Basic Information cluster's `NodeLabel`, which holds up to 32 bytes.
    func rename(_ newName: String) {
        let label = Self.label(from: newName)
        nodeLabel = label
        connection.write(
            DataValue.utf8String(label), endpoint: Self.rootEndpoint, cluster: .basicInformationID,
            attribute: .clusterBasicInformationAttributeNodeLabelID)
    }

    /// Tells the node that Lumen has a firmware update for it.
    func announceOTAProvider(providerNodeID: UInt64, vendorID: UInt16) async throws {
        guard let otaRequestorEndpoint else { throw FirmwareError.deviceDidNotAsk }
        try await connection.announceOTAProvider(
            providerNodeID: providerNodeID, vendorID: vendorID, requestorEndpoint: otaRequestorEndpoint)
    }

    /// Removes Lumen's fabric from the node with the Operational Credentials cluster's
    /// `RemoveFabric` command, which removes all of the node's lights from Lumen.
    ///
    /// Other administrators, such as Apple Home, keep the node.
    /// - Throws: ``LumenError/removalNotConfirmed`` if the node doesn't confirm the
    ///   removal, or the error from sending the command.
    func leaveFabric() async throws {
        try await connection.removeFabric()
    }

    /// Trims a name to the ``nodeLabelMaxBytes`` that `NodeLabel` holds, without splitting a
    /// character.
    nonisolated static func label(from name: String) -> String {
        var trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.utf8.count > nodeLabelMaxBytes { trimmed.removeLast() }
        return trimmed
    }

    // MARK: - State

    /// Finds the node's lights and updates every value from the `MTRDevice` attribute cache.
    private func refresh() {
        updateLights()
        let path = MTRAttributeRequestPath(
            endpointID: NSNumber(value: Self.rootEndpoint),
            clusterID: NSNumber(value: Cluster.basicInformationID.rawValue),
            attributeID: nil
        )
        apply(report: connection.readAttributePaths([path]))
        for light in lights { light.refreshFromCache() }
        stateChanged(connection.state)
    }

    /// Creates a light for each endpoint the Descriptor cluster lists, and drops lights
    /// whose endpoints are gone.
    private func updateLights() {
        let endpoints = Self.endpoints(fromDescriptors: connection.descriptorClusters())
        isBridge = endpoints.contains { $0.deviceTypes.contains(MatterDeviceType.aggregator) }
        otaRequestorEndpoint =
            endpoints
            .filter { $0.serverClusters.contains(Cluster.otaSoftwareUpdateRequestorID.rawValue) }
            .map(\.endpoint).min()
        let found = EndpointDescription.lights(in: endpoints)
        let existing = Dictionary(uniqueKeysWithValues: lights.map { ($0.endpoint, $0) })
        let updated = found.map { description in
            let light =
                existing[description.endpoint]
                ?? LightAccessory(id: LightID(nodeID: nodeID, endpoint: description.endpoint), node: self)
            let bridgedNodeEndpoint = light.bridgedNodeEndpoint
            light.update(description: description)
            if existing[description.endpoint] == nil || light.bridgedNodeEndpoint != bridgedNodeEndpoint {
                light.refreshFromCache()
            }
            return light
        }
        guard updated.map(\.endpoint) != lights.map(\.endpoint) else { return }
        lights = updated
        onLightsChanged?()
    }

    /// Groups the Descriptor cluster's server lists and device type lists by endpoint.
    nonisolated static func endpoints(fromDescriptors descriptors: [MTRAttributePath: [String: Any]])
        -> [EndpointDescription]
    {
        var result: [UInt16: EndpointDescription] = [:]
        for (path, value) in descriptors {
            let endpoint = path.endpoint.uint16Value
            var description = result[endpoint] ?? EndpointDescription(endpoint: endpoint)
            switch path.attribute.uint32Value {
            case Attribute.clusterDescriptorAttributeServerListID.rawValue:
                description.serverClusters = Set(DataValue.numberArray(value).map(\.uint32Value))
            case Attribute.clusterDescriptorAttributeDeviceTypeListID.rawValue:
                // DeviceTypeStruct: field 0 is the device type, field 1 its revision.
                description.deviceTypes = Set(
                    DataValue.structArray(value).compactMap { DataValue.number($0[0])?.uint32Value })
            case Attribute.clusterDescriptorAttributePartsListID.rawValue:
                description.parts = Set(DataValue.numberArray(value).map(\.uint16Value))
            default:
                continue
            }
            result[endpoint] = description
        }
        return Array(result.values)
    }

    private func stateChanged(_ state: MTRDeviceState) {
        reachability =
            switch state {
            case .reachable: .reachable
            case .unreachable: .unreachable
            default: .unknown
            }
        onUpdate?()
    }

    private func receive(report: [[String: Any]]) {
        apply(report: report)
        onUpdate?()
    }

    private func apply(report: [[String: Any]]) {
        var descriptorChanged = false
        for item in report {
            guard let path = item[MTRAttributePathKey] as? MTRAttributePath else { continue }
            let endpoint = path.endpoint.uint16Value
            let cluster = path.cluster.uint32Value
            let value = item[MTRDataKey] as? [String: Any]
            if cluster == Cluster.descriptorID.rawValue {
                descriptorChanged = true
            } else if endpoint == Self.rootEndpoint, cluster == Cluster.basicInformationID.rawValue {
                applyBasicInformation(attribute: path.attribute.uint32Value, value: value)
            } else if cluster == Cluster.bridgedDeviceBasicInformationID.rawValue {
                // A bridged device composed of several endpoints keeps it on its Bridged Node endpoint.
                for light in lights where light.bridgedNodeEndpoint == endpoint {
                    light.apply(cluster: cluster, attribute: path.attribute.uint32Value, value: value)
                }
            } else if let light = lights.first(where: { $0.endpoint == endpoint }) {
                light.apply(cluster: cluster, attribute: path.attribute.uint32Value, value: value)
            }
        }
        if descriptorChanged { updateLights() }
    }

    private func applyBasicInformation(attribute: UInt32, value: [String: Any]?) {
        let text = DataValue.string(value)
        switch attribute {
        case Attribute.clusterBasicInformationAttributeVendorNameID.rawValue: info.vendor = text
        case Attribute.clusterBasicInformationAttributeProductNameID.rawValue: info.product = text
        case Attribute.clusterBasicInformationAttributeNodeLabelID.rawValue: nodeLabel = text
        case Attribute.clusterBasicInformationAttributeSoftwareVersionStringID.rawValue: info.firmware = text
        case Attribute.clusterBasicInformationAttributeSerialNumberID.rawValue: info.serial = text
        case Attribute.clusterBasicInformationAttributeVendorIDID.rawValue:
            update(product: \.vendorID, to: DataValue.number(value)?.uint16Value)
        case Attribute.clusterBasicInformationAttributeProductIDID.rawValue:
            update(product: \.productID, to: DataValue.number(value)?.uint16Value)
        case Attribute.clusterBasicInformationAttributeSoftwareVersionID.rawValue:
            let version = DataValue.number(value)?.uint32Value
            update(product: \.softwareVersion, to: version)
            if let version { firmwareVersionChanged(to: version) }
        default: break
        }
    }

    private func update<Value>(product keyPath: WritableKeyPath<ProductIdentity, Value?>, to value: Value?) {
        var identity = product ?? ProductIdentity()
        identity[keyPath: keyPath] = value
        product = identity
    }

    /// Marks an update done once the node reports the new version, which it does after it
    /// restarts on the new firmware.
    private func firmwareVersionChanged(to version: UInt32) {
        switch firmware {
        case .waitingForDevice(let update), .transferring(let update, _), .installing(let update):
            if version >= update.softwareVersion { firmware = .updated(update) }
        case .available(let update):
            if version >= update.softwareVersion { firmware = .upToDate }
        default:
            break
        }
    }
}

extension MatterNode: NodeConnectionObserver {
    func connection(_ connection: any NodeConnection, didChangeState state: MTRDeviceState) {
        stateChanged(state)
    }

    func connection(_ connection: any NodeConnection, didReceive report: [[String: Any]]) {
        receive(report: report)
    }

    func connectionDidRefresh(_ connection: any NodeConnection) {
        refresh()
    }
}

private typealias Cluster = MTRClusterIDType
private typealias Attribute = MTRAttributeIDType
