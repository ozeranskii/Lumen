import Foundation
import Testing

@testable import LumenKit

@Suite("Errors")
struct LumenErrorTests {
    private static let errors: [LumenError] = [
        .controllerNotRunning, .invalidSetupCode, .commissioningInProgress, .commissioningTimedOut,
        .attestationFailed, .fabricMissing, .removalNotConfirmed, .keyFailure("errSecItemNotFound"),
        .certificateFailure("The CSR is invalid"), .unsupportedDataVersion, .lightNotFound,
    ]

    @Test("Each error explains itself in English and in Russian", arguments: errors)
    func explainsItself(error: LumenError) throws {
        var english = error.message
        english.locale = Locale(identifier: "en")
        var russian = error.message
        russian.locale = Locale(identifier: "ru")

        let description = String(localized: english)
        #expect(!description.isEmpty)
        #expect(String(localized: russian) != description, "Not translated: \(description)")
        #expect(error.errorDescription == String(localized: error.message))
    }

    @Test(
        "An error's reason is part of its description",
        arguments: [
            LumenError.keyFailure("errSecItemNotFound"), .certificateFailure("errSecItemNotFound"),
        ])
    func keepsTheReason(error: LumenError) {
        var russian = error.message
        russian.locale = Locale(identifier: "ru")
        #expect(error.localizedDescription.contains("errSecItemNotFound"))
        #expect(String(localized: russian).contains("errSecItemNotFound"))
    }
}

@Suite("App paths")
struct AppPathsTests {
    @Test("Each controller keeps its own cache", arguments: ControllerRole.allCases)
    func separatesCaches(role: ControllerRole) {
        let paths = AppPaths(root: URL(filePath: "/Lumen", directoryHint: .isDirectory))
        let cache = paths.controllerCache(for: role)
        #expect(cache.deletingLastPathComponent().path() == "/Lumen/")
        #expect(cache.lastPathComponent == "controller-cache-\(role.rawValue).plist")
    }

    @Test("Preparing creates the folder and can be repeated")
    func prepares() throws {
        let root = URL.temporaryDirectory.appending(path: "LumenKitTests-\(UUID())/Lumen", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        let paths = AppPaths(root: root)
        try paths.prepare()
        try paths.prepare()
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: root.path(), isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
    }

    @Test("Without an App Group, Lumen keeps its data in its own Application Support folder")
    func defaultsToApplicationSupport() {
        #expect(
            AppPaths.default.root.standardizedFileURL
                == URL.applicationSupportDirectory.appending(path: "Lumen", directoryHint: .isDirectory)
                .standardizedFileURL)
    }
}
