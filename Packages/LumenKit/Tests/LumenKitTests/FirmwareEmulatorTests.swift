import Foundation
import Testing

@testable import LumenKit

/// What `scripts/emulators/test-firmware.sh` passes to the test, or `nil` when it isn't
/// running one, as in `just test`.
private struct EmulatedRequestor {
    let setupCode: SetupCode
    let image: String
    let roots: [String]
    let signers: [String]

    static let current: EmulatedRequestor? = {
        let environment = ProcessInfo.processInfo.environment
        guard let code = environment["LUMEN_EMULATOR_OTA_REQUESTOR"].flatMap(SetupCode.init),
            let image = environment["LUMEN_TEST_FIRMWARE"]
        else { return nil }
        // Property list arrays of base64 DER, as the app reads them from launch arguments.
        func certificates(_ name: String) -> [String] {
            environment[name].flatMap {
                try? PropertyListSerialization.propertyList(from: Data($0.utf8), format: nil) as? [String]
            } ?? []
        }
        return EmulatedRequestor(
            setupCode: code, image: image, roots: certificates("LUMEN_DEVELOPMENT_PAA_ROOTS"),
            signers: certificates("LUMEN_DEVELOPMENT_CD_SIGNERS"))
    }()
}

/// Updates the Matter SDK's OTA Requestor example through Lumen's own controller and OTA
/// provider: Lumen adds the device, finds the test image for it, and the device downloads
/// the whole image and asks to install it. Run it with `just test-firmware`.
@Suite("Firmware update of an emulated device", .enabled(if: EmulatedRequestor.current != nil))
@MainActor
struct FirmwareEmulatorTests {
    @Test(.timeLimit(.minutes(5)))
    func emulatedDeviceDownloadsTheUpdateFromLumen() async throws {
        let requestor = try #require(EmulatedRequestor.current)
        // The arguments a debug build of the app is launched with, for this process only.
        UserDefaults.standard.setVolatileDomain(
            [
                DevelopmentAttestation.rootsKey: requestor.roots,
                DevelopmentAttestation.signersKey: requestor.signers,
                DevelopmentFirmware.key: requestor.image,
            ], forName: UserDefaults.argumentDomain)
        let root = URL.temporaryDirectory.appending(path: "LumenFirmwareTest-\(UUID())", directoryHint: .isDirectory)
        let scratch = TestDefaults()
        let settings = try scratch.make()
        let stack = MatterStack(
            paths: AppPaths(root: root), keyStore: .inMemory(), registry: LightRegistry(defaults: settings),
            settings: settings)
        defer {
            stack.shutdown()
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            withExtendedLifetime(scratch) {}
        }

        stack.start()
        #expect(stack.status == .ready)
        try await stack.addLight(setupCode: requestor.setupCode)
        let node = try #require(stack.nodes.first)
        try await waitUntil("the device reports its version", within: .seconds(30)) {
            node.product?.softwareVersion != nil && node.otaRequestorEndpoint != nil
        }

        await stack.checkForFirmwareUpdate(on: node)
        let update = try #require(node.firmware.update, "No update offered: \(node.firmware)")
        #expect(update.softwareVersion == 9999)

        await stack.installFirmwareUpdate(on: node)
        try await waitUntil("the device installs the update", within: .seconds(180)) {
            if case .failed(let reason) = node.firmware { Issue.record("The update failed: \(reason)") }
            return switch node.firmware {
            case .installing, .updated, .failed: true
            default: false
            }
        }
        #expect(node.firmware == .installing(update) || node.firmware == .updated(update))
    }

    /// Checks a condition four times a second until it holds.
    private func waitUntil(
        _ description: String, within timeout: Duration, _ condition: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            guard ContinuousClock.now < deadline else {
                Issue.record("Timed out waiting until \(description)")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(250))
        }
    }
}
