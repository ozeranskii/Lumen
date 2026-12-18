import Foundation
import Matter
import os

/// Controls lights from a process other than the app, such as the widget extension.
///
/// Each call starts a short-lived controller with the process's own identity on Lumen's
/// fabric, sends the commands through each light's node, and stops the controller. A
/// light's capabilities and ranges come from the snapshot the app recorded, so only
/// commands the light supports are sent. The snapshots are then updated, so widgets show
/// the new state before the app's subscription reports it.
///
/// In a Debug build, while ``DemoWidgets`` is active, it changes only the demo's
/// snapshots and sends nothing.
@MainActor
public enum LightRemote {
    /// Sends a command to each of the given lights.
    public static func send(_ command: LightCommand, to ids: [LightID]) async throws {
        try await perform(on: ids) { _ in [command] }
    }

    /// Turns a light on if it's off, or off if it's on.
    public static func toggle(_ id: LightID) async throws {
        try await perform(on: [id]) { [.power(!$0.isOn)] }
    }

    /// Applies a scene to each of the given lights with whatever each one supports.
    public static func apply(_ scene: LightScene, to ids: [LightID]) async throws {
        try await perform(on: ids) { scene.commands(for: $0.capabilities) }
    }

    private static func perform(
        on ids: [LightID], commands: (LightSnapshot) -> [LightCommand]
    ) async throws {
        #if DEBUG
            // The demo's made-up lights have no nodes: the commands only change their snapshots.
            if let demo = DemoWidgets().activeStore() {
                let targets = ids.compactMap(demo.snapshot(for:))
                guard !targets.isEmpty else { throw LumenError.lightNotFound }
                demo.update(targets.map { commands($0).reduce($0) { $0.applying($1) } })
                return
            }
        #endif
        let store = LightSnapshotStore()
        let targets = ids.compactMap(store.snapshot(for:))
        guard !targets.isEmpty else { throw LumenError.lightNotFound }
        let lumenController = try LumenController.start(
            role: .widgetExtension, keyStore: KeyStore(), paths: .default)
        defer { lumenController.shutdown() }
        let transitionTime = LightMath.transitionTime(seconds: LumenSettings.transition(in: SharedContainer.defaults))

        var results: [LightSnapshot] = []
        var firstError: (any Error)?
        for snapshot in targets {
            let control = EndpointControl(
                device: MTRDevice(nodeID: NSNumber(value: snapshot.id.nodeID), controller: lumenController.controller),
                profile: EndpointProfile(
                    endpoint: snapshot.id.endpoint, capabilities: snapshot.capabilities,
                    levelRange: snapshot.levelRange, miredsRange: snapshot.miredsRange, transitionTime: transitionTime))
            var result = snapshot
            do {
                for command in commands(snapshot) {
                    try await control.send(command)
                    result = result.applying(command)
                }
                result.isReachable = true
            } catch {
                Log.light.error(
                    "Command failed for light \(snapshot.id): \(error.localizedDescription, privacy: .public)")
                firstError = firstError ?? error
            }
            results.append(result)
        }
        store.update(results)
        if let firstError { throw firstError }
    }
}
