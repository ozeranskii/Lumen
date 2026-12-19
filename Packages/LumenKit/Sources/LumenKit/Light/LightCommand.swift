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

extension EndpointProfile {
    private static let executeIfOff = MTRColorControlOptionsBitmap.executeIfOff.rawValue

    /// Returns the Matter command that carries out a light command on the endpoint, or
    /// `nil` if the endpoint's capabilities don't cover it.
    ///
    /// Each command has the attribute values it's expected to set, so the interface
    /// updates before the device reports them. Color commands run even while the light is
    /// off (`ExecuteIfOff`), so it turns on in the new color.
    func command(for command: LightCommand) -> MatterCommand? {
        switch command {
        case .power(let on): power(on)
        case .brightness(let fraction): brightness(fraction)
        case .kelvin(let kelvin): self.kelvin(kelvin)
        case .color(let color): self.color(color)
        }
    }

    /// The On/Off cluster's `On` or `Off` command.
    private func power(_ on: Bool) -> MatterCommand {
        MatterCommand(
            endpoint: endpoint, cluster: .onOffID,
            command: on ? .clusterOnOffCommandOnID : .clusterOnOffCommandOffID,
            expectedValues: [expected(.onOffID, .clusterOnOffAttributeOnOffID, DataValue.boolean(on))])
    }

    /// The Level Control cluster's `MoveToLevelWithOnOff` command, which also turns the
    /// light on.
    private func brightness(_ fraction: Double) -> MatterCommand? {
        guard capabilities.contains(.brightness) else { return nil }
        let level = LightMath.level(fromFraction: fraction, in: levelRange)
        return MatterCommand(
            endpoint: endpoint, cluster: .levelControlID, command: .clusterLevelControlCommandMoveToLevelWithOnOffID,
            fields: [
                0: DataValue.unsigned(level),
                1: DataValue.unsigned(transitionTime),
                2: DataValue.unsigned(0),
                3: DataValue.unsigned(0),
            ],
            expectedValues: [
                expected(.levelControlID, .clusterLevelControlAttributeCurrentLevelID, DataValue.unsigned(level)),
                expected(.onOffID, .clusterOnOffAttributeOnOffID, DataValue.boolean(true)),
            ])
    }

    /// The Color Control cluster's `MoveToColorTemperature` command, with the
    /// temperature clamped to the light's range.
    private func kelvin(_ kelvin: Double) -> MatterCommand? {
        guard capabilities.contains(.colorTemperature) else { return nil }
        let mireds = LightMath.mireds(fromKelvin: kelvin, clampedTo: miredsRange)
        return MatterCommand(
            endpoint: endpoint, cluster: .colorControlID, command: .clusterColorControlCommandMoveToColorTemperatureID,
            fields: [
                0: DataValue.unsigned(mireds),
                1: DataValue.unsigned(transitionTime),
                2: DataValue.unsigned(Self.executeIfOff),
                3: DataValue.unsigned(Self.executeIfOff),
            ],
            expectedValues: [
                expected(
                    .colorControlID, .clusterColorControlAttributeColorTemperatureMiredsID, DataValue.unsigned(mireds)),
                colorMode(.colorTemperatureMireds),
            ])
    }

    /// The Color Control cluster's `MoveToHueAndSaturation` command, or `MoveToColor` with
    /// CIE 1931 coordinates for a light that supports only those.
    private func color(_ color: LightColor) -> MatterCommand? {
        guard capabilities.supportsColor else { return nil }
        if capabilities.contains(.hueSaturation) {
            let hue = LightMath.hueSaturationValue(color.hue)
            let saturation = LightMath.hueSaturationValue(color.saturation)
            return MatterCommand(
                endpoint: endpoint, cluster: .colorControlID,
                command: .clusterColorControlCommandMoveToHueAndSaturationID,
                fields: [
                    0: DataValue.unsigned(hue),
                    1: DataValue.unsigned(saturation),
                    2: DataValue.unsigned(transitionTime),
                    3: DataValue.unsigned(Self.executeIfOff),
                    4: DataValue.unsigned(Self.executeIfOff),
                ],
                expectedValues: [
                    expected(.colorControlID, .clusterColorControlAttributeCurrentHueID, DataValue.unsigned(hue)),
                    expected(
                        .colorControlID, .clusterColorControlAttributeCurrentSaturationID,
                        DataValue.unsigned(saturation)),
                    colorMode(.currentHueAndCurrentSaturation),
                ])
        }
        let chromaticity = LightMath.chromaticity(of: color)
        let x = LightMath.chromaticityValue(chromaticity.x)
        let y = LightMath.chromaticityValue(chromaticity.y)
        return MatterCommand(
            endpoint: endpoint, cluster: .colorControlID, command: .clusterColorControlCommandMoveToColorID,
            fields: [
                0: DataValue.unsigned(x),
                1: DataValue.unsigned(y),
                2: DataValue.unsigned(transitionTime),
                3: DataValue.unsigned(Self.executeIfOff),
                4: DataValue.unsigned(Self.executeIfOff),
            ],
            expectedValues: [
                expected(.colorControlID, .clusterColorControlAttributeCurrentXID, DataValue.unsigned(x)),
                expected(.colorControlID, .clusterColorControlAttributeCurrentYID, DataValue.unsigned(y)),
                colorMode(.currentXAndCurrentY),
            ])
    }

    private func colorMode(_ mode: MTRColorControlColorMode) -> [String: Any] {
        expected(.colorControlID, .clusterColorControlAttributeColorModeID, DataValue.unsigned(mode.rawValue))
    }

    private func expected(_ cluster: MTRClusterIDType, _ attribute: MTRAttributeIDType, _ value: [String: Any])
        -> [String: Any]
    {
        DataValue.expected(endpoint: endpoint, cluster: cluster, attribute: attribute, value: value)
    }
}
