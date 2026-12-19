#if DEBUG
    import Foundation
    import Matter

    /// An in-memory Matter node for the demo.
    ///
    /// It keeps attribute values as Matter.framework data-value dictionaries and answers
    /// commands and writes by changing them and reporting the change, as a device would.
    /// Nothing reaches the network, the fabric or the keychain.
    @MainActor
    final class SimulatedConnection: NodeConnection {
        /// An attribute's place on the node.
        struct Path: Hashable {
            var endpoint: UInt16
            var cluster: MTRClusterIDType
            var attribute: MTRAttributeIDType

            var attributePath: MTRAttributePath {
                MTRAttributePath(
                    endpointID: NSNumber(value: endpoint), clusterID: NSNumber(value: cluster.rawValue),
                    attributeID: NSNumber(value: attribute.rawValue))
            }

            func matches(_ request: MTRAttributeRequestPath) -> Bool {
                (request.endpoint.map { $0.uint16Value == endpoint } ?? true)
                    && (request.cluster.map { $0.uint32Value == cluster.rawValue } ?? true)
                    && (request.attribute.map { $0.uint32Value == attribute.rawValue } ?? true)
            }
        }

        private(set) var state: MTRDeviceState
        private var values: [Path: [String: Any]]
        private weak var observer: (any NodeConnectionObserver)?

        init(state: MTRDeviceState = .reachable, values: [Path: [String: Any]]) {
            self.state = state
            self.values = values
        }

        func setObserver(_ observer: (any NodeConnectionObserver)?) {
            self.observer = observer
        }

        func descriptorClusters() -> [MTRAttributePath: [String: Any]] {
            var result: [MTRAttributePath: [String: Any]] = [:]
            for (path, value) in values where path.cluster == .descriptorID {
                result[path.attributePath] = value
            }
            return result
        }

        func readAttributePaths(_ attributePaths: [MTRAttributeRequestPath]) -> [[String: Any]] {
            values
                .filter { path, _ in attributePaths.contains(where: path.matches) }
                .sorted {
                    ($0.key.endpoint, $0.key.cluster.rawValue, $0.key.attribute.rawValue) < (
                        $1.key.endpoint, $1.key.cluster.rawValue, $1.key.attribute.rawValue
                    )
                }
                .map { [MTRAttributePathKey: $0.key.attributePath, MTRDataKey: $0.value] }
        }

        func readSnapshot() async throws -> DeviceSnapshot {
            try requireReachable()
            return DeviceSnapshot(
                report: readAttributePaths([MTRAttributeRequestPath(endpointID: nil, clusterID: nil, attributeID: nil)])
            )
        }

        /// Demo lights have no firmware to update.
        func announceOTAProvider(providerNodeID: UInt64, vendorID: UInt16, requestorEndpoint: UInt16) async throws {
            try requireReachable()
        }

        func write(_ value: [String: Any], endpoint: UInt16, cluster: MTRClusterIDType, attribute: MTRAttributeIDType) {
            set([Path(endpoint: endpoint, cluster: cluster, attribute: attribute): value])
        }

        /// Sets the attribute values that the command is expected to set, as a device
        /// reports them once it carries the command out.
        func send(_ command: LightCommand, to profile: EndpointProfile) async throws {
            try requireReachable()
            guard let command = profile.command(for: command) else { return }
            apply(command)
        }

        /// Counts `IdentifyTime` down to zero, as the Identify cluster does.
        func identify(endpoint: UInt16, seconds: UInt16) async throws {
            try requireReachable()
            let identifyTime = Path(
                endpoint: endpoint, cluster: .identifyID, attribute: .clusterIdentifyAttributeIdentifyTimeID)
            apply(.identify(endpoint: endpoint, seconds: seconds))
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Int(seconds)))
                self?.set([identifyTime: DataValue.unsigned(0)])
            }
        }

        func removeFabric() async throws {
            try requireReachable()
        }

        /// Reports a new software version, as a device does when it restarts on new firmware.
        func restart(on version: UInt32, named name: String) {
            func path(_ attribute: MTRAttributeIDType) -> Path {
                Path(endpoint: MatterNode.rootEndpoint, cluster: .basicInformationID, attribute: attribute)
            }
            set([
                path(.clusterBasicInformationAttributeSoftwareVersionID): DataValue.unsigned(version),
                path(.clusterBasicInformationAttributeSoftwareVersionStringID): DataValue.utf8String(name),
            ])
        }

        private func apply(_ command: MatterCommand) {
            var changes: [Path: [String: Any]] = [:]
            for expected in command.expectedValues {
                guard let path = expected[MTRAttributePathKey] as? MTRAttributePath,
                    let cluster = MTRClusterIDType(rawValue: path.cluster.uint32Value),
                    let attribute = MTRAttributeIDType(rawValue: path.attribute.uint32Value),
                    let value = expected[MTRDataKey] as? [String: Any]
                else { continue }
                changes[Path(endpoint: path.endpoint.uint16Value, cluster: cluster, attribute: attribute)] = value
            }
            set(changes)
        }

        private func set(_ changes: [Path: [String: Any]]) {
            values.merge(changes) { _, new in new }
            observer?.connection(
                self, didReceive: changes.map { [MTRAttributePathKey: $0.key.attributePath, MTRDataKey: $0.value] })
        }

        /// Fails as an unreachable node does: the command times out.
        private func requireReachable() throws {
            guard state == .reachable else { throw MTRError(.timeout) }
        }
    }
#endif
