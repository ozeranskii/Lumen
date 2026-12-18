import Foundation
import Matter

/// A change to a light's state, independent of the process that sends it.
public enum LightCommand: Sendable, Equatable {
    case power(Bool)
    /// A brightness from 0 to 1; it also turns the light on.
    case brightness(Double)
    case kelvin(Double)
    case color(LightColor)
}

extension LightScene {
    /// Returns the commands that apply the scene to a light with the given capabilities.
    ///
    /// A color light takes the scene's color, a tunable-white light its color temperature,
    /// and a dimmable light its brightness. A light that only switches turns on.
    public func commands(for capabilities: LightCapabilities) -> [LightCommand] {
        var commands: [LightCommand] = []
        if let color, capabilities.supportsColor {
            commands.append(.color(color))
        } else if capabilities.contains(.colorTemperature) {
            commands.append(.kelvin(kelvin))
        }
        commands.append(capabilities.contains(.brightness) ? .brightness(brightness) : .power(true))
        return commands
    }
}

/// What a command needs to know about the endpoint it goes to.
struct EndpointProfile: Sendable, Equatable {
    let endpoint: UInt16
    let capabilities: LightCapabilities
    let levelRange: ClosedRange<UInt8>
    let miredsRange: ClosedRange<UInt16>
    /// The transition time in tenths of a second.
    let transitionTime: UInt16
}

/// Sends commands to one endpoint of a node through its `MTRDevice`.
///
/// Commands pass expected values, so the device cache, and with it the interface, updates
/// immediately and rolls back if the command fails. A command the endpoint's capabilities
/// don't cover does nothing.
@MainActor
struct EndpointControl {
    let device: MTRDevice
    let profile: EndpointProfile

    private var endpoint: UInt16 { profile.endpoint }
    private var capabilities: LightCapabilities { profile.capabilities }
    private var levelRange: ClosedRange<UInt8> { profile.levelRange }
    private var miredsRange: ClosedRange<UInt16> { profile.miredsRange }
    private var transitionTime: UInt16 { profile.transitionTime }

    /// How long expected values stay in the cache without a report, in milliseconds.
    static let expectedInterval: NSNumber = 5_000
    private static let executeIfOff = NSNumber(value: MTRColorControlOptionsBitmap.executeIfOff.rawValue)

    func send(_ command: LightCommand) async throws {
        switch command {
        case .power(let on): try await setPower(on)
        case .brightness(let fraction): try await setBrightness(fraction)
        case .kelvin(let kelvin): try await setKelvin(kelvin)
        case .color(let color): try await setColor(color)
        }
    }

    // MARK: - Commands

    private func setPower(_ on: Bool) async throws {
        guard let cluster = MTRClusterOnOff(device: device, endpointID: endpointNumber, queue: .main) else { return }
        let expected = [expected(Cluster.onOffID, Attribute.clusterOnOffAttributeOnOffID, DataValue.boolean(on))]
        if on {
            try await cluster.on(with: nil, expectedValues: expected, expectedValueInterval: Self.expectedInterval)
        } else {
            try await cluster.off(with: nil, expectedValues: expected, expectedValueInterval: Self.expectedInterval)
        }
    }

    /// Uses `MoveToLevelWithOnOff`, so the on/off state follows the level.
    private func setBrightness(_ fraction: Double) async throws {
        guard capabilities.contains(.brightness),
            let cluster = MTRClusterLevelControl(device: device, endpointID: endpointNumber, queue: .main)
        else { return }
        let target = LightMath.level(fromFraction: fraction, in: levelRange)
        let params = MTRLevelControlClusterMoveToLevelWithOnOffParams()
        params.level = NSNumber(value: target)
        params.transitionTime = NSNumber(value: transitionTime)
        params.optionsMask = 0
        params.optionsOverride = 0
        let expected = [
            expected(
                Cluster.levelControlID, Attribute.clusterLevelControlAttributeCurrentLevelID, DataValue.unsigned(target)
            ),
            expected(Cluster.onOffID, Attribute.clusterOnOffAttributeOnOffID, DataValue.boolean(true)),
        ]
        try await cluster.moveToLevelWithOnOff(
            with: params, expectedValues: expected, expectedValueInterval: Self.expectedInterval)
    }

    /// Uses the `ExecuteIfOff` option, so a light that's off takes the new temperature and
    /// shows it when it turns on.
    private func setKelvin(_ kelvin: Double) async throws {
        guard capabilities.contains(.colorTemperature),
            let cluster = MTRClusterColorControl(device: device, endpointID: endpointNumber, queue: .main)
        else { return }
        let target = LightMath.mireds(fromKelvin: kelvin, clampedTo: miredsRange)
        let params = MTRColorControlClusterMoveToColorTemperatureParams()
        params.colorTemperatureMireds = NSNumber(value: target)
        params.transitionTime = NSNumber(value: transitionTime)
        params.optionsMask = Self.executeIfOff
        params.optionsOverride = Self.executeIfOff
        let expected = [
            expected(
                Cluster.colorControlID, Attribute.clusterColorControlAttributeColorTemperatureMiredsID,
                DataValue.unsigned(target)),
            expected(
                Cluster.colorControlID, Attribute.clusterColorControlAttributeColorModeID,
                DataValue.unsigned(MTRColorControlColorMode.colorTemperatureMireds.rawValue)),
        ]
        try await cluster.moveToColorTemperature(
            with: params, expectedValues: expected, expectedValueInterval: Self.expectedInterval)
    }

    /// Uses `MoveToHueAndSaturation` when the light supports hue and saturation, and
    /// otherwise `MoveToColor` with the color's CIE 1931 chromaticity, both with the
    /// `ExecuteIfOff` option.
    private func setColor(_ color: LightColor) async throws {
        guard capabilities.supportsColor,
            let cluster = MTRClusterColorControl(device: device, endpointID: endpointNumber, queue: .main)
        else { return }
        if capabilities.contains(.hueSaturation) {
            let hue = LightMath.hueSaturationValue(color.hue)
            let saturation = LightMath.hueSaturationValue(color.saturation)
            let params = MTRColorControlClusterMoveToHueAndSaturationParams()
            params.hue = NSNumber(value: hue)
            params.saturation = NSNumber(value: saturation)
            params.transitionTime = NSNumber(value: transitionTime)
            params.optionsMask = Self.executeIfOff
            params.optionsOverride = Self.executeIfOff
            let expected = [
                expected(
                    Cluster.colorControlID, Attribute.clusterColorControlAttributeCurrentHueID, DataValue.unsigned(hue)),
                expected(
                    Cluster.colorControlID, Attribute.clusterColorControlAttributeCurrentSaturationID,
                    DataValue.unsigned(saturation)),
                expected(
                    Cluster.colorControlID, Attribute.clusterColorControlAttributeColorModeID,
                    DataValue.unsigned(MTRColorControlColorMode.currentHueAndCurrentSaturation.rawValue)),
            ]
            try await cluster.moveToHueAndSaturation(
                with: params, expectedValues: expected, expectedValueInterval: Self.expectedInterval)
        } else {
            let chromaticity = LightMath.chromaticity(of: color)
            let x = LightMath.chromaticityValue(chromaticity.x)
            let y = LightMath.chromaticityValue(chromaticity.y)
            let params = MTRColorControlClusterMoveToColorParams()
            params.colorX = NSNumber(value: x)
            params.colorY = NSNumber(value: y)
            params.transitionTime = NSNumber(value: transitionTime)
            params.optionsMask = Self.executeIfOff
            params.optionsOverride = Self.executeIfOff
            let expected = [
                expected(
                    Cluster.colorControlID, Attribute.clusterColorControlAttributeCurrentXID, DataValue.unsigned(x)),
                expected(
                    Cluster.colorControlID, Attribute.clusterColorControlAttributeCurrentYID, DataValue.unsigned(y)),
                expected(
                    Cluster.colorControlID, Attribute.clusterColorControlAttributeColorModeID,
                    DataValue.unsigned(MTRColorControlColorMode.currentXAndCurrentY.rawValue)),
            ]
            try await cluster.moveToColor(
                with: params, expectedValues: expected, expectedValueInterval: Self.expectedInterval)
        }
    }

    // MARK: - Internals

    private var endpointNumber: NSNumber { NSNumber(value: endpoint) }

    private func expected(_ cluster: Cluster, _ attribute: Attribute, _ value: [String: Any]) -> [String: Any] {
        DataValue.expected(endpoint: endpoint, cluster: cluster, attribute: attribute, value: value)
    }
}

private typealias Cluster = MTRClusterIDType
private typealias Attribute = MTRAttributeIDType
