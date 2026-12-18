import Foundation
import Matter

/// The identity of a light: a Matter node and one of its endpoints.
///
/// A bridge, a light strip with zones or a two-gang switch is one node with several
/// lights, one per endpoint.
public struct LightID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let nodeID: UInt64
    public let endpoint: UInt16

    public init(nodeID: UInt64, endpoint: UInt16) {
        self.nodeID = nodeID
        self.endpoint = endpoint
    }

    /// A stable string form, `<node ID>/<endpoint>` in decimal, for storage and identifiers.
    public var description: String { "\(nodeID)/\(endpoint)" }

    /// Parses the string form that ``description`` produces.
    public init?(_ description: String) {
        let parts = description.split(separator: "/")
        guard parts.count == 2, let nodeID = UInt64(parts[0]), let endpoint = UInt16(parts[1]) else { return nil }
        self.init(nodeID: nodeID, endpoint: endpoint)
    }
}

/// What a light can do beyond turning on and off.
public struct LightCapabilities: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// Dimming, from the Level Control cluster.
    public static let brightness = LightCapabilities(rawValue: 1 << 0)
    /// Tunable white, from the Color Control cluster's color temperature feature.
    public static let colorTemperature = LightCapabilities(rawValue: 1 << 1)
    /// Color by hue and saturation, from the Color Control cluster.
    public static let hueSaturation = LightCapabilities(rawValue: 1 << 2)
    /// Color by CIE 1931 x and y chromaticity, from the Color Control cluster.
    public static let xy = LightCapabilities(rawValue: 1 << 3)

    /// Either way of setting a color.
    public static let color: LightCapabilities = [.hueSaturation, .xy]

    /// A Boolean value that indicates whether the light can show a color.
    public var supportsColor: Bool { !isDisjoint(with: .color) }
}

/// The kind of device behind a light's endpoint.
public enum LightKind: String, Sendable, Hashable, Codable {
    case light
    /// A plug-in unit that switches whatever is plugged into it.
    case outlet
    /// A control mounted in a wall or ceiling that switches the load wired to it.
    case mountedControl
}

/// The Matter device type of a light's endpoint, from the Matter Device Library
/// specification's lighting and smart plug types.
public enum LightDeviceType: String, Sendable, Hashable, Codable, CaseIterable {
    case onOffLight
    case dimmableLight
    case colorTemperatureLight
    case extendedColorLight
    case onOffPlugInUnit
    case dimmablePlugInUnit
    case mountedOnOffControl
    case mountedDimmableLoadControl

    /// The device type's identifier.
    var id: UInt32 {
        switch self {
        case .onOffLight: MatterDeviceType.onOffLight
        case .dimmableLight: MatterDeviceType.dimmableLight
        case .colorTemperatureLight: MatterDeviceType.colorTemperatureLight
        case .extendedColorLight: MatterDeviceType.extendedColorLight
        case .onOffPlugInUnit: MatterDeviceType.onOffPlugInUnit
        case .dimmablePlugInUnit: MatterDeviceType.dimmablePlugInUnit
        case .mountedOnOffControl: MatterDeviceType.mountedOnOffControl
        case .mountedDimmableLoadControl: MatterDeviceType.mountedDimmableLoadControl
        }
    }

    /// Every type, the one to show first when an endpoint lists several: lights before
    /// plugs and mounted controls, and each type before the types it extends.
    static let byPrecedence: [LightDeviceType] = [
        .extendedColorLight, .colorTemperatureLight, .dimmableLight, .onOffLight,
        .mountedDimmableLoadControl, .mountedOnOffControl, .dimmablePlugInUnit, .onOffPlugInUnit,
    ]

    /// The kind of device the type stands for.
    public var kind: LightKind {
        switch self {
        case .onOffLight, .dimmableLight, .colorTemperatureLight, .extendedColorLight: .light
        case .onOffPlugInUnit, .dimmablePlugInUnit: .outlet
        case .mountedOnOffControl, .mountedDimmableLoadControl: .mountedControl
        }
    }

    /// The device type's name, as the specification gives it, for the current locale.
    public var localizedName: String {
        switch self {
        case .onOffLight: String(localized: "On/Off Light", bundle: .module)
        case .dimmableLight: String(localized: "Dimmable Light", bundle: .module)
        case .colorTemperatureLight: String(localized: "Color Temperature Light", bundle: .module)
        case .extendedColorLight: String(localized: "Extended Color Light", bundle: .module)
        case .onOffPlugInUnit: String(localized: "On/Off Plug-in Unit", bundle: .module)
        case .dimmablePlugInUnit: String(localized: "Dimmable Plug-in Unit", bundle: .module)
        case .mountedOnOffControl: String(localized: "Mounted On/Off Control", bundle: .module)
        case .mountedDimmableLoadControl: String(localized: "Mounted Dimmable Load Control", bundle: .module)
        }
    }
}

/// A color as hue and saturation, each from 0 to 1.
public struct LightColor: Sendable, Hashable, Codable {
    public var hue: Double
    public var saturation: Double

    public init(hue: Double, saturation: Double) {
        self.hue = hue - hue.rounded(.down)
        self.saturation = min(max(saturation, 0), 1)
    }
}

/// How a color light currently produces its light, from the Color Control cluster's `ColorMode`.
public enum LightColorMode: String, Sendable, Hashable, Codable {
    case colorTemperature
    case color
}

/// The Matter device types Lumen looks for in a node's Descriptor cluster.
enum MatterDeviceType {
    static let aggregator = MTRDeviceTypeIDType.aggregatorID.rawValue
    static let bridgedNode = MTRDeviceTypeIDType.bridgedNodeID.rawValue
    static let onOffLight = MTRDeviceTypeIDType.onOffLightID.rawValue
    static let dimmableLight = MTRDeviceTypeIDType.dimmableLightID.rawValue
    static let colorTemperatureLight = MTRDeviceTypeIDType.colorTemperatureLightID.rawValue
    static let extendedColorLight = MTRDeviceTypeIDType.extendedColorLightID.rawValue
    static let onOffPlugInUnit = MTRDeviceTypeIDType.onOffPlugInUnitID.rawValue
    static let dimmablePlugInUnit = MTRDeviceTypeIDType.dimmablePlugInUnitID.rawValue
    /// Mounted On/Off Control, 0x010F in the Matter Device Library specification.
    /// Matter.framework's constant for it is provisional and not in the public SDK.
    static let mountedOnOffControl: UInt32 = 0x010F
    /// Mounted Dimmable Load Control, 0x0110 in the Matter Device Library specification.
    /// Matter.framework's constant for it is provisional and not in the public SDK.
    static let mountedDimmableLoadControl: UInt32 = 0x0110

    static let lights: Set<UInt32> = [onOffLight, dimmableLight, colorTemperatureLight, extendedColorLight]
    static let outlets: Set<UInt32> = [
        onOffPlugInUnit, dimmablePlugInUnit, mountedOnOffControl, mountedDimmableLoadControl,
    ]
}

/// What a node's Descriptor cluster says about one of its endpoints.
struct EndpointDescription: Sendable, Hashable {
    var endpoint: UInt16
    var deviceTypes: Set<UInt32> = []
    var serverClusters: Set<UInt32> = []
    /// The endpoints the Descriptor cluster's `PartsList` puts under this one.
    var parts: Set<UInt16> = []
    /// The endpoint that stands for the bridged device the light belongs to, with its
    /// Bridged Device Basic Information cluster, or `nil` if the light isn't behind a bridge.
    ///
    /// ``lights(in:)`` sets it: it's the light's own endpoint or, for a bridged device
    /// composed of several endpoints, the Bridged Node endpoint above it.
    var bridgedNodeEndpoint: UInt16?

    /// A Boolean value that indicates whether the endpoint is a light or outlet that Lumen controls.
    ///
    /// The endpoint needs an On/Off server and, if it lists device types, a lighting or
    /// outlet device type, so a fan or an air purifier with On/Off isn't taken for a light.
    var isControllableLight: Bool {
        guard endpoint != 0, serverClusters.contains(MTRClusterIDType.onOffID.rawValue) else { return false }
        return deviceTypes.isEmpty
            || !deviceTypes.isDisjoint(with: MatterDeviceType.lights.union(MatterDeviceType.outlets))
    }

    /// The endpoint's most specific lighting or smart plug device type, or `nil` if it
    /// lists none.
    ///
    /// An endpoint can list more than one; a light type wins over the others, and a type
    /// with more features over the ones it extends, so an Extended Color Light that also
    /// lists Dimmable Light counts as an Extended Color Light.
    var deviceType: LightDeviceType? {
        LightDeviceType.byPrecedence.first { deviceTypes.contains($0.id) }
    }

    /// The kind of device, from its device type; an endpoint without one counts as a light.
    var kind: LightKind { deviceType?.kind ?? .light }

    /// A Boolean value that indicates whether the light is behind a bridge.
    var isBridged: Bool { bridgedNodeEndpoint != nil }

    private var isBridgedNode: Bool { deviceTypes.contains(MatterDeviceType.bridgedNode) }

    /// Returns the capabilities the endpoint's clusters and Color Control features allow.
    ///
    /// The color capabilities come from the Color Control cluster's `ColorCapabilities`
    /// or, until it arrives, its `FeatureMap`. With neither known, the light offers no color
    /// controls rather than guessing.
    ///
    /// - Parameters:
    ///   - colorCapabilities: The `ColorCapabilities` bitmap, or `nil` if unknown.
    ///   - colorFeatures: The Color Control `FeatureMap`, or `nil` if unknown.
    func capabilities(colorCapabilities: UInt32?, colorFeatures: UInt32?) -> LightCapabilities {
        var result: LightCapabilities = []
        if serverClusters.contains(MTRClusterIDType.levelControlID.rawValue) { result.insert(.brightness) }
        guard serverClusters.contains(MTRClusterIDType.colorControlID.rawValue) else { return result }
        if let colorCapabilities {
            let bits = ColorCapabilities(rawValue: UInt16(truncatingIfNeeded: colorCapabilities))
            if bits.contains(.colorTemperature) { result.insert(.colorTemperature) }
            if bits.contains(.hueSaturation) { result.insert(.hueSaturation) }
            if bits.contains(.XY) { result.insert(.xy) }
        } else if let colorFeatures {
            let features = ColorFeatures(rawValue: colorFeatures)
            if features.contains(.colorTemperature) { result.insert(.colorTemperature) }
            if features.contains(.hueAndSaturation) { result.insert(.hueSaturation) }
            if features.contains(.XY) { result.insert(.xy) }
        }
        return result
    }

    /// Returns the endpoints that Lumen shows as lights, in endpoint order, each with the
    /// bridged device it belongs to.
    ///
    /// A bridge puts the Bridged Node device type on the light's endpoint or, for a device
    /// composed of several endpoints, on an endpoint whose `PartsList` holds the light's
    /// (Matter Device Library specification, Bridged Node). Of several such endpoints, the
    /// one with the fewest parts is the nearest.
    static func lights(in endpoints: [EndpointDescription]) -> [EndpointDescription] {
        let bridgedNodes = endpoints.filter(\.isBridgedNode).sorted { $0.parts.count < $1.parts.count }
        return endpoints.filter(\.isControllableLight).sorted { $0.endpoint < $1.endpoint }.map { light in
            var light = light
            light.bridgedNodeEndpoint =
                light.isBridgedNode
                ? light.endpoint : bridgedNodes.first { $0.parts.contains(light.endpoint) }?.endpoint
            return light
        }
    }
}

private typealias ColorCapabilities = MTRColorControlColorCapabilitiesBitmap
private typealias ColorFeatures = MTRColorControlFeature

extension Sequence<LightAccessory> {
    /// What at least one of the lights can do.
    @MainActor public var capabilities: LightCapabilities {
        reduce(into: []) { $0.formUnion($1.capabilities) }
    }
}
