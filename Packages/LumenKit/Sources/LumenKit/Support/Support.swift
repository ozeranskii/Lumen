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
    /// Lumen shows its sample lights, which can't be joined by real ones.
    case sampleLightsOnly

    public var errorDescription: String? { String(localized: message) }

    /// The description, to show in the person's language.
    var message: LocalizedStringResource {
        switch self {
        case .controllerNotRunning:
            .lumen("The Matter controller is not running.")
        case .invalidSetupCode:
            .lumen(
                "Code not recognized. Enter an 11- or 21-digit setup code or a QR code string starting with “MT:”.")
        case .commissioningInProgress:
            .lumen("Pairing is already in progress.")
        case .commissioningTimedOut:
            .lumen(
                "The light did not respond in time. Make sure pairing mode is on and the light is on the Thread network."
            )
        case .attestationFailed:
            .lumen("Could not verify the device’s authenticity (Matter attestation).")
        case .fabricMissing:
            .lumen(
                "Lumen’s Matter fabric hasn’t been created yet. Open Lumen and try again.")
        case .removalNotConfirmed:
            .lumen(
                "The light didn’t confirm that it removed Lumen. Make sure it’s powered on and try again.")
        case .keyFailure(let reason):
            .lumen("Key error: \(reason)")
        case .certificateFailure(let reason):
            .lumen("Certificate error: \(reason)")
        case .unsupportedDataVersion:
            .lumen(
                "Lumen’s data was saved by a newer version of Lumen. Install the latest version.")
        case .lightNotFound:
            .lumen("The light is no longer in Lumen.")
        case .sampleLightsOnly:
            .lumen("Lumen is showing sample lights. Exit Sample Lights to add your own lights.")
        }
    }
}
