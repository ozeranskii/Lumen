import LumenKit
import SwiftUI

/// The light's inspector, with its name, room, power-on behavior and device details,
/// each on its own card.
struct LightSettingsPanel: View {
    @Environment(AppState.self) private var appState
    @Environment(MatterStack.self) private var stack
    let light: LightAccessory

    @State private var name = ""
    @State private var showsDiagnostics = DemoMode.opensDiagnostics
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    nameCard
                    roomCard
                    if light.supportsStartUpBehavior {
                        behaviorCard
                    }
                    if light.supportsFirmwareUpdates {
                        FirmwareCard(light: light)
                    }
                    aboutCard
                    Button("Remove from Lumen…", role: .destructive) {
                        appState.lightPendingRemoval = light
                    }
                    .buttonStyle(PillButtonStyle(kind: .destructive, isFullWidth: true))
                    .padding(.top, Spacing.xSmall)
                }
                .padding(.horizontal, Spacing.medium)
                .padding(.bottom, Spacing.large)
            }
            .scrollIndicators(.never)
        }
        .frame(maxHeight: .infinity)
        .onAppear { name = storedName }
        .onChange(of: nameFocused) { _, focused in if !focused { commitName() } }
        .sheet(isPresented: $showsDiagnostics) { DiagnosticsView(light: light) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Light Settings")
    }

    private var header: some View {
        Text("Light Settings")
            .font(TypeScale.headline)
            .foregroundStyle(.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.small)
    }

    // MARK: Cards

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow("Name")
            TextField("Name", text: $name, prompt: Text(light.defaultName))
                .fieldWell()
                .accessibilityLabel(Text("Name"))
                .focused($nameFocused)
                .onSubmit(commitName)
            Group {
                if light.sharesNode {
                    Text(
                        "The name is kept in Lumen: Matter stores one name per device, and this light shares its device."
                    )
                } else {
                    Text("The name is saved on the light, so other apps show it too.")
                }
            }
            .font(TypeScale.callout)
            .foregroundStyle(.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: Spacing.medium)
    }

    private var roomCard: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow("Room")
            RoomMenu(light: light, showsRoomOnly: true)
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Room")
        }
        .card(padding: Spacing.medium)
    }

    private var behaviorCard: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow("After Power Loss")
            HStack {
                Menu {
                    Picker(
                        "After Power Loss",
                        selection: Binding(
                            get: { light.startUpBehavior },
                            set: { light.setStartUpBehavior($0) }
                        )
                    ) {
                        ForEach(StartUpBehavior.allCases) { behavior in
                            Text(behavior.title).tag(behavior)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    MenuPill { Text(light.startUpBehavior.title) }
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("After Power Loss")
                .accessibilityValue(Text(light.startUpBehavior.title))
                Spacer()
            }
            Text("What the light does when power returns, for example after being switched off at the wall.")
                .font(TypeScale.callout)
                .foregroundStyle(.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: Spacing.medium)
        .disabled(!light.isReachable)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow("About")
            DetailList {
                if light.sharesNode && !light.isBridged {
                    DetailRow(title: "Device", value: light.deviceName)
                }
                if let deviceType = light.deviceType {
                    DetailRow(title: "Type", value: deviceType.localizedName)
                }
                if light.isBridged {
                    DetailRow(title: "Bridge", value: light.deviceName)
                }
                DetailRow(title: "Manufacturer", value: light.info.vendor ?? "—")
                DetailRow(title: "Model", value: light.info.product ?? "—")
                DetailRow(title: "Firmware", value: light.info.firmware ?? "—", isMonospaced: true)
                DetailRow(title: "Serial Number", value: light.info.serial ?? "—", isMonospaced: true)
                DetailRow(
                    title: "Node ID", value: MatterFormat.nodeID(light.nodeID), isMonospaced: true)
                DetailRow(
                    title: "Endpoint", value: light.endpoint.formatted(), isMonospaced: true)
            }
            Button("Diagnostics…") { showsDiagnostics = true }
                .buttonStyle(PillButtonStyle(isFullWidth: true))
                .help("Shows everything the device reports, such as its Thread signal and uptime.")
        }
        .card(padding: Spacing.medium)
    }

    // MARK: Name

    /// The name the light has now: the light's `NodeLabel`, or the name Lumen keeps for
    /// a light that shares its device.
    private var storedName: String {
        (light.sharesNode ? light.customName : light.nodeLabel) ?? ""
    }

    private func commitName() {
        guard name != storedName else { return }
        stack.rename(light, to: name)
    }
}

/// A row of device details: a title and a value that can be selected and copied.
struct DetailRow: View {
    let title: LocalizedStringKey
    let value: String
    var isMonospaced = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(title)
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
            Spacer(minLength: Spacing.xSmall)
            Text(value)
                .font(isMonospaced ? TypeScale.readout : TypeScale.callout)
                .foregroundStyle(.textPrimary)
                // A long value wraps rather than losing characters, so it's always whole.
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(.vertical, Spacing.xSmall)
        // One element with the title as its label and the value as its value: combining
        // the children leaves out the selectable value text.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(value)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// Detail rows with a hairline between each, however many the content has.
struct DetailList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id {
                        Rectangle().fill(.hairline).frame(height: 1)
                    }
                }
            }
        }
    }
}
