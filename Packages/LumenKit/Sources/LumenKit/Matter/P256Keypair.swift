import CryptoKit
import Foundation
import Matter
import Security
import os

/// An ECDSA P-256 key that Matter.framework can sign with.
///
/// On Macs with a Secure Enclave the private key is created in the enclave and never
/// leaves it; elsewhere a CryptoKit software key is used.
final class P256Keypair: NSObject, MTRKeypair, Sendable {
    enum Backing: Sendable {
        case secureEnclave(SecureEnclave.P256.Signing.PrivateKey)
        case software(P256.Signing.PrivateKey)
    }

    let backing: Backing

    /// The public key in uncompressed X9.63 form (`0x04 || X || Y`, 65 bytes).
    let publicKeyX963: Data

    init(_ backing: Backing) {
        self.backing = backing
        switch backing {
        case .secureEnclave(let key): publicKeyX963 = key.publicKey.x963Representation
        case .software(let key): publicKeyX963 = key.publicKey.x963Representation
        }
    }

    /// A Boolean value that indicates whether the private key is in the Secure Enclave.
    var isHardwareBacked: Bool {
        if case .secureEnclave = backing { return true }
        return false
    }

    // MARK: - MTRKeypair

    func copyPublicKey() -> SecKey {
        // A valid 65-byte X9.63 P-256 point is always accepted.
        Self.secKey(fromX963: publicKeyX963)!
    }

    // swift-format-ignore: AlwaysUseLowerCamelCase
    // The name is an `MTRKeypair` protocol requirement.
    /// Signs a message with ECDSA-with-SHA256 and returns the raw `r || s` signature.
    ///
    /// Matter passes the unhashed message; CryptoKit hashes it with SHA-256.
    func signMessageECDSA_RAW(_ message: Data) -> Data {
        do {
            switch backing {
            case .secureEnclave(let key): return try key.signature(for: message).rawRepresentation
            case .software(let key): return try key.signature(for: message).rawRepresentation
            }
        } catch {
            Log.keys.error("ECDSA signing failed: \(error.localizedDescription, privacy: .public)")
            // Matter treats an empty signature as a signing failure.
            return Data()
        }
    }

    /// Returns a public `SecKey` for an uncompressed X9.63 P-256 point.
    static func secKey(fromX963 data: Data) -> SecKey? {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits: 256,
        ]
        return SecKeyCreateWithData(data as CFData, attributes as CFDictionary, nil)
    }
}
