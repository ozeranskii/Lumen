#if DEBUG
    import Foundation
    import Matter

    /// Made-up lights for demos, screenshots and previews.
    ///
    /// Each light is a whole Matter node on a ``SimulatedConnection``, described the way a real
    /// node describes itself: a root endpoint with Basic Information, diagnostics and fabrics,
    /// and a light endpoint whose Descriptor lists its clusters. Lumen discovers everything
    /// else, so the demo exercises the same code as real lights.
    public enum DemoHome {
        /// A sample light and the state it starts in.
        struct Light {
            enum Kind {
                case onOff, dimmable, tunableWhite, color, plug

                var deviceType: MTRDeviceTypeIDType {
                    switch self {
                    case .onOff: .onOffLightID
                    case .dimmable: .dimmableLightID
                    case .tunableWhite: .colorTemperatureLightID
                    case .color: .extendedColorLightID
                    case .plug: .onOffPlugInUnitID
                    }
                }
            }

            var name: String
            var room: String
            var product: String
            var kind: Kind
            var isOn = true
            var brightness = 1.0
            var kelvin = 2_700.0
            var color: LightColor?
            var isReachable = true
        }

        /// The sample lights: one of each kind Lumen supports, and one that doesn't respond.
        static let lights: [Light] = [
            Light(
                name: "Desk Lamp", room: "Office", product: "Tunable White Bulb", kind: .tunableWhite, brightness: 0.6),
            Light(
                name: "Hallway", room: "Entrance", product: "Color Bulb", kind: .color, brightness: 0.8,
                color: LightColor(hue: 0.49, saturation: 0.75)),
            Light(
                name: "Reading Light", room: "Living Room", product: "Tunable White Bulb", kind: .tunableWhite,
                isOn: false, kelvin: 4_000),
            Light(name: "Floor Lamp", room: "Living Room", product: "Dimmable Bulb", kind: .dimmable, brightness: 0.35),
            Light(name: "Porch Plug", room: "Entrance", product: "Smart Plug", kind: .plug),
            Light(
                name: "Bedroom Strip", room: "Bedroom", product: "Light Strip", kind: .color, brightness: 0.5,
                color: LightColor(hue: 0.83, saturation: 0.6), isReachable: false),
        ]

        /// The name of the Thread network the sample lights are on.
        public static let threadNetworkName = "Demo Mesh"

        /// The node ID of the sample light at the given position.
        static func nodeID(at index: Int) -> UInt64 {
            0xDE_0000_0000_0000 + UInt64(index) + 1
        }

        /// A simulated connection for the sample light at the given position.
        @MainActor
        static func connection(for light: Light, at index: Int) -> SimulatedConnection {
            SimulatedConnection(
                state: light.isReachable ? .reachable : .unreachable,
                values: rootEndpoint(for: light, at: index).merging(lightEndpoint(for: light)) { _, new in new })
        }

        // MARK: - Endpoints

        private typealias Path = SimulatedConnection.Path
        /// The endpoint of each sample light; endpoint 0 is the node's root.
        static let lightEndpointID: UInt16 = 1
        /// A test vendor ID that the Matter specification reserves, so no real vendor has it;
        /// the next one names the other administrator.
        private static let testVendorID = 0xFFF1
        /// A tunable range from 2,200 K to 6,500 K.
        private static let physicalMiredsRange: ClosedRange<UInt16> = 153...454

        private static func rootEndpoint(for light: Light, at index: Int) -> [Path: [String: Any]] {
            func path(_ cluster: MTRClusterIDType, _ attribute: MTRAttributeIDType) -> Path {
                Path(endpoint: MatterNode.rootEndpoint, cluster: cluster, attribute: attribute)
            }
            let serial = String(format: "DEMO-%04d", index + 1)
            return [
                path(.descriptorID, .clusterDescriptorAttributeDeviceTypeListID): deviceTypes([.rootNodeID]),
                path(.descriptorID, .clusterDescriptorAttributeServerListID): clusters([
                    .descriptorID, .basicInformationID, .generalDiagnosticsID, .threadNetworkDiagnosticsID,
                    .operationalCredentialsID, .otaSoftwareUpdateRequestorID,
                ]),
                path(.descriptorID, .clusterDescriptorAttributePartsListID): .array([
                    DataValue.unsigned(lightEndpointID)
                ]),

                path(.basicInformationID, .clusterBasicInformationAttributeVendorNameID): DataValue.utf8String(
                    "Example Lighting"),
                path(.basicInformationID, .clusterBasicInformationAttributeVendorIDID): DataValue.unsigned(
                    testVendorID),
                path(.basicInformationID, .clusterBasicInformationAttributeProductNameID): DataValue.utf8String(
                    light.product),
                path(.basicInformationID, .clusterBasicInformationAttributeProductIDID): DataValue.unsigned(
                    0x8000 + index),
                path(.basicInformationID, .clusterBasicInformationAttributeNodeLabelID): DataValue.utf8String(
                    light.name),
                path(.basicInformationID, .clusterBasicInformationAttributeHardwareVersionStringID):
                    DataValue.utf8String(
                        "1.0"),
                path(.basicInformationID, .clusterBasicInformationAttributeSoftwareVersionID): DataValue.unsigned(
                    DemoFirmware.installed.version),
                path(.basicInformationID, .clusterBasicInformationAttributeSoftwareVersionStringID):
                    DataValue.utf8String(DemoFirmware.installed.string),
                path(.basicInformationID, .clusterBasicInformationAttributeManufacturingDateID): DataValue.utf8String(
                    "20250314"),
                path(.basicInformationID, .clusterBasicInformationAttributeSpecificationVersionID): DataValue.unsigned(
                    0x0104_0200),
                path(.basicInformationID, .clusterBasicInformationAttributeSerialNumberID): DataValue.utf8String(
                    serial),

                path(.generalDiagnosticsID, .clusterGeneralDiagnosticsAttributeUpTimeID): DataValue.unsigned(
                    3 * 86_400 + 7_200 * (index + 1)),
                path(.generalDiagnosticsID, .clusterGeneralDiagnosticsAttributeTotalOperationalHoursID):
                    DataValue.unsigned(
                        1_200 + 40 * index),
                path(.generalDiagnosticsID, .clusterGeneralDiagnosticsAttributeRebootCountID): DataValue.unsigned(
                    4 + index),
                path(.generalDiagnosticsID, .clusterGeneralDiagnosticsAttributeBootReasonID): DataValue.unsigned(
                    MTRGeneralDiagnosticsBootReason.powerOnReboot.rawValue),
                path(.generalDiagnosticsID, .clusterGeneralDiagnosticsAttributeNetworkInterfacesID): .array([
                    .structure([
                        0: DataValue.utf8String("thread0"),
                        1: DataValue.boolean(true),
                        4: .octets(Data((0..<8).map { UInt8(0xD0 + $0 + index) })),
                        6: .array([
                            .octets(Data(repeating: 0xFD, count: 16)), .octets(Data(repeating: 0xFE, count: 16)),
                        ]),
                        7: DataValue.unsigned(MTRGeneralDiagnosticsInterfaceType.thread.rawValue),
                    ])
                ]),

                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeRoutingRoleID):
                    DataValue.unsigned(
                        (light.kind == .color ? MTRThreadNetworkDiagnosticsRoutingRole.endDevice : .router).rawValue),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeNetworkNameID):
                    DataValue.utf8String(threadNetworkName),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeChannelID):
                    DataValue.unsigned(15),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributePanIdID): DataValue.unsigned(
                    0xD3E0),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeExtendedPanIdID):
                    DataValue.unsigned(0xDE30_DE30_DE30_DE30 as UInt64),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeNeighborTableID): .array([
                    neighbor(address: 0xDE30_0000_0000_00A1, rloc16: 0x4400, quality: 3, rssi: -58, isChild: false),
                    neighbor(address: 0xDE30_0000_0000_00B2, rloc16: 0x8000, quality: 2, rssi: -71, isChild: false),
                ]),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeParentChangeCountID):
                    DataValue.unsigned(1),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeAttachAttemptCountID):
                    DataValue.unsigned(2),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeTxTotalCountID):
                    DataValue.unsigned(
                        18_420),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeTxRetryCountID):
                    DataValue.unsigned(
                        212),
                path(.threadNetworkDiagnosticsID, .clusterThreadNetworkDiagnosticsAttributeRxTotalCountID):
                    DataValue.unsigned(
                        23_905),

                path(.operationalCredentialsID, .clusterOperationalCredentialsAttributeFabricsID): .array([
                    fabric(index: 1, vendorID: testVendorID, label: "Lumen"),
                    fabric(index: 2, vendorID: testVendorID + 1, label: "Home"),
                ]),
                path(.operationalCredentialsID, .clusterOperationalCredentialsAttributeCurrentFabricIndexID):
                    DataValue.unsigned(1),
                path(.operationalCredentialsID, .clusterOperationalCredentialsAttributeCommissionedFabricsID):
                    DataValue.unsigned(2),
                path(.operationalCredentialsID, .clusterOperationalCredentialsAttributeSupportedFabricsID):
                    DataValue.unsigned(5),
            ]
        }

        private static func lightEndpoint(for light: Light) -> [Path: [String: Any]] {
            func path(_ cluster: MTRClusterIDType, _ attribute: MTRAttributeIDType) -> Path {
                Path(endpoint: lightEndpointID, cluster: cluster, attribute: attribute)
            }
            var servers: [MTRClusterIDType] = [.descriptorID, .identifyID, .onOffID]
            var values: [Path: [String: Any]] = [
                path(.descriptorID, .clusterDescriptorAttributeDeviceTypeListID): deviceTypes([light.kind.deviceType]),
                path(.identifyID, .clusterIdentifyAttributeIdentifyTimeID): DataValue.unsigned(0),
                path(.onOffID, .clusterOnOffAttributeOnOffID): DataValue.boolean(light.isOn),
                path(.onOffID, .clusterOnOffAttributeStartUpOnOffID): DataValue.null,
            ]
            let levels = LightMath.defaultLevelRange(lighting: true)
            if light.kind != .onOff, light.kind != .plug {
                servers.append(.levelControlID)
                values[path(.levelControlID, .clusterLevelControlAttributeCurrentLevelID)] = DataValue.unsigned(
                    LightMath.level(fromFraction: light.brightness, in: levels))
                values[path(.levelControlID, .clusterLevelControlAttributeMinLevelID)] = DataValue.unsigned(
                    levels.lowerBound)
                values[path(.levelControlID, .clusterLevelControlAttributeMaxLevelID)] = DataValue.unsigned(
                    levels.upperBound)
                values[path(.levelControlID, .globalAttributeFeatureMapID)] = DataValue.unsigned(
                    (MTRLevelControlFeature.onOff.rawValue | MTRLevelControlFeature.lighting.rawValue))
            }
            if light.kind == .tunableWhite || light.kind == .color {
                servers.append(.colorControlID)
                var features: MTRColorControlFeature = [.colorTemperature]
                if light.kind == .color { features.formUnion([.hueAndSaturation, .XY]) }
                let mireds = LightMath.mireds(fromKelvin: light.kelvin, clampedTo: physicalMiredsRange)
                let color = light.color ?? LightColor(hue: 0, saturation: 0)
                let mode: MTRColorControlColorMode =
                    light.color == nil ? .colorTemperatureMireds : .currentHueAndCurrentSaturation
                values[path(.colorControlID, .globalAttributeFeatureMapID)] = DataValue.unsigned(features.rawValue)
                values[path(.colorControlID, .clusterColorControlAttributeColorCapabilitiesID)] = DataValue.unsigned(
                    features.rawValue)
                values[path(.colorControlID, .clusterColorControlAttributeColorTemperatureMiredsID)] =
                    DataValue.unsigned(
                        mireds)
                values[path(.colorControlID, .clusterColorControlAttributeColorTempPhysicalMinMiredsID)] =
                    DataValue.unsigned(physicalMiredsRange.lowerBound)
                values[path(.colorControlID, .clusterColorControlAttributeColorTempPhysicalMaxMiredsID)] =
                    DataValue.unsigned(physicalMiredsRange.upperBound)
                values[path(.colorControlID, .clusterColorControlAttributeCurrentHueID)] = DataValue.unsigned(
                    LightMath.hueSaturationValue(color.hue))
                values[path(.colorControlID, .clusterColorControlAttributeCurrentSaturationID)] = DataValue.unsigned(
                    LightMath.hueSaturationValue(color.saturation))
                values[path(.colorControlID, .clusterColorControlAttributeColorModeID)] = DataValue.unsigned(
                    mode.rawValue)
            }
            values[path(.descriptorID, .clusterDescriptorAttributeServerListID)] = clusters(servers)
            return values
        }

        // MARK: - Values

        private static func deviceTypes(_ types: [MTRDeviceTypeIDType]) -> [String: Any] {
            .array(types.map { .structure([0: DataValue.unsigned($0.rawValue), 1: DataValue.unsigned(1)]) })
        }

        private static func clusters(_ clusters: [MTRClusterIDType]) -> [String: Any] {
            .array(clusters.map { DataValue.unsigned($0.rawValue) })
        }

        private static func neighbor(address: UInt64, rloc16: Int, quality: Int, rssi: Int, isChild: Bool) -> [String:
            Any]
        {
            .structure([
                0: DataValue.unsigned(address), 2: DataValue.unsigned(rloc16), 5: DataValue.unsigned(quality),
                6: .signed(rssi), 7: .signed(rssi - 2), 8: DataValue.unsigned(0), 13: DataValue.boolean(isChild),
            ])
        }

        private static func fabric(index: Int, vendorID: Int, label: String) -> [String: Any] {
            .structure([
                2: DataValue.unsigned(vendorID), 5: DataValue.utf8String(label), 0xFE: DataValue.unsigned(index),
            ])
        }
    }

    extension [String: Any] {
        fileprivate static func array(_ items: [[String: Any]]) -> Self {
            [MTRTypeKey: MTRArrayValueType, MTRValueKey: items.map { [MTRDataKey: $0] }]
        }

        fileprivate static func structure(_ fields: [UInt64: [String: Any]]) -> Self {
            [
                MTRTypeKey: MTRStructureValueType,
                MTRValueKey: fields.sorted { $0.key < $1.key }.map {
                    [MTRContextTagKey: NSNumber(value: $0.key), MTRDataKey: $0.value]
                },
            ]
        }

        fileprivate static func signed(_ value: Int) -> Self {
            [MTRTypeKey: MTRSignedIntegerValueType, MTRValueKey: NSNumber(value: value)]
        }

        fileprivate static func octets(_ value: Data) -> Self {
            [MTRTypeKey: MTROctetStringValueType, MTRValueKey: value]
        }
    }
#endif
