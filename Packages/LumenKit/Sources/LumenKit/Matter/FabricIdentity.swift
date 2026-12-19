import CryptoKit
import Foundation
import Matter
import os

/// The process a Matter controller runs in.
///
/// Each role has its own node ID and storage on the same fabric, so Lumen's processes
/// never share sessions.
enum ControllerRole: String, Codable, Sendable, CaseIterable {
    case app
    case setupExtension = "setup"
    /// The widget extension, which runs widget and control actions.
    case widgetExtension = "widget"
}

/// Lumen's own Matter fabric, rooted in a private certificate authority that all of
/// Lumen's controllers share.
///
/// Lumen is a full Matter administrator with no vendor cloud or hub, following Apple's
/// "Onboarding a Matter device", which has an ecosystem create its own fabric.
struct FabricIdentity: Codable, Sendable {
    /// The vendor ID that Lumen's controllers use: the Matter test vendor ID, as Lumen
    /// isn't a certified product.
    static let vendorID: UInt16 = 0xFFF1

    /// The range of operational node IDs that the Matter specification allows.
    static let operationalNodeIDRange: ClosedRange<UInt64> = 0x1...0xFFFF_FFEF_FFFF_FFFF

    /// The range that new fabric IDs come from: the specification reserves 0, and Lumen also
    /// avoids the all-ones value.
    static let fabricIDRange: ClosedRange<UInt64> = 0x1...0xFFFF_FFFF_FFFF_FFFE

    /// The CASE Authenticated Tag that every Lumen controller carries.
    ///
    /// The tag identifier is `0x4C55` ("LU") and its version is 1. Lights grant
    /// Administer to this tag rather than to one node, so all of Lumen's controllers can
    /// manage a light whichever of them commissioned it (Matter Core Specification
    /// 6.6.2.1.2).
    static let adminCAT: UInt32 = 0x4C55_0001

    /// The access control subject for ``adminCAT``; CAT subjects occupy `0xFFFF_FFFD_xxxx_xxxx`.
    static var adminSubject: UInt64 { 0xFFFF_FFFD_0000_0000 | UInt64(adminCAT) }

    /// The version of the stored format that this build writes and reads.
    ///
    /// Raise it, and migrate in ``decode(_:)``, whenever the stored form changes.
    /// Fabrics saved before the format had a version decode with `nil`, which counts as 1.
    static let currentFormatVersion = 1

    var fabricID: UInt64
    var ipk: Data
    var rootCertificate: Data
    var createdAt: Date
    var formatVersion: Int? = currentFormatVersion

    /// Decodes a stored fabric.
    ///
    /// - Throws: ``LumenError/unsupportedDataVersion`` if a newer version of Lumen saved
    ///   it, or a decoding error.
    static func decode(_ data: Data) throws -> FabricIdentity {
        let fabric = try JSONDecoder().decode(FabricIdentity.self, from: data)
        guard fabric.formatVersion ?? 1 <= currentFormatVersion else { throw LumenError.unsupportedDataVersion }
        return fabric
    }

    /// The validity period for new certificates: 20 years.
    static var validity: DateInterval {
        let calendar = Calendar(identifier: .gregorian)
        // Start a day in the past to tolerate clock skew on devices.
        let start = calendar.date(byAdding: .day, value: -1, to: .now) ?? .now
        let end = calendar.date(byAdding: .year, value: 20, to: start) ?? start
        return DateInterval(start: start, end: end)
    }

    /// Creates a new fabric with a random fabric ID and identity protection key.
    ///
    /// `UInt64.random(in:)` uses `SystemRandomNumberGenerator`, a cryptographically secure
    /// generator on Apple platforms.
    ///
    /// - Parameter rootKey: The key that signs the fabric's root certificate.
    /// - Throws: ``LumenError/certificateFailure(_:)`` if the certificate can't be created.
    static func create(rootKey: P256Keypair) throws -> FabricIdentity {
        let fabricID = UInt64.random(in: fabricIDRange)
        do {
            let rootCertificate = try MTRCertificates.createRootCertificate(
                rootKey, issuerID: nil, fabricID: NSNumber(value: fabricID), validityPeriod: validity
            )
            return FabricIdentity(
                fabricID: fabricID,
                ipk: SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) },
                rootCertificate: rootCertificate,
                createdAt: .now
            )
        } catch {
            throw LumenError.certificateFailure(error.localizedDescription)
        }
    }

    /// Issues an operational certificate, with ``adminCAT``, for one of Lumen's controllers.
    ///
    /// - Parameters:
    ///   - rootKey: The fabric's root key.
    ///   - operationalKey: The controller's operational key.
    /// - Returns: The controller's new node ID, unique identifier and certificate.
    /// - Throws: ``LumenError/certificateFailure(_:)`` if the certificate can't be created.
    func makeControllerCredentials(rootKey: P256Keypair, operationalKey: P256Keypair) throws -> ControllerCredentials {
        let nodeID = UInt64.random(in: Self.operationalNodeIDRange)
        do {
            let certificate = try MTRCertificates.createOperationalCertificate(
                rootKey,
                signingCertificate: rootCertificate,
                operationalPublicKey: operationalKey.copyPublicKey(),
                fabricID: NSNumber(value: fabricID),
                nodeID: NSNumber(value: nodeID),
                caseAuthenticatedTags: [NSNumber(value: Self.adminCAT)],
                validityPeriod: Self.validity
            )
            return ControllerCredentials(nodeID: nodeID, uniqueIdentifier: UUID(), operationalCertificate: certificate)
        } catch {
            throw LumenError.certificateFailure(error.localizedDescription)
        }
    }

    /// Returns a Boolean value that indicates whether the root certificate belongs to a key.
    ///
    /// It doesn't after a restore onto another Mac, whose Secure Enclave can't open the
    /// original key.
    func matches(rootKey: P256Keypair) -> Bool {
        MTRCertificates.keypair(rootKey, matchesCertificate: rootCertificate)
    }
}

/// The identity of one of Lumen's controllers on the fabric.
struct ControllerCredentials: Codable, Sendable {
    var nodeID: UInt64
    var uniqueIdentifier: UUID
    var operationalCertificate: Data

    /// Returns a Boolean value that indicates whether the certificate belongs to a key.
    func matches(operationalKey: P256Keypair) -> Bool {
        MTRCertificates.keypair(operationalKey, matchesCertificate: operationalCertificate)
    }
}

/// An issuer of node operational certificates for devices that join Lumen's fabric.
///
/// Matter.framework calls it during commissioning, once the device's certificate signing
/// request arrives. The node ID in the certificate becomes the device's node ID, which
/// `MTRCommissioningOperation` then reports.
final class DeviceCertificateIssuer: NSObject, MTROperationalCertificateIssuer, Sendable {
    private let rootKey: P256Keypair
    private let rootCertificate: Data
    private let fabricID: UInt64

    init(rootKey: P256Keypair, rootCertificate: Data, fabricID: UInt64) {
        self.rootKey = rootKey
        self.rootCertificate = rootCertificate
        self.fabricID = fabricID
    }

    // Matter.framework validates attestation against the PAA roots that Lumen supplies.
    let shouldSkipAttestationCertificateValidation = false

    func issueOperationalCertificate(
        forRequest csrInfo: MTROperationalCSRInfo,
        attestationInfo: MTRDeviceAttestationInfo,
        controller: MTRDeviceController,
        completion: @escaping @Sendable (MTROperationalCertificateChain?, (any Error)?) -> Void
    ) {
        do {
            completion(try issue(csr: csrInfo.csr), nil)
        } catch {
            Log.matter.error("NOC issuance failed: \(error.localizedDescription, privacy: .public)")
            completion(nil, error)
        }
    }

    /// Issues a node operational certificate, with a new node ID, for the key in a device's
    /// certificate signing request.
    ///
    /// - Throws: ``LumenError/certificateFailure(_:)`` if the request holds no valid
    ///   public key, or a Matter.framework error if the certificate can't be created.
    func issue(csr: Data) throws -> MTROperationalCertificateChain {
        // A random 64-bit ID, as the Matter SDK's own issuer assigns; a collision is negligible.
        let nodeID = UInt64.random(in: FabricIdentity.operationalNodeIDRange)
        let publicKeyData = try MTRCertificates.publicKey(fromCSR: csr)
        guard let publicKey = P256Keypair.secKey(fromX963: publicKeyData) else {
            throw LumenError.certificateFailure(
                String(localized: "the device sent an invalid certificate signing request", bundle: .module)
            )
        }
        let noc = try MTRCertificates.createOperationalCertificate(
            rootKey,
            signingCertificate: rootCertificate,
            operationalPublicKey: publicKey,
            fabricID: NSNumber(value: fabricID),
            nodeID: NSNumber(value: nodeID),
            caseAuthenticatedTags: nil,
            validityPeriod: FabricIdentity.validity
        )
        Log.matter.info("Issued NOC for node 0x\(String(nodeID, radix: 16), privacy: .public)")
        return MTROperationalCertificateChain(
            operationalCertificate: noc,
            intermediateCertificate: nil,
            rootCertificate: rootCertificate,
            // Administer is granted to Lumen's CAT, not to a single controller node.
            adminSubject: NSNumber(value: FabricIdentity.adminSubject)
        )
    }
}
