import AppIntents
import LumenKit
import SwiftUI
import WidgetKit

struct LightEntry: TimelineEntry {
    let date: Date
    /// The configured light, or `nil` if it's no longer in Lumen.
    let light: LightSnapshot?
}

/// Provides the configured light's last recorded state.
///
/// The app reloads the timeline whenever a light changes, so a single entry is enough.
struct LightProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LightEntry {
        LightEntry(date: .now, light: .placeholder)
    }

    func snapshot(for configuration: LightWidgetConfiguration, in context: Context) async -> LightEntry {
        entry(for: configuration) ?? placeholder(in: context)
    }

    func timeline(for configuration: LightWidgetConfiguration, in context: Context) async -> Timeline<LightEntry> {
        Timeline(
            entries: [entry(for: configuration) ?? LightEntry(date: .now, light: nil)], policy: .untilLightsChange)
    }

    private func entry(for configuration: LightWidgetConfiguration) -> LightEntry? {
        let store = LightSnapshotStore.current
        let light = configuration.light?.lightID.flatMap(store.snapshot(for:)) ?? store.snapshots.first
        return light.map { LightEntry(date: .now, light: $0) }
    }
}

extension TimelineReloadPolicy {
    /// No reload: the app reloads the timelines whenever a light changes.
    ///
    /// In a Debug build's widget demo, a reload once the demo expires, so the person's
    /// lights come back even if the demo never ended properly.
    static var untilLightsChange: TimelineReloadPolicy {
        #if DEBUG
            if let expiry = DemoWidgets().expiry() { return .after(expiry) }
        #endif
        return .never
    }
}

/// A light with its state, which turns on or off with a click.
struct LightWidget: Widget {
    static let kind = "Light"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: LightWidgetConfiguration.self, provider: LightProvider()) {
            LightWidgetView(entry: $0)
        }
        .configurationDisplayName("Light")
        .description("Shows a light and turns it on or off.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LightWidgetView: View {
    let entry: LightEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let light = entry.light {
                content(light)
            } else {
                ContentUnavailableView("No Light", systemImage: "lightbulb.slash")
            }
        }
        .containerBackground(Color.canvas, for: .widget)
    }

    @ViewBuilder
    private func content(_ light: LightSnapshot) -> some View {
        let toggle = ToggleLightIntent(light: LightEntity(light))
        switch family {
        case .systemMedium:
            HStack(spacing: WidgetMetrics.spacing) {
                Button(intent: toggle) { LightOrb(light: light, diameter: WidgetMetrics.largeOrb) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(light.isOn ? "Turn Off" : "Turn On")
                details(light)
            }
        default:
            VStack(alignment: .leading, spacing: WidgetMetrics.spacing) {
                Button(intent: toggle) { LightOrb(light: light, diameter: WidgetMetrics.smallOrb) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(light.isOn ? "Turn Off" : "Turn On")
                Spacer(minLength: 0)
                details(light)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func details(_ light: LightSnapshot) -> some View {
        VStack(alignment: .leading, spacing: WidgetMetrics.textSpacing) {
            if let room = light.room {
                Text(room.uppercased())
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
            }
            Text(light.name)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
            Text(light.statusText)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color.textSecondary)
            if light.capabilities.contains(.brightness) {
                BrightnessBar(light: light)
                    .padding(.top, WidgetMetrics.textSpacing)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum WidgetMetrics {
    static let spacing: CGFloat = 12
    static let textSpacing: CGFloat = 4
    static let smallOrb: CGFloat = 44
    static let largeOrb: CGFloat = 64
}

extension LightSnapshot {
    /// A light shown while the widget gallery loads.
    static var placeholder: LightSnapshot {
        LightSnapshot(
            id: LightID(nodeID: 1, endpoint: 1), name: String(localized: "Light"), capabilities: [.brightness],
            isOn: true, level: 180)
    }
}
