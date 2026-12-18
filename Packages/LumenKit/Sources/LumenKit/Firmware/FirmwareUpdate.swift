import Foundation

/// A firmware version for a Matter device, as its manufacturer published it.
public struct FirmwareUpdate: Sendable, Hashable {
    public let vendorID: UInt16
    public let productID: UInt16
    /// The version number the device compares, from the Basic Information cluster's
    /// `SoftwareVersion` and the OTA image header.
    public let softwareVersion: UInt32
    /// The version as people read it, such as "1.4.2".
    public let softwareVersionString: String
    /// Where the OTA image is: an HTTPS address, or a local file for a development image.
    let imageURL: URL
    /// The image's size in bytes, if published.
    let fileSize: Int?
    /// The SHA-256 digest of the whole image file.
    let sha256: Data
    /// The manufacturer's release notes, if published.
    public let releaseNotesURL: URL?
}

/// Where a device's firmware update stands in Lumen.
public enum FirmwareStatus: Sendable, Equatable {
    /// Lumen hasn't looked for an update yet.
    case unknown
    /// Lumen is looking for an update in the Matter registry.
    case checking
    /// No newer version is published for the device.
    case upToDate
    /// A newer version is published for the device.
    case available(FirmwareUpdate)
    /// Lumen is downloading and verifying the image.
    case downloading(FirmwareUpdate)
    /// Lumen told the device about the update and waits for it to ask for the image.
    case waitingForDevice(FirmwareUpdate)
    /// The device is downloading the image from Lumen; the fraction runs from 0 to 1.
    case transferring(FirmwareUpdate, Double)
    /// The device has the image and is installing it, which restarts it.
    case installing(FirmwareUpdate)
    /// The device runs the new version.
    case updated(FirmwareUpdate)
    /// The check or the update failed, with the reason.
    case failed(String)

    /// A Boolean value that indicates whether an update is under way, so Lumen must stay open.
    /// The update the status is about, if any.
    public var update: FirmwareUpdate? {
        switch self {
        case .available(let update), .downloading(let update), .waitingForDevice(let update),
            .transferring(let update, _), .installing(let update), .updated(let update):
            update
        case .unknown, .checking, .upToDate, .failed:
            nil
        }
    }

    public var isInProgress: Bool {
        switch self {
        case .downloading, .waitingForDevice, .transferring, .installing: true
        default: false
        }
    }
}

/// Why Lumen couldn't check for or install a firmware update.
public enum FirmwareError: LocalizedError, Equatable {
    /// The device hasn't reported its vendor, product or software version yet.
    case versionUnknown
    /// The Matter registry couldn't be reached or answered with an error.
    case registryUnavailable
    /// The downloaded image isn't the one the registry describes.
    case imageMismatch
    /// The device didn't ask Lumen for the image after Lumen announced it.
    case deviceDidNotAsk
    /// The device asked, but for a version or product the image isn't for.
    case deviceDeclined
    /// The transfer to the device stopped, with the reason.
    case transferFailed(String)

    public var errorDescription: String? {
        switch self {
        case .versionUnknown:
            String(
                localized: "The device hasn’t reported its firmware version yet. Try again in a moment.",
                bundle: .module)
        case .registryUnavailable:
            String(
                localized: "Couldn’t reach the Matter registry. Check the internet connection and try again.",
                bundle: .module)
        case .imageMismatch:
            String(
                localized:
                    "The downloaded update doesn’t match what the manufacturer published, so Lumen didn’t use it.",
                bundle: .module)
        case .deviceDidNotAsk:
            String(localized: "The device didn’t ask for the update. Make sure it’s on and try again.", bundle: .module)
        case .deviceDeclined:
            String(localized: "The device declined the update.", bundle: .module)
        case .transferFailed(let reason):
            String(localized: "Sending the update to the device stopped: \(reason)", bundle: .module)
        }
    }
}
