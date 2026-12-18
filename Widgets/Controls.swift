import AppIntents
import LumenKit
import SwiftUI
import WidgetKit

/// A Control Center and menu bar toggle for one light.
struct LightPowerControl: ControlWidget {
    static let kind = "LightPower"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: Self.kind, provider: Provider()) { value in
            ControlWidgetToggle(isOn: value.isOn, action: SetLightPowerIntent(light: value.entity)) {
                Label(value.name, systemImage: value.symbolName)
            } valueLabel: { isOn in
                Text(isOn ? "On" : "Off")
            }
        }
        .displayName("Light")
        .description("Turns a light on or off.")
        .promptsForUserConfiguration()
    }

    struct Value {
        let entity: LightEntity?
        let name: String
        let isOn: Bool
        let symbolName: String
    }

    struct Provider: AppIntentControlValueProvider {
        func previewValue(configuration: LightControlConfiguration) -> Value {
            Value(
                entity: configuration.light, name: configuration.light?.name ?? String(localized: "Light"),
                isOn: false, symbolName: "lightbulb")
        }

        func currentValue(configuration: LightControlConfiguration) async throws -> Value {
            guard let entity = configuration.light, let id = entity.lightID,
                let light = LightSnapshotStore.current.snapshot(for: id)
            else { return previewValue(configuration: configuration) }
            return Value(entity: entity, name: light.name, isOn: light.isOn, symbolName: light.symbolName)
        }
    }
}

/// A Control Center and menu bar button that applies a scene to every light.
struct SceneControl: ControlWidget {
    static let kind = "Scene"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: Self.kind, intent: SceneControlConfiguration.self) { configuration in
            ControlWidgetButton(action: ApplySceneToAllIntent(scene: configuration.scene)) {
                Label(configuration.scene.scene.title, systemImage: configuration.scene.scene.symbol)
            }
        }
        .displayName("Lighting Scene")
        .description("Applies a lighting scene to all lights.")
    }
}

@main
struct LumenWidgets: WidgetBundle {
    var body: some Widget {
        LightWidget()
        ScenesWidget()
        LightPowerControl()
        SceneControl()
    }
}
