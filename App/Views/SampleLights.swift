import LumenKit
import SwiftUI

// Lumen's sample lights, for trying Lumen without Matter lights: where to start them, and
// a constant sign that they're showing, with the way back to the person's own lights.
// Switching relaunches Lumen; see `DemoMode`.

/// A card that offers the sample lights or, while they show, explains them and leads
/// back to the person's own lights.
struct SampleLightsCard: View {
    @Environment(MatterStack.self) private var stack

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
                Image(systemName: "sparkles")
                    .foregroundStyle(stack.isDemo ? Color.accent : .textSecondary)
                    .accessibilityHidden(true)
                title
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            .font(TypeScale.headline)
            detail
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            SampleLightsButton()
        }
        .card(padding: Spacing.large)
    }

    private var title: Text {
        stack.isDemo ? Text("Showing Sample Lights") : Text("No Matter Lights Yet?")
    }

    private var detail: Text {
        stack.isDemo
            ? Text("These lights are simulated. Exit Sample Lights to add and control your own.")
            : Text("Explore Lumen with simulated lights. They never reach your network or your own lights.")
    }
}

/// Explore with Sample Lights, or Exit Sample Lights while they show; either relaunches
/// Lumen.
struct SampleLightsButton: View {
    @Environment(MatterStack.self) private var stack

    var body: some View {
        if stack.isDemo {
            Button("Exit Sample Lights") { DemoMode.relaunch(showingSampleLights: false, from: stack) }
                .buttonStyle(PillButtonStyle())
                .help("Relaunch Lumen with your own lights")
        } else {
            Button("Explore with Sample Lights") { DemoMode.relaunch(showingSampleLights: true, from: stack) }
                .buttonStyle(PillButtonStyle())
                .help("Relaunch Lumen with simulated lights")
        }
    }
}

/// The sidebar's sign that the sample lights are showing, in place of the Matter
/// controller's status, with the way back to the person's own lights.
struct SampleLightsStatus: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(spacing: Spacing.xSmall) {
                Image(systemName: "sparkles")
                    .font(TypeScale.label)
                    .foregroundStyle(Color.accent)
                    .accessibilityHidden(true)
                Eyebrow("Sample Lights")
            }
            Text("These lights are simulated.")
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            SampleLightsButton()
        }
    }
}
