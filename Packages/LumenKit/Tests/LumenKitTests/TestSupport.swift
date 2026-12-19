import Foundation
import Matter
import Testing

@testable import LumenKit

/// What Lumen keeps between launches, for one test: keys in memory instead of the
/// keychain, and files and settings that no other test shares.
@MainActor
final class StoredState {
    let keyStore = KeyStore.inMemory()
    let paths = AppPaths(
        root: .temporaryDirectory.appending(path: "LumenKitTests-\(UUID())", directoryHint: .isDirectory))
    let suiteName = "LumenKitTests.\(UUID().uuidString)"
    let settings: UserDefaults

    init() throws {
        settings = try #require(UserDefaults(suiteName: suiteName))
    }

    deinit {
        try? FileManager.default.removeItem(at: paths.root)
        UserDefaults().removePersistentDomain(forName: suiteName)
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
