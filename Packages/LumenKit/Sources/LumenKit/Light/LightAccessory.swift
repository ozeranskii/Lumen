import Foundation
import Matter
import Observation
import os

/// A light, or another switchable load, on one endpoint of a Matter node on Lumen's fabric.
///
/// State comes from the node's connection: its `MTRDevice` keeps a subscription to the
/// node, caches every attribute in the controller storage and reports changes, including
/// those made by other administrators such as Apple Home. Commands pass expected values,
/// so the cache and the interface update immediately and roll back if the command fails.
///
/// The light offers only the controls its clusters support; ``capabilities`` lists them.
@MainActor
@Observable
public final class LightAccessory: Identifiable {
    /// Whether the light answers on the network, as `MTRDevice` last saw it.
    public enum Reachability: Sendable { case unknown, reachable, unreachable }

    /// Details from the Basic Information cluster, or, for a light behind a bridge, from
    /// its Bridged Device Basic Information cluster.
    public struct Info: Sendable, Equatable {
        public var vendor: String?
        public var product: String?
        public var firmware: String?
        public var serial: String?
    }

    public nonisolated let id: LightID
    public nonisolated var nodeID: UInt64 { id.nodeID }
    public nonisolated var endpoint: UInt16 { id.endpoint }

    public private(set) var kind: LightKind = .light
    /// What the light can do beyond turning on and off.
    public private(set) var capabilities: LightCapabilities = []
    public private(set) var isOn = false
    /// The Level Control cluster's `CurrentLevel`, or the top of ``levelRange`` until it's known.
    public var level: UInt8 { currentLevel ?? levelRange.upperBound }
    /// The levels the light supports, from its `MinLevel` and `MaxLevel`, or the
    /// specification's defaults for its Level Control features until they're known.
    public var levelRange: ClosedRange<UInt8> {
        let defaults = LightMath.defaultLevelRange(lighting: levelFeatures.contains(.lighting))
        let lower = minLevel ?? defaults.lowerBound
        let upper = maxLevel ?? defaults.upperBound
        return lower <= upper ? lower...upper : defaults
    }
    public private(set) var mireds: UInt16 = 250
    public private(set) var miredsRange: ClosedRange<UInt16> = LightMath.defaultMiredsRange
    /// How a color light currently produces its light.
    public private(set) var colorMode: LightColorMode = .colorTemperature
    /// The light's color when ``colorMode`` is ``LightColorMode/color``.
    public private(set) var color = LightColor(hue: 0, saturation: 0)
    public private(set) var startUpBehavior: StartUpBehavior = .previous
    /// A Boolean value that indicates whether the light stores what it does when power
    /// returns, in the On/Off cluster's optional `StartUpOnOff` attribute.
    public private(set) var supportsStartUpBehavior = false
    /// A Boolean value that indicates whether the light can blink to show where it is.
    public private(set) var supportsIdentify = false
    /// The message of the last command that failed.
    public private(set) var lastError: String?
    /// A Boolean value that indicates whether the light is blinking to show where it is,
    /// from the Identify cluster's `IdentifyTime`.
    public var isIdentifying: Bool { identifyTime > 0 }

    /// The transition time, in seconds, for brightness, color temperature and color changes.
    public internal(set) var transition: Double = LumenSettings.defaultTransition
    /// The room Lumen lists the light in, or `nil` if it has none.
    public internal(set) var room: String?
    /// The name Lumen stores for a light that shares its node with other lights.
    public internal(set) var customName: String?

    /// The light's Matter device type, or `nil` if its endpoint lists none Lumen knows.
    public private(set) var deviceType: LightDeviceType?
    /// A Boolean value that indicates whether the light is behind a bridge, such as a
    /// Zigbee light that a hub brings into Matter.
    public var isBridged: Bool { bridgedNodeEndpoint != nil }
    /// The endpoint with the Bridged Device Basic Information cluster that describes the
    /// light, or `nil` if the light isn't behind a bridge.
    private(set) var bridgedNodeEndpoint: UInt16?

    @ObservationIgnored let node: MatterNode
    private var bridgedLabel: String?
    private var bridgedInfo = Info()
    private var bridgedReachable = true
    private var currentLevel: UInt8?
    private var minLevel: UInt8?
    private var maxLevel: UInt8?
    private var levelFeatures: MTRLevelControlFeature = []
    private var identifyTime: UInt16 = 0
    private var colorCapabilityBits: UInt32?
    private var colorFeatureBits: UInt32?
    private var colorModeValue: UInt8?
    private var currentHue: UInt8 = 0
    private var currentSaturation: UInt8 = 0
    private var currentX: UInt16?
    private var currentY: UInt16?
    private var endpointDescription: EndpointDescription

    init(id: LightID, node: MatterNode) {
        self.id = id
        self.node = node
        endpointDescription = EndpointDescription(endpoint: id.endpoint)
    }

    // MARK: - Derived values

    /// The name Lumen shows for the light.
    public var name: String {
        if let customName, !customName.isEmpty { return customName }
        if let bridgedLabel, !bridgedLabel.isEmpty { return bridgedLabel }
        if !sharesNode, let nodeLabel = node.nodeLabel, !nodeLabel.isEmpty { return nodeLabel }
        return defaultName
    }

    /// The name shown when the light has none of its own.
    ///
    /// A light behind a bridge shows its product name. A light that shares a device with
    /// other lights, such as one zone of a light strip, shows the device's name and its
    /// position, like "Light Strip 2".
    public var defaultName: String {
        if isBridged, let product = bridgedInfo.product { return product }
        guard sharesNode else { return deviceName }
        return String(localized: "\(deviceName) \(node.position(of: self))", bundle: .module)
    }

    /// The name of the device the light is on: its `NodeLabel`, or its product name.
    public var deviceName: String {
        if let nodeLabel = node.nodeLabel, !nodeLabel.isEmpty { return nodeLabel }
        return node.info.product ?? String(localized: "Light", bundle: .module)
    }

    /// The name the light can store on itself for every Matter controller to show, or
    /// `nil` if Lumen keeps the name because the light shares its node with other lights.
    public var nodeLabel: String? { sharesNode ? nil : node.nodeLabel }

    /// A Boolean value that indicates whether the light shares its Matter node with other
    /// lights, as on a bridge, a light strip with zones or a multi-gang switch.
    ///
    /// Removing such a light removes the whole node, with all of its lights.
    public var sharesNode: Bool { node.isBridge || node.lights.count > 1 }

    /// The other lights on the same Matter node.
    public var siblings: [LightAccessory] { node.lights.filter { $0 !== self } }

    public var info: Info { isBridged ? bridgedInfo : node.info }

    /// Where the firmware update of the light's node stands.
    public var firmwareStatus: FirmwareStatus { node.firmware }
    /// A Boolean value that indicates whether Lumen can update the light's firmware over
    /// Matter: its node has an OTA Software Update Requestor, and the light isn't behind a
    /// bridge, whose devices update through the bridge's own app.
    public var supportsFirmwareUpdates: Bool { !isBridged && node.otaRequestorEndpoint != nil }

    public var reachability: Reachability {
        isBridged && !bridgedReachable ? .unreachable : node.reachability
    }

    public var brightness: Double { LightMath.fraction(fromLevel: level, in: levelRange) }
    /// The brightness range, from 0 to 1, over which the light stays on.
    public var brightnessRange: ClosedRange<Double> { LightMath.brightnessRange(for: levelRange) }
    public var kelvin: Double { LightMath.kelvin(fromMireds: mireds) }
    public var kelvinRange: ClosedRange<Double> { LightMath.kelvinRange(for: miredsRange) }
    /// Where the color temperature lies in the light's range, from 0 for warmest to 1 for coolest.
    public var coolness: Double { LightMath.coolness(mireds: mireds, in: miredsRange) }
    /// A Boolean value that indicates whether commands can be sent; an unknown state counts as reachable.
    public var isReachable: Bool { reachability != .unreachable }

    // MARK: - Commands

    public func setPower(_ on: Bool) async {
        await send(.power(on))
    }

    public func toggle() async {
        await setPower(!isOn)
    }

    /// Sets the brightness, from 0 to 1, and turns the light on if it's off.
    ///
    /// Uses `MoveToLevelWithOnOff`, so the on/off state follows the level. Does nothing if
    /// the light can't dim.
    public func setBrightness(_ fraction: Double) async {
        await send(.brightness(fraction))
    }

    /// Sets the color temperature in kelvin, clamped to the light's range.
    ///
    /// Uses the `ExecuteIfOff` option, so a light that's off takes the new temperature and
    /// shows it when it turns on. Does nothing if the light has no tunable white.
    public func setKelvin(_ kelvin: Double) async {
        await send(.kelvin(kelvin))
    }

    /// Sets the color, with the `ExecuteIfOff` option like ``setKelvin(_:)``.
    ///
    /// Uses `MoveToHueAndSaturation` when the light supports hue and saturation, and
    /// otherwise `MoveToColor` with the color's CIE 1931 chromaticity. Does nothing if the
    /// light can't show a color.
    public func setColor(_ color: LightColor) async {
        await send(.color(color))
    }

    /// Applies the scene with whatever the light supports; see ``LightScene/commands(for:)``.
    public func apply(_ scene: LightScene) async {
        for command in scene.commands(for: capabilities) {
            await send(command)
        }
    }

    /// How long the light blinks when asked to identify itself, in seconds.
    public static let identifyDuration: UInt16 = 6

    /// Makes the light blink so the person can find it.
    ///
    /// ``isIdentifying`` follows the light's `IdentifyTime`. The expected value lasts as
    /// long as the blinking, so it also ends for a light that doesn't report the attribute.
    public func identify(seconds: UInt16 = identifyDuration) async {
        guard supportsIdentify else { return }
        await perform { try await node.connection.identify(endpoint: endpoint, seconds: seconds) }
    }

    /// Sets what the light does when power returns.
    public func setStartUpBehavior(_ behavior: StartUpBehavior) {
        guard supportsStartUpBehavior else { return }
        let value = behavior.matterValue.map { DataValue.unsigned($0.rawValue) } ?? DataValue.null
        startUpBehavior = behavior
        node.connection.write(
            value, endpoint: endpoint, cluster: .onOffID, attribute: .clusterOnOffAttributeStartUpOnOffID)
    }

    public func clearError() { lastError = nil }

    // MARK: - Internals

    private var endpointNumber: NSNumber { NSNumber(value: endpoint) }

    private var profile: EndpointProfile {
        EndpointProfile(
            endpoint: endpoint, capabilities: capabilities, levelRange: levelRange, miredsRange: miredsRange,
            transitionTime: LightMath.transitionTime(seconds: transition))
    }

    private func send(_ command: LightCommand) async {
        await perform { try await node.connection.send(command, to: profile) }
    }

    private func perform(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            lastError = nil
        } catch {
            Log.light.error("Command failed for light \(self.id): \(error.localizedDescription, privacy: .public)")
            lastError = error.localizedDescription
        }
    }

    /// Takes the clusters and device types the node's Descriptor cluster lists for the endpoint.
    func update(description: EndpointDescription) {
        endpointDescription = description
        kind = description.kind
        deviceType = description.deviceType
        bridgedNodeEndpoint = description.bridgedNodeEndpoint
        supportsIdentify = description.serverClusters.contains(Cluster.identifyID.rawValue)
        updateCapabilities()
    }

    /// Updates every value from the connection's attribute cache.
    func refreshFromCache() {
        let clusters: [Cluster] = [.onOffID, .levelControlID, .colorControlID, .identifyID]
        var paths = clusters.map { cluster in
            MTRAttributeRequestPath(
                endpointID: endpointNumber, clusterID: NSNumber(value: cluster.rawValue), attributeID: nil
            )
        }
        if let bridgedNodeEndpoint {
            paths.append(
                MTRAttributeRequestPath(
                    endpointID: NSNumber(value: bridgedNodeEndpoint),
                    clusterID: NSNumber(value: Cluster.bridgedDeviceBasicInformationID.rawValue), attributeID: nil))
        }
        for item in node.connection.readAttributePaths(paths) {
            guard let path = item[MTRAttributePathKey] as? MTRAttributePath else { continue }
            apply(
                cluster: path.cluster.uint32Value, attribute: path.attribute.uint32Value,
                value: item[MTRDataKey] as? [String: Any]
            )
        }
    }

    /// Applies one attribute value from a report or the cache.
    func apply(cluster: UInt32, attribute: UInt32, value: [String: Any]?) {
        switch cluster {
        case Cluster.onOffID.rawValue: applyOnOff(attribute: attribute, value: value)
        case Cluster.levelControlID.rawValue: applyLevelControl(attribute: attribute, value: value)
        case Cluster.colorControlID.rawValue: applyColorControl(attribute: attribute, value: value)
        case Cluster.identifyID.rawValue:
            if attribute == Attribute.clusterIdentifyAttributeIdentifyTimeID.rawValue {
                identifyTime = DataValue.number(value)?.uint16Value ?? 0
            }
        case Cluster.bridgedDeviceBasicInformationID.rawValue:
            applyBridgedInformation(attribute: attribute, value: value)
        default: break
        }
    }

    private func applyOnOff(attribute: UInt32, value: [String: Any]?) {
        let number = DataValue.number(value)
        switch attribute {
        case Attribute.clusterOnOffAttributeOnOffID.rawValue:
            if let number { isOn = number.boolValue }
        case Attribute.clusterOnOffAttributeStartUpOnOffID.rawValue:
            supportsStartUpBehavior = true
            startUpBehavior = StartUpBehavior(matterValue: DataValue.isNull(value) ? nil : number?.uint8Value)
        case Attribute.globalAttributeAttributeListID.rawValue:
            let attributes = DataValue.numberArray(value).map(\.uint32Value)
            supportsStartUpBehavior = attributes.contains(Attribute.clusterOnOffAttributeStartUpOnOffID.rawValue)
        default:
            break
        }
    }

    private func applyLevelControl(attribute: UInt32, value: [String: Any]?) {
        let number = DataValue.number(value)
        switch attribute {
        case Attribute.clusterLevelControlAttributeCurrentLevelID.rawValue:
            if let number { currentLevel = number.uint8Value }
        case Attribute.clusterLevelControlAttributeMinLevelID.rawValue:
            minLevel = number?.uint8Value
        case Attribute.clusterLevelControlAttributeMaxLevelID.rawValue:
            maxLevel = number?.uint8Value
        case Attribute.globalAttributeFeatureMapID.rawValue:
            levelFeatures = MTRLevelControlFeature(rawValue: number?.uint32Value ?? 0)
        default:
            break
        }
    }

    private func applyColorControl(attribute: UInt32, value: [String: Any]?) {
        guard let number = DataValue.number(value) else { return }
        switch attribute {
        case Attribute.clusterColorControlAttributeColorTemperatureMiredsID.rawValue:
            mireds = number.uint16Value
        case Attribute.clusterColorControlAttributeColorTempPhysicalMinMiredsID.rawValue:
            if number.uint16Value > 0, number.uint16Value < miredsRange.upperBound {
                miredsRange = number.uint16Value...miredsRange.upperBound
            }
        case Attribute.clusterColorControlAttributeColorTempPhysicalMaxMiredsID.rawValue:
            if number.uint16Value > miredsRange.lowerBound {
                miredsRange = miredsRange.lowerBound...number.uint16Value
            }
        case Attribute.clusterColorControlAttributeColorModeID.rawValue:
            colorModeValue = number.uint8Value
            colorMode =
                number.uint8Value == MTRColorControlColorMode.colorTemperatureMireds.rawValue
                ? .colorTemperature : .color
        case Attribute.clusterColorControlAttributeCurrentHueID.rawValue:
            currentHue = number.uint8Value
        case Attribute.clusterColorControlAttributeCurrentSaturationID.rawValue:
            currentSaturation = number.uint8Value
        case Attribute.clusterColorControlAttributeCurrentXID.rawValue:
            currentX = number.uint16Value
        case Attribute.clusterColorControlAttributeCurrentYID.rawValue:
            currentY = number.uint16Value
        case Attribute.clusterColorControlAttributeColorCapabilitiesID.rawValue:
            colorCapabilityBits = number.uint32Value
            updateCapabilities()
        case Attribute.globalAttributeFeatureMapID.rawValue:
            colorFeatureBits = number.uint32Value
            updateCapabilities()
        default:
            return
        }
        updateColor()
    }

    private func applyBridgedInformation(attribute: UInt32, value: [String: Any]?) {
        let text = DataValue.string(value)
        switch attribute {
        case Attribute.clusterBridgedDeviceBasicInformationAttributeNodeLabelID.rawValue: bridgedLabel = text
        case Attribute.clusterBridgedDeviceBasicInformationAttributeVendorNameID.rawValue: bridgedInfo.vendor = text
        case Attribute.clusterBridgedDeviceBasicInformationAttributeProductNameID.rawValue: bridgedInfo.product = text
        case Attribute.clusterBridgedDeviceBasicInformationAttributeSoftwareVersionStringID.rawValue:
            bridgedInfo.firmware = text
        case Attribute.clusterBridgedDeviceBasicInformationAttributeSerialNumberID.rawValue: bridgedInfo.serial = text
        case Attribute.clusterBridgedDeviceBasicInformationAttributeReachableID.rawValue:
            bridgedReachable = DataValue.number(value)?.boolValue ?? true
        default: break
        }
    }

    private func updateCapabilities() {
        capabilities = endpointDescription.capabilities(
            colorCapabilities: colorCapabilityBits, colorFeatures: colorFeatureBits)
    }

    /// Updates ``color`` from the attributes that the current color mode uses.
    private func updateColor() {
        switch colorModeValue {
        case MTRColorControlColorMode.currentHueAndCurrentSaturation.rawValue:
            color = LightColor(
                hue: LightMath.fraction(fromHueSaturationValue: currentHue),
                saturation: LightMath.fraction(fromHueSaturationValue: currentSaturation)
            )
        case MTRColorControlColorMode.currentXAndCurrentY.rawValue:
            guard let currentX, let currentY else { return }
            color = LightMath.color(
                fromChromaticity: LightMath.coordinate(fromChromaticityValue: currentX),
                LightMath.coordinate(fromChromaticityValue: currentY)
            )
        default:
            break
        }
    }
}

private typealias Cluster = MTRClusterIDType
private typealias Attribute = MTRAttributeIDType
