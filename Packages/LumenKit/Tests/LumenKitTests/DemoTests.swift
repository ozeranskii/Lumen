#if DEBUG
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

        @Test("The demo resets its own settings each time")
        func freshSettings() {
            let first = MatterStack.demo()
            first.setRoom("Garage", for: first.lights[0])
            #expect(MatterStack.demo().lights[0].room == DemoHome.lights[0].room)
        }
    }
#endif
