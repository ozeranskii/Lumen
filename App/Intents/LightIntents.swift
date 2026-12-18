import AppIntents
import LumenKit

// Intents run in the app process and reach the running Matter controller through
// `AppDependencyManager`, which `AppDelegate` sets up at launch.

// MARK: - Entities

/// A light, as Shortcuts, Spotlight and Siri see it.
struct LightEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Light"
    static let defaultQuery = LightQuery()

    /// The light's ``LightID`` in its string form.
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    @MainActor
    init(_ light: LightAccessory) {
        id = light.id.description
        name = light.name
    }
}

struct LightQuery: EntityQuery {
    @Dependency private var stack: MatterStack

    @MainActor
    func entities(for identifiers: [LightEntity.ID]) async throws -> [LightEntity] {
        identifiers.compactMap(stack.light(forEntityID:)).map(LightEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [LightEntity] {
        stack.lights.map(LightEntity.init)
    }
}

/// A room in Lumen, as Shortcuts, Spotlight and Siri see it.
struct RoomEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Room"
    static let defaultQuery = RoomQuery()

    /// The room's name, which is unique.
    let id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)")
    }
}

struct RoomQuery: EntityQuery {
    @Dependency private var stack: MatterStack

    @MainActor
    func entities(for identifiers: [RoomEntity.ID]) async throws -> [RoomEntity] {
        identifiers.filter(stack.rooms.contains).map(RoomEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [RoomEntity] {
        stack.rooms.map(RoomEntity.init)
    }
}

enum ColorOption: String, AppEnum {
    case red, orange, yellow, green, cyan, blue, purple, pink

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Color"
    static let caseDisplayRepresentations: [ColorOption: DisplayRepresentation] = [
        .red: "Red",
        .orange: "Orange",
        .yellow: "Yellow",
        .green: "Green",
        .cyan: "Cyan",
        .blue: "Blue",
        .purple: "Purple",
        .pink: "Pink",
    ]

    var color: LightColor {
        let hue: Double =
            switch self {
            case .red: 0
            case .orange: 0.08
            case .yellow: 0.15
            case .green: 0.33
            case .cyan: 0.5
            case .blue: 0.64
            case .purple: 0.77
            case .pink: 0.9
            }
        return LightColor(hue: hue, saturation: 1)
    }
}

enum LightIntentError: Error, CustomLocalizedStringResourceConvertible {
    case lightNotFound
    case roomNotFound
    case controllerNotReady
    case brightnessNotSupported
    case colorTemperatureNotSupported
    case colorNotSupported

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .lightNotFound: "The light is no longer in Lumen."
        case .roomNotFound: "The room no longer has lights in Lumen."
        case .brightnessNotSupported: "The light can’t dim."
        case .colorTemperatureNotSupported: "The light has no adjustable white."
        case .colorNotSupported: "The light can’t show colors."
        case .controllerNotReady: "Lumen’s Matter controller isn’t running. Open Lumen to see why."
        }
    }
}

extension MatterStack {
    /// Returns the light an entity refers to.
    ///
    /// - Throws: ``LightIntentError/controllerNotReady`` or ``LightIntentError/lightNotFound``.
    @MainActor
    func accessory(for entity: LightEntity) throws -> LightAccessory {
        guard status == .ready else { throw LightIntentError.controllerNotReady }
        guard let light = light(forEntityID: entity.id) else { throw LightIntentError.lightNotFound }
        return light
    }

    /// Returns the light an entity identifier refers to.
    @MainActor
    func light(forEntityID id: String) -> LightAccessory? {
        LightID(id).flatMap(light(withID:))
    }

    /// Returns the name of the room an entity refers to.
    ///
    /// - Throws: ``LightIntentError/controllerNotReady`` or ``LightIntentError/roomNotFound``
    ///   if the room no longer has lights.
    @MainActor
    func roomName(for entity: RoomEntity) throws -> String {
        guard status == .ready else { throw LightIntentError.controllerNotReady }
        guard rooms.contains(entity.id) else { throw LightIntentError.roomNotFound }
        return entity.id
    }
}

// MARK: - Intents

struct SetLightPowerIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Light On or Off"
    static let description: IntentDescription? = IntentDescription("Turns a Matter light on or off.")

    @Parameter(title: "Light") var light: LightEntity
    @Parameter(title: "On") var isOn: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Turn \(\.$light) \(\.$isOn)")
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        try await stack.accessory(for: light).setPower(isOn)
        return .result()
    }
}

struct ToggleLightIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Light"
    static let description: IntentDescription? = IntentDescription("Turns a light on if it’s off, or off if it’s on.")

    @Parameter(title: "Light") var light: LightEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Toggle \(\.$light)")
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        try await stack.accessory(for: light).toggle()
        return .result()
    }
}

struct SetBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Brightness"
    static let description: IntentDescription? = IntentDescription("Sets a light’s brightness and turns it on.")

    @Parameter(title: "Light") var light: LightEntity
    @Parameter(title: "Brightness", inclusiveRange: (1, 100)) var percent: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$light) brightness to \(\.$percent)%")
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        let accessory = try stack.accessory(for: light)
        guard accessory.capabilities.contains(.brightness) else { throw LightIntentError.brightnessNotSupported }
        await accessory.setBrightness(Double(percent) / 100)
        return .result()
    }
}

struct SetColorTemperatureIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Color Temperature"
    static let description: IntentDescription? = IntentDescription(
        "Sets a light’s white color temperature in kelvin, from warm 2000 K to cool 6500 K; the light uses the nearest value it supports."
    )

    @Parameter(title: "Light") var light: LightEntity
    @Parameter(title: "Temperature", inclusiveRange: (2000, 6500)) var kelvin: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$light) to \(\.$kelvin) K")
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        let accessory = try stack.accessory(for: light)
        guard accessory.capabilities.contains(.colorTemperature) else {
            throw LightIntentError.colorTemperatureNotSupported
        }
        let range = accessory.kelvinRange
        await accessory.setKelvin(min(max(Double(kelvin), range.lowerBound), range.upperBound))
        return .result()
    }
}

struct SetColorIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Color"
    static let description: IntentDescription? = IntentDescription("Sets a color light’s color.")

    @Parameter(title: "Light") var light: LightEntity
    @Parameter(title: "Color") var color: ColorOption

    static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$light) to \(\.$color)")
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        let accessory = try stack.accessory(for: light)
        guard accessory.capabilities.supportsColor else { throw LightIntentError.colorNotSupported }
        await accessory.setColor(color.color)
        return .result()
    }
}

struct ApplySceneIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Lighting Scene"
    static let description: IntentDescription? = IntentDescription(
        "Sets a preset brightness and color temperature, or a color on color lights, on one light or on all lights.")

    @Parameter(title: "Scene") var scene: SceneOption
    @Parameter(title: "Light", description: "Leave empty to apply the scene to all lights.") var light: LightEntity?

    static var parameterSummary: some ParameterSummary {
        When(\.$light, .hasAnyValue) {
            Summary("Apply \(\.$scene) to \(\.$light)")
        } otherwise: {
            Summary("Apply \(\.$scene) to all lights") { \.$light }
        }
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        let preset = scene.scene
        if let light {
            try await stack.accessory(for: light).apply(preset)
        } else {
            guard stack.status == .ready else { throw LightIntentError.controllerNotReady }
            await stack.applyToAll(preset)
        }
        return .result()
    }
}

struct SetAllLightsPowerIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn All Lights On or Off"
    static let description: IntentDescription? = IntentDescription("Turns every light in Lumen on or off.")

    @Parameter(title: "On") var isOn: Bool

    init() {}

    init(isOn: Bool) {
        self.isOn = isOn
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Turn all lights \(\.$isOn)")
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        guard stack.status == .ready else { throw LightIntentError.controllerNotReady }
        await stack.setAll(on: isOn)
        return .result()
    }
}

struct SetRoomPowerIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Room On or Off"
    static let description: IntentDescription? = IntentDescription("Turns every light in a room on or off.")

    @Parameter(title: "Room") var room: RoomEntity
    @Parameter(title: "On") var isOn: Bool

    init() {}

    init(isOn: Bool) {
        self.isOn = isOn
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Turn \(\.$room) \(\.$isOn)")
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        await stack.setAll(on: isOn, room: try stack.roomName(for: room))
        return .result()
    }
}

struct ApplyRoomSceneIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Lighting Scene to Room"
    static let description: IntentDescription? = IntentDescription(
        "Sets a preset brightness and color temperature, or a color on color lights, on every light in a room.")

    @Parameter(title: "Scene") var scene: SceneOption
    @Parameter(title: "Room") var room: RoomEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Apply \(\.$scene) to \(\.$room)")
    }

    @Dependency private var stack: MatterStack

    @MainActor
    func perform() async throws -> some IntentResult {
        await stack.applyToAll(scene.scene, room: try stack.roomName(for: room))
        return .result()
    }
}

// MARK: - App Shortcuts

struct LumenShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetAllLightsPowerIntent(isOn: true),
            phrases: ["Turn on the lights with \(.applicationName)", "\(.applicationName) lights on"],
            shortTitle: "All Lights On",
            systemImageName: "lightbulb.2.fill"
        )
        AppShortcut(
            intent: SetAllLightsPowerIntent(isOn: false),
            phrases: ["Turn off the lights with \(.applicationName)", "\(.applicationName) lights off"],
            shortTitle: "All Lights Off",
            systemImageName: "lightbulb.2"
        )
        AppShortcut(
            intent: SetRoomPowerIntent(isOn: true),
            phrases: ["Turn on \(\.$room) with \(.applicationName)"],
            shortTitle: "Room On",
            systemImageName: "square.split.bottomrightquarter.fill"
        )
        AppShortcut(
            intent: SetRoomPowerIntent(isOn: false),
            phrases: ["Turn off \(\.$room) with \(.applicationName)"],
            shortTitle: "Room Off",
            systemImageName: "square.split.bottomrightquarter"
        )
        AppShortcut(
            intent: ToggleLightIntent(),
            phrases: ["Toggle \(\.$light) with \(.applicationName)"],
            shortTitle: "Toggle Light",
            systemImageName: "lightbulb"
        )
        AppShortcut(
            intent: ApplySceneIntent(),
            phrases: ["Set \(\.$scene) lighting with \(.applicationName)"],
            shortTitle: "Lighting Scene",
            systemImageName: "sparkles"
        )
    }
}
