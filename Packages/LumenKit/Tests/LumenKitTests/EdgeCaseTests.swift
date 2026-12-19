import CryptoKit
import Foundation
import Matter
import Testing

@testable import LumenKit

// MARK: - Values from devices

/// What a device reports comes over the network: Lumen reads what it can and drops the
/// rest instead of trusting it.
@Suite("Malformed values")
struct MalformedValueTests {
    @Test(
        "A data value whose payload doesn't match its type isn't read",
        arguments: [
            MTRBooleanValueType, MTRSignedIntegerValueType, MTRUnsignedIntegerValueType, MTRFloatValueType,
            MTRDoubleValueType, MTRUTF8StringValueType, MTROctetStringValueType, MTRStructureValueType,
            MTRArrayValueType,
        ])
    func refusesMismatchedPayloads(type: String) {
        // A dictionary is no type's payload.
        #expect(MatterValue(dataValue: [MTRTypeKey: type, MTRValueKey: ["not": "it"]]) == nil)
    }

    @Test("A data value without a type, or with one Matter doesn't define, isn't read")
    func refusesUnknownTypes() {
        #expect(MatterValue(dataValue: [:]) == nil)
        #expect(MatterValue(dataValue: [MTRTypeKey: "Decimal", MTRValueKey: NSNumber(value: 1)]) == nil)
    }

    @Test("Fields and elements that can't be read are left out, and the rest kept")
    func keepsWhatItCanRead() throws {
        let structure: [String: Any] = [
            MTRTypeKey: MTRStructureValueType,
            MTRValueKey: [
                [MTRContextTagKey: NSNumber(value: 0), MTRDataKey: DataValue.unsigned(7)],
                [MTRDataKey: DataValue.unsigned(8)], // no tag
                [MTRContextTagKey: NSNumber(value: 2), MTRDataKey: [MTRTypeKey: "Decimal"]],
            ],
        ]
        let value = try #require(MatterValue(dataValue: structure))
        #expect(value[0]?.unsignedValue == 7)
        #expect(value[1] == nil)
        #expect(value[2] == nil)

        let array: [String: Any] = [
            MTRTypeKey: MTRArrayValueType,
            MTRValueKey: [[MTRDataKey: DataValue.boolean(true)], ["no": "data"]],
        ]
        #expect(MatterValue(dataValue: array)?.arrayValue == [.boolean(true)])
    }

    @Test("Asking a value for another type gives nothing")
    func answersOnlyForItsType() {
        let number = MatterValue.unsigned(1)
        #expect(number.stringValue == nil)
        #expect(number.boolValue == nil)
        #expect(number.arrayValue == nil)
        #expect(number.bytesValue == nil)
        #expect(number[0] == nil)
        #expect(MatterValue.string("1").unsignedValue == nil)
        #expect(MatterValue.signed(-1).unsignedValue == nil)
        #expect(MatterValue.unsigned(.max).signedValue == nil)
        #expect(MatterValue.null.signedValue == nil)
    }

    private static let descriptions: [(MatterValue, String)] = [
        (.null, "null"), (.boolean(true), "true"), (.boolean(false), "false"), (.signed(-3), "-3"),
        (.floatingPoint(1.5), "1.5"), (.floatingPoint(12_345.5), "12345.5"), (.string("Desk"), "\"Desk\""),
        (
            .structure([.init(tag: 0, value: .floatingPoint(0.25)), .init(tag: 1, value: .unsigned(3))]),
            "{0: 0.25, 1: 3}"
        ),
    ]

    /// Numbers read the same in every locale: a decimal comma would be taken for the
    /// separator between fields.
    @Test("Each value reads on one line, the same in every locale", arguments: descriptions)
    func describesValues(value: MatterValue, description: String) {
        #expect(value.description == description)
    }

    @Test("Structures and arrays in the Matter.framework form read as empty when they hold nothing readable")
    func readsEmptyContainers() {
        #expect(DataValue.numberArray(DataValue.utf8String("1, 2")).isEmpty)
        #expect(DataValue.structArray(nil).isEmpty)
        #expect(DataValue.structArray(DataValue.array([DataValue.unsigned(1)])).isEmpty)
        #expect(DataValue.field(0, of: DataValue.unsigned(1)) == nil)
    }
}

// MARK: - Light math

@Suite("Light math at the edges")
struct LightMathEdgeTests {
    @Test("A level range that ends at zero has no brightness")
    func handlesAnEmptyLevelRange() {
        #expect(LightMath.fraction(fromLevel: 0, in: 0...0) == 0)
    }

    @Test("Zero kelvin is as warm as the light goes, and zero mireds is no temperature")
    func handlesZeroTemperatures() {
        #expect(LightMath.mireds(fromKelvin: 0, clampedTo: 153...454) == 454)
        #expect(LightMath.mireds(fromKelvin: -100, clampedTo: 153...454) == 454)
        #expect(LightMath.kelvin(fromMireds: 0) == 0)
    }

    @Test("A light with a single color temperature is halfway between cool and warm")
    func handlesAFixedTemperature() {
        #expect(LightMath.coolness(mireds: 250, in: 250...250) == 0.5)
    }

    @Test("Black has the white point's chromaticity, and coordinates on the axis have no color")
    func handlesBlackAndTheAxis() {
        let black = LightMath.chromaticity(of: LightColor(hue: 0, saturation: 0))
        let white = LightMath.chromaticity(of: LightColor(hue: 0.5, saturation: 0))
        #expect(abs(black.x - white.x) < 0.001 && abs(black.y - white.y) < 0.001)
        #expect(LightMath.color(fromChromaticity: 0.3, 0) == LightColor(hue: 0, saturation: 0))
        #expect(LightMath.color(fromChromaticity: 0, 0) == LightColor(hue: 0, saturation: 0))
    }

    @Test(
        "Every sixth of the hue circle comes back from its coordinates",
        arguments: (0..<6).map { Double($0) / 6 } + [0.95])
    func roundTripsHues(hue: Double) {
        let color = LightColor(hue: hue, saturation: 1)
        let chromaticity = LightMath.chromaticity(of: color)
        let back = LightMath.color(fromChromaticity: chromaticity.x, chromaticity.y)
        let distance = abs(back.hue - hue)
        #expect(min(distance, 1 - distance) < 0.01)
        #expect(back.saturation > 0.99)
    }
}

// MARK: - Lights

#if DEBUG
    @Suite("Lights at the edges")
    @MainActor
    struct LightEdgeTests {
        private let connection = DemoHome.connection(for: DemoHome.lights[3], at: 3)
        private let node: MatterNode

        init() {
            node = MatterNode(nodeID: 4, connection: connection)
        }

        private var light: LightAccessory { node.lights[0] }

        private func level(_ attribute: MTRAttributeIDType, _ value: UInt8) {
            connection.write(DataValue.unsigned(value), endpoint: 1, cluster: .levelControlID, attribute: attribute)
        }

        @Test("A device reporting a minimum level above its maximum gets the specification's range")
        func ignoresAnInvertedLevelRange() {
            level(.clusterLevelControlAttributeMinLevelID, 200)
            level(.clusterLevelControlAttributeMaxLevelID, 100)
            #expect(light.levelRange == LightMath.defaultLevelRange(lighting: true))

            level(.clusterLevelControlAttributeMinLevelID, 10)
            #expect(light.levelRange == 10...100)
        }

        @Test("A blank custom name and a device without a name or product fall back to a generic name")
        func fallsBackToAGenericName() {
            light.customName = ""
            #expect(light.name == "Floor Lamp")

            let unnamed = MatterNode(nodeID: 5, connection: SimulatedConnection(values: [:]))
            #expect(unnamed.lights.isEmpty)
            #expect(unnamed.nodeLabel == nil && unnamed.info.product == nil)
        }

        @Test("Identify and the power-on behavior do nothing on a light that lacks them")
        func skipsWhatTheLightLacks() async throws {
            let plug = MatterNode(nodeID: 6, connection: bridge())
            let bulb = try #require(plug.lights.first { $0.endpoint == 3 })
            #expect(!bulb.supportsIdentify)
            await bulb.identify()
            #expect(!bulb.isIdentifying)

            let strip = try #require(plug.lights.first { $0.endpoint == 2 })
            #expect(!strip.supportsStartUpBehavior)
            strip.setStartUpBehavior(.on)
            #expect(strip.startUpBehavior == StartUpBehavior.previous)
        }

        @Test("A light without Level Control is as bright as it goes")
        func hasFullLevelWithoutLevelControl() throws {
            let bridge = MatterNode(nodeID: 6, connection: bridge())
            let bulb = try #require(bridge.lights.first { $0.endpoint == 3 })
            #expect(bulb.level == bulb.levelRange.upperBound)
        }

        @Test("A device that reports a newer version than an available update is up to date")
        func dropsAnUpdateTheDeviceAlreadyHas() throws {
            let update = FirmwareUpdate(
                vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 3, softwareVersionString: "3.0",
                imageURL: URL(filePath: "/dev/null"), fileSize: nil, sha256: Data(count: 32), releaseNotesURL: nil)
            node.firmware = .available(update)
            connection.restart(on: 2, named: "2.0")
            #expect(node.firmware == .available(update))
            connection.restart(on: 4, named: "4.0")
            #expect(node.firmware == .upToDate)
        }

        @Test("A node without an OTA Requestor can't be offered an update")
        func needsAnOTARequestor() async {
            let bridge = MatterNode(nodeID: 6, connection: bridge())
            await #expect(throws: FirmwareError.deviceDidNotAsk) {
                try await bridge.announceOTAProvider(providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            }
        }
    }
#endif

// MARK: - Firmware

@Suite("Firmware at the edges")
@MainActor
struct FirmwareEdgeTests {
    private let image = Bundle.module.url(forResource: "test-image", withExtension: "ota")!

    @Test("A device asking to skip past the end of the image gets its end")
    func endsATransferSkippedPastTheEnd() throws {
        let provider = OTAProvider()
        let data = try Data(contentsOf: image)
        let update = FirmwareUpdate(
            vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 2, softwareVersionString: "2.0", imageURL: image,
            fileSize: data.count, sha256: Data(SHA256.hash(data: data)), releaseNotesURL: nil)
        provider.stage(try FirmwareImage.verify(image, against: update), for: 1)
        try provider.beginTransfer(nodeID: 1, designator: "65521-32769-2.ota", offset: 100)

        let block = try #require(provider.block(nodeID: 1, blockSize: 1024, blockIndex: 0, bytesToSkip: .max))
        #expect(block.0.isEmpty)
        #expect(block.isEOF)
        // A block index whose offset doesn't fit in 64 bits is past the end too.
        #expect(provider.block(nodeID: 1, blockSize: .max, blockIndex: 2, bytesToSkip: 0)?.isEOF == true)
    }

    @Test("A ledger answer that isn't JSON makes the ledger unavailable")
    func refusesAMalformedLedgerAnswer() async {
        let catalog = FirmwareCatalog { _ in (Data("<html>".utf8), 200) }
        await #expect(throws: FirmwareError.registryUnavailable) {
            _ = try await catalog.latestUpdate(vendorID: 0xFFF1, productID: 0x8001, installedVersion: 1)
        }
    }

    @Test("Release notes are linked only over HTTPS")
    func linksReleaseNotesOverHTTPSOnly() throws {
        func update(notes: String) throws -> FirmwareUpdate? {
            let json = #"""
                {"softwareVersion":2,"softwareVersionString":"2.0","softwareVersionValid":true,
                "otaUrl":"https://example.com/2.ota","otaChecksum":"\#(Data(count: 32).base64EncodedString())",
                "otaChecksumType":1,"releaseNotesUrl":"\#(notes)"}
                """#
            return try JSONDecoder().decode(FirmwareCatalog.ModelVersion.self, from: Data(json.utf8))
                .update(vendorID: 0xFFF1, productID: 0x8001, from: 1)
        }
        #expect(
            try update(notes: "https://example.com/notes")?.releaseNotesURL == URL(string: "https://example.com/notes"))
        #expect(try update(notes: "http://example.com/notes")?.releaseNotesURL == nil)
        #expect(try update(notes: "http://example.com/notes") != nil)
    }

    #if DEBUG
        @Test("An update under way isn't started again")
        func doesntRestartAnUpdate() async throws {
            let node = MatterNode(nodeID: 42, connection: DemoHome.connection(for: DemoHome.lights[1], at: 1))
            let updater = FirmwareUpdater(directory: .temporaryDirectory.appending(path: "LumenKitTests-\(UUID())")) {
                _ in node
            }
            let data = try Data(contentsOf: image)
            let update = FirmwareUpdate(
                vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 2, softwareVersionString: "2.0",
                imageURL: image, fileSize: data.count, sha256: Data(SHA256.hash(data: data)), releaseNotesURL: nil)
            node.firmware = .transferring(update, 0.5)

            await updater.install(update, on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)

            #expect(node.firmware == .transferring(update, 0.5))
            #expect(
                updater.provider.offer(
                    nodeID: 42, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 1, supportsBDX: true) == nil)
        }
    #endif
}

// MARK: - Commissioning

@Suite("Commissioning at the edges", .serialized)
@MainActor
final class CommissioningEdgeTests {
    private let state: StoredState
    private let controller: LumenController

    init() throws {
        state = try StoredState()
        controller = try state.startController(.app)
    }

    isolated deinit {
        controller.shutdown()
    }

    /// An operation whose device answers only when the test says so.
    private final class LateDevice: CommissioningOperation {
        var started = false
        var stopped = false

        func start(with controller: MTRDeviceController) { started = true }
        func stop() -> Bool {
            stopped = true
            return true
        }
    }

    @Test("A device that answers after the attempt was cancelled changes nothing", .timeLimit(.minutes(1)))
    func ignoresLateAnswers() async throws {
        let device = LateDevice()
        var commissioner: Commissioner?
        let made = Commissioner { _, current in
            commissioner = current
            return device
        }
        var events: [CommissioningEvent] = []
        made.onEvent = { events.append($0) }
        let controller = controller.controller
        let attempt = Task {
            try await made.commission(
                controller: controller, setupCode: SetupCode("MT:-24J0AFN00KA0648G00")!, allowUnverifiedDevices: true)
        }
        while !device.started { await Task.yield() }

        attempt.cancel()
        await #expect(throws: CancellationError.self) { try await attempt.value }
        #expect(device.stopped)

        let late = try #require(commissioner)
        #expect(!late.attestationCompleted(vendorID: 0xFFF1, productID: 0x8001, error: nil))
        late.succeeded(nodeID: 0x42)
        late.failed(with: MTRError(.timeout))
        #expect(events == [.connecting])
    }
}

// MARK: - Reset

@Suite("Resetting", .serialized)
@MainActor
struct ResetTests {
    @Test("Resetting asks each node to leave, forgets them and starts on a new fabric", .timeLimit(.minutes(1)))
    func resets() async throws {
        let state = try StoredState()
        let stack = state.makeStack()
        stack.lightDiscoveryTimeout = .zero
        stack.start()
        defer { stack.shutdown() }
        stack.makeCommissioningOperation = { _, commissioner in
            ImmediateDevice(commissioner: commissioner, nodeID: 0x42)
        }
        try await stack.addLight(setupCode: SetupCode("MT:-24J0AFN00KA0648G00")!)
        let fabric = try state.storedFabric().fabricID

        await stack.resetEverything()
        stack.start()

        #expect(stack.nodes.isEmpty)
        #expect(state.registry.nodeIDs.isEmpty)
        #expect(try state.storedFabric().fabricID != fabric)
    }

    #if DEBUG
        @Test("The demo has nothing to reset")
        func keepsTheDemo() async {
            let demo = MatterStack.demo()
            await demo.resetEverything()
            #expect(demo.lights.count == DemoHome.lights.count)
        }
    #endif

    /// A device that joins as soon as Lumen starts commissioning it.
    private final class ImmediateDevice: CommissioningOperation {
        private unowned let commissioner: Commissioner
        private let nodeID: UInt64

        init(commissioner: Commissioner, nodeID: UInt64) {
            self.commissioner = commissioner
            self.nodeID = nodeID
        }

        func start(with controller: MTRDeviceController) {
            commissioner.succeeded(nodeID: nodeID)
        }

        func stop() -> Bool { true }
    }
}
