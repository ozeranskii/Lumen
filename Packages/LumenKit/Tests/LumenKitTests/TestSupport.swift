import Foundation
import Matter
import Testing

@testable import LumenKit

/// A user defaults domain that no other test shares, kept in a temporary folder that goes
/// with the test.
///
/// A domain named like `LumenKitTests.<UUID>` would live in `~/Library/Preferences`, and
/// `removePersistentDomain(forName:)` only empties it: its file stays, one per test run.
/// A suite name that is an absolute path is that file instead, here in the folder.
final class TestDefaults: Sendable {
    let folder = URL.temporaryDirectory.appending(path: "LumenKitTests-\(UUID())", directoryHint: .isDirectory)
    var suiteName: String { folder.appending(path: "Settings").path() }

    func make() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: suiteName))
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// What Lumen keeps between launches, for one test: keys in memory instead of the
/// keychain, and files and settings that no other test shares.
@MainActor
final class StoredState {
    let keyStore = KeyStore.inMemory()
    let paths = AppPaths(
        root: .temporaryDirectory.appending(path: "LumenKitTests-\(UUID())", directoryHint: .isDirectory))
    private let defaults = TestDefaults()
    var suiteName: String { defaults.suiteName }
    let settings: UserDefaults

    init() throws {
        settings = try defaults.make()
    }

    deinit {
        try? FileManager.default.removeItem(at: paths.root)
    }

    var registry: LightRegistry { LightRegistry(defaults: settings) }

    /// A stack on this state, as each launch of the app makes one.
    func makeStack() -> MatterStack {
        MatterStack(paths: paths, keyStore: keyStore, registry: registry, settings: settings)
    }

    func startController(_ role: ControllerRole) throws -> LumenController {
        try LumenController.start(role: role, keyStore: keyStore, paths: paths)
    }

    /// The fabric that the keychain holds.
    func storedFabric() throws -> FabricIdentity {
        try FabricIdentity.decode(try #require(try keyStore.read(account: KeychainAccount.fabric)))
    }

    /// The fabric ID in the operational certificate that a controller's credentials hold.
    func fabricID(of role: ControllerRole) throws -> UInt64? {
        let data = try #require(try keyStore.read(account: KeychainAccount.credentials(for: role)))
        let credentials = try JSONDecoder().decode(ControllerCredentials.self, from: data)
        return try certificateInfo(credentials.operationalCertificate).subject.fabricID?.uint64Value
    }
}

/// Decodes an X.509 certificate that Matter.framework made.
func certificateInfo(_ der: Data) throws -> MTRCertificateInfo {
    try #require(MTRCertificates.convertX509Certificate(der).flatMap(MTRCertificateInfo.init(tlvBytes:)))
}
