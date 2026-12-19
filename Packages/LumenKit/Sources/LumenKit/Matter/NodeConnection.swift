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
    /// Sends a command to the node and returns its response.
    typealias Invoke = @MainActor (MatterCommand) async throws -> [[String: Any]]

    let device: MTRDevice
    private let nodeID: UInt64
    private let invoke: Invoke
    private var delegate: DeviceDelegate?

    /// Creates a connection to a node on the controller's fabric.
    ///
    /// - Parameter invoke: Sends each command; by default, the node's `MTRDevice` does.
    ///   Tests answer for a node that isn't there.
    init(nodeID: UInt64, controller: MTRDeviceController, invoke: Invoke? = nil) {
        self.nodeID = nodeID
        let device = MTRDevice(nodeID: NSNumber(value: nodeID), controller: controller)
        self.device = device
        self.invoke = invoke ?? { try await device.invoke($0) }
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
            expectedValueInterval: NSNumber(value: MatterCommand.defaultExpectedValueInterval),
            timedWriteTimeout: nil
        )
    }

    func send(_ command: LightCommand, to endpoint: EndpointProfile) async throws {
        guard let command = endpoint.command(for: command) else { return }
        _ = try await invoke(command)
    }

    func identify(endpoint: UInt16, seconds: UInt16) async throws {
        _ = try await invoke(.identify(endpoint: endpoint, seconds: seconds))
    }

    /// Sends the Operational Credentials cluster's `RemoveFabric` command for Lumen's
    /// fabric index.
    ///
    /// - Throws: ``LumenError/removalNotConfirmed`` if the node doesn't confirm the
    ///   removal, or the error from sending the command.
    func removeFabric() async throws {
        let index = device.readAttribute(
            withEndpointID: NSNumber(value: MatterNode.rootEndpoint),
            clusterID: NSNumber(value: MTRClusterIDType.operationalCredentialsID.rawValue),
            attributeID: NSNumber(
                value: MTRAttributeIDType.clusterOperationalCredentialsAttributeCurrentFabricIndexID.rawValue),
            params: nil
        )
        guard let index = DataValue.number(index) else { throw LumenError.removalNotConfirmed }
        let response = try await invoke(.removeFabric(index: index.uint8Value))
        // The node answers with an NOCResponse, whose first field is the status.
        let status = DataValue.number(DataValue.field(0, of: response.first?[MTRDataKey] as? [String: Any]))
        guard status?.uint8Value == MTROperationalCredentialsNodeOperationalCertStatus.OK.rawValue else {
            throw LumenError.removalNotConfirmed
        }
    }

    func announceOTAProvider(providerNodeID: UInt64, vendorID: UInt16, requestorEndpoint: UInt16) async throws {
        _ = try await invoke(
            .announceOTAProvider(
                providerNodeID: providerNodeID, vendorID: vendorID, requestorEndpoint: requestorEndpoint))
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
