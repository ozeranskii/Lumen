import Foundation
import Matter
import Testing

@testable import LumenKit

/// Records the commands a connection sends and answers them as a node would.
@MainActor
private final class Node {
    private(set) var commands: [MatterCommand] = []
    /// The response to each command, or the error it fails with.
    var answer: (MatterCommand) throws -> [[String: Any]] = { _ in [] }

    func invoke(_ command: MatterCommand) throws -> [[String: Any]] {
        commands.append(command)
        return try answer(command)
    }
}

/// Collects what a connection reports to its observer.
@MainActor
private final class Reports: NodeConnectionObserver {
    private(set) var attributes: [[String: Any]] = []

    func connection(_ connection: any NodeConnection, didChangeState state: MTRDeviceState) {}

    func connection(_ connection: any NodeConnection, didReceive report: [[String: Any]]) {
        attributes += report
    }

    func connectionDidRefresh(_ connection: any NodeConnection) {}
}

/// Matter.framework's `MTRDevice` for a node on a controller that runs in memory. The node
/// isn't on the network, so the tests answer its commands; the device's cache, expected
/// values and delegate reports are Matter.framework's own.
@Suite("Device connection", .serialized)
@MainActor
final class DeviceConnectionTests {
    private let state: StoredState
    private let controller: LumenController
    private let node = Node()
    private let connection: DeviceConnection

    init() throws {
        state = try StoredState()
        controller = try state.startController(.app)
        connection = DeviceConnection(nodeID: 0x1234, controller: controller.controller) { [node] in
            try node.invoke($0)
        }
    }

    isolated deinit {
        controller.shutdown()
    }

    private static let colorLight = EndpointProfile(
        endpoint: 1, capabilities: [.brightness, .colorTemperature, .hueSaturation, .xy], levelRange: 1...254,
        miredsRange: 153...370, transitionTime: 4)

    // MARK: Commands

    @Test("Power goes as the On/Off cluster's On and Off commands")
    func sendsPower() async throws {
        try await connection.send(.power(true), to: Self.colorLight)
        try await connection.send(.power(false), to: Self.colorLight)

        #expect(node.commands.map(\.cluster) == [.onOffID, .onOffID])
        #expect(node.commands.map(\.command) == [.clusterOnOffCommandOnID, .clusterOnOffCommandOffID])
        #expect(node.commands.allSatisfy { $0.endpoint == 1 && $0.fields.isEmpty })
        #expect(expectedValues(of: node.commands[0]) == [path(.onOffID, .clusterOnOffAttributeOnOffID): true])
        #expect(expectedValues(of: node.commands[1]) == [path(.onOffID, .clusterOnOffAttributeOnOffID): false])
    }

    @Test("Brightness moves to a level in the light's range and turns it on")
    func sendsBrightness() async throws {
        try await connection.send(.brightness(0.5), to: Self.colorLight)

        let command = try #require(node.commands.first)
        #expect(command.cluster == .levelControlID)
        #expect(command.command == .clusterLevelControlCommandMoveToLevelWithOnOffID)
        let level = LightMath.level(fromFraction: 0.5, in: 1...254)
        #expect(fieldNumbers(of: command) == [UInt64(level), 4, 0, 0])
        #expect(
            expectedValues(of: command) == [
                path(.levelControlID, .clusterLevelControlAttributeCurrentLevelID): UInt64(level),
                path(.onOffID, .clusterOnOffAttributeOnOffID): true,
            ])
        #expect(command.expectedValueInterval == MatterCommand.defaultExpectedValueInterval)
    }

    @Test("A color temperature is clamped to the light's range and runs while the light is off")
    func sendsColorTemperature() async throws {
        try await connection.send(.kelvin(10_000), to: Self.colorLight)

        let command = try #require(node.commands.first)
        #expect(command.command == .clusterColorControlCommandMoveToColorTemperatureID)
        let executeIfOff = UInt64(MTRColorControlOptionsBitmap.executeIfOff.rawValue)
        #expect(fieldNumbers(of: command) == [153, 4, executeIfOff, executeIfOff])
        #expect(
            expectedValues(of: command) == [
                path(.colorControlID, .clusterColorControlAttributeColorTemperatureMiredsID): 153,
                path(.colorControlID, .clusterColorControlAttributeColorModeID):
                    UInt64(MTRColorControlColorMode.colorTemperatureMireds.rawValue),
            ])
    }

    @Test("A color goes as hue and saturation where the light supports them")
    func sendsHueAndSaturation() async throws {
        let color = LightColor(hue: 0.5, saturation: 0.25)
        try await connection.send(.color(color), to: Self.colorLight)

        let command = try #require(node.commands.first)
        #expect(command.command == .clusterColorControlCommandMoveToHueAndSaturationID)
        let hue = UInt64(LightMath.hueSaturationValue(0.5))
        let saturation = UInt64(LightMath.hueSaturationValue(0.25))
        let executeIfOff = UInt64(MTRColorControlOptionsBitmap.executeIfOff.rawValue)
        #expect(fieldNumbers(of: command) == [hue, saturation, 4, executeIfOff, executeIfOff])
        #expect(
            expectedValues(of: command) == [
                path(.colorControlID, .clusterColorControlAttributeCurrentHueID): hue,
                path(.colorControlID, .clusterColorControlAttributeCurrentSaturationID): saturation,
                path(.colorControlID, .clusterColorControlAttributeColorModeID):
                    UInt64(MTRColorControlColorMode.currentHueAndCurrentSaturation.rawValue),
            ])
    }

    @Test("A color goes as CIE 1931 coordinates to a light that supports only those")
    func sendsChromaticity() async throws {
        let light = EndpointProfile(
            endpoint: 2, capabilities: [.brightness, .xy], levelRange: 1...254, miredsRange: 153...370,
            transitionTime: 0)
        let color = LightColor(hue: 0, saturation: 1)
        try await connection.send(.color(color), to: light)

        let command = try #require(node.commands.first)
        #expect(command.endpoint == 2)
        #expect(command.command == .clusterColorControlCommandMoveToColorID)
        let chromaticity = LightMath.chromaticity(of: color)
        let x = UInt64(LightMath.chromaticityValue(chromaticity.x))
        let y = UInt64(LightMath.chromaticityValue(chromaticity.y))
        #expect(fieldNumbers(of: command).prefix(3) == [x, y, 0])
        #expect(
            expectedValues(of: command) == [
                path(.colorControlID, .clusterColorControlAttributeCurrentXID): x,
                path(.colorControlID, .clusterColorControlAttributeCurrentYID): y,
                path(.colorControlID, .clusterColorControlAttributeColorModeID):
                    UInt64(MTRColorControlColorMode.currentXAndCurrentY.rawValue),
            ])
    }

    @Test(
        "A light gets no command it can't carry out",
        arguments: [LightCommand.brightness(0.5), .kelvin(4_000), .color(LightColor(hue: 0.5, saturation: 1))])
    func skipsUnsupportedCommands(command: LightCommand) async throws {
        let plug = EndpointProfile(
            endpoint: 1, capabilities: [], levelRange: 1...254, miredsRange: 153...370, transitionTime: 0)
        try await connection.send(command, to: plug)
        #expect(node.commands.isEmpty)
    }

    @Test("Identify makes the endpoint blink, and the expected IdentifyTime lasts as long")
    func identifies() async throws {
        try await connection.identify(endpoint: 3, seconds: 6)

        let command = try #require(node.commands.first)
        #expect(
            (command.endpoint, command.cluster, command.command) == (3, .identifyID, .clusterIdentifyCommandIdentifyID))
        #expect(fieldNumbers(of: command) == [6])
        #expect(command.expectedValueInterval == 6_000)
    }

    @Test("Lumen announces itself as the OTA provider on endpoint 0 of its node")
    func announcesTheProvider() async throws {
        try await connection.announceOTAProvider(
            providerNodeID: controller.nodeID, vendorID: FabricIdentity.vendorID, requestorEndpoint: 0)

        let command = try #require(node.commands.first)
        #expect(command.cluster == .otaSoftwareUpdateRequestorID)
        #expect(command.command == .clusterOTASoftwareUpdateRequestorCommandAnnounceOTAProviderID)
        #expect(command.fields.keys.sorted() == [0, 1, 2, 4])
        #expect(
            fieldNumbers(of: command) == [
                controller.nodeID, UInt64(FabricIdentity.vendorID),
                UInt64(MTROTASoftwareUpdateRequestorAnnouncementReason.updateAvailable.rawValue), 0,
            ])
        #expect(command.expectedValues.isEmpty)
    }

    @Test("A command the node rejects fails with the node's error")
    func passesOnErrors() async {
        node.answer = { _ in throw MTRError(.timeout) }
        await #expect(throws: MTRError.self) { try await self.connection.send(.power(true), to: Self.colorLight) }
    }

    // MARK: Leaving the fabric

    @Test("Lumen leaves a node by removing its own fabric index")
    func removesItsFabric() async throws {
        knowFabricIndex(3)
        node.answer = { _ in Self.nocResponse(.OK) }

        try await connection.removeFabric()

        let command = try #require(node.commands.first)
        #expect(command.endpoint == MatterNode.rootEndpoint)
        #expect(command.cluster == .operationalCredentialsID)
        #expect(command.command == .clusterOperationalCredentialsCommandRemoveFabricID)
        #expect(fieldNumbers(of: command) == [3])
    }

    @Test("A node that refuses the removal hasn't confirmed it")
    func needsTheNodesConfirmation() async {
        knowFabricIndex(3)
        node.answer = { _ in Self.nocResponse(.invalidFabricIndex) }
        await #expect(throws: LumenError.removalNotConfirmed) { try await self.connection.removeFabric() }
    }

    @Test("Without the node's fabric index, Lumen can't ask it to remove the fabric")
    func needsTheFabricIndex() async {
        await #expect(throws: LumenError.removalNotConfirmed) { try await self.connection.removeFabric() }
        #expect(node.commands.isEmpty)
    }

    // MARK: Attributes

    @Test("A written value counts at once: the observer hears of it before the node answers")
    func writesThroughTheCache() async throws {
        let reports = Reports()
        connection.setObserver(reports)
        let label = DataValue.utf8String("Desk")

        connection.write(
            label, endpoint: MatterNode.rootEndpoint, cluster: .basicInformationID,
            attribute: .clusterBasicInformationAttributeNodeLabelID)

        // Matter.framework reports on the main queue.
        while reports.attributes.isEmpty { await Task.yield() }
        #expect(DataValue.string(reports.attributes.first?[MTRDataKey] as? [String: Any]) == "Desk")

        connection.setObserver(nil)
    }

    @Test("A node Lumen hasn't reached yet has no descriptors and an unknown state")
    func startsEmpty() {
        #expect(connection.descriptorClusters().isEmpty)
        #expect(connection.state == .unknown)
    }

    // MARK: Helpers

    /// Puts Lumen's fabric index for the node in the device cache, as a read would.
    private func knowFabricIndex(_ index: UInt8) {
        connection.write(
            DataValue.unsigned(index), endpoint: MatterNode.rootEndpoint, cluster: .operationalCredentialsID,
            attribute: .clusterOperationalCredentialsAttributeCurrentFabricIndexID)
    }

    private static func nocResponse(_ status: MTROperationalCredentialsNodeOperationalCertStatus) -> [[String: Any]] {
        [[MTRDataKey: DataValue.structure([0: DataValue.unsigned(status.rawValue)])]]
    }

    private func path(_ cluster: MTRClusterIDType, _ attribute: MTRAttributeIDType) -> String {
        "\(cluster.rawValue)/\(attribute.rawValue)"
    }

    /// The expected values by cluster and attribute, booleans and numbers as such.
    private func expectedValues(of command: MatterCommand) -> [String: AnyHashable] {
        var result: [String: AnyHashable] = [:]
        for expected in command.expectedValues {
            guard let path = expected[MTRAttributePathKey] as? MTRAttributePath,
                let value = expected[MTRDataKey] as? [String: Any], let number = DataValue.number(value)
            else { continue }
            #expect(path.endpoint.uint16Value == command.endpoint)
            let key = "\(path.cluster.uint32Value)/\(path.attribute.uint32Value)"
            result[key] = (value[MTRTypeKey] as? String) == MTRBooleanValueType ? number.boolValue : number.uint64Value
        }
        return result
    }

    private func fieldNumbers(of command: MatterCommand) -> [UInt64] {
        command.fields.sorted { $0.key < $1.key }.compactMap { DataValue.number($0.value)?.uint64Value }
    }
}
