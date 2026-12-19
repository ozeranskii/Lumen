import Foundation
import Matter
import MatterSupport
import Testing

@testable import LumenKit

/// A commissioning attempt in which the test plays the device: when Lumen starts it, it
/// runs the steps the test gives, calling back as Matter.framework's operation does.
@MainActor
private final class SimulatedCommissioning: CommissioningOperation {
    private unowned let commissioner: Commissioner
    private let steps: (Commissioner) -> Void
    private(set) var controller: MTRDeviceController?
    private(set) var isStopped = false

    init(commissioner: Commissioner, steps: @escaping (Commissioner) -> Void) {
        self.commissioner = commissioner
        self.steps = steps
    }

    func start(with controller: MTRDeviceController) {
        self.controller = controller
        steps(commissioner)
    }

    func stop() -> Bool {
        isStopped = true
        return true
    }
}

/// The attempts that a commissioner made, each run with the same steps.
@MainActor
private final class Attempts {
    private(set) var operations: [SimulatedCommissioning] = []
    private(set) var setupCodes: [SetupCode] = []
    var steps: (Commissioner) -> Void

    init(steps: @escaping (Commissioner) -> Void) {
        self.steps = steps
    }

    var makeOperation: Commissioner.MakeOperation {
        { [self] setupCode, commissioner in
            setupCodes.append(setupCode)
            let operation = SimulatedCommissioning(commissioner: commissioner, steps: steps)
            operations.append(operation)
            return operation
        }
    }

    /// A device that proves it's certified and joins as the given node.
    static func joins(as nodeID: UInt64) -> (Commissioner) -> Void {
        { commissioner in
            if commissioner.attestationCompleted(vendorID: 0xFFF1, productID: 0x8001, error: nil) {
                commissioner.succeeded(nodeID: nodeID)
            }
        }
    }

    /// A device whose attestation fails, and that joins if Lumen goes on.
    static func uncertifiedJoins(as nodeID: UInt64) -> (Commissioner) -> Void {
        { commissioner in
            if commissioner.attestationCompleted(vendorID: 0xFFF1, productID: 0x8001, error: Self.attestationError) {
                commissioner.succeeded(nodeID: nodeID)
            }
        }
    }

    /// A device that never answers.
    static let silent: (Commissioner) -> Void = { _ in }

    static let attestationError = MTRError(.integrityCheckFailed)
}

private let setupCode = SetupCode("MT:-24J0AFN00KA0648G00")!

// MARK: - Commissioner

@Suite("Commissioner", .serialized)
@MainActor
final class CommissionerTests {
    private let state: StoredState
    private let controller: LumenController
    private var events: [CommissioningEvent] = []

    init() throws {
        state = try StoredState()
        controller = try state.startController(.app)
    }

    isolated deinit {
        controller.shutdown()
    }

    private func commissioner(_ attempts: Attempts) -> Commissioner {
        let commissioner = Commissioner(makeOperation: attempts.makeOperation)
        commissioner.onEvent = { [unowned self] in events.append($0) }
        return commissioner
    }

    @Test("A certified device joins the fabric, and Lumen reports each step")
    func commissions() async throws {
        let attempts = Attempts(steps: Attempts.joins(as: 0x42))

        let nodeID = try await commissioner(attempts).commission(
            controller: controller.controller, setupCode: setupCode, allowUnverifiedDevices: false)

        #expect(nodeID == 0x42)
        #expect(events == [.connecting, .attestationVerified(vendorID: 0xFFF1, productID: 0x8001), .succeeded])
        #expect(attempts.setupCodes == [setupCode])
        #expect(attempts.operations.first?.controller === controller.controller)
    }

    @Test("A device that fails attestation is stopped unless Settings allow it")
    func refusesUncertifiedDevices() async throws {
        let attempts = Attempts(steps: Attempts.uncertifiedJoins(as: 0x42))

        await #expect(throws: LumenError.attestationFailed) {
            try await self.commissioner(attempts).commission(
                controller: self.controller.controller, setupCode: setupCode, allowUnverifiedDevices: false)
        }
        let reason = Attempts.attestationError.localizedDescription
        #expect(events == [.connecting, .attestationFailed(vendorID: 0xFFF1, productID: 0x8001, reason: reason)])
        #expect(attempts.operations.first?.isStopped == true)
    }

    @Test("Settings can let a device that fails attestation join")
    func allowsUncertifiedDevices() async throws {
        let attempts = Attempts(steps: Attempts.uncertifiedJoins(as: 0x42))

        let nodeID = try await commissioner(attempts).commission(
            controller: controller.controller, setupCode: setupCode, allowUnverifiedDevices: true)

        #expect(nodeID == 0x42)
        #expect(events.suffix(2) == [.continuingUnverified, .succeeded])
        #expect(attempts.operations.first?.isStopped == false)
    }

    @Test("A failure that Matter.framework reports ends the attempt with its error")
    func passesOnFailures() async {
        let attempts = Attempts { $0.failed(with: MTRError(.timeout)) }
        await #expect(throws: MTRError.self) {
            try await self.commissioner(attempts).commission(
                controller: self.controller.controller, setupCode: setupCode, allowUnverifiedDevices: false)
        }
        #expect(events == [.connecting])
    }

    @Test("A device that doesn't answer in time is abandoned", .timeLimit(.minutes(1)))
    func timesOut() async {
        let attempts = Attempts(steps: Attempts.silent)
        await #expect(throws: LumenError.commissioningTimedOut) {
            try await self.commissioner(attempts).commission(
                controller: self.controller.controller, setupCode: setupCode, allowUnverifiedDevices: false,
                timeout: .milliseconds(50))
        }
        while attempts.operations.first?.isStopped != true { await Task.yield() }
    }

    @Test("One attempt runs at a time, and cancelling it stops it")
    func runsOneAttemptAtATime() async throws {
        let attempts = Attempts(steps: Attempts.silent)
        let commissioner = commissioner(attempts)
        let first = Task {
            try await commissioner.commission(
                controller: controller.controller, setupCode: setupCode, allowUnverifiedDevices: false)
        }
        while attempts.operations.isEmpty { await Task.yield() }

        await #expect(throws: LumenError.commissioningInProgress) {
            try await commissioner.commission(
                controller: self.controller.controller, setupCode: setupCode, allowUnverifiedDevices: false)
        }

        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(attempts.operations.count == 1)
        #expect(attempts.operations[0].isStopped)
    }

    @Test("A code Matter.framework can't use isn't accepted")
    func refusesAnUnusableCode() async {
        let commissioner = Commissioner { _, _ in nil }
        await #expect(throws: LumenError.invalidSetupCode) {
            try await commissioner.commission(
                controller: self.controller.controller, setupCode: setupCode, allowUnverifiedDevices: false)
        }
    }
}

// MARK: - Adding lights

@Suite("Adding lights", .serialized)
@MainActor
final class AddingLightTests {
    private let state: StoredState
    private let stack: MatterStack

    init() throws {
        state = try StoredState()
        stack = state.makeStack()
        stack.lightDiscoveryTimeout = .zero
        stack.start()
    }

    isolated deinit {
        stack.shutdown()
    }

    @Test("A light added with a setup code joins Lumen and stays after a restart")
    func addsALight() async throws {
        let attempts = Attempts(steps: Attempts.joins(as: 0x42))
        stack.makeCommissioningOperation = attempts.makeOperation

        // The new node hasn't described its lights yet.
        #expect(try await stack.addLight(setupCode: setupCode) == nil)

        #expect(stack.commissioningEvents.last == .succeeded)
        #expect(!stack.isCommissioning)
        #expect(stack.nodes.map(\.nodeID) == [0x42])
        #expect(state.registry.nodeIDs == [0x42])

        stack.shutdown()
        let next = state.makeStack()
        next.start()
        defer { next.shutdown() }
        #expect(next.nodes.map(\.nodeID) == [0x42])
    }

    @Test("Settings decide whether a light that fails attestation may join")
    func followsTheAttestationSetting() async throws {
        let attempts = Attempts(steps: Attempts.uncertifiedJoins(as: 0x42))
        stack.makeCommissioningOperation = attempts.makeOperation

        await #expect(throws: LumenError.attestationFailed) { try await self.stack.addLight(setupCode: setupCode) }
        #expect(stack.nodes.isEmpty)
        #expect(!stack.isCommissioning)

        stack.allowUnverifiedDevices = true
        try await stack.addLight(setupCode: setupCode)
        #expect(stack.nodes.map(\.nodeID) == [0x42])
        #expect(state.settings.bool(forKey: LumenSettings.allowUnverifiedDevices))
    }

    @Test("A second light waits until the first is added")
    func addsOneLightAtATime() async throws {
        let attempts = Attempts(steps: Attempts.silent)
        stack.makeCommissioningOperation = attempts.makeOperation
        let first = Task { try await stack.addLight(setupCode: setupCode) }
        while !stack.isCommissioning { await Task.yield() }

        await #expect(throws: LumenError.commissioningInProgress) {
            try await self.stack.addLight(setupCode: setupCode)
        }

        first.cancel()
        _ = try? await first.value
        #expect(!stack.isCommissioning)
    }

    @Test("A light whose version Lumen doesn't know yet can't be checked for updates")
    func checksFirmwareOfARealNode() async throws {
        stack.makeCommissioningOperation = Attempts(steps: Attempts.joins(as: 0x42)).makeOperation
        try await stack.addLight(setupCode: setupCode)
        let node = try #require(stack.nodes.first)

        await stack.checkForFirmwareUpdate(on: node)
        #expect(node.firmware == .failed(FirmwareError.versionUnknown.localizedDescription))
        // With nothing to install, installing does nothing.
        await stack.installFirmwareUpdate(on: node)
        #expect(node.firmware == .failed(FirmwareError.versionUnknown.localizedDescription))
    }

    @Test("The system setup flow is offered where macOS supports it, but not in the demo")
    func offersSystemSetup() {
        #expect(stack.supportsSystemSetup == MatterAddDeviceRequest.isSupported)
        #if DEBUG
            #expect(!MatterStack.demo().supportsSystemSetup)
        #endif
    }
}

// MARK: - System setup

@Suite("System setup", .serialized)
@MainActor
struct SystemSetupTests {
    private let state: StoredState

    init() throws {
        state = try StoredState()
    }

    private func commissioner(_ attempts: Attempts) -> SystemSetupCommissioner {
        SystemSetupCommissioner(
            keyStore: state.keyStore, paths: state.paths, registry: state.registry, settings: state.settings,
            makeOperation: attempts.makeOperation)
    }

    /// The app creates the fabric the first time it starts.
    private func openTheApp() throws {
        try state.startController(.app).shutdown()
    }

    @Test("The setup extension adds the light to Lumen's fabric and leaves its name for the app")
    func commissions() async throws {
        try openTheApp()
        let setup = commissioner(Attempts(steps: Attempts.joins(as: 0x42)))

        #expect(try await setup.commission(onboardingPayload: "MT:-24J0AFN00KA0648G00") == 0x42)
        #expect(state.registry.nodeIDs == [0x42])

        setup.nameLastCommissionedLight("")
        #expect(state.registry.pendingNames.isEmpty)
        setup.nameLastCommissionedLight("Desk Lamp")
        #expect(state.registry.pendingNames == [0x42: "Desk Lamp"])
    }

    @Test("A name before any light is added goes nowhere")
    func namesNothingBeforeCommissioning() {
        let setup = commissioner(Attempts(steps: Attempts.silent))
        setup.nameLastCommissionedLight("Desk Lamp")
        #expect(state.registry.pendingNames.isEmpty)
    }

    @Test("The extension follows the app's attestation setting")
    func followsTheAttestationSetting() async throws {
        try openTheApp()
        state.settings.set(true, forKey: LumenSettings.allowUnverifiedDevices)
        let setup = commissioner(Attempts(steps: Attempts.uncertifiedJoins(as: 0x42)))
        #expect(try await setup.commission(onboardingPayload: "MT:-24J0AFN00KA0648G00") == 0x42)
    }

    @Test("The extension needs the fabric that the app creates")
    func needsTheApp() async {
        let setup = commissioner(Attempts(steps: Attempts.joins(as: 0x42)))
        await #expect(throws: LumenError.fabricMissing) {
            try await setup.commission(onboardingPayload: "MT:-24J0AFN00KA0648G00")
        }
    }

    @Test("A payload that isn't a setup code is refused")
    func refusesAnInvalidPayload() async {
        let setup = commissioner(Attempts(steps: Attempts.joins(as: 0x42)))
        await #expect(throws: LumenError.invalidSetupCode) { try await setup.commission(onboardingPayload: "hello") }
    }
}

// MARK: - Nearby devices

/// Plays `MTRDeviceController`'s browse: the test reports what the network advertises.
@MainActor
private final class Network: CommissionableBrowsing {
    private(set) var starts = 0
    private(set) var stops = 0
    var canBrowse = true

    func startBrowse(forCommissionables delegate: any MTRCommissionableBrowserDelegate, queue: DispatchQueue) -> Bool {
        starts += 1
        return canBrowse
    }

    func stopBrowseForCommissionables() -> Bool {
        stops += 1
        return true
    }
}

@Suite("Nearby devices")
@MainActor
struct CommissionableBrowserTests {
    private let network = Network()
    private let browser: CommissionableBrowser
    private let found: Found

    @MainActor
    private final class Found {
        var devices: [CommissionableDevice] = []
    }

    init() {
        browser = CommissionableBrowser(controller: network)
        let found = Found()
        browser.onChange = { found.devices = $0 }
        self.found = found
    }

    private func device(_ id: String, vendor: UInt16 = 0xFFF1, product: UInt16 = 0x8001, open: Bool = true)
        -> CommissionableDevice
    {
        CommissionableDevice(
            id: id, vendorID: vendor, productID: product, discriminator: 3840, isInCommissioningMode: open)
    }

    @Test("Devices are listed by vendor and product, and updated in place")
    func listsDevices() {
        browser.start()
        browser.start()
        #expect(network.starts == 1)

        browser.found(device("B"))
        browser.found(device("A", product: 0x8002))
        browser.found(device("C", vendor: 0x1037))
        #expect(found.devices.map(\.id) == ["C", "B", "A"])

        browser.found(device("B", open: false))
        #expect(found.devices.map(\.isInCommissioningMode) == [true, false, true])

        browser.removed(device("C"))
        #expect(found.devices.map(\.id) == ["B", "A"])
    }

    @Test("Devices found over Bluetooth LE aren't listed, since Lumen reaches devices over IP")
    func skipsBluetoothResults() {
        browser.start()
        browser.found(device("BLE"))
        #expect(found.devices.isEmpty)
    }

    @Test("Stopping forgets the devices, and stopping again does nothing")
    func stops() {
        browser.stop()
        #expect(network.stops == 0)

        browser.start()
        browser.found(device("A"))
        browser.stop()
        browser.stop()
        #expect(network.stops == 1)
        #expect(found.devices.isEmpty)
    }

    @Test("A browse that can't start can be tried again")
    func retriesAFailedStart() {
        network.canBrowse = false
        browser.start()
        network.canBrowse = true
        browser.start()
        #expect(network.starts == 2)
        browser.stop()
        #expect(network.stops == 1)
    }
}
