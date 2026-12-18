import Foundation
import Matter
import Testing

@testable import LumenKit

/// Builders for the data-value dictionaries Matter.framework reports.
private enum Fixture {
    static func unsigned(_ value: UInt64) -> [String: Any] {
        [MTRTypeKey: MTRUnsignedIntegerValueType, MTRValueKey: NSNumber(value: value)]
    }

    static func signed(_ value: Int64) -> [String: Any] {
        [MTRTypeKey: MTRSignedIntegerValueType, MTRValueKey: NSNumber(value: value)]
    }

    static func boolean(_ value: Bool) -> [String: Any] {
        [MTRTypeKey: MTRBooleanValueType, MTRValueKey: NSNumber(value: value)]
    }

    static func string(_ value: String) -> [String: Any] {
        [MTRTypeKey: MTRUTF8StringValueType, MTRValueKey: value]
    }

    static func bytes(_ value: Data) -> [String: Any] {
        [MTRTypeKey: MTROctetStringValueType, MTRValueKey: value]
    }

    static func array(_ items: [[String: Any]]) -> [String: Any] {
        [MTRTypeKey: MTRArrayValueType, MTRValueKey: items.map { [MTRDataKey: $0] }]
    }

    static func structure(_ fields: [UInt64: [String: Any]]) -> [String: Any] {
        [
            MTRTypeKey: MTRStructureValueType,
            MTRValueKey: fields.keys.sorted().map { [MTRContextTagKey: NSNumber(value: $0), MTRDataKey: fields[$0]!] },
        ]
    }

    static func entry(
        _ endpoint: UInt16, _ cluster: MTRClusterIDType, _ attribute: UInt32, _ value: [String: Any]
    ) -> [String: Any] {
        [
            MTRAttributePathKey: MTRAttributePath(
                endpointID: NSNumber(value: endpoint), clusterID: NSNumber(value: cluster.rawValue),
                attributeID: NSNumber(value: attribute)),
            MTRDataKey: value,
        ]
    }

    static func entry(
        _ endpoint: UInt16, _ cluster: MTRClusterIDType, _ attribute: MTRAttributeIDType, _ value: [String: Any]
    ) -> [String: Any] {
        entry(endpoint, cluster, attribute.rawValue, value)
    }

    /// A Descriptor `ServerList` and `DeviceTypeList` for an endpoint.
    static func descriptor(_ endpoint: UInt16, clusters: [MTRClusterIDType], deviceType: UInt64) -> [[String: Any]] {
        [
            entry(
                endpoint, .descriptorID, .clusterDescriptorAttributeServerListID,
                array(clusters.map { unsigned(UInt64($0.rawValue)) })),
            entry(
                endpoint, .descriptorID, .clusterDescriptorAttributeDeviceTypeListID,
                array([structure([0: unsigned(deviceType), 1: unsigned(3)])])),
        ]
    }

    /// A root endpoint with Basic Information, and a light endpoint with On/Off.
    static var light: [[String: Any]] {
        descriptor(0, clusters: [.descriptorID, .basicInformationID], deviceType: 0x0016)
            + descriptor(1, clusters: [.descriptorID, .onOffID], deviceType: 0x010C)
            + [
                entry(0, .basicInformationID, .clusterBasicInformationAttributeVendorNameID, string("Vendor")),
                entry(0, .basicInformationID, .clusterBasicInformationAttributeSerialNumberID, string("SN-1")),
                entry(
                    0, .basicInformationID, .clusterBasicInformationAttributeSpecificationVersionID,
                    unsigned(0x0104_0200)),
                entry(1, .onOffID, .clusterOnOffAttributeOnOffID, boolean(true)),
                entry(1, .onOffID, .globalAttributeClusterRevisionID, unsigned(6)),
                entry(1, .onOffID, .globalAttributeFeatureMapID, unsigned(1)),
                entry(
                    1, .onOffID, .globalAttributeAcceptedCommandListID,
                    array([unsigned(0), unsigned(1)])),
            ]
    }
}

@Suite("Matter values")
struct MatterValueTests {
    @Test func decodesScalars() {
        #expect(MatterValue(dataValue: Fixture.unsigned(7)) == .unsigned(7))
        #expect(MatterValue(dataValue: Fixture.signed(-62)) == .signed(-62))
        #expect(MatterValue(dataValue: Fixture.boolean(true)) == .boolean(true))
        #expect(MatterValue(dataValue: Fixture.string("Lamp")) == .string("Lamp"))
        #expect(MatterValue(dataValue: [MTRTypeKey: MTRNullValueType]) == .null)
        #expect(MatterValue(dataValue: [MTRTypeKey: "Unknown"]) == nil)
    }

    @Test func decodesNestedStructuresAndArrays() {
        let value = MatterValue(
            dataValue: Fixture.array([Fixture.structure([0: Fixture.unsigned(0x0100), 1: Fixture.string("a")])]))
        #expect(
            value == .array([.structure([.init(tag: 0, value: .unsigned(256)), .init(tag: 1, value: .string("a"))])]))
        #expect(value?.arrayValue?.first?[1] == .string("a"))
        #expect(value?.description == "[{0: 256, 1: \"a\"}]")
    }

    @Test func shortensLongByteStrings() {
        #expect(MatterValue.bytes(Data([0xAB, 0x01])).description == "0xAB01")
        let long = MatterValue.bytes(Data(repeating: 0xFF, count: 65)).description
        #expect(long.hasSuffix("… (65 bytes)"))
    }

    @Test func convertsIntegersBetweenSignedness() {
        #expect(MatterValue.signed(5).unsignedValue == 5)
        #expect(MatterValue.signed(-1).unsignedValue == nil)
        #expect(MatterValue.unsigned(.max).signedValue == nil)
    }
}

@Suite("Device snapshots")
struct DeviceSnapshotTests {
    @Test func buildsTheTreeFromDiscovery() throws {
        let snapshot = DeviceSnapshot(report: Fixture.light)
        #expect(snapshot.endpoints.map(\.id) == [0, 1])
        let light = try #require(snapshot.endpoints.last)
        #expect(light.deviceTypes.map(\.id) == [0x010C])
        #expect(light.deviceTypes.first?.revision == 3)
        #expect(light.deviceTypes.first?.name == MTRDeviceType(forID: 0x010C)?.name)
        let onOff = try #require(light.clusters.first { $0.id == MTRClusterIDType.onOffID.rawValue })
        #expect(onOff.name == MTRClusterNameForID(.onOffID))
        #expect(onOff.revision == 6)
        #expect(onOff.featureMap == 1)
        #expect(onOff.attributes.map(\.value) == [.boolean(true)])
        #expect(onOff.acceptedCommands.count == 2)
    }

    @Test func listsClustersTheServerListNamesWithoutValues() {
        let report = Fixture.descriptor(1, clusters: [.descriptorID, .identifyID], deviceType: 0x0100)
        let snapshot = DeviceSnapshot(report: report)
        #expect(snapshot.endpoints.first?.clusters.contains { $0.id == MTRClusterIDType.identifyID.rawValue } == true)
    }

    @Test func namesManufacturerSpecificIDsInHexadecimal() {
        let report = [Fixture.entry(1, .onOffID, 0x4001_0000, Fixture.unsigned(1))]
        let snapshot = DeviceSnapshot(report: report)
        #expect(snapshot.endpoints.first?.clusters.first?.attributes.first?.name == "0x40010000")
    }

    @Test func redactsIdentifiersInTheReport() {
        let text = DeviceSnapshot(report: Fixture.light).reportText
        #expect(!text.contains("SN-1"))
        #expect(text.contains("redacted"))
        #expect(text.contains("\"Vendor\""))
    }
}

@Suite("Device diagnostics")
struct DeviceDiagnosticsTests {
    @Test func includesOnlyTheClustersTheDeviceHas() {
        let diagnostics = DeviceDiagnostics(snapshot: DeviceSnapshot(report: Fixture.light))
        #expect(diagnostics.product?.vendorName == "Vendor")
        #expect(diagnostics.product?.specificationVersion == "1.4.2")
        #expect(diagnostics.general == nil)
        #expect(diagnostics.thread == nil)
        #expect(diagnostics.software == nil)
        #expect(diagnostics.fabrics == nil)
    }

    @Test(
        arguments: [
            (MTRThreadNetworkDiagnosticsRoutingRole.sleepyEndDevice, true), (.endDevice, true), (.REED, true),
            (.router, false), (.leader, false), (.unassigned, false),
        ])
    func knowsWhenTheDeviceHasAParent(role: MTRThreadNetworkDiagnosticsRoutingRole, isChild: Bool) throws {
        let report =
            Fixture.descriptor(0, clusters: [.threadNetworkDiagnosticsID], deviceType: 0x0016) + [
                Fixture.entry(
                    0, .threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeRoutingRoleID,
                    Fixture.unsigned(UInt64(role.rawValue)))
            ]
        let thread = try #require(DeviceDiagnostics(snapshot: DeviceSnapshot(report: report)).thread)
        #expect(thread.isAttachedAsChild == isChild)
    }

    @Test func readsThreadNeighbors() throws {
        let neighbor = Fixture.structure([
            0: Fixture.unsigned(0x1122_3344_5566_7788), 2: Fixture.unsigned(0x5800), 5: Fixture.unsigned(3),
            6: Fixture.signed(-62), 7: Fixture.signed(-60), 8: Fixture.unsigned(1), 13: Fixture.boolean(false),
        ])
        let report =
            Fixture.descriptor(0, clusters: [.threadNetworkDiagnosticsID], deviceType: 0x0016) + [
                Fixture.entry(
                    0, .threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeRoutingRoleID,
                    Fixture.unsigned(UInt64(MTRThreadNetworkDiagnosticsRoutingRole.endDevice.rawValue))),
                Fixture.entry(
                    0, .threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeNeighborTableID,
                    Fixture.array([neighbor])),
            ]
        let thread = try #require(DeviceDiagnostics(snapshot: DeviceSnapshot(report: report)).thread)
        #expect(thread.isAttachedAsChild)
        #expect(thread.neighbors.first?.averageRSSI == -62)
        #expect(thread.neighbors.first?.linkQuality == 3)
        #expect(thread.neighbors.first?.isChild == false)
        #expect(thread.channel == nil)
    }

    @Test func marksLumensFabric() throws {
        let fabric = { (index: UInt64, label: String) in
            Fixture.structure([2: Fixture.unsigned(0xFFF1), 5: Fixture.string(label), 0xFE: Fixture.unsigned(index)])
        }
        let report =
            Fixture.descriptor(0, clusters: [.operationalCredentialsID], deviceType: 0x0016) + [
                Fixture.entry(
                    0, .operationalCredentialsID, .clusterOperationalCredentialsAttributeFabricsID,
                    Fixture.array([fabric(1, "Home"), fabric(2, "")])),
                Fixture.entry(
                    0, .operationalCredentialsID, .clusterOperationalCredentialsAttributeCurrentFabricIndexID,
                    Fixture.unsigned(2)),
            ]
        let fabrics = try #require(DeviceDiagnostics(snapshot: DeviceSnapshot(report: report)).fabrics)
        #expect(fabrics.fabrics.map(\.isCurrent) == [false, true])
        #expect(fabrics.fabrics.map(\.label) == ["Home", nil])
    }
}
