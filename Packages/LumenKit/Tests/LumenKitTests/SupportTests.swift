import Foundation
import Testing

@testable import LumenKit

/// Returns a resource's text in English and in Russian.
private func texts(of resource: LocalizedStringResource) -> (english: String, russian: String) {
    var english = resource
    english.locale = Locale(identifier: "en")
    var russian = resource
    russian.locale = Locale(identifier: "ru")
    return (String(localized: english), String(localized: russian))
}

/// Everything LumenKit shows comes in English and Russian; the String Catalog has both.
@Suite("Localization")
struct LocalizationTests {
    private static let errors: [LumenError] = [
        .controllerNotRunning, .invalidSetupCode, .commissioningInProgress, .commissioningTimedOut,
        .attestationFailed, .fabricMissing, .removalNotConfirmed, .keyFailure("errSecItemNotFound"),
        .certificateFailure("The CSR is invalid"), .unsupportedDataVersion, .lightNotFound,
    ]

    @Test("Each error explains itself in English and in Russian", arguments: errors)
    func explainsErrors(error: LumenError) {
        let (english, russian) = texts(of: error.message)
        #expect(!english.isEmpty)
        #expect(russian != english, "Not translated: \(english)")
        #expect(error.errorDescription == String(localized: error.message))
    }

    @Test(
        "An error's reason is part of its description",
        arguments: [LumenError.keyFailure("errSecItemNotFound"), .certificateFailure("errSecItemNotFound")])
    func keepsTheReason(error: LumenError) {
        #expect(error.localizedDescription.contains("errSecItemNotFound"))
        #expect(texts(of: error.message).russian.contains("errSecItemNotFound"))
    }

    @Test("Each device type has its specification name, translated", arguments: LightDeviceType.allCases)
    func namesDeviceTypes(type: LightDeviceType) {
        let (english, russian) = texts(of: type.name)
        #expect(type.localizedName == String(localized: type.name))
        #expect(russian != english, "Not translated: \(english)")
    }

    @Test("Each power-on behavior has a title, translated", arguments: StartUpBehavior.allCases)
    func titlesStartUpBehaviors(behavior: StartUpBehavior) {
        let (english, russian) = texts(of: behavior.title)
        #expect(behavior.id == behavior)
        #expect(russian != english, "Not translated: \(english)")
    }

    @Test("Each scene has a title, translated", arguments: LightScene.all)
    func titlesScenes(scene: LightScene) {
        let (english, russian) = texts(of: scene.title)
        #expect(scene.id == scene.preset)
        #expect(russian != english, "Not translated: \(english)")
    }

    @Test("Every name is different")
    func namesDiffer() {
        #expect(Set(LightDeviceType.allCases.map(\.localizedName)).count == LightDeviceType.allCases.count)
        #expect(
            Set(StartUpBehavior.allCases.map { String(localized: $0.title) }).count == StartUpBehavior.allCases.count)
        #expect(Set(LightScene.all.map { String(localized: $0.title) }).count == LightScene.all.count)
    }
}

@Suite("Scenes are identified by their preset")
struct SceneIdentityTests {
    @Test func scenesAreEqualByPreset() {
        #expect(LightScene(.ocean) == LightScene(.ocean))
        #expect(LightScene(.ocean) != LightScene(.forest))
        #expect(Set(LightScene.all + LightScene.all).count == LightScene.all.count)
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
