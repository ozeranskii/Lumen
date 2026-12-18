import Foundation
import os

/// Loggers for the unified logging system, under Lumen's identifier as the subsystem.
enum Log {
    static let subsystem = SharedContainer.identifier
    static let matter = Logger(subsystem: subsystem, category: "matter")
    static let keys = Logger(subsystem: subsystem, category: "keys")
    static let storage = Logger(subsystem: subsystem, category: "storage")
    static let light = Logger(subsystem: subsystem, category: "light")
}

/// The locations of Lumen's non-secret state on disk.
struct AppPaths: Sendable {
    let root: URL

    /// The paths inside the App Group container that the app and its setup extension share.
    ///
    /// Falls back to the process's own Application Support directory when the App Group
    /// isn't available, as in tests and previews.
    static var `default`: AppPaths {
        if let group = SharedContainer.groupIdentifier,
            let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        {
            return AppPaths(
                root: container.appending(path: "Library/Application Support/Lumen", directoryHint: .isDirectory))
        }
        return AppPaths(root: URL.applicationSupportDirectory.appending(path: "Lumen", directoryHint: .isDirectory))
    }

    /// Returns the file that holds non-secret Matter data, such as the device attribute
    /// cache, for the controller with the given role.
    func controllerCache(for role: ControllerRole) -> URL {
        root.appending(path: "controller-cache-\(role.rawValue).plist")
    }

    /// Creates the root directory if it doesn't exist.
    func prepare() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
}

/// Errors that Lumen reports to the person using it.
public enum LumenError: LocalizedError, Equatable {
    case controllerNotRunning
    case invalidSetupCode
    case commissioningInProgress
    case commissioningTimedOut
    case attestationFailed
    case fabricMissing
    case removalNotConfirmed
    case keyFailure(String)
    case certificateFailure(String)
    /// Stored data was written by a newer version of Lumen.
    case unsupportedDataVersion
    /// None of the lights a widget or control refers to are in Lumen any more.
    case lightNotFound

    public var errorDescription: String? {
        switch self {
        case .controllerNotRunning:
            String(localized: "The Matter controller is not running.", bundle: .module)
        case .invalidSetupCode:
            String(
                localized:
                    "Code not recognized. Enter an 11- or 21-digit setup code or a QR code string starting with “MT:”.",
                bundle: .module)
        case .commissioningInProgress:
            String(localized: "Pairing is already in progress.", bundle: .module)
        case .commissioningTimedOut:
            String(
                localized:
                    "The light did not respond in time. Make sure pairing mode is on and the light is on the Thread network.",
                bundle: .module)
        case .attestationFailed:
            String(localized: "Could not verify the device’s authenticity (Matter attestation).", bundle: .module)
        case .fabricMissing:
            String(
                localized: "Lumen’s Matter fabric hasn’t been created yet. Open Lumen and try again.", bundle: .module)
        case .removalNotConfirmed:
            String(
                localized: "The light didn’t confirm that it removed Lumen. Make sure it’s powered on and try again.",
                bundle: .module)
        case .keyFailure(let reason):
            String(localized: "Key error: \(reason)", bundle: .module)
        case .certificateFailure(let reason):
            String(localized: "Certificate error: \(reason)", bundle: .module)
        case .unsupportedDataVersion:
            String(
                localized: "Lumen’s data was saved by a newer version of Lumen. Install the latest version.",
                bundle: .module)
        case .lightNotFound:
            String(localized: "The light is no longer in Lumen.", bundle: .module)
        }
    }
}
