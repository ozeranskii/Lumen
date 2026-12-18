import AppIntents
import LumenKit

// Widgets and controls run their actions in this extension: only Lumen's processes hold
// the fabric's credentials, and the extension controls lights with its own identity on
// the fabric through `LightRemote`. What they show comes from the snapshots the app
// records, so they stay usable while the app isn't running.

// MARK: - Entities

/// A light, as widget and control configuration presents it.
struct LightEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Light"
    static let defaultQuery = LightQuery()

    /// The light's ``LightID`` in its string form.
    let id: String
    let name: String
    let room: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: room.map { "\($0)" })
    }

    var lightID: LightID? { LightID(id) }

    init(_ snapshot: LightSnapshot) {
        id = snapshot.id.description
        name = snapshot.name
        room = snapshot.room
    }
}

struct LightQuery: EntityQuery {
    func entities(for identifiers: [LightEntity.ID]) async throws -> [LightEntity] {
        let snapshots = LightSnapshotStore.current.snapshots
        return identifiers.compactMap { id in snapshots.first { $0.id.description == id }.map(LightEntity.init) }
    }

    func suggestedEntities() async throws -> [LightEntity] {
        LightSnapshotStore.current.snapshots.map(LightEntity.init)
    }

    func defaultResult() async -> LightEntity? {
        LightSnapshotStore.current.snapshots.first.map(LightEntity.init)
    }
}

// MARK: - Configuration

struct LightWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Light"
    static let description: IntentDescription? = IntentDescription("Shows a light and turns it on or off.")

    @Parameter(title: "Light") var light: LightEntity?
}

struct LightControlConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Light"
    static let description: IntentDescription? = IntentDescription("The light that the control turns on or off.")

    @Parameter(title: "Light") var light: LightEntity?
}

struct SceneControlConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Lighting Scene"
    static let description: IntentDescription? = IntentDescription("The scene that the control applies to all lights.")

    @Parameter(title: "Scene", default: .relax) var scene: SceneOption
}

// MARK: - Actions

struct ToggleLightIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Light"
    static let isDiscoverable = false

    @Parameter(title: "Light") var light: LightEntity

    init() {}

    init(light: LightEntity) {
        self.light = light
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let id = light.lightID else { throw LumenError.lightNotFound }
        try await LightRemote.toggle(id)
        return .result()
    }
}

struct SetLightPowerIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Turn Light On or Off"
    static let isDiscoverable = false

    @Parameter(title: "Light") var light: LightEntity?
    @Parameter(title: "On") var value: Bool

    init() {}

    init(light: LightEntity?) {
        self.light = light
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let id = light?.lightID else { throw LumenError.lightNotFound }
        try await LightRemote.send(.power(value), to: [id])
        return .result()
    }
}

struct ApplySceneToAllIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Lighting Scene"
    static let isDiscoverable = false

    @Parameter(title: "Scene") var scene: SceneOption

    init() {}

    init(scene: SceneOption) {
        self.scene = scene
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await LightRemote.apply(scene.scene, to: LightSnapshotStore.current.snapshots.map(\.id))
        return .result()
    }
}
