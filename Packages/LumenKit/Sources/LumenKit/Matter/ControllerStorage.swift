import Foundation
import Matter
import os

/// The persistent storage behind one Matter controller.
///
/// Matter.framework decides what's secret: values marked `.secure` (fabric and session
/// material) go to the keychain, and the rest, such as the device attribute cache, goes
/// to a property list in the shared container. Values are archived with
/// `NSKeyedArchiver` and decoded only as `MTRDeviceControllerStorageClasses()`. Writes
/// are batched and flushed ``flushDelay`` after the first change.
final class ControllerStorage: NSObject, MTRDeviceControllerStorageDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "\(Log.subsystem).matter.storage")

    // All mutable state is confined to `queue`.
    private var secure: [String: Data] = [:]
    private var plain: [String: Data] = [:]
    private var dirtySecure = false
    private var dirtyPlain = false
    private var flushScheduled = false
    /// How long after the first change a batch of changes is written.
    private static let flushDelay = DispatchTimeInterval.seconds(1)

    private let keyStore: KeyStore
    private let cacheURL: URL
    private let allowedClasses: [AnyClass]
    private let secureAccount: String

    init(keyStore: KeyStore, secureAccount: String, cacheURL: URL) throws {
        self.keyStore = keyStore
        self.secureAccount = secureAccount
        self.cacheURL = cacheURL
        self.allowedClasses = MTRDeviceControllerStorageClasses().compactMap { $0.base as? AnyClass }
        super.init()
        let decoder = PropertyListDecoder()
        if let data = try keyStore.read(account: secureAccount) {
            secure = try decoder.decode([String: Data].self, from: data)
        }
        if let data = try? Data(contentsOf: cacheURL) {
            plain = (try? decoder.decode([String: Data].self, from: data)) ?? [:]
        }
    }

    // MARK: - MTRDeviceControllerStorageDelegate

    func controller(
        _ controller: MTRDeviceController, valueForKey key: String,
        securityLevel: MTRStorageSecurityLevel, sharingType: MTRStorageSharingType
    ) -> (any NSSecureCoding)? {
        value(forKey: key, securityLevel: securityLevel)
    }

    func controller(
        _ controller: MTRDeviceController, storeValue value: any NSSecureCoding, forKey key: String,
        securityLevel: MTRStorageSecurityLevel, sharingType: MTRStorageSharingType
    ) -> Bool {
        store([key: value], securityLevel: securityLevel)
    }

    func controller(
        _ controller: MTRDeviceController, removeValueForKey key: String,
        securityLevel: MTRStorageSecurityLevel, sharingType: MTRStorageSharingType
    ) -> Bool {
        removeValue(forKey: key, securityLevel: securityLevel)
        return true
    }

    func values(
        for controller: MTRDeviceController,
        securityLevel: MTRStorageSecurityLevel, sharingType: MTRStorageSharingType
    ) -> [String: any NSSecureCoding]? {
        values(securityLevel: securityLevel)
    }

    func controller(
        _ controller: MTRDeviceController, storeValues values: [String: any NSSecureCoding],
        securityLevel: MTRStorageSecurityLevel, sharingType: MTRStorageSharingType
    ) -> Bool {
        store(values, securityLevel: securityLevel)
    }

    // MARK: - Values

    // Matter.framework calls the delegate on `queue`, and so must anything else that calls
    // these methods.

    /// Returns the value stored for a key, or `nil` if there's none or it doesn't decode as
    /// one of Matter.framework's storage classes.
    func value(forKey key: String, securityLevel: MTRStorageSecurityLevel) -> (any NSSecureCoding)? {
        bucket(securityLevel)[key].flatMap(decode)
    }

    /// Returns every value stored at a security level, or `nil` if there are none.
    func values(securityLevel: MTRStorageSecurityLevel) -> [String: any NSSecureCoding]? {
        let result = bucket(securityLevel).compactMapValues(decode)
        return result.isEmpty ? nil : result
    }

    /// Stores values for their keys, and returns `false` if one can't be archived.
    func store(_ values: [String: any NSSecureCoding], securityLevel: MTRStorageSecurityLevel) -> Bool {
        for (key, value) in values {
            guard let data = encode(value) else { return false }
            set(data, forKey: key, securityLevel)
        }
        return true
    }

    func removeValue(forKey key: String, securityLevel: MTRStorageSecurityLevel) {
        set(nil, forKey: key, securityLevel)
    }

    // MARK: - Persistence

    /// Writes pending changes before returning, for use at shutdown.
    func flushNow() {
        queue.sync { flush() }
    }

    /// Erases this controller's storage on disk and in the keychain.
    func removeAll() {
        queue.sync {
            secure = [:]
            plain = [:]
            dirtySecure = false
            dirtyPlain = false
            try? FileManager.default.removeItem(at: cacheURL)
            keyStore.delete(account: secureAccount)
        }
    }

    private func bucket(_ level: MTRStorageSecurityLevel) -> [String: Data] {
        dispatchPrecondition(condition: .onQueue(queue))
        return level == .secure ? secure : plain
    }

    private func set(_ data: Data?, forKey key: String, _ level: MTRStorageSecurityLevel) {
        dispatchPrecondition(condition: .onQueue(queue))
        if level == .secure {
            secure[key] = data
            dirtySecure = true
        } else {
            plain[key] = data
            dirtyPlain = true
        }
        guard !flushScheduled else { return }
        flushScheduled = true
        queue.asyncAfter(deadline: .now() + Self.flushDelay) { [self] in flush() }
    }

    private func flush() {
        flushScheduled = false
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            if dirtySecure {
                try keyStore.write(try encoder.encode(secure), account: secureAccount)
                dirtySecure = false
            }
            if dirtyPlain {
                try encoder.encode(plain).write(to: cacheURL, options: .atomic)
                dirtyPlain = false
            }
        } catch {
            Log.storage.error("Persisting controller storage failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func encode(_ value: any NSSecureCoding) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: value, requiringSecureCoding: true)
    }

    private func decode(_ data: Data) -> (any NSSecureCoding)? {
        (try? NSKeyedUnarchiver.unarchivedObject(ofClasses: allowedClasses, from: data)) as? any NSSecureCoding
    }
}
