import LumenKit
import SwiftUI

/// The first-run view, which explains the two ways to add a light and whether the
/// network has the Thread border router that Lumen needs, and offers the sample lights to
/// people without Matter lights.
struct FirstRunView: View {
    @Environment(MatterStack.self) private var stack
    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.xLarge) {
                LightGlow(
                    symbol: "lightbulb.fill", glow: .glowWarm, brightness: 0.3, isOn: true, diameter: Layout.welcomeOrb
                )
                .accessibilityHidden(true)

                VStack(spacing: Spacing.xSmall) {
                    Eyebrow("Welcome to Lumen")
                    Text("Add Your First Light")
                        .font(TypeScale.display)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Lumen controls Matter lights over Thread, directly from this Mac.")
                        .font(TypeScale.body)
                        .foregroundStyle(.textSecondary)
                }
                .multilineTextAlignment(.center)

                HStack(alignment: .top, spacing: Spacing.small) {
                    AddLightChoice(
                        symbol: "lightbulb.max",
                        title: "New or Reset Light",
                        detail: "A new or reset light. You’ll scan or enter the code from the light or its box.",
                        button: "Add Light…",
                        isProminent: true,
                        action: { appState.addLight(using: stack) }
                    )
                    .disabled(appState.isRunningSystemSetup)
                    AddLightChoice(
                        symbol: "link",
                        title: "Light in Another App",
                        detail:
                            "A light already set up in another app. That app gives you a pairing code, and the light keeps working there.",
                        button: "Add Light from Another App…",
                        isProminent: false,
                        action: { appState.isEnteringSetupCode = true }
                    )
                }

                VStack(alignment: .leading, spacing: Spacing.small) {
                    Eyebrow("Thread Network")
                    ThreadNetworkStatus()
                }
                .card(padding: Spacing.large)

                SampleLightsCard()
            }
            .frame(maxWidth: Layout.readableWidth)
            .padding(.horizontal, Layout.pageMargin)
            .padding(.top, Spacing.large)
            .padding(.bottom, Spacing.xLarge)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background {
            StageLighting(sources: [.init(color: .glowWarm, intensity: 0.25)], height: 0.05)
                .backgroundExtensionEffect()
        }
    }
}

/// A way to add a light: what it's for and the button that starts it.
private struct AddLightChoice: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let button: LocalizedStringKey
    let isProminent: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Image(systemName: symbol)
                .font(TypeScale.glyph)
                .foregroundStyle(isProminent ? Color.accent : .textSecondary)
                .accessibilityHidden(true)
            Text(title)
                .font(TypeScale.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(button, action: action)
                .buttonStyle(PillButtonStyle(kind: isProminent ? .primary : .secondary, isFullWidth: true))
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .card(padding: Spacing.large)
    }
}

/// What the window shows while the Matter controller starts.
struct StartingView: View {
    var body: some View {
        VStack(spacing: Spacing.medium) {
            LightOrb(symbol: "lightbulb", glow: .glowWarm, isOn: false, diameter: Layout.stateOrb)
            HStack(spacing: Spacing.xSmall) {
                ProgressView()
                    .controlSize(.small)
                Text("Starting Matter controller…")
                    .font(TypeScale.body)
                    .foregroundStyle(.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.canvas)
    }
}

/// What the window shows when the Matter controller can't start.
struct ControllerFailedView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: Spacing.large) {
            LightOrb(symbol: "lightbulb.slash", glow: .danger, isOn: false, diameter: Layout.stateOrb)
            VStack(spacing: Spacing.xSmall) {
                Text("Controller Failed to Start")
                    .font(TypeScale.title)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(TypeScale.body)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: Layout.messageWidth)
            Button("Try Again", action: retry)
                .buttonStyle(PillButtonStyle(kind: .primary))
                .controlSize(.large)
        }
        .padding(Layout.pageMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { StageLighting(sources: [.init(color: .danger, intensity: 0.1)], height: 0.05) }
    }
}
