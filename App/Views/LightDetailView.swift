import LumenKit
import SwiftUI

/// The controls of one light, with its settings in an inspector beside them.
///
/// The page is a stage: the light glows with its color and brightness and lights the
/// page around it, and large capsule sliders adjust it. The settings inspector opens
/// from the toolbar or with View → Show Light Settings (⌃⌘I).
struct LightDetailView: View {
    @AppStorage(SettingsKey.showsLightInspector) private var showsSettings = SettingsDefault.showsLightInspector
    let light: LightAccessory

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.large) {
                LightHero(light: light)

                if light.reachability == .unreachable {
                    NoticeCard(
                        status: .caution,
                        title: Text("The light isn’t responding"),
                        message: Text(
                            "Check that it has power and isn’t switched off at the wall, and that your Thread border router is on and on the same network as this Mac."
                        ))
                }
                if let error = light.lastError {
                    NoticeCard(status: .caution, title: Text(error), message: nil) {
                        Button("Dismiss") { light.clearError() }
                            .buttonStyle(PillButtonStyle())
                    }
                }

                if !light.capabilities.isEmpty {
                    VStack(spacing: Spacing.large) {
                        LightAdjustments(light: light)
                    }
                    .card()
                    .disabled(!light.isReachable)

                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Eyebrow("Scenes")
                        SceneGrid(capabilities: light.capabilities) { scene in await light.apply(scene) }
                            .accessibilityLabel(Text("Scenes"))
                    }
                    .disabled(!light.isReachable)
                }
            }
            .padding(.horizontal, Layout.pageMargin)
            .padding(.bottom, Layout.pageMargin)
            .frame(maxWidth: Layout.pageMaximumWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background {
            StageLighting(sources: [light].stageSources, height: 0.12)
                .backgroundExtensionEffect()
        }
        .navigationTitle(light.name)
        .inspector(isPresented: $showsSettings) {
            LightSettingsPanel(light: light)
                .inspectorColumnWidth(Layout.settingsPanelWidth)
        }
        .toolbar {
            ToolbarSpacer(.flexible)
            ToolbarItemGroup {
                if light.supportsIdentify {
                    Button("Identify Light", systemImage: "scope") {
                        Task { await light.identify() }
                    }
                    .disabled(!light.isReachable || light.isIdentifying)
                    .help("Make the light blink so you can find it")
                }
                Toggle("Light Settings", systemImage: "sidebar.trailing", isOn: $showsSettings)
                    .help("Show or hide the light’s settings and details")
                    // Escape closes the open inspector wherever focus is; a key equivalent,
                    // unlike `onExitCommand`, doesn't need a focused view inside it.
                    .keyboardShortcut(showsSettings ? .cancelAction : nil)
            }
        }
    }
}

// MARK: - Hero

/// The light, glowing with its color and brightness, with its room, name and state;
/// clicking the light turns it on or off.
private struct LightHero: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let light: LightAccessory

    var body: some View {
        VStack(spacing: Spacing.xSmall) {
            Toggle(isOn: Binding(get: { light.isOn }, set: { on in Task { await light.setPower(on) } })) {
                Text("Power, \(light.name)")
            }
            .toggleStyle(
                LightPowerToggleStyle { isOn in
                    LightGlow(
                        symbol: light.symbolName, kind: light.kind, glow: light.glowColor, brightness: light.brightness,
                        isOn: isOn,
                        isPulsing: light.isIdentifying, diameter: Layout.heroOrb)
                }
            )
            .disabled(!light.isReachable)
            .padding(.bottom, -Spacing.large)

            if let room = light.room {
                Eyebrow(verbatim: room)
            }
            Text(light.name)
                .font(TypeScale.display)
                .foregroundStyle(.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(light.isIdentifying ? String(localized: "Identifying…") : light.statusText)
                .font(TypeScale.readout)
                .foregroundStyle(.textSecondary)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
        .animation(Motion.change(reduceMotion: reduceMotion), value: light.statusText)
    }
}

// MARK: - Notices

/// A card that reports a problem, with an optional action.
struct NoticeCard<Actions: View>: View {
    let status: StatusDot.Status
    let title: Text
    let message: Text?
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                StatusDot(status: status)
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    title
                        .font(TypeScale.bodyEmphasized)
                        .foregroundStyle(.textPrimary)
                    if let message {
                        message
                            .font(TypeScale.callout)
                            .foregroundStyle(.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            actions
        }
        .card(padding: Spacing.medium)
    }
}

extension NoticeCard where Actions == EmptyView {
    init(status: StatusDot.Status, title: Text, message: Text?) {
        self.init(status: status, title: title, message: message) { EmptyView() }
    }
}
