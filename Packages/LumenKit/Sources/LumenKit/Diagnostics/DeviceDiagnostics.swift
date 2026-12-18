import Foundation
import Matter

/// The most useful details from a device's diagnostic clusters, each present only when
/// the device has the cluster.
///
/// Values come from a ``DeviceSnapshot``; an attribute the device doesn't report is `nil`.
public struct DeviceDiagnostics: Sendable {
    /// Details from the Basic Information cluster.
    public struct Product: Sendable {
        public var vendorName: String?
        public var vendorID: UInt64?
        public var productName: String?
        public var productID: UInt64?
        public var hardwareVersion: String?
        public var softwareVersion: String?
        public var manufacturingDate: String?
        public var specificationVersion: String?
        public var serialNumber: String?
    }

    /// Details from the General Diagnostics cluster.
    public struct General: Sendable {
        public var uptime: Duration?
        public var totalOperationalHours: UInt64?
        public var rebootCount: UInt64?
        public var bootReason: MTRGeneralDiagnosticsBootReason?
        public var interfaces: [NetworkInterface] = []
    }

    /// A `NetworkInterface` structure of the General Diagnostics cluster.
    public struct NetworkInterface: Sendable, Hashable {
        public var name: String
        public var isOperational: Bool
        public var type: MTRGeneralDiagnosticsInterfaceType?
        public var hardwareAddress: Data?
        public var ipv6AddressCount: Int
    }

    /// Details from the Thread Network Diagnostics cluster.
    public struct Thread: Sendable {
        public var role: MTRThreadNetworkDiagnosticsRoutingRole?
        public var networkName: String?
        public var channel: UInt64?
        public var panID: UInt64?
        public var extendedPanID: UInt64?
        public var neighbors: [Neighbor] = []
        public var parentChangeCount: UInt64?
        public var attachAttemptCount: UInt64?
        public var transmittedCount: UInt64?
        public var transmitRetryCount: UInt64?
        public var receivedCount: UInt64?

        /// A Boolean value that indicates whether the device is attached to the network as
        /// a child, as end devices and router-eligible end devices are, so the neighbor
        /// that isn't its child is its parent router.
        public var isAttachedAsChild: Bool {
            role == .endDevice || role == .sleepyEndDevice || role == .REED
        }
    }

    /// A `NeighborTableStruct` of the Thread Network Diagnostics cluster.
    public struct Neighbor: Sendable, Hashable {
        public var extendedAddress: UInt64
        public var rloc16: UInt64?
        public var linkQuality: UInt64?
        public var averageRSSI: Int64?
        public var lastRSSI: Int64?
        public var frameErrorRate: UInt64?
        public var isChild: Bool
    }

    /// Details from the Software Diagnostics cluster.
    public struct Software: Sendable {
        public var heapFree: UInt64?
        public var heapUsed: UInt64?
        public var heapHighWatermark: UInt64?
        public var threadCount: Int?
    }

    /// Details from the Operational Credentials cluster: the Matter fabrics, that is the
    /// controllers, that the device belongs to.
    public struct Fabrics: Sendable {
        public var commissioned: UInt64?
        public var supported: UInt64?
        /// The fabrics whose descriptions the device shared; a device may share only
        /// Lumen's own.
        public var fabrics: [Fabric] = []
    }

    /// A `FabricDescriptorStruct` of the Operational Credentials cluster.
    public struct Fabric: Sendable, Hashable {
        public var index: UInt64?
        public var vendorID: UInt64?
        public var label: String?
        public var isCurrent: Bool
    }

    public var product: Product?
    public var general: General?
    public var thread: Thread?
    public var software: Software?
    public var fabrics: Fabrics?

    public init(snapshot: DeviceSnapshot) {
        product = Self.product(in: snapshot)
        general = Self.general(in: snapshot)
        thread = Self.thread(in: snapshot)
        software = Self.software(in: snapshot)
        fabrics = Self.fabrics(in: snapshot)
    }

    // MARK: Clusters

    private static func product(in snapshot: DeviceSnapshot) -> Product? {
        let cluster = MTRClusterIDType.basicInformationID
        guard snapshot.endpoint(with: cluster) != nil else { return nil }
        func value(_ attribute: MTRAttributeIDType) -> MatterValue? { snapshot.value(of: attribute, in: cluster) }
        return Product(
            vendorName: value(.clusterBasicInformationAttributeVendorNameID)?.stringValue,
            vendorID: value(.clusterBasicInformationAttributeVendorIDID)?.unsignedValue,
            productName: value(.clusterBasicInformationAttributeProductNameID)?.stringValue,
            productID: value(.clusterBasicInformationAttributeProductIDID)?.unsignedValue,
            hardwareVersion: value(.clusterBasicInformationAttributeHardwareVersionStringID)?.stringValue,
            softwareVersion: value(.clusterBasicInformationAttributeSoftwareVersionStringID)?.stringValue,
            manufacturingDate: value(.clusterBasicInformationAttributeManufacturingDateID)?.stringValue,
            specificationVersion: value(.clusterBasicInformationAttributeSpecificationVersionID)?.unsignedValue
                .map(specificationVersion(from:)),
            serialNumber: value(.clusterBasicInformationAttributeSerialNumberID)?.stringValue
        )
    }

    private static func general(in snapshot: DeviceSnapshot) -> General? {
        let cluster = MTRClusterIDType.generalDiagnosticsID
        guard snapshot.endpoint(with: cluster) != nil else { return nil }
        func value(_ attribute: MTRAttributeIDType) -> MatterValue? { snapshot.value(of: attribute, in: cluster) }
        return General(
            uptime: value(.clusterGeneralDiagnosticsAttributeUpTimeID)?.unsignedValue
                .map { Duration.seconds(Int64(clamping: $0)) },
            totalOperationalHours: value(.clusterGeneralDiagnosticsAttributeTotalOperationalHoursID)?.unsignedValue,
            rebootCount: value(.clusterGeneralDiagnosticsAttributeRebootCountID)?.unsignedValue,
            bootReason: value(.clusterGeneralDiagnosticsAttributeBootReasonID)?.unsignedValue
                .flatMap { MTRGeneralDiagnosticsBootReason(rawValue: UInt8(truncatingIfNeeded: $0)) },
            interfaces: value(.clusterGeneralDiagnosticsAttributeNetworkInterfacesID)?.arrayValue?
                .compactMap(networkInterface(from:)) ?? []
        )
    }

    private static func thread(in snapshot: DeviceSnapshot) -> Thread? {
        let cluster = MTRClusterIDType.threadNetworkDiagnosticsID
        guard snapshot.endpoint(with: cluster) != nil else { return nil }
        func value(_ attribute: MTRAttributeIDType) -> MatterValue? { snapshot.value(of: attribute, in: cluster) }
        func count(_ attribute: MTRAttributeIDType) -> UInt64? { value(attribute)?.unsignedValue }
        return Thread(
            role: value(.clusterThreadNetworkDiagnosticsAttributeRoutingRoleID)?.unsignedValue
                .flatMap { MTRThreadNetworkDiagnosticsRoutingRole(rawValue: UInt8(truncatingIfNeeded: $0)) },
            networkName: value(.clusterThreadNetworkDiagnosticsAttributeNetworkNameID)?.stringValue,
            channel: count(.clusterThreadNetworkDiagnosticsAttributeChannelID),
            panID: count(.clusterThreadNetworkDiagnosticsAttributePanIdID),
            extendedPanID: count(.clusterThreadNetworkDiagnosticsAttributeExtendedPanIdID),
            neighbors: value(.clusterThreadNetworkDiagnosticsAttributeNeighborTableID)?.arrayValue?
                .compactMap(neighbor(from:)) ?? [],
            parentChangeCount: count(.clusterThreadNetworkDiagnosticsAttributeParentChangeCountID),
            attachAttemptCount: count(.clusterThreadNetworkDiagnosticsAttributeAttachAttemptCountID),
            transmittedCount: count(.clusterThreadNetworkDiagnosticsAttributeTxTotalCountID),
            transmitRetryCount: count(.clusterThreadNetworkDiagnosticsAttributeTxRetryCountID),
            receivedCount: count(.clusterThreadNetworkDiagnosticsAttributeRxTotalCountID)
        )
    }

    private static func software(in snapshot: DeviceSnapshot) -> Software? {
        let cluster = MTRClusterIDType.softwareDiagnosticsID
        guard snapshot.endpoint(with: cluster) != nil else { return nil }
        func value(_ attribute: MTRAttributeIDType) -> MatterValue? { snapshot.value(of: attribute, in: cluster) }
        return Software(
            heapFree: value(.clusterSoftwareDiagnosticsAttributeCurrentHeapFreeID)?.unsignedValue,
            heapUsed: value(.clusterSoftwareDiagnosticsAttributeCurrentHeapUsedID)?.unsignedValue,
            heapHighWatermark: value(.clusterSoftwareDiagnosticsAttributeCurrentHeapHighWatermarkID)?.unsignedValue,
            threadCount: value(.clusterSoftwareDiagnosticsAttributeThreadMetricsID)?.arrayValue?.count
        )
    }

    private static func fabrics(in snapshot: DeviceSnapshot) -> Fabrics? {
        let cluster = MTRClusterIDType.operationalCredentialsID
        guard snapshot.endpoint(with: cluster) != nil else { return nil }
        func value(_ attribute: MTRAttributeIDType) -> MatterValue? { snapshot.value(of: attribute, in: cluster) }
        let current = value(.clusterOperationalCredentialsAttributeCurrentFabricIndexID)?.unsignedValue
        return Fabrics(
            commissioned: value(.clusterOperationalCredentialsAttributeCommissionedFabricsID)?.unsignedValue,
            supported: value(.clusterOperationalCredentialsAttributeSupportedFabricsID)?.unsignedValue,
            fabrics: value(.clusterOperationalCredentialsAttributeFabricsID)?.arrayValue?.map { descriptor in
                let index = descriptor[FabricDescriptorField.fabricIndex]?.unsignedValue
                return Fabric(
                    index: index,
                    vendorID: descriptor[FabricDescriptorField.vendorID]?.unsignedValue,
                    label: descriptor[FabricDescriptorField.label]?.stringValue.flatMap { $0.isEmpty ? nil : $0 },
                    isCurrent: index != nil && index == current
                )
            } ?? []
        )
    }

    // MARK: Structures

    private static func networkInterface(from value: MatterValue) -> NetworkInterface? {
        guard let name = value[NetworkInterfaceField.name]?.stringValue else { return nil }
        return NetworkInterface(
            name: name,
            isOperational: value[NetworkInterfaceField.isOperational]?.boolValue ?? false,
            type: value[NetworkInterfaceField.type]?.unsignedValue
                .flatMap { MTRGeneralDiagnosticsInterfaceType(rawValue: UInt8(truncatingIfNeeded: $0)) },
            hardwareAddress: value[NetworkInterfaceField.hardwareAddress]?.bytesValue,
            ipv6AddressCount: value[NetworkInterfaceField.ipv6Addresses]?.arrayValue?.count ?? 0
        )
    }

    private static func neighbor(from value: MatterValue) -> Neighbor? {
        guard let address = value[NeighborField.extendedAddress]?.unsignedValue else { return nil }
        return Neighbor(
            extendedAddress: address,
            rloc16: value[NeighborField.rloc16]?.unsignedValue,
            linkQuality: value[NeighborField.linkQuality]?.unsignedValue,
            averageRSSI: value[NeighborField.averageRSSI]?.signedValue,
            lastRSSI: value[NeighborField.lastRSSI]?.signedValue,
            frameErrorRate: value[NeighborField.frameErrorRate]?.unsignedValue,
            isChild: value[NeighborField.isChild]?.boolValue ?? false
        )
    }

    /// Formats `SpecificationVersion`, which holds the major, minor and patch versions in
    /// its three high bytes, as "1.4.2".
    static func specificationVersion(from value: UInt64) -> String {
        [24, 16, 8].map { String((value >> $0) & 0xFF) }.joined(separator: ".")
    }
}

// Field context tags from the Matter specification's structure definitions.

/// `NetworkInterface`, General Diagnostics cluster.
private enum NetworkInterfaceField {
    static let name: UInt64 = 0
    static let isOperational: UInt64 = 1
    static let hardwareAddress: UInt64 = 4
    static let ipv6Addresses: UInt64 = 6
    static let type: UInt64 = 7
}

/// `NeighborTableStruct`, Thread Network Diagnostics cluster.
private enum NeighborField {
    static let extendedAddress: UInt64 = 0
    static let rloc16: UInt64 = 2
    static let linkQuality: UInt64 = 5
    static let averageRSSI: UInt64 = 6
    static let lastRSSI: UInt64 = 7
    static let frameErrorRate: UInt64 = 8
    static let isChild: UInt64 = 13
}

/// `FabricDescriptorStruct`, Operational Credentials cluster.
private enum FabricDescriptorField {
    static let vendorID: UInt64 = 2
    static let label: UInt64 = 5
    /// The fabric index every fabric-scoped structure carries.
    static let fabricIndex: UInt64 = 0xFE
}
