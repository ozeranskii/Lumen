import Foundation
import Testing

@testable import LumenKit

/// LumenKit's String Catalog, read from the package's sources: older Swift Package
/// Manager versions copy it into the bundle uncompiled, so `swift test` can't look up its
/// translations everywhere.
private struct StringCatalog: Decodable {
    struct Entry: Decodable {
        var localizations: [String: Localization]?
    }

    struct Localization: Decodable {
        var stringUnit: StringUnit?
    }

    struct StringUnit: Decodable {
        var state: String
        var value: String
    }

    var sourceLanguage: String
    var strings: [String: Entry]

    /// Reads the catalog in LumenKit's sources.
    static func lumenKit() throws -> StringCatalog {
        let file = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/LumenKit/Resources/Localizable.xcstrings")
        return try JSONDecoder().decode(StringCatalog.self, from: Data(contentsOf: file))
    }

    /// The translation of a resource, if the catalog has one that's done.
    func translation(of resource: LocalizedStringResource, into language: String) -> String? {
        guard let unit = strings[resource.key]?.localizations?[language]?.stringUnit, unit.state == "translated"
        else { return nil }
        return unit.value
    }
}

/// Everything LumenKit shows comes in English and Russian: the String Catalog has each
/// text's Russian translation.
@Suite("Localization")
struct LocalizationTests {
    private let catalog: StringCatalog

    init() throws {
        catalog = try StringCatalog.lumenKit()
    }

    private func expectTranslated(
        _ resource: LocalizedStringResource, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(!String(localized: resource).isEmpty, sourceLocation: sourceLocation)
        #expect(
            catalog.translation(of: resource, into: "ru") != nil, "Not translated: \(resource.key)",
            sourceLocation: sourceLocation)
    }

    private static let errors: [LumenError] = [
        .controllerNotRunning, .invalidSetupCode, .commissioningInProgress, .commissioningTimedOut,
        .attestationFailed, .fabricMissing, .removalNotConfirmed, .keyFailure("errSecItemNotFound"),
        .certificateFailure("The CSR is invalid"), .unsupportedDataVersion, .lightNotFound,
        .sampleLightsOnly,
    ]

    @Test("The catalog's source language is English")
    func isInEnglish() {
        #expect(catalog.sourceLanguage == "en")
    }

    @Test("Each error explains itself in English and in Russian", arguments: errors)
    func explainsErrors(error: LumenError) {
        expectTranslated(error.message)
        #expect(error.errorDescription == String(localized: error.message))
    }

    @Test(
        "An error's reason is part of its description",
        arguments: [LumenError.keyFailure("errSecItemNotFound"), .certificateFailure("errSecItemNotFound")])
    func keepsTheReason(error: LumenError) throws {
        #expect(error.localizedDescription.contains("errSecItemNotFound"))
        // The Russian text has a place for the reason, as the English one does.
        let russian = try #require(catalog.translation(of: error.message, into: "ru"))
        #expect(russian.contains("%@"))
    }

    @Test("Each device type has its specification name, translated", arguments: LightDeviceType.allCases)
    func namesDeviceTypes(type: LightDeviceType) {
        expectTranslated(type.name)
        #expect(type.localizedName == String(localized: type.name))
    }

    @Test("Each power-on behavior has a title, translated", arguments: StartUpBehavior.allCases)
    func titlesStartUpBehaviors(behavior: StartUpBehavior) {
        expectTranslated(behavior.title)
        #expect(behavior.id == behavior)
    }

    @Test("Each scene has a title, translated", arguments: LightScene.all)
    func titlesScenes(scene: LightScene) {
        expectTranslated(scene.title)
        #expect(scene.id == scene.preset)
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
