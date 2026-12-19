import Foundation
import Matter
import Testing

@testable import LumenKit

/// Records the commands that reach each node and answers them, as the nodes would.
@MainActor
private final class Nodes {
    private(set) var commands: [(nodeID: UInt64, command: MatterCommand)] = []
    /// The nodes that don't answer.
    var unreachable: Set<UInt64> = []

    func invoke(_ nodeID: UInt64) -> DeviceConnection.Invoke {
        { [self] command in
            commands.append((nodeID, command))
            if unreachable.contains(nodeID) { throw MTRError(.timeout) }
            return []
        }
    }
}

/// Widgets and controls change lights with the widget extension's own controller on
/// Lumen's fabric, and record the result in the snapshots they show.
@Suite("Widget commands", .serialized)
@MainActor
final class LightRemoteTests {
    private let state: StoredState
    private let nodes = Nodes()
    private let context: LightRemote.Context

    private let lamp = LightSnapshot(
        id: LightID(nodeID: 1, endpoint: 1), name: "Desk Lamp", capabilities: [.brightness, .colorTemperature])
    private let bulb = LightSnapshot(
        id: LightID(nodeID: 2, endpoint: 1), name: "Hallway", capabilities: [.brightness, .hueSaturation],
        isOn: true)
    private let stranger = LightID(nodeID: 3, endpoint: 1)

    init() throws {
        state = try StoredState()
        let nodes = nodes
        context = LightRemote.Context(
            snapshots: LightSnapshotStore(suiteName: state.suiteName), keyStore: state.keyStore, paths: state.paths,
            settings: state.settings, invoke: { nodes.invoke($0) }, demo: DemoWidgets(suiteName: state.suiteName))
        context.snapshots.store([lamp, bulb])
        state.settings.set(0.4, forKey: LumenSettings.transition)
    }

    /// The app creates the fabric that the widget extension joins.
    private func openTheApp() throws {
        try state.startController(.app).shutdown()
    }

    private func snapshot(_ id: LightID) throws -> LightSnapshot {
        try #require(context.snapshots.snapshot(for: id))
    }

    @Test("A command reaches each light Lumen knows, with Lumen's transition, and updates its snapshot")
    func sendsACommand() async throws {
        try openTheApp()

        try await LightRemote.send(.brightness(0.25), to: [lamp.id, bulb.id, stranger], in: context)

        #expect(nodes.commands.map(\.nodeID) == [1, 2])
        for (_, command) in nodes.commands {
            #expect(command.command == .clusterLevelControlCommandMoveToLevelWithOnOffID)
            #expect(DataValue.number(command.fields[1])?.uint16Value == LightMath.transitionTime(seconds: 0.4))
        }
        #expect(abs(try snapshot(lamp.id).brightness - 0.25) < 0.01)
        #expect(try snapshot(lamp.id).isOn)
        #expect(try snapshot(bulb.id).isReachable)
    }

    @Test("Toggling turns a light that's off on")
    func toggles() async throws {
        try openTheApp()
        try await LightRemote.toggle(lamp.id, in: context)
        #expect(nodes.commands.map(\.command.command) == [.clusterOnOffCommandOnID])
        #expect(try snapshot(lamp.id).isOn)
    }

    @Test("A scene gives each light what it supports")
    func appliesAScene() async throws {
        try openTheApp()
        let scene = LightScene(.ocean)

        try await LightRemote.apply(scene, to: [lamp.id, bulb.id], in: context)

        let lampCommands = nodes.commands.filter { $0.nodeID == 1 }.map(\.command.command)
        let bulbCommands = nodes.commands.filter { $0.nodeID == 2 }.map(\.command.command)
        #expect(
            lampCommands == [
                .clusterColorControlCommandMoveToColorTemperatureID, .clusterLevelControlCommandMoveToLevelWithOnOffID,
            ])
        #expect(
            bulbCommands == [
                .clusterColorControlCommandMoveToHueAndSaturationID, .clusterLevelControlCommandMoveToLevelWithOnOffID,
            ])
        #expect(try snapshot(bulb.id).showsColor)
        #expect(try snapshot(bulb.id).color == scene.color)
    }

    @Test("A light that doesn't answer keeps its snapshot, and the others change")
    func reportsALightThatDoesntAnswer() async throws {
        try openTheApp()
        nodes.unreachable = [2]

        await #expect(throws: MTRError.self) {
            try await LightRemote.send(.power(false), to: [self.lamp.id, self.bulb.id], in: self.context)
        }

        #expect(try snapshot(bulb.id) == bulb)
        #expect(try !snapshot(lamp.id).isOn)
        #expect(try snapshot(lamp.id).isReachable)
    }

    @Test("Lights that aren't in Lumen any more can't be changed")
    func needsAKnownLight() async {
        await #expect(throws: LumenError.lightNotFound) {
            try await LightRemote.toggle(self.stranger, in: self.context)
        }
        #expect(nodes.commands.isEmpty)
    }

    @Test("The widget extension needs the fabric that the app creates")
    func needsTheApp() async {
        await #expect(throws: LumenError.fabricMissing) {
            try await LightRemote.toggle(self.lamp.id, in: self.context)
        }
        #expect(nodes.commands.isEmpty)
    }

    #if DEBUG
        @Test("While the widget demo runs, commands change only its made-up lights")
        func leavesLightsAloneInTheDemo() async throws {
            let demo = context.demo.begin()
            demo.store([lamp])

            try await LightRemote.toggle(lamp.id, in: context)

            #expect(demo.snapshot(for: lamp.id)?.isOn == true)
            #expect(try !snapshot(lamp.id).isOn)
            #expect(nodes.commands.isEmpty)
        }
    #endif
}
