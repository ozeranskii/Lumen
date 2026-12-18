import Foundation
import Matter

/// Everything a Matter node reports, arranged as endpoints, their device types and
/// clusters, and each cluster's attributes.
///
/// The snapshot is built only from what the device reports: endpoints and clusters come
/// from the Descriptor cluster and the attribute report itself, and names come from
/// Matter.framework's metadata, so it describes any device without knowing its model.
public struct DeviceSnapshot: Sendable {
    public struct Endpoint: Sendable, Identifiable {
        public let id: UInt16
        public let deviceTypes: [DeviceType]
        public let clusters: [Cluster]
    }

    /// An entry of an endpoint's Descriptor `DeviceTypeList`.
    public struct DeviceType: Sendable, Hashable {
        public let id: UInt32
        public let revision: UInt64?
        /// The name Matter.framework gives the device type, or its hexadecimal ID if the
        /// framework doesn't know it.
        public let name: String
        /// A Boolean value that indicates whether the device type is a utility type, such
        /// as Root Node, rather than the device's function.
        public let isUtility: Bool
    }

    public struct Cluster: Sendable, Identifiable {
        public let id: UInt32
        public let name: String
        public let revision: UInt64?
        public let featureMap: UInt64?
        /// The cluster's attributes, apart from the global ones, in ID order.
        public let attributes: [Attribute]
        /// The names of the commands the cluster accepts, from its `AcceptedCommandList`.
        public let acceptedCommands: [String]
    }

    public struct Attribute: Sendable, Identifiable {
        public let id: UInt32
        public let name: String
        public let value: MatterValue
    }

    /// The endpoints in ID order.
    public let endpoints: [Endpoint]

    /// Builds a snapshot from attribute report entries, each with an `MTRAttributePathKey`
    /// and an `MTRDataKey`, as `MTRDevice.readAttributePaths(_:)` returns them.
    public init(report: [[String: Any]]) {
        var values: [UInt16: [UInt32: [UInt32: MatterValue]]] = [:]
        for item in report {
            guard let path = item[MTRAttributePathKey] as? MTRAttributePath,
                let data = item[MTRDataKey] as? [String: Any],
                let value = MatterValue(dataValue: data)
            else { continue }
            values[path.endpoint.uint16Value, default: [:]][path.cluster.uint32Value, default: [:]][
                path.attribute.uint32Value] = value
        }
        endpoints = values.keys.sorted().map { endpointID in
            Self.endpoint(endpointID, values: values[endpointID] ?? [:])
        }
    }

    private static func endpoint(_ id: UInt16, values: [UInt32: [UInt32: MatterValue]]) -> Endpoint {
        let descriptor = values[ClusterID.descriptorID.rawValue] ?? [:]
        let serverList =
            descriptor[AttributeID.clusterDescriptorAttributeServerListID.rawValue]?.arrayValue?
            .compactMap { $0.unsignedValue.map(UInt32.init(truncatingIfNeeded:)) } ?? []
        let deviceTypes =
            descriptor[AttributeID.clusterDescriptorAttributeDeviceTypeListID.rawValue]?.arrayValue?
            .compactMap(deviceType(from:)) ?? []
        let clusterIDs = Set(serverList).union(values.keys).sorted()
        return Endpoint(
            id: id,
            deviceTypes: deviceTypes,
            clusters: clusterIDs.map { cluster($0, values: values[$0] ?? [:]) }
        )
    }

    /// Reads a `DeviceTypeStruct`: field 0 is the device type, field 1 its revision.
    private static func deviceType(from value: MatterValue) -> DeviceType? {
        guard let id = value[0]?.unsignedValue.map(UInt32.init(truncatingIfNeeded:)) else { return nil }
        let known = MTRDeviceType(forID: NSNumber(value: id))
        return DeviceType(
            id: id,
            revision: value[1]?.unsignedValue,
            name: known?.name ?? hexID(id),
            isUtility: known?.isUtility ?? false
        )
    }

    private static func cluster(_ id: UInt32, values: [UInt32: MatterValue]) -> Cluster {
        let attributes = values.keys.sorted().filter { !globalAttributes.contains($0) }.map { attributeID in
            Attribute(
                id: attributeID,
                name: Names.attribute(attributeID, in: id),
                value: values[attributeID] ?? .null
            )
        }
        let commands =
            values[AttributeID.globalAttributeAcceptedCommandListID.rawValue]?.arrayValue?
            .compactMap { $0.unsignedValue.map { Names.command(UInt32(truncatingIfNeeded: $0), in: id) } } ?? []
        return Cluster(
            id: id,
            name: Names.cluster(id),
            revision: values[AttributeID.globalAttributeClusterRevisionID.rawValue]?.unsignedValue,
            featureMap: values[AttributeID.globalAttributeFeatureMapID.rawValue]?.unsignedValue,
            attributes: attributes,
            acceptedCommands: commands
        )
    }

    /// The global attributes every cluster has, which the snapshot shows as the cluster's
    /// revision, features and commands instead of as attributes.
    private static let globalAttributes: Set<UInt32> = [
        AttributeID.globalAttributeGeneratedCommandListID.rawValue,
        AttributeID.globalAttributeAcceptedCommandListID.rawValue,
        AttributeID.globalAttributeAttributeListID.rawValue,
        AttributeID.globalAttributeFeatureMapID.rawValue,
        AttributeID.globalAttributeClusterRevisionID.rawValue,
    ]

    static func hexID(_ id: UInt32) -> String {
        String(format: "0x%04X", id)
    }

    /// Names from Matter.framework's metadata, or hexadecimal IDs for the
    /// manufacturer-specific clusters, attributes and commands it doesn't know.
    enum Names {
        static func cluster(_ id: UInt32) -> String {
            known(MTRClusterNameForID(MTRClusterIDType(id)), or: id)
        }

        static func attribute(_ id: UInt32, in cluster: UInt32) -> String {
            known(MTRAttributeNameForID(MTRClusterIDType(cluster), MTRAttributeIDType(id)), or: id)
        }

        static func command(_ id: UInt32, in cluster: UInt32) -> String {
            known(MTRRequestCommandNameForID(MTRClusterIDType(cluster), MTRCommandIDType(id)), or: id)
        }

        /// Matter.framework names unknown IDs `<Unknown …>`.
        private static func known(_ name: String, or id: UInt32) -> String {
            name.hasPrefix("<Unknown") ? hexID(id) : name
        }
    }

    // MARK: Lookup

    /// The first endpoint whose clusters include the given cluster.
    public func endpoint(with cluster: MTRClusterIDType) -> Endpoint? {
        endpoints.first { $0.clusters.contains { $0.id == cluster.rawValue } }
    }

    /// The value of an attribute on the first endpoint that has its cluster.
    public func value(of attribute: MTRAttributeIDType, in cluster: MTRClusterIDType) -> MatterValue? {
        endpoint(with: cluster)?.clusters.first { $0.id == cluster.rawValue }?
            .attributes.first { $0.id == attribute.rawValue }?.value
    }
}

private typealias ClusterID = MTRClusterIDType
private typealias AttributeID = MTRAttributeIDType

// Imported `NS_ENUM`s are open: `init(rawValue:)` accepts any value, including the
// manufacturer-specific IDs a device may report.
extension MTRClusterIDType {
    init(_ id: UInt32) { self.init(rawValue: id)! }
}

extension MTRAttributeIDType {
    init(_ id: UInt32) { self.init(rawValue: id)! }
}

extension MTRCommandIDType {
    init(_ id: UInt32) { self.init(rawValue: id)! }
}
