import AppIntents
import LumenKit

// Compiled into the app and the widget extension, so Shortcuts, widgets and controls
// offer the same scenes.

/// A lighting scene, as App Intents present it.
enum SceneOption: String, AppEnum {
    case relax, read, focus, daylight, night
    case sunset, ocean, forest

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Scene"
    // App Intents metadata needs literal display representations, so they mirror LightScene.
    static let caseDisplayRepresentations: [SceneOption: DisplayRepresentation] = [
        .relax: DisplayRepresentation(title: "Relax", image: .init(systemName: "sofa")),
        .read: DisplayRepresentation(title: "Reading", image: .init(systemName: "book")),
        .focus: DisplayRepresentation(title: "Focus", image: .init(systemName: "laptopcomputer")),
        .daylight: DisplayRepresentation(title: "Daylight", image: .init(systemName: "sun.max")),
        .night: DisplayRepresentation(title: "Night Light", image: .init(systemName: "moon.stars")),
        .sunset: DisplayRepresentation(title: "Sunset", image: .init(systemName: "sun.horizon")),
        .ocean: DisplayRepresentation(title: "Ocean", image: .init(systemName: "water.waves")),
        .forest: DisplayRepresentation(title: "Forest", image: .init(systemName: "leaf")),
    ]

    var scene: LightScene { LightScene(preset) }

    var preset: LightScene.Preset {
        switch self {
        case .relax: .relax
        case .read: .read
        case .focus: .focus
        case .daylight: .daylight
        case .night: .night
        case .sunset: .sunset
        case .ocean: .ocean
        case .forest: .forest
        }
    }

    init(_ preset: LightScene.Preset) {
        switch preset {
        case .relax: self = .relax
        case .read: self = .read
        case .focus: self = .focus
        case .daylight: self = .daylight
        case .night: self = .night
        case .sunset: self = .sunset
        case .ocean: self = .ocean
        case .forest: self = .forest
        }
    }
}
