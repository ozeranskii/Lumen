import LumenKit
import ServiceManagement
import SwiftUI

/// The Settings window, with checkboxes for on/off preferences as the Human Interface
/// Guidelines recommend.
struct SettingsView: View {
    @Environment(MatterStack.self) private var stack
    @Environment(SoftwareUpdater.self) private var updater
    @AppStorage(SettingsKey.showMenuBarExtra) private var showMenuBarExtra = SettingsDefault.showMenuBarExtra
    @AppStorage(SettingsKey.showInDock) private var showInDock = SettingsDefault.showInDock
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginItemError: String?
    @State private var isConfirmingReset = false

    var body: some View {
        @Bindable var stack = stack
        Form {
            Section("General") {
                Toggle("Open at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in updateLoginItem(enabled) }
                if let loginItemError {
                    Text(loginItemError)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Open Login Items Settings") {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
                // Lumen must stay reachable, so one of the two always stays on.
                Toggle("Show in Menu Bar", isOn: $showMenuBarExtra)
                    .disabled(!showInDock)
                Toggle("Show in Dock", isOn: $showInDock)
                    .disabled(!showMenuBarExtra)
                    .onChange(of: showInDock) { _, visible in
                        NSApp.setActivationPolicy(visible ? .regular : .accessory)
                        NSApp.activate()
                    }
            }
            .toggleStyle(.checkbox)

            if updater.isAvailable {
                SoftwareUpdateSettings()
            }

            Section {
                Picker("Transition", selection: $stack.transition) {
                    ForEach(TransitionPreset.allCases, id: \.self) { preset in
                        Text(preset.title).tag(preset.seconds)
                    }
                }
            } header: {
                Text("Lighting")
            } footer: {
                Text("How long brightness and color temperature changes take.")
            }

            Section {
                Toggle("Allow Unverified Devices", isOn: $stack.allowUnverifiedDevices)
                    .toggleStyle(.checkbox)
                LabeledContent("Fabric Keys") {
                    Text(stack.usesSecureEnclave ? "Secure Enclave" : "Keychain")
                }
                if let nodeID = stack.controllerNodeID {
                    LabeledContent("Controller Node ID") {
                        Text(MatterFormat.nodeID(nodeID))
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                    }
                }
            } header: {
                Text("Security")
            } footer: {
                Text(
                    "Lumen verifies device certificates against Matter manufacturer root certificates. Turn off verification only for your own or test devices."
                )
            }

            Section {
                Button("Reset Lumen…", role: .destructive) {
                    isConfirmingReset = true
                }
                // The sample lights have no fabric or keys, and reset never touches them.
                .disabled(stack.isDemo)
            } footer: {
                if stack.isDemo {
                    Text("Sample lights have no fabric or keys to reset.")
                } else {
                    Text("Deletes Lumen’s own Matter fabric and all keys. Lights stay in other apps.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: Layout.settingsWindowWidth)
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Reset Lumen?", isPresented: $isConfirmingReset) {
            Button("Reset", role: .destructive) {
                Task { await stack.resetEverything() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You will have to add all lights again. This can’t be undone.")
        }
    }

    private func updateLoginItem(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval {
            loginItemError = String(localized: "Allow Lumen in System Settings → General → Login Items.")
        }
    }
}

extension TransitionPreset {
    /// The name shown in Settings.
    var title: LocalizedStringResource {
        switch self {
        case .instant: "Instant"
        case .fast: "Fast"
        case .smooth: "Smooth"
        case .verySmooth: "Very Smooth"
        }
    }
}
