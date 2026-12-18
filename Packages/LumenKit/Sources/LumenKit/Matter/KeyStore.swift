import CryptoKit
import Foundation
import Security
import Synchronization
import os

/// A store for fabric keys and other secrets in the keychain.
///
/// Follows Apple's "Storing CryptoKit Keys in the Keychain": Secure Enclave keys are
/// stored by their opaque, device-bound `dataRepresentation` as generic-password
/// items. Without an enclave, a software key's raw representation is stored instead.
///
/// Items live in the data protection keychain, as TN3137 "On Mac keychain APIs and
/// implementations" recommends. That requires the `keychain-access-groups`
/// entitlement, which Xcode signing provides through the provisioning profile. The app
/// and its MatterSupport extension list the same single access group, so it's the
/// default group for new items and both processes share them.
final class KeyStore: Sendable {
    let service: String
    let useSecureEnclave: Bool
    /// Whether the store was made with ``inMemory()`` and keeps its items in ``memory``
    /// instead of the keychain.
    private let isInMemory: Bool
    private let memory = Mutex<[String: Data]>([:])

    init(service: String = SharedContainer.identifier, preferSecureEnclave: Bool = true) {
        self.service = service
        self.useSecureEnclave = preferSecureEnclave && SecureEnclave.isAvailable
        self.isInMemory = false
    }

    private init(memoryService service: String) {
        self.service = service
        self.useSecureEnclave = false
        self.isInMemory = true
    }

    /// A store that keeps its items and software keys in memory until it's released, for
    /// tests: the data protection keychain needs an entitlement that a test runner lacks.
    // periphery:ignore - used by LumenKit's tests
    static func inMemory() -> KeyStore {
        KeyStore(memoryService: "memory")
    }

    /// Returns the P-256 signing key with the given name, creating it on first use.
    ///
    /// The app and its setup extension may both ask for a key at the same time; a key that
    /// another process stored first wins, so both always end up with the same key.
    ///
    /// - Throws: ``LumenError/keyFailure(_:)`` if the keychain or the Secure Enclave
    ///   refuses the operation.
    func signingKey(named name: String) throws -> P256Keypair {
        if let existing = try storedSigningKey(named: name) { return existing }
        let created: P256Keypair
        let account: String
        let data: Data
        if useSecureEnclave {
            let key = try SecureEnclave.P256.Signing.PrivateKey()
            (created, account, data) = (
                P256Keypair(.secureEnclave(key)), KeychainAccount.secureEnclaveKey(name), key.dataRepresentation
            )
        } else {
            let key = P256.Signing.PrivateKey()
            (created, account, data) = (
                P256Keypair(.software(key)), KeychainAccount.softwareKey(name), key.rawRepresentation
            )
        }
        guard try insert(data, account: account) else {
            return try storedSigningKey(named: name) ?? created
        }
        Log.keys.info("Created key '\(name, privacy: .public)'")
        return created
    }

    private func storedSigningKey(named name: String) throws -> P256Keypair? {
        if let stored = try read(account: KeychainAccount.secureEnclaveKey(name)) {
            return P256Keypair(.secureEnclave(try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: stored)))
        }
        if let stored = try read(account: KeychainAccount.softwareKey(name)) {
            return P256Keypair(.software(try P256.Signing.PrivateKey(rawRepresentation: stored)))
        }
        return nil
    }

    // MARK: - Secret items

    /// Returns the data stored for an account, or `nil` if there's none.
    func read(account: String) throws -> Data? {
        if isInMemory { return memory.withLock { $0[account] } }
        var query = baseQuery(account: account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw LumenError.keyFailure(Self.message(status))
        }
    }

    /// Stores data for an account, replacing any existing data.
    func write(_ data: Data, account: String) throws {
        if isInMemory { return memory.withLock { $0[account] = data } }
        let update = SecItemUpdate(baseQuery(account: account) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw LumenError.keyFailure(Self.message(update)) }
        if try !insert(data, account: account) {
            try write(data, account: account)
        }
    }

    /// Adds an item for an account.
    ///
    /// - Returns: `false` if the account already has an item, which stays unchanged.
    func insert(_ data: Data, account: String) throws -> Bool {
        if isInMemory {
            return memory.withLock { items in
                guard items[account] == nil else { return false }
                items[account] = data
                return true
            }
        }
        var add = baseQuery(account: account)
        add[kSecValueData] = data
        add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecAttrLabel] = "Lumen Matter (\(account))"
        let status = SecItemAdd(add as CFDictionary, nil)
        switch status {
        case errSecSuccess: return true
        case errSecDuplicateItem: return false
        default: throw LumenError.keyFailure(Self.message(status))
        }
    }

    func delete(account: String) {
        if isInMemory { return memory.withLock { $0[account] = nil } }
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }

    /// Deletes every item in the service, as part of a fabric reset.
    func deleteAll() {
        if isInMemory { return memory.withLock { $0.removeAll() } }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecUseDataProtectionKeychain: true,
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func baseQuery(account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecUseDataProtectionKeychain: true,
        ]
    }

    private static func message(_ status: OSStatus) -> String {
        (SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus \(status)"
    }
}

/// The keychain accounts that hold Lumen's secrets, all under ``KeyStore/service``.
///
/// Existing keychain items are found by these names, so they must never change.
enum KeychainAccount {
    /// The fabric: its ID, identity protection key and root certificate.
    static let fabric = "fabric.identity"

    /// A controller's operational credentials.
    static func credentials(for role: ControllerRole) -> String { "controller.\(role.rawValue)" }

    /// The values that Matter.framework marks as secure for a controller.
    static func controllerStorage(for role: ControllerRole) -> String { "controller.secure.\(role.rawValue)" }

    /// A signing key held in the Secure Enclave, stored by its data representation.
    static func secureEnclaveKey(_ name: String) -> String { "key.se.\(name)" }

    /// A software signing key, stored by its raw representation.
    static func softwareKey(_ name: String) -> String { "key.sw.\(name)" }
}
