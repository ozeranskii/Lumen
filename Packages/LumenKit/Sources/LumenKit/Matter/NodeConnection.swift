import Foundation
import Matter

/// How Lumen reads, writes and commands one Matter node.
///
/// Values travel as Matter.framework data-value dictionaries keyed by attribute path, the
/// form `MTRDevice` uses, so ``MatterNode`` and ``LightAccessory`` work the same over any
/// connection. ``DeviceConnection`` is the real one.
@MainActor
protocol NodeConnection: AnyObject {
    /// Whether the node answers on the network.
    var state: MTRDeviceState { get }

    /// Sets the object that receives the node's reports and state changes, or clears it.
    func setObserver(_ observer: (any NodeConnectionObserver)?)

    /// The Descriptor cluster's attributes on every endpoint.
    func descriptorClusters() -> [MTRAttributePath: [String: Any]]

    /// The known values of the attributes that match the paths, each an item with an
    /// `MTRAttributePathKey` and an `MTRDataKey`.
    func readAttributePaths(_ attributePaths: [MTRAttributeRequestPath]) -> [[String: Any]]

    /// Reads every attribute from the node now, from every fabric's point of view.
    func readSnapshot() async throws -> DeviceSnapshot

    /// Writes an attribute; the value counts as current until the node reports otherwise.
    func write(_ value: [String: Any], endpoint: UInt16, cluster: MTRClusterIDType, attribute: MTRAttributeIDType)

    /// Sends a light command to an endpoint.
    func send(_ command: LightCommand, to endpoint: EndpointProfile) async throws

    /// Makes an endpoint blink for the given number of seconds.
    func identify(endpoint: UInt16, seconds: UInt16) async throws

    /// Removes Lumen's fabric from the node.
    func removeFabric() async throws

    /// Tells the node's OTA Software Update Requestor that a provider has an update for it,
    /// so the node asks that provider for the image.
    func announceOTAProvider(providerNodeID: UInt64, vendorID: UInt16, requestorEndpoint: UInt16) async throws
}

/// Receives what a ``NodeConnection`` learns about its node.
@MainActor
protocol NodeConnectionObserver: AnyObject {
    func connection(_ connection: any NodeConnection, didChangeState state: MTRDeviceState)
    func connection(_ connection: any NodeConnection, didReceive report: [[String: Any]])
    /// The node's cached values or its configuration changed as a whole.
    func connectionDidRefresh(_ connection: any NodeConnection)
}

/// A connection to a node through Matter.framework's `MTRDevice`.
///
/// One `MTRDevice` keeps one subscription to the node, caches every attribute in the
/// controller storage and reports changes, including those made by other administrators.
@MainActor
final class DeviceConnection: NodeConnection {
    let device: MTRDevice
    private let nodeID: UInt64
    private var delegate: DeviceDelegate?

    init(nodeID: UInt64, controller: MTRDeviceController) {
        self.nodeID = nodeID
        device = MTRDevice(nodeID: NSNumber(value: nodeID), controller: controller)
    }

    var state: MTRDeviceState { device.state }

    func setObserver(_ observer: (any NodeConnectionObserver)?) {
        if let delegate { device.remove(delegate) }
        delegate = observer.map { DeviceDelegate(connection: self, observer: $0) }
        if let delegate { device.add(delegate, queue: .main) }
    }

    func descriptorClusters() -> [MTRAttributePath: [String: Any]] {
        device.descriptorClusters()
    }

    func readAttributePaths(_ attributePaths: [MTRAttributeRequestPath]) -> [[String: Any]] {
        device.readAttributePaths(attributePaths)
    }

    /// Reads past the cache with an `MTRBaseDevice`; the read isn't filtered by fabric, so
    /// the node can describe the other fabrics it belongs to as well as Lumen's.
    func readSnapshot() async throws -> DeviceSnapshot {
        guard let controller = device.deviceController else { throw LumenError.controllerNotRunning }
        let base = MTRBaseDevice(nodeID: NSNumber(value: nodeID), controller: controller)
        let params = MTRReadParams()
        params.shouldFilterByFabric = false
        let everything = MTRAttributeRequestPath(endpointID: nil, clusterID: nil, attributeID: nil)
        return try await withCheckedThrowingContinuation { continuation in
            base.readAttributePaths(
                [everything], eventPaths: nil, params: params, queue: .global(qos: .userInitiated)
            ) { report, error in
                if let report {
                    continuation.resume(returning: DeviceSnapshot(report: report))
                } else {
                    continuation.resume(throwing: error ?? LumenError.controllerNotRunning)
                }
            }
        }
    }

    func write(_ value: [String: Any], endpoint: UInt16, cluster: MTRClusterIDType, attribute: MTRAttributeIDType) {
        device.writeAttribute(
            withEndpointID: NSNumber(value: endpoint),
            clusterID: NSNumber(value: cluster.rawValue),
            attributeID: NSNumber(value: attribute.rawValue),
            value: value,
            expectedValueInterval: EndpointControl.expectedInterval,
            timedWriteTimeout: nil
        )
    }

    func send(_ command: LightCommand, to endpoint: EndpointProfile) async throws {
        try await EndpointControl(device: device, profile: endpoint).send(command)
    }

    /// The expected `IdentifyTime` lasts as long as the blinking, so it also ends for a
    /// light that doesn't report the attribute.
    func identify(endpoint: UInt16, seconds: UInt16) async throws {
        guard let cluster = MTRClusterIdentify(device: device, endpointID: NSNumber(value: endpoint), queue: .main)
        else { return }
        let params = MTRIdentifyClusterIdentifyParams()
        params.identifyTime = NSNumber(value: seconds)
        let expected = [
            DataValue.expected(
                endpoint: endpoint, cluster: .identifyID, attribute: .clusterIdentifyAttributeIdentifyTimeID,
                value: DataValue.unsigned(seconds))
        ]
        try await cluster.identify(
            with: params, expectedValues: expected, expectedValueInterval: NSNumber(value: Int(seconds) * 1_000))
    }

    /// Sends the Operational Credentials cluster's `RemoveFabric` command for Lumen's
    /// fabric index.
    ///
    /// - Throws: ``LumenError/removalNotConfirmed`` if the node doesn't confirm the
    ///   removal, or the error from sending the command.
    func removeFabric() async throws {
        let indexValue = device.readAttribute(
            withEndpointID: NSNumber(value: MatterNode.rootEndpoint),
            clusterID: NSNumber(value: MTRClusterIDType.operationalCredentialsID.rawValue),
            attributeID: NSNumber(
                value: MTRAttributeIDType.clusterOperationalCredentialsAttributeCurrentFabricIndexID.rawValue),
            params: nil
        )
        guard let index = DataValue.number(indexValue),
            let cluster = MTRClusterOperationalCredentials(
                device: device, endpointID: NSNumber(value: MatterNode.rootEndpoint), queue: .main)
        else { throw LumenError.removalNotConfirmed }
        let params = MTROperationalCredentialsClusterRemoveFabricParams()
        params.fabricIndex = index
        let response = try await cluster.removeFabric(with: params, expectedValues: nil, expectedValueInterval: nil)
        guard response.statusCode.uint8Value == MTROperationalCredentialsNodeOperationalCertStatus.OK.rawValue else {
            throw LumenError.removalNotConfirmed
        }
    }

    /// Sends the OTA Software Update Requestor cluster's `AnnounceOTAProvider` command
    /// with the reason "update available", naming the provider on endpoint 0 of the
    /// given node.
    func announceOTAProvider(providerNodeID: UInt64, vendorID: UInt16, requestorEndpoint: UInt16) async throws {
        guard
            let cluster = MTRClusterOTASoftwareUpdateRequestor(
                device: device, endpointID: NSNumber(value: requestorEndpoint), queue: .main)
        else { throw LumenError.controllerNotRunning }
        let params = MTROTASoftwareUpdateRequestorClusterAnnounceOTAProviderParams()
        params.providerNodeID = NSNumber(value: providerNodeID)
        params.vendorID = NSNumber(value: vendorID)
        params.announcementReason = NSNumber(
            value: MTROTASoftwareUpdateRequestorAnnouncementReason.updateAvailable.rawValue)
        params.endpoint = NSNumber(value: MatterNode.rootEndpoint)
        try await cluster.announceOTAProvider(with: params, expectedValues: nil, expectedValueInterval: nil)
    }
}

/// A device delegate that forwards updates to the connection's observer.
///
/// The delegate is registered on the main queue, so the conformance is main-actor
/// isolated (SE-0470).
@MainActor
private final class DeviceDelegate: NSObject, @MainActor MTRDeviceDelegate {
    unowned let connection: DeviceConnection
    weak var observer: (any NodeConnectionObserver)?

    init(connection: DeviceConnection, observer: any NodeConnectionObserver) {
        self.connection = connection
        self.observer = observer
    }

    func device(_ device: MTRDevice, stateChanged state: MTRDeviceState) {
        observer?.connection(connection, didChangeState: state)
    }

    func device(_ device: MTRDevice, receivedAttributeReport attributeReport: [[String: Any]]) {
        observer?.connection(connection, didReceive: attributeReport)
    }

    func device(_ device: MTRDevice, receivedEventReport eventReport: [[String: Any]]) {}

    func deviceCachePrimed(_ device: MTRDevice) {
        observer?.connectionDidRefresh(connection)
    }

    func deviceConfigurationChanged(_ device: MTRDevice) {
        observer?.connectionDidRefresh(connection)
    }
}
