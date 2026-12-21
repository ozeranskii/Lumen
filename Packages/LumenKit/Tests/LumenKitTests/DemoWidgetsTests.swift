import Foundation
import Testing

@testable import LumenKit

@Suite("Demo widgets")
struct DemoWidgetsTests {
    private let scratch = TestDefaults()
    private var suite: String { scratch.suiteName }
    private let light = LightSnapshot(
        id: LightID(nodeID: 1, endpoint: 1), name: "Desk Lamp", capabilities: [.brightness, .colorTemperature])

    @Test("The demo is active from its beginning until it expires or ends")
    func expires() {
        let demo = DemoWidgets(suiteName: suite)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(demo.expiry(now: start) == nil)
        #expect(demo.activeStore(now: start) == nil)

        demo.begin(now: start)
        #expect(demo.expiry(now: start) == start.addingTimeInterval(DemoWidgets.duration))
        #expect(demo.activeStore(now: start.addingTimeInterval(DemoWidgets.duration - 1)) != nil)
        #expect(demo.activeStore(now: start.addingTimeInterval(DemoWidgets.duration)) == nil)

        demo.begin(now: .now)
        #expect(demo.end())
        #expect(demo.expiry() == nil)
        #expect(!demo.end())
    }

    @Test("While the sample lights run, the demo keeps being extended, and stops when they quit")
    func staysActive() async throws {
        let demo = DemoWidgets(suiteName: suite)
        defer { demo.end() }
        let keeping = Task { await demo.keepActive(renewingEvery: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(5))
        let first = try #require(demo.expiry())
        try await Task.sleep(for: .milliseconds(100))
        let renewed = try #require(demo.expiry())
        #expect(renewed > first)

        keeping.cancel()
        await keeping.value
        let last = try #require(demo.expiry())
        try await Task.sleep(for: .milliseconds(60))
        #expect(demo.expiry() == last)
        #expect(DemoWidgets.renewalInterval < .seconds(DemoWidgets.duration))
    }

    @Test("The demo's lights live apart from the person's and go when it ends")
    func keepsItsOwnStore() throws {
        let person = LightSnapshotStore(suiteName: suite)
        person.store([light])
        let demo = DemoWidgets(suiteName: suite)
        let store = demo.begin()
        var demoLight = light
        demoLight.name = "Hallway"
        store.store([demoLight])

        #expect(person.snapshots == [light])
        #expect(try #require(demo.activeStore()).snapshots == [demoLight])
        demo.end()
        #expect(store.snapshots.isEmpty)
        #expect(person.snapshots == [light])
    }

    // Without an App Group, as in tests, the demo lives in the standard user defaults.
    @Test("Actions change only the demo's lights, without a controller")
    @MainActor
    func actionsChangeTheDemo() async throws {
        let demo = DemoWidgets()
        defer { demo.end() }
        demo.begin().store([light])

        try await LightRemote.toggle(light.id)
        #expect(LightSnapshotStore.current.snapshot(for: light.id)?.isOn == true)
        await #expect(throws: LumenError.lightNotFound) {
            try await LightRemote.toggle(LightID(nodeID: 2, endpoint: 1))
        }

        // Lights that aren't in Lumen are skipped while any of the others are.
        try await LightRemote.send(.brightness(0.25), to: [light.id, LightID(nodeID: 2, endpoint: 1)])
        let dimmed = try #require(LightSnapshotStore.current.snapshot(for: light.id))
        #expect(abs(dimmed.brightness - 0.25) < 0.01)

        // A scene changes only what the light supports: this one has no color.
        let scene = LightScene(.ocean)
        try await LightRemote.apply(scene, to: [light.id])
        let lit = try #require(LightSnapshotStore.current.snapshot(for: light.id))
        #expect(abs(lit.brightness - scene.brightness) < 0.01)
        #expect(lit.color == dimmed.color)
        #expect(!lit.showsColor)
    }
}
