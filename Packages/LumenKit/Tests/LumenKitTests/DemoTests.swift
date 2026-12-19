import Foundation
import Testing

@testable import LumenKit

@Suite("Demo")
@MainActor
struct DemoTests {
    @Test("Every sample light is discovered with what its kind supports")
    func discoversLights() {
        let stack = MatterStack.demo()
        #expect(stack.status == .ready)
        #expect(stack.lights.map(\.name) == DemoHome.lights.map(\.name))
        #expect(stack.rooms == ["Bedroom", "Entrance", "Living Room", "Office"])

        let byName = Dictionary(uniqueKeysWithValues: stack.lights.map { ($0.name, $0) })
        #expect(byName["Desk Lamp"]?.capabilities == [.brightness, .colorTemperature])
        #expect(byName["Hallway"]?.capabilities == [.brightness, .colorTemperature, .hueSaturation, .xy])
        #expect(byName["Floor Lamp"]?.capabilities == [.brightness])
        #expect(byName["Porch Plug"]?.kind == .outlet)
        #expect(byName["Porch Plug"]?.capabilities == [])
        #expect(byName["Bedroom Strip"]?.isReachable == false)
        #expect(byName["Reading Light"]?.isOn == false)
        #expect(byName["Desk Lamp"]?.supportsStartUpBehavior == true)
    }

    @Test("A firmware update under way is listed until it ends")
    func listsDevicesUpdatingFirmware() async throws {
        DemoFirmware.step = .milliseconds(1)
        defer { DemoFirmware.step = .milliseconds(800) }
        let stack = MatterStack.demo()
        let light = try #require(stack.lights.first { $0.supportsFirmwareUpdates })
        #expect(stack.devicesUpdatingFirmware.isEmpty)

        await stack.checkForFirmwareUpdate(light)
        #expect(stack.devicesUpdatingFirmware.isEmpty)

        // Both run on the main actor, so the status can't change between the wait and the check.
        let install = Task { await stack.installFirmwareUpdate(light) }
        while !light.firmwareStatus.isInProgress { await Task.yield() }
        #expect(stack.devicesUpdatingFirmware == [light.deviceName])

        await install.value
        #expect(stack.devicesUpdatingFirmware.isEmpty)
    }

    @Test("A demo light finds and installs a firmware update")
    func updatesFirmware() async throws {
        DemoFirmware.step = .milliseconds(1)
        defer { DemoFirmware.step = .milliseconds(800) }
        let stack = MatterStack.demo()
        let light = try #require(stack.lights.first { $0.name == "Hallway" })
        #expect(light.supportsFirmwareUpdates)
        #expect(light.info.firmware == DemoFirmware.installed.string)

        await stack.checkForFirmwareUpdate(light)
        let update = try #require(light.firmwareStatus.update)
        #expect(light.firmwareStatus == .available(update))
        #expect(update.softwareVersionString == DemoFirmware.latest.string)

        await stack.installFirmwareUpdate(light)
        #expect(light.firmwareStatus == .updated(update))
        #expect(light.info.firmware == DemoFirmware.latest.string)

        await stack.checkForFirmwareUpdate(light)
        #expect(light.firmwareStatus == .upToDate)
    }

    @Test("Commands change the simulated state")
    func commandsChangeState() async throws {
        let stack = MatterStack.demo()
        let light = try #require(stack.lights.first { $0.name == "Reading Light" })
        await light.setBrightness(0.5)
        #expect(light.isOn)
        #expect(abs(light.brightness - 0.5) < 0.01)
        await light.setKelvin(5_000)
        #expect(abs(light.kelvin - 5_000) < 50)
        await light.setPower(false)
        #expect(!light.isOn)
        #expect(light.lastError == nil)
    }

    @Test("An unreachable light reports the failure")
    func unreachableLightFails() async throws {
        let stack = MatterStack.demo()
        let light = try #require(stack.lights.first { !$0.isReachable })
        let wasOn = light.isOn
        await light.setPower(!wasOn)
        #expect(light.isOn == wasOn)
        #expect(light.lastError != nil)
    }

    @Test("Diagnostics describe only made-up devices")
    func diagnostics() throws {
        let stack = MatterStack.demo()
        let light = try #require(stack.lights.first)
        let diagnostics = DeviceDiagnostics(snapshot: light.cachedDiagnostics())
        #expect(diagnostics.product?.vendorName == "Example Lighting")
        #expect(diagnostics.product?.serialNumber == "DEMO-0001")
        #expect(diagnostics.thread?.networkName == "Demo Mesh")
        #expect(diagnostics.fabrics?.fabrics.count == 2)
    }

    @Test("The sample lights can't be joined by real lights")
    func addsNoLights() async throws {
        let stack = MatterStack.demo()
        #expect(stack.isDemo)
        #expect(!stack.supportsSystemSetup)
        let code = try #require(SetupCode("MT:-24J0AFN00KA0648G00"))
        await #expect(throws: LumenError.sampleLightsOnly) { try await stack.addLight(setupCode: code) }
        await #expect(throws: LumenError.sampleLightsOnly) { try await stack.addLightWithSystemSetup() }
        #expect(!stack.isCommissioning)
        #expect(stack.commissioningEvents.isEmpty)
        #expect(stack.lights.count == DemoHome.lights.count)
    }

    @Test("Starting and reloading leave the sample lights alone, without a controller")
    func startsWithoutAController() {
        let stack = MatterStack.demo()
        stack.start()
        stack.reloadLights()
        stack.startBrowsingForDevices()
        #expect(stack.status == .ready)
        #expect(stack.controllerNodeID == nil)
        #expect(stack.nearbyDevices.isEmpty)
        #expect(stack.lights.count == DemoHome.lights.count)
        stack.shutdown()
        #expect(stack.lights.isEmpty)
    }

    @Test("A stack of the person's lights isn't the demo")
    func personsStackIsntTheDemo() throws {
        #expect(try !StoredState().makeStack().isDemo)
    }

    @Test("The demo resets its own settings each time")
    func freshSettings() {
        let first = MatterStack.demo()
        first.setRoom("Garage", for: first.lights[0])
        #expect(MatterStack.demo().lights[0].room == DemoHome.lights[0].room)
    }
}

/// What a person does with lights, on the demo's made-up lights: every action goes through
/// Lumen's model to a simulated node and back as an attribute report, as with a device.
@Suite("Light actions")
@MainActor
struct LightActionTests {
    private let stack = MatterStack.demo()

    private func light(_ name: String) throws -> LightAccessory {
        try #require(stack.lights.first { $0.name == name })
    }

    @Test("Toggling turns a light off and on again")
    func toggles() async throws {
        let lamp = try light("Desk Lamp")
        #expect(lamp.isOn)
        await lamp.toggle()
        #expect(!lamp.isOn)
        await lamp.toggle()
        #expect(lamp.isOn)
    }

    @Test("A color light takes a color, and a tunable-white light ignores it")
    func setsColorOnlyWhereSupported() async throws {
        let hallway = try light("Hallway")
        await hallway.setColor(LightColor(hue: 0.6, saturation: 0.5))
        #expect(hallway.colorMode == .color)
        #expect(abs(hallway.color.hue - 0.6) < 0.01)
        #expect(abs(hallway.color.saturation - 0.5) < 0.01)

        let lamp = try light("Desk Lamp")
        let mode = lamp.colorMode
        await lamp.setColor(LightColor(hue: 0.6, saturation: 0.5))
        #expect(lamp.colorMode == mode)
        #expect(lamp.lastError == nil)
    }

    @Test("A scene for a room gives each light what it supports")
    func appliesASceneToARoom() async throws {
        let scene = LightScene(.ocean)
        let sceneColor = try #require(scene.color)
        let plug = try light("Porch Plug")
        await plug.setPower(false)

        await stack.applyToAll(scene, room: "Entrance")

        let hallway = try light("Hallway")
        #expect(hallway.colorMode == .color)
        #expect(abs(hallway.color.hue - sceneColor.hue) < 0.01)
        #expect(abs(hallway.brightness - scene.brightness) < 0.01)
        #expect(plug.isOn)
        // Lights in other rooms keep their state.
        #expect(try !light("Reading Light").isOn)
    }

    @Test("Turning everything off skips the lights that can't be reached")
    func turnsReachableLightsOff() async throws {
        #expect(stack.anyOn)
        await stack.setAll(on: false)
        for light in stack.lights where light.isReachable { #expect(!light.isOn, "\(light.name)") }
        let strip = try light("Bedroom Strip")
        #expect(strip.lastError == nil)

        await stack.setAll(on: true, room: "Living Room")
        #expect(stack.lights(in: "Living Room").allSatisfy { $0.isOn })
        #expect(try !light("Desk Lamp").isOn)
    }

    @Test("A room can do what at least one of its lights can")
    func roomCapabilities() {
        #expect(stack.capabilities(in: "Living Room") == [.brightness, .colorTemperature])
        #expect(stack.capabilities(in: "Entrance").supportsColor)
        #expect(stack.capabilities(in: "Garage").isEmpty)
        #expect(stack.capabilities() == [.brightness, .colorTemperature, .hueSaturation, .xy])
    }

    @Test("A light alone on its node keeps its name on the device, and a blank name restores the product's")
    func renames() throws {
        let lamp = try light("Desk Lamp")
        stack.rename(lamp, to: "  Study  ")
        #expect(lamp.name == "Study")
        #expect(lamp.nodeLabel == "Study")

        stack.rename(lamp, to: " ")
        #expect(lamp.name == "Tunable White Bulb")
    }

    @Test(
        "A node label fits Matter's 32 bytes without splitting a character",
        arguments: [
            ("  Desk Lamp \n", "Desk Lamp"),
            (String(repeating: "a", count: 40), String(repeating: "a", count: 32)),
            // Two bytes each in UTF-8: 16 fit.
            (String(repeating: "й", count: 20), String(repeating: "й", count: 16)),
            // A flag is one character of 8 bytes: 4 fit.
            (String(repeating: "🇳🇱", count: 5), String(repeating: "🇳🇱", count: 4)),
        ])
    func trimsNodeLabels(name: String, label: String) {
        #expect(MatterNode.label(from: name) == label)
        #expect(MatterNode.label(from: name).utf8.count <= MatterNode.nodeLabelMaxBytes)
    }

    @Test("Rooms list the lights in them, and a blank room takes a light out")
    func setsRooms() throws {
        let lamp = try light("Desk Lamp")
        stack.setRoom("  Living Room ", for: lamp)
        #expect(lamp.room == "Living Room")
        #expect(stack.lights(in: "Living Room").map(\.name) == ["Desk Lamp", "Reading Light", "Floor Lamp"])
        #expect(!stack.rooms.contains("Office"))

        stack.setRoom(" ", for: lamp)
        #expect(lamp.room == nil)
        stack.setRoom(nil, for: try light("Hallway"))
        #expect(try light("Hallway").room == nil)
    }

    @Test("Moving a light keeps the new order")
    func movesLights() {
        let names = stack.lights.map(\.name)
        stack.moveLights(fromOffsets: [0], toOffset: names.count)
        #expect(stack.lights.map(\.name) == Array(names.dropFirst()) + [names[0]])
        #expect(stack.light(withID: stack.lights[0].id) === stack.lights[0])
    }

    @Test("Removing a light that answers takes it out of Lumen")
    func removesALight() async throws {
        let lamp = try light("Floor Lamp")
        try await stack.remove(lamp)
        #expect(stack.light(withID: lamp.id) == nil)
        #expect(stack.lights.count == DemoHome.lights.count - 1)
    }

    @Test("A light that can't be reached is removed only when forced")
    func removesAnUnreachableLightWhenForced() async throws {
        let strip = try light("Bedroom Strip")
        await #expect(throws: (any Error).self) { try await stack.remove(strip) }
        #expect(stack.light(withID: strip.id) != nil)
        try await stack.remove(strip, force: true)
        #expect(stack.light(withID: strip.id) == nil)
    }

    @Test("Identifying makes the light blink for the time asked")
    func identifies() async throws {
        let lamp = try light("Desk Lamp")
        #expect(lamp.supportsIdentify)
        #expect(!lamp.isIdentifying)
        await lamp.identify(seconds: 60)
        #expect(lamp.isIdentifying)
    }

    @Test("The power-on behavior is written to the light and read back", arguments: StartUpBehavior.allCases)
    func setsStartUpBehavior(behavior: StartUpBehavior) throws {
        let lamp = try light("Desk Lamp")
        lamp.setStartUpBehavior(behavior)
        #expect(lamp.startUpBehavior == behavior)
        #expect(MatterStack.demo().lights[0].startUpBehavior == .previous)
    }

    @Test("A failed command's error can be dismissed")
    func clearsTheError() async throws {
        let strip = try light("Bedroom Strip")
        await strip.toggle()
        #expect(strip.lastError != nil)
        strip.clearError()
        #expect(strip.lastError == nil)
    }

    @Test("A snapshot for widgets records the light as it is")
    func snapshotsALight() async throws {
        let hallway = try light("Hallway")
        await hallway.setBrightness(0.3)
        let snapshot = LightSnapshot(hallway)
        #expect(snapshot.id == hallway.id)
        #expect(snapshot.name == "Hallway")
        #expect(snapshot.room == "Entrance")
        #expect(snapshot.capabilities == hallway.capabilities)
        #expect(snapshot.isOn && snapshot.isReachable)
        #expect(abs(snapshot.brightness - 0.3) < 0.01)
        #expect(snapshot.showsColor)
    }
}
