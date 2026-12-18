import AppIntents
import LumenKit
import SwiftUI
import WidgetKit

struct ScenesEntry: TimelineEntry {
    let date: Date
    /// The scenes that suit the lights in Lumen.
    let scenes: [LightScene]
}

/// Provides the scenes that the recorded lights can show: color scenes only when at least
/// one light shows color.
struct ScenesProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScenesEntry {
        ScenesEntry(date: .now, scenes: LightScene.all(for: [.brightness, .colorTemperature]))
    }

    func getSnapshot(in context: Context, completion: @escaping (ScenesEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScenesEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .untilLightsChange))
    }

    private func entry() -> ScenesEntry {
        let capabilities = LightSnapshotStore.current.snapshots.reduce(into: LightCapabilities()) {
            $0.formUnion($1.capabilities)
        }
        return ScenesEntry(date: .now, scenes: LightScene.all(for: capabilities))
    }
}

/// Buttons that apply a scene to every light.
struct ScenesWidget: Widget {
    static let kind = "Scenes"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ScenesProvider()) { ScenesWidgetView(entry: $0) }
            .configurationDisplayName("Scenes")
            .description("Applies a lighting scene to all lights.")
            .supportedFamilies([.systemMedium])
    }
}

struct ScenesWidgetView: View {
    let entry: ScenesEntry

    @Environment(\.widgetRenderingMode) private var renderingMode

    private let columns = Array(repeating: GridItem(.flexible(), spacing: WidgetMetrics.textSpacing * 2), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: WidgetMetrics.textSpacing * 2) {
            ForEach(entry.scenes) { scene in
                Button(intent: ApplySceneToAllIntent(scene: SceneOption(scene.preset))) {
                    VStack(spacing: WidgetMetrics.textSpacing) {
                        // Each scene's symbol in the color of its light, as in the app; tinted
                        // and clear widgets draw it in the accent group instead.
                        Image(systemName: scene.symbol)
                            .font(.title3)
                            .foregroundStyle(renderingMode == .fullColor ? scene.tint : Color.primary)
                            .shadow(
                                color: renderingMode == .fullColor ? scene.glow.opacity(0.6) : .clear,
                                radius: Halo.medium
                            )
                            .widgetAccentable()
                        // Two lines rather than a cut-off name, such as Дневной свет.
                        Text(scene.title)
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .containerBackground(Color.canvas, for: .widget)
    }
}
