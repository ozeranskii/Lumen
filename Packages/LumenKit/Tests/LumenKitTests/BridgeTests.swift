#if DEBUG
    import Foundation
    import Matter
    import Testing

    @testable import LumenKit

    private typealias Path = SimulatedConnection.Path

    /// A Matter bridge, such as a Zigbee hub, as its node describes itself: an aggregator
    /// on endpoint 1 with two bridged lights. Endpoint 2 is a color light that knows only
    /// CIE 1931 coordinates and has a name of its own; endpoint 3 only switches and is
    /// named after its product.
    @MainActor
    private func bridge() -> SimulatedConnection {
        func path(_ endpoint: UInt16, _ cluster: MTRClusterIDType, _ attribute: MTRAttributeIDType) -> Path {
            Path(endpoint: endpoint, cluster: cluster, attribute: attribute)
        }
        func deviceTypes(_ types: [MTRDeviceTypeIDType]) -> [String: Any] {
            DataValue.array(
                types.map { DataValue.structure([0: DataValue.unsigned($0.rawValue), 1: DataValue.unsigned(1)]) })
        }
        func numbers(_ values: [UInt32]) -> [String: Any] {
            DataValue.array(values.map { DataValue.unsigned($0) })
        }
        let xy = MTRColorControlFeature.XY.rawValue
        return SimulatedConnection(values: [
            path(0, .descriptorID, .clusterDescriptorAttributeDeviceTypeListID): deviceTypes([.rootNodeID]),
            path(0, .descriptorID, .clusterDescriptorAttributePartsListID): numbers([1, 2, 3]),
            path(0, .basicInformationID, .clusterBasicInformationAttributeProductNameID): DataValue.utf8String("Hub"),
            path(1, .descriptorID, .clusterDescriptorAttributeDeviceTypeListID): deviceTypes([.aggregatorID]),
            path(1, .descriptorID, .clusterDescriptorAttributePartsListID): numbers([2, 3]),

            path(2, .descriptorID, .clusterDescriptorAttributeDeviceTypeListID):
                deviceTypes([.extendedColorLightID, .bridgedNodeID]),
            path(2, .descriptorID, .clusterDescriptorAttributeServerListID): numbers([
                MTRClusterIDType.descriptorID.rawValue, MTRClusterIDType.onOffID.rawValue,
                MTRClusterIDType.levelControlID.rawValue, MTRClusterIDType.colorControlID.rawValue,
                MTRClusterIDType.bridgedDeviceBasicInformationID.rawValue,
            ]),
            path(2, .onOffID, .clusterOnOffAttributeOnOffID): DataValue.boolean(true),
            path(2, .levelControlID, .clusterLevelControlAttributeCurrentLevelID): DataValue.unsigned(127),
            path(2, .colorControlID, .globalAttributeFeatureMapID): DataValue.unsigned(xy),
            path(2, .colorControlID, .clusterColorControlAttributeColorCapabilitiesID): DataValue.unsigned(xy),
            path(2, .colorControlID, .clusterColorControlAttributeColorModeID):
                DataValue.unsigned(MTRColorControlColorMode.currentXAndCurrentY.rawValue),
            path(2, .colorControlID, .clusterColorControlAttributeCurrentXID): DataValue.unsigned(45_000),
            path(2, .colorControlID, .clusterColorControlAttributeCurrentYID): DataValue.unsigned(20_000),
            path(2, .bridgedDeviceBasicInformationID, .clusterBridgedDeviceBasicInformationAttributeNodeLabelID):
                DataValue.utf8String("Kitchen Strip"),
            path(2, .bridgedDeviceBasicInformationID, .clusterBridgedDeviceBasicInformationAttributeVendorNameID):
                DataValue.utf8String("Example Lighting"),
            path(2, .bridgedDeviceBasicInformationID, .clusterBridgedDeviceBasicInformationAttributeProductNameID):
                DataValue.utf8String("Color Strip"),
            path(
                2, .bridgedDeviceBasicInformationID,
                .clusterBridgedDeviceBasicInformationAttributeSoftwareVersionStringID): DataValue.utf8String("1.2"),
            path(2, .bridgedDeviceBasicInformationID, .clusterBridgedDeviceBasicInformationAttributeSerialNumberID):
                DataValue.utf8String("STRIP-1"),
            path(2, .bridgedDeviceBasicInformationID, .clusterBridgedDeviceBasicInformationAttributeReachableID):
                DataValue.boolean(true),

            path(3, .descriptorID, .clusterDescriptorAttributeDeviceTypeListID):
                deviceTypes([.onOffLightID, .bridgedNodeID]),
            path(3, .descriptorID, .clusterDescriptorAttributeServerListID): numbers([
                MTRClusterIDType.descriptorID.rawValue, MTRClusterIDType.onOffID.rawValue,
                MTRClusterIDType.bridgedDeviceBasicInformationID.rawValue,
            ]),
            path(3, .onOffID, .clusterOnOffAttributeOnOffID): DataValue.boolean(false),
            path(3, .onOffID, .globalAttributeAttributeListID): numbers([
                MTRAttributeIDType.clusterOnOffAttributeOnOffID.rawValue,
                MTRAttributeIDType.clusterOnOffAttributeStartUpOnOffID.rawValue,
            ]),
            path(3, .bridgedDeviceBasicInformationID, .clusterBridgedDeviceBasicInformationAttributeProductNameID):
                DataValue.utf8String("Switch Bulb"),
        ])
    }

    @Suite("Bridges")
    @MainActor
    struct BridgeTests {
        private let connection = bridge()
        private let node: MatterNode

        init() {
            node = MatterNode(nodeID: 7, connection: connection)
        }

        private func light(at endpoint: UInt16) throws -> LightAccessory {
            try #require(node.lights.first { $0.endpoint == endpoint })
        }

        @Test("Each bridged light is a light of its own, described by its Bridged Node endpoint")
        func listsBridgedLights() throws {
            #expect(node.isBridge)
            #expect(node.lights.map(\.endpoint) == [2, 3])
            let strip = try light(at: 2)
            #expect(strip.isBridged)
            #expect(strip.nodeID == 7)
            #expect(strip.name == "Kitchen Strip")
            #expect(strip.info.vendor == "Example Lighting")
            #expect(strip.info.product == "Color Strip")
            #expect(strip.info.firmware == "1.2")
            #expect(strip.info.serial == "STRIP-1")
            #expect(strip.siblings.map(\.endpoint) == [3])
            // Bridged lights get their firmware from the bridge, not from Lumen.
            #expect(!strip.supportsFirmwareUpdates)

            let bulb = try light(at: 3)
            #expect(bulb.name == "Switch Bulb")
            #expect(bulb.defaultName == "Switch Bulb")
            #expect(bulb.capabilities.isEmpty)
        }

        @Test("A light that knows only CIE 1931 coordinates shows the color they give")
        func readsChromaticity() throws {
            let strip = try light(at: 2)
            #expect(strip.capabilities.contains(.xy))
            #expect(!strip.capabilities.contains(.hueSaturation))
            #expect(strip.colorMode == .color)
            let expected = LightMath.color(
                fromChromaticity: LightMath.coordinate(fromChromaticityValue: 45_000),
                LightMath.coordinate(fromChromaticityValue: 20_000))
            #expect(strip.color == expected)
        }

        @Test("A color sent to it goes as coordinates and comes back as the same color")
        func setsChromaticity() async throws {
            let strip = try light(at: 2)
            let red = LightColor(hue: 0, saturation: 1)
            await strip.setColor(red)
            #expect(strip.lastError == nil)
            #expect(abs(strip.color.hue - red.hue) < 0.02 || abs(strip.color.hue - 1) < 0.02)
            #expect(abs(strip.color.saturation - red.saturation) < 0.05)
        }

        @Test("A light whose bridge lost it is unreachable, and comes back when the bridge says so")
        func followsTheBridgedReachability() throws {
            let strip = try light(at: 2)
            #expect(strip.isReachable)
            connection.write(
                DataValue.boolean(false), endpoint: 2, cluster: .bridgedDeviceBasicInformationID,
                attribute: .clusterBridgedDeviceBasicInformationAttributeReachableID)
            #expect(strip.reachability == .unreachable)
            #expect(try light(at: 3).isReachable)

            connection.write(
                DataValue.boolean(true), endpoint: 2, cluster: .bridgedDeviceBasicInformationID,
                attribute: .clusterBridgedDeviceBasicInformationAttributeReachableID)
            #expect(strip.isReachable)
        }

        @Test("A name given on the bridge replaces the product's")
        func followsTheBridgedLabel() throws {
            connection.write(
                DataValue.utf8String("Porch"), endpoint: 3, cluster: .bridgedDeviceBasicInformationID,
                attribute: .clusterBridgedDeviceBasicInformationAttributeNodeLabelID)
            #expect(try light(at: 3).name == "Porch")
        }

        @Test("A light whose On/Off cluster lists StartUpOnOff offers a power-on behavior")
        func findsStartUpBehaviorInTheAttributeList() throws {
            #expect(try light(at: 3).supportsStartUpBehavior)
            #expect(try !light(at: 2).supportsStartUpBehavior)
        }

        @Test("The node follows its connection's state")
        func followsTheConnectionState() {
            node.connection(connection, didChangeState: .unreachable)
            #expect(node.reachability == .unreachable)
            node.connection(connection, didChangeState: .unknown)
            #expect(node.reachability == .unknown)
            node.connectionDidRefresh(connection)
            #expect(node.reachability == .reachable)
        }
    }

    @Suite("Light values")
    @MainActor
    struct LightValueTests {
        @Test("A light describes its ranges and coolness from its device's values")
        func describesRanges() throws {
            let stack = MatterStack.demo()
            let lamp = try #require(stack.lights.first { $0.name == "Desk Lamp" })
            #expect(lamp.brightnessRange == LightMath.brightnessRange(for: lamp.levelRange))
            #expect(lamp.kelvinRange == LightMath.kelvinRange(for: lamp.miredsRange))
            #expect(lamp.coolness == LightMath.coolness(mireds: lamp.mireds, in: lamp.miredsRange))
            #expect((0...1).contains(lamp.coolness))

            let snapshot = LightSnapshot(lamp)
            #expect(snapshot.coolness == lamp.coolness)
        }

        @Test("A light that shares its node is named after the device and its position")
        func namesZones() throws {
            let connection = DemoHome.connection(for: DemoHome.lights[0], at: 0)
            // A second endpoint like the first makes a device with two zones.
            connection.write(
                DataValue.array([DataValue.unsigned(1), DataValue.unsigned(2)]), endpoint: 0,
                cluster: .descriptorID, attribute: .clusterDescriptorAttributePartsListID)
            let node = MatterNode(nodeID: 9, connection: connection)
            for (path, value) in Self.endpoint(1, of: connection) {
                connection.write(value, endpoint: 2, cluster: path.cluster, attribute: path.attribute)
            }
            #expect(node.lights.map(\.endpoint) == [1, 2])
            // The device's own name, from its NodeLabel, with each zone's position.
            #expect(node.lights.map(\.name) == ["Desk Lamp 1", "Desk Lamp 2"])
            #expect(node.lights[0].nodeLabel == nil)
        }

        /// The values of one endpoint, as the connection reports them.
        private static func endpoint(_ endpoint: UInt16, of connection: SimulatedConnection) -> [(
            Path, [String: Any]
        )] {
            connection.readAttributePaths([
                MTRAttributeRequestPath(endpointID: NSNumber(value: endpoint), clusterID: nil, attributeID: nil)
            ]).compactMap { item in
                guard let path = item[MTRAttributePathKey] as? MTRAttributePath,
                    let cluster = MTRClusterIDType(rawValue: path.cluster.uint32Value),
                    let attribute = MTRAttributeIDType(rawValue: path.attribute.uint32Value),
                    let value = item[MTRDataKey] as? [String: Any]
                else { return nil }
                return (Path(endpoint: endpoint, cluster: cluster, attribute: attribute), value)
            }
        }
    }
#endif
