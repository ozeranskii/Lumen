#if DEBUG
    import Foundation

    /// Firmware updates for the demo lights.
    ///
    /// The demo makes up a newer version instead of asking the Matter registry, and plays an
    /// update's steps on a timer instead of sending an image, so the firmware card shows
    /// every state with no network or device behind it.
    @MainActor
    enum DemoFirmware {
        /// The version every demo light starts on.
        nonisolated static let installed: (version: UInt32, string: String) = (20_401, "2.4.1")
        /// The version the demo offers.
        nonisolated static let latest: (version: UInt32, string: String) = (20_500, "2.5.0")
        /// How long a step of a check or an update takes; tests shorten it.
        static var step: Duration = .milliseconds(800)

        /// Offers ``latest`` to a light on an older version.
        static func check(_ node: MatterNode) async {
            guard !node.firmware.isInProgress else { return }
            node.firmware = .checking
            try? await Task.sleep(for: step)
            guard let product = node.product, let vendorID = product.vendorID, let productID = product.productID,
                let installed = product.softwareVersion
            else {
                node.firmware = .failed(FirmwareError.versionUnknown.localizedDescription)
                return
            }
            guard installed < latest.version else {
                node.firmware = .upToDate
                return
            }
            node.firmware = .available(
                FirmwareUpdate(
                    vendorID: vendorID, productID: productID, softwareVersion: latest.version,
                    softwareVersionString: latest.string, imageURL: URL(filePath: "/dev/null"), fileSize: nil,
                    sha256: Data(count: 32), releaseNotesURL: nil))
        }

        /// Plays the update's steps, then restarts the light on the new version, which marks
        /// the update done as it does for a real device.
        static func install(_ update: FirmwareUpdate, on node: MatterNode) async {
            guard !node.firmware.isInProgress, let connection = node.connection as? SimulatedConnection else { return }
            node.firmware = .downloading(update)
            try? await Task.sleep(for: step)
            node.firmware = .waitingForDevice(update)
            try? await Task.sleep(for: step)
            for tenth in 1...10 {
                node.firmware = .transferring(update, Double(tenth) / 10)
                try? await Task.sleep(for: step / 4)
            }
            node.firmware = .installing(update)
            try? await Task.sleep(for: step * 2)
            connection.restart(on: update.softwareVersion, named: update.softwareVersionString)
        }
    }
#endif
