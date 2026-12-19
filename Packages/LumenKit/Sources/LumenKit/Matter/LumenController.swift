import Foundation
import Matter
import os

/// A running Matter controller for one of Lumen's processes, with the storage and
/// certificate issuer it depends on.
@MainActor
final class LumenController {
    let controller: MTRDeviceController
    let nodeID: UInt64
    let usesSecureEnclave: Bool
    private let storage: ControllerStorage
    /// Keeps the controller's certificate issuer alive for as long as the controller:
    /// Matter.framework doesn't document whether it retains the issuer it's given.
    // periphery:ignore - only held, never read
    private let issuer: DeviceCertificateIssuer

    /// The names of the signing keys in ``KeyStore``; existing keys are found by them.
    private static let rootKeyName = "fabric-root"
    private static func operationalKeyName(for role: ControllerRole) -> String { "controller-\(role.rawValue)" }

    private init(
        controller: MTRDeviceController, issuer: DeviceCertificateIssuer, storage: ControllerStorage,
        nodeID: UInt64, usesSecureEnclave: Bool
    ) {
        self.controller = controller
        self.issuer = issuer
        self.storage = storage
        self.nodeID = nodeID
        self.usesSecureEnclave = usesSecureEnclave
    }

    /// Starts a controller with the given role on Lumen's fabric.
    ///
    /// The app creates the fabric on first launch; the setup extension only joins an
    /// existing one.
    ///
    /// - Parameter otaProvider: The provider that sends firmware updates to devices, for
    ///   the app's controller. The controller then advertises itself on the network, so
    ///   devices can reach it to download an update.
    /// - Throws: ``LumenError/fabricMissing`` if the extension runs before the app has
    ///   created the fabric, or a key, certificate or Matter.framework error.
    static func start(
        role: ControllerRole, keyStore: KeyStore, paths: AppPaths, otaProvider: OTAProvider? = nil
    ) throws -> LumenController {
        try paths.prepare()
        let storedFabric = try keyStore.read(account: KeychainAccount.fabric)
        guard storedFabric != nil || role == .app else { throw LumenError.fabricMissing }
        let rootKey = try keyStore.signingKey(named: rootKeyName)
        let fabric =
            try storedFabric.map { try decodeFabric($0, rootKey: rootKey) }
            ?? createFabric(rootKey: rootKey, keyStore: keyStore)
        let operationalKey = try keyStore.signingKey(named: operationalKeyName(for: role))
        let credentials = try loadOrCreateCredentials(
            role: role, fabric: fabric, rootKey: rootKey, operationalKey: operationalKey, keyStore: keyStore
        )

        let storage = try ControllerStorage(
            keyStore: keyStore,
            secureAccount: KeychainAccount.controllerStorage(for: role),
            cacheURL: paths.controllerCache(for: role)
        )
        let issuer = DeviceCertificateIssuer(
            rootKey: rootKey, rootCertificate: fabric.rootCertificate, fabricID: fabric.fabricID
        )
        let parameters = MTRDeviceControllerExternalCertificateParameters(
            storageDelegate: storage,
            storageDelegateQueue: storage.queue,
            uniqueIdentifier: credentials.uniqueIdentifier,
            ipk: fabric.ipk,
            vendorID: NSNumber(value: FabricIdentity.vendorID),
            operationalKeypair: operationalKey,
            operationalCertificate: credentials.operationalCertificate,
            intermediateCertificate: nil,
            rootCertificate: fabric.rootCertificate
        )
        var attestationRoots = ProductAttestation.productionRoots
        #if DEBUG
            // Emulated test devices, when a debug build is launched to trust them.
            if let development = DevelopmentAttestation.load() {
                attestationRoots += development.productAttestationAuthorities
                parameters.certificationDeclarationCertificates = development.certificationDeclarationSigners
            }
        #endif
        parameters.productAttestationAuthorityCertificates = attestationRoots
        if let otaProvider {
            parameters.setOTAProviderDelegate(otaProvider, queue: .main)
            parameters.shouldAdvertiseOperational = true
        }
        parameters.setOperationalCertificateIssuer(
            issuer, queue: DispatchQueue(label: "\(Log.subsystem).matter.issuer.\(role.rawValue)")
        )

        // Starts MTRDeviceControllerFactory itself, in per-controller storage mode.
        let controller = try MTRDeviceController(parameters: parameters)
        Log.matter.info(
            "Controller '\(role.rawValue, privacy: .public)' ready on fabric 0x\(String(fabric.fabricID, radix: 16), privacy: .public)"
        )
        return LumenController(
            controller: controller, issuer: issuer, storage: storage,
            nodeID: credentials.nodeID, usesSecureEnclave: rootKey.isHardwareBacked
        )
    }

    /// Writes pending storage changes and stops the controller.
    func shutdown() {
        controller.shutdown()
        storage.flushNow()
    }

    /// Stops the controller and erases its storage, as part of a fabric reset.
    func shutdownAndErase() {
        controller.shutdown()
        storage.removeAll()
    }

    // MARK: - Fabric and credentials

    private static func decodeFabric(_ data: Data, rootKey: P256Keypair) throws -> FabricIdentity {
        let fabric = try FabricIdentity.decode(data)
        guard fabric.matches(rootKey: rootKey) else {
            throw LumenError.certificateFailure(
                String(localized: "keys do not match certificates; reset Lumen in Settings", bundle: .module)
            )
        }
        return fabric
    }

    private static func createFabric(rootKey: P256Keypair, keyStore: KeyStore) throws -> FabricIdentity {
        let fabric = try FabricIdentity.create(rootKey: rootKey)
        try keyStore.write(try JSONEncoder().encode(fabric), account: KeychainAccount.fabric)
        Log.matter.info("Created new fabric")
        return fabric
    }

    private static func loadOrCreateCredentials(
        role: ControllerRole, fabric: FabricIdentity, rootKey: P256Keypair,
        operationalKey: P256Keypair, keyStore: KeyStore
    ) throws -> ControllerCredentials {
        let account = KeychainAccount.credentials(for: role)
        if let data = try keyStore.read(account: account) {
            let credentials = try JSONDecoder().decode(ControllerCredentials.self, from: data)
            if credentials.matches(operationalKey: operationalKey) { return credentials }
        }
        let credentials = try fabric.makeControllerCredentials(rootKey: rootKey, operationalKey: operationalKey)
        try keyStore.write(try JSONEncoder().encode(credentials), account: account)
        return credentials
    }
}

/// The production Product Attestation Authority roots that Lumen trusts.
///
/// The DER files are the approved roots on the production CSA Distributed Compliance
/// Ledger, which `scripts/update-paa-roots.sh` fetches.
enum ProductAttestation {
    /// The DER-encoded root certificates bundled with LumenKit.
    ///
    /// Without them every device fails attestation, so a missing or unreadable bundle is
    /// logged as a fault and stops debug builds.
    static var productionRoots: [Data] {
        do {
            let roots = try rootFiles().map { try Data(contentsOf: $0) }
            guard !roots.isEmpty else { throw CocoaError(.fileNoSuchFile) }
            return roots
        } catch {
            Log.matter.fault("Can't load the bundled PAA roots: \(error, privacy: .public)")
            assertionFailure("Can't load the bundled PAA roots: \(error)")
            return []
        }
    }

    /// The bundled DER files, each named by its certificate's subject key identifier.
    static func rootFiles() throws -> [URL] {
        guard let folder = Bundle.module.url(forResource: "PAA", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "der" }
    }
}
