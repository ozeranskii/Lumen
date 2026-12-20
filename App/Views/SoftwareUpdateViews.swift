import SwiftUI

/// The Lumen menu's update command: Check for Updates…, or the update that a scheduled
/// check found, which it then shows.
struct CheckForUpdatesButton: View {
    let updater: SoftwareUpdater

    var body: some View {
        Button(title) { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
    }

    private var title: LocalizedStringKey {
        if let version = updater.pendingVersion {
            "Update to Lumen \(version)…"
        } else {
            "Check for Updates…"
        }
    }
}

/// The Software Update section of Settings: whether Lumen checks for updates and installs
/// them by itself, and when it last checked.
struct SoftwareUpdateSettings: View {
    @Environment(SoftwareUpdater.self) private var updater

    var body: some View {
        @Bindable var updater = updater
        Section {
            Toggle("Check for Updates Automatically", isOn: $updater.checksAutomatically)
            Toggle("Download and Install Automatically", isOn: $updater.installsAutomatically)
                .disabled(!updater.checksAutomatically)
            LabeledContent {
                Button("Check Now") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            } label: {
                if let date = updater.lastCheckDate {
                    Text("Last checked \(date, format: .relative(presentation: .named))")
                } else {
                    Text("Not checked yet")
                }
            }
        } header: {
            Text("Software Update")
        } footer: {
            Text(
                "Updates come from Lumen’s releases on GitHub and are signed by its developer. Automatic updates install when Lumen quits."
            )
        }
        .toggleStyle(.checkbox)
    }
}

/// A reminder in the menu bar panel of an update that a scheduled check found while Lumen
/// was in the background.
struct PendingUpdateBanner: View {
    let updater: SoftwareUpdater
    let version: String

    var body: some View {
        Button {
            updater.checkForUpdates()
        } label: {
            Label("Lumen \(version) Is Available", systemImage: "arrow.down.circle")
        }
        .buttonStyle(PillButtonStyle(kind: .primary, isFullWidth: true))
        .help("Show the update")
    }
}
