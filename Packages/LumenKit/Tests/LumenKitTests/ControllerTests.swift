import CryptoKit
import Foundation
import Matter
import Testing

@testable import LumenKit

/// What Lumen keeps between launches, for one test: keys in memory instead of the
/// keychain, and files and settings that no other test shares.
@MainActor
private final class StoredState {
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

// MARK: - Controller

/// Lumen's own controllers, started with Matter.framework on a fabric in memory. They talk
/// to no device, so the tests need neither the network nor a signing team.
@Suite("Matter controller", .serialized)
@MainActor
struct MatterControllerTests {
    @Test("The first launch creates a fabric that later launches reuse")
    func reusesTheFabric() throws {
        let state = try StoredState()
        let first = state.makeStack()
        first.start()
        #expect(first.status == .ready)
        #expect(!first.usesSecureEnclave)
        let nodeID = try #require(first.controllerNodeID)
        let fabric = try state.storedFabric()
        first.shutdown()
        #expect(first.status == .idle)
        #expect(first.controllerNodeID == nil)

        let next = state.makeStack()
        next.start()
        defer { next.shutdown() }
        #expect(next.status == .ready)
        #expect(next.controllerNodeID == nodeID)
        #expect(try state.storedFabric().fabricID == fabric.fabricID)
    }

    @Test("Starting a running stack again changes nothing")
    func startsOnce() throws {
        let state = try StoredState()
        let stack = state.makeStack()
        stack.start()
        defer { stack.shutdown() }
        let nodeID = stack.controllerNodeID
        stack.start()
        #expect(stack.status == .ready)
        #expect(stack.controllerNodeID == nodeID)
    }

    @Test("The extensions join the app's fabric with identities of their own")
    func extensionsJoinTheFabric() throws {
        let state = try StoredState()
        #expect(throws: LumenError.fabricMissing) { try state.startController(.setupExtension) }

        let app = try state.startController(.app)
        defer { app.shutdown() }
        let setup = try state.startController(.setupExtension)
        defer { setup.shutdown() }
        let widgets = try state.startController(.widgetExtension)
        defer { widgets.shutdown() }

        #expect(Set([app.nodeID, setup.nodeID, widgets.nodeID]).count == 3)
        let fabricID = try state.storedFabric().fabricID
        for role in ControllerRole.allCases {
            #expect(try state.fabricID(of: role) == fabricID, "\(role)")
        }
    }

    @Test("A fabric saved by a newer version of Lumen stops the controller")
    func refusesANewerFabric() throws {
        let state = try StoredState()
        try state.startController(.app).shutdown()
        var fabric = try state.storedFabric()
        fabric.formatVersion = FabricIdentity.currentFormatVersion + 1
        try state.keyStore.write(try JSONEncoder().encode(fabric), account: KeychainAccount.fabric)

        let stack = state.makeStack()
        stack.start()
        #expect(stack.status == .failed(LumenError.unsupportedDataVersion.localizedDescription))
        #expect(stack.controllerNodeID == nil)
    }

    @Test("A root key that doesn't match the fabric's certificate stops the controller")
    func refusesAnotherRootKey() throws {
        let state = try StoredState()
        try state.startController(.app).shutdown()
        // As after a restore onto another Mac, whose keychain lacks the original key.
        state.keyStore.delete(account: KeychainAccount.softwareKey("fabric-root"))

        #expect {
            try state.startController(.app)
        } throws: { error in
            guard case .certificateFailure = error as? LumenError else { return false }
            return true
        }
    }

    @Test("A controller whose key changed gets new credentials on the same fabric")
    func reissuesCredentials() throws {
        let state = try StoredState()
        let first = try state.startController(.app)
        let nodeID = first.nodeID
        first.shutdown()
        state.keyStore.delete(account: KeychainAccount.softwareKey("controller-app"))

        let next = try state.startController(.app)
        defer { next.shutdown() }
        #expect(next.nodeID != nodeID)
        #expect(try state.fabricID(of: .app) == state.storedFabric().fabricID)
    }

    @Test("Resetting erases the fabric and the lights, and starts on a new fabric")
    func resetsEverything() async throws {
        let state = try StoredState()
        let stack = state.makeStack()
        stack.start()
        defer { stack.shutdown() }
        let fabricID = try state.storedFabric().fabricID
        let nodeID = try #require(stack.controllerNodeID)
        state.registry.add(0x1234)
        try Data().write(to: state.paths.controllerCache(for: .setupExtension))

        await stack.resetEverything()

        #expect(stack.status == .ready)
        #expect(stack.controllerNodeID != nodeID)
        #expect(try state.storedFabric().fabricID != fabricID)
        #expect(state.registry.nodeIDs.isEmpty)
        #expect(stack.lights.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: state.paths.controllerCache(for: .setupExtension).path()))
    }

    @Test("Adding a light needs a running controller")
    func addingNeedsTheController() async throws {
        let stack = try StoredState().makeStack()
        let code = try #require(SetupCode("MT:-24J0AFN00KA0648G00"))
        await #expect(throws: LumenError.controllerNotRunning) { try await stack.addLight(setupCode: code) }
    }
}

/// Decodes an X.509 certificate that Matter.framework made.
func certificateInfo(_ der: Data) throws -> MTRCertificateInfo {
    try #require(MTRCertificates.convertX509Certificate(der).flatMap(MTRCertificateInfo.init(tlvBytes:)))
}

// MARK: - Storage

@Suite("Controller storage")
@MainActor
struct ControllerStorageTests {
    private let state: StoredState
    private let account = KeychainAccount.controllerStorage(for: .app)

    init() throws {
        state = try StoredState()
        try state.paths.prepare()
    }

    private var cacheURL: URL { state.paths.controllerCache(for: .app) }

    private func makeStorage() throws -> ControllerStorage {
        try ControllerStorage(keyStore: state.keyStore, secureAccount: account, cacheURL: cacheURL)
    }

    @Test("Secure values go to the keychain and the rest to the cache file")
    func separatesSecureValues() throws {
        let storage = try makeStorage()
        storage.queue.sync {
            #expect(storage.store(["session": "secret" as NSString], securityLevel: .secure))
            #expect(storage.store(["attributes": [1, 2, 3] as NSArray], securityLevel: .notSecure))
        }
        storage.flushNow()

        let secure = try PropertyListDecoder().decode(
            [String: Data].self, from: try #require(try state.keyStore.read(account: account)))
        #expect(secure.keys.sorted() == ["session"])
        let plain = try PropertyListDecoder().decode([String: Data].self, from: try Data(contentsOf: cacheURL))
        #expect(plain.keys.sorted() == ["attributes"])
    }

    @Test("Values survive a restart")
    func persistsValues() throws {
        let storage = try makeStorage()
        storage.queue.sync {
            _ = storage.store(["session": "secret" as NSString], securityLevel: .secure)
            _ = storage.store(["count": 7 as NSNumber, "name": "Desk" as NSString], securityLevel: .notSecure)
        }
        storage.flushNow()

        let reopened = try makeStorage()
        reopened.queue.sync {
            #expect(reopened.value(forKey: "session", securityLevel: .secure) as? String == "secret")
            #expect(reopened.value(forKey: "session", securityLevel: .notSecure) == nil)
            #expect(reopened.value(forKey: "count", securityLevel: .notSecure) as? NSNumber == 7)
            let values = reopened.values(securityLevel: .notSecure)
            #expect(Set(values?.keys ?? [:].keys) == ["count", "name"])
        }
    }

    @Test("Removed values are gone after a restart")
    func removesValues() throws {
        let storage = try makeStorage()
        storage.queue.sync {
            _ = storage.store(["a": "1" as NSString, "b": "2" as NSString], securityLevel: .notSecure)
            storage.removeValue(forKey: "a", securityLevel: .notSecure)
        }
        storage.flushNow()

        let reopened = try makeStorage()
        reopened.queue.sync {
            #expect(reopened.value(forKey: "a", securityLevel: .notSecure) == nil)
            #expect(reopened.value(forKey: "b", securityLevel: .notSecure) as? String == "2")
        }
    }

    @Test("A security level without values has none to list")
    func listsNothingWhenEmpty() throws {
        let storage = try makeStorage()
        storage.queue.sync { #expect(storage.values(securityLevel: .secure) == nil) }
    }

    @Test("A class that Matter.framework doesn't store isn't decoded")
    func decodesOnlyStorageClasses() throws {
        let storage = try makeStorage()
        storage.queue.sync {
            #expect(storage.store(["url": NSURL(string: "https://example.com")!], securityLevel: .notSecure))
            #expect(storage.value(forKey: "url", securityLevel: .notSecure) == nil)
        }
    }

    @Test("Erasing removes the cache file and the keychain item")
    func removesEverything() throws {
        let storage = try makeStorage()
        storage.queue.sync {
            _ = storage.store(["session": "secret" as NSString], securityLevel: .secure)
            _ = storage.store(["count": 7 as NSNumber], securityLevel: .notSecure)
        }
        storage.flushNow()
        storage.removeAll()

        #expect(try state.keyStore.read(account: account) == nil)
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path()))
        storage.queue.sync { #expect(storage.values(securityLevel: .notSecure) == nil) }
    }

    @Test("An unreadable cache file starts empty instead of failing")
    func ignoresACorruptCache() throws {
        try Data("not a property list".utf8).write(to: cacheURL)
        let storage = try makeStorage()
        storage.queue.sync { #expect(storage.values(securityLevel: .notSecure) == nil) }
    }
}

// MARK: - Keys

@Suite("Key store")
struct KeyStoreTests {
    private let keyStore = KeyStore.inMemory()

    @Test("Writing replaces an item; inserting keeps the existing one")
    func writesAndInserts() throws {
        #expect(try keyStore.read(account: "a") == nil)
        #expect(try keyStore.insert(Data([1]), account: "a"))
        #expect(try !keyStore.insert(Data([2]), account: "a"))
        #expect(try keyStore.read(account: "a") == Data([1]))
        try keyStore.write(Data([3]), account: "a")
        #expect(try keyStore.read(account: "a") == Data([3]))
    }

    @Test("Deleting removes one item, and deleting all removes every item")
    func deletes() throws {
        try keyStore.write(Data([1]), account: "a")
        try keyStore.write(Data([2]), account: "b")
        keyStore.delete(account: "a")
        #expect(try keyStore.read(account: "a") == nil)
        #expect(try keyStore.read(account: "b") == Data([2]))
        keyStore.deleteAll()
        #expect(try keyStore.read(account: "b") == nil)
    }

    @Test("A signing key is created once and then read back")
    func createsASigningKeyOnce() throws {
        let key = try keyStore.signingKey(named: "root")
        #expect(!key.isHardwareBacked)
        #expect(try keyStore.read(account: KeychainAccount.softwareKey("root")) != nil)
        #expect(try keyStore.signingKey(named: "root").publicKeyX963 == key.publicKeyX963)
        #expect(try keyStore.signingKey(named: "other").publicKeyX963 != key.publicKeyX963)
    }

    @Test("A key that another process stored first is the one both use")
    func keepsTheKeyStoredFirst() throws {
        let stored = P256.Signing.PrivateKey()
        #expect(try keyStore.insert(stored.rawRepresentation, account: KeychainAccount.softwareKey("root")))
        #expect(try keyStore.signingKey(named: "root").publicKeyX963 == stored.publicKey.x963Representation)
    }

    @Test("The keychain account names stay as existing items have them")
    func accountNames() {
        #expect(KeychainAccount.fabric == "fabric.identity")
        #expect(KeychainAccount.credentials(for: .app) == "controller.app")
        #expect(KeychainAccount.controllerStorage(for: .setupExtension) == "controller.secure.setup")
        #expect(KeychainAccount.credentials(for: .widgetExtension) == "controller.widget")
        #expect(KeychainAccount.secureEnclaveKey("root") == "key.se.root")
        #expect(KeychainAccount.softwareKey("root") == "key.sw.root")
    }
}
