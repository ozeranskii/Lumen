#if DEBUG
    import CryptoKit
    import Foundation
    import Matter

    /// A local OTA image for emulated Matter devices, in debug builds only.
    ///
    /// The Matter SDK's example devices use test vendor IDs that the Distributed Compliance
    /// Ledger has no firmware for. To test updates against them, launch a debug build with
    /// `-LumenDevelopmentFirmware <path to an .ota image>`, as `just test-firmware` does.
    /// Lumen then offers that image, instead of asking the ledger, to any device whose
    /// vendor and product match its header and that runs an older version.
    struct DevelopmentFirmware {
        static let key = "LumenDevelopmentFirmware"

        let file: URL
        let header: MTROTAHeader
        let sha256: Data
        let size: Int

        /// The image the launch argument names, or `nil` when it names none or the file
        /// isn't an OTA image.
        static func load(from defaults: UserDefaults = .standard) -> DevelopmentFirmware? {
            guard let path = defaults.string(forKey: key),
                let data = try? Data(contentsOf: URL(filePath: path), options: .mappedIfSafe),
                let header = MTROTAHeader.parse(data)
            else { return nil }
            return DevelopmentFirmware(
                file: URL(filePath: path), header: header, sha256: Data(SHA256.hash(data: data)), size: data.count)
        }

        /// The update the image offers a device, or `nil` if it isn't for the device.
        func update(vendorID: UInt16, productID: UInt16, installedVersion: UInt32) -> FirmwareUpdate? {
            guard header.vendorID.uint16Value == vendorID, header.productID.uint16Value == productID,
                header.softwareVersion.uint32Value > installedVersion
            else { return nil }
            return FirmwareUpdate(
                vendorID: vendorID, productID: productID, softwareVersion: header.softwareVersion.uint32Value,
                softwareVersionString: header.softwareVersionString, imageURL: file, fileSize: size,
                sha256: sha256, releaseNotesURL: nil)
        }
    }
#endif
