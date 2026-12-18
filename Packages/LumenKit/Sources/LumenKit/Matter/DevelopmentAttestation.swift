#if DEBUG
    import Foundation
    import os

    /// Test attestation certificates for emulated Matter devices, in debug builds only.
    ///
    /// The Matter SDK's example devices carry test attestation credentials that no
    /// production root vouches for, so Lumen refuses to commission them. To test against
    /// them, launch a debug build with these arguments, each an array of base64-encoded
    /// DER certificates, as `just emulators` does:
    ///
    /// - `-LumenDevelopmentPAARoots`: extra Product Attestation Authority roots.
    /// - `-LumenDevelopmentCDSigners`: extra certification declaration signing certificates.
    ///
    /// Launch arguments land in the argument domain, which isn't saved, so the trust ends
    /// with that launch. Release builds don't contain this type: they only ever trust the
    /// production roots.
    struct DevelopmentAttestation: Equatable {
        static let rootsKey = "LumenDevelopmentPAARoots"
        static let signersKey = "LumenDevelopmentCDSigners"

        let productAttestationAuthorities: [Data]
        let certificationDeclarationSigners: [Data]

        /// The certificates the launch arguments name, or `nil` when they name none.
        static func load(from defaults: UserDefaults = .standard) -> DevelopmentAttestation? {
            let attestation = DevelopmentAttestation(
                productAttestationAuthorities: certificates(defaults, rootsKey),
                certificationDeclarationSigners: certificates(defaults, signersKey)
            )
            guard
                !attestation.productAttestationAuthorities.isEmpty
                    || !attestation.certificationDeclarationSigners.isEmpty
            else { return nil }
            let roots = attestation.productAttestationAuthorities.count
            let signers = attestation.certificationDeclarationSigners.count
            Log.matter.notice("Trusting \(roots) development PAA roots and \(signers) CD signers")
            return attestation
        }

        private static func certificates(_ defaults: UserDefaults, _ key: String) -> [Data] {
            (defaults.stringArray(forKey: key) ?? []).compactMap { Data(base64Encoded: $0) }
        }
    }
#endif
