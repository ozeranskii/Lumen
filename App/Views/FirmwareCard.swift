import LumenKit
import SwiftUI

/// The inspector card that checks for a firmware update in the Matter registry, offers it,
/// and follows it while the device downloads and installs it.
struct FirmwareCard: View {
    @Environment(MatterStack.self) private var stack
    @Environment(\.openURL) private var openURL
    let light: LightAccessory

    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow("Firmware Update")
            status
            if let action {
                Button(action.title) { action.run() }
                    .buttonStyle(PillButtonStyle(kind: action.isPrimary ? .primary : .secondary, isFullWidth: true))
            }
            if let note {
                Text(note)
                    .font(TypeScale.callout)
                    .foregroundStyle(.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: Spacing.medium)
        .disabled(!light.isReachable && !light.firmwareStatus.isInProgress)
        .confirmationDialog(
            Text(
                "Update “\(light.deviceName)” to version \(light.firmwareStatus.update?.softwareVersionString ?? "")?"),
            isPresented: $isConfirming
        ) {
            Button("Update") { Task { await stack.installFirmwareUpdate(light) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "The device downloads the update from Lumen, then restarts to install it and is off for a moment. Keep Lumen open until the download finishes."
            )
        }
    }

    // MARK: Status

    @ViewBuilder private var status: some View {
        switch light.firmwareStatus {
        case .unknown:
            line(Text("Installed version \(light.info.firmware ?? "—")."))
        case .checking:
            progress("Checking for an update…")
        case .upToDate:
            line(Text("The firmware is up to date."), symbol: "checkmark.circle.fill", tint: .positive)
        case .available(let update):
            line(
                Text("Version \(update.softwareVersionString) is available."), symbol: "arrow.down.circle.fill",
                tint: .accent)
            if let notes = update.releaseNotesURL {
                Button("Release Notes") { openURL(notes) }
                    .buttonStyle(.link)
                    .font(TypeScale.callout)
            }
        case .downloading:
            progress("Downloading the update…")
        case .waitingForDevice:
            progress("Waiting for the device…")
        case .transferring(_, let fraction):
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text("Sending the update to the device…")
                    .font(TypeScale.callout)
                    .foregroundStyle(.textSecondary)
                ProgressView(value: fraction)
                    .accessibilityLabel("Sending the update")
                    .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
            }
        case .installing:
            progress("Installing. The device restarts when it’s done.")
        case .updated(let update):
            line(
                Text("Updated to version \(update.softwareVersionString)."), symbol: "checkmark.circle.fill",
                tint: .positive)
        case .failed(let reason):
            line(Text(verbatim: reason), symbol: "exclamationmark.triangle.fill", tint: .danger)
        }
    }

    private func line(_ text: Text, symbol: String? = nil, tint: Color = .textTertiary) -> some View {
        Label {
            text
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(tint)
            }
        }
        .labelStyle(.titleAndIcon)
    }

    private func progress(_ text: LocalizedStringKey) -> some View {
        HStack(spacing: Spacing.xSmall) {
            ProgressView().controlSize(.small)
            Text(text)
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Actions

    private struct Action {
        let title: LocalizedStringKey
        var isPrimary = false
        let run: () -> Void
    }

    private var action: Action? {
        let check = { Task { await stack.checkForFirmwareUpdate(light) } }
        return switch light.firmwareStatus {
        case .unknown: Action(title: "Check for Update") { _ = check() }
        case .upToDate, .updated: Action(title: "Check Again") { _ = check() }
        case .failed: Action(title: "Try Again") { _ = check() }
        case .available: Action(title: "Update…", isPrimary: true) { isConfirming = true }
        case .checking, .downloading, .waitingForDevice, .transferring, .installing: nil
        }
    }

    private var note: LocalizedStringKey? {
        switch light.firmwareStatus {
        case .unknown:
            "Lumen asks the Matter registry for the device’s newest firmware, sending only its vendor, product and version numbers."
        case .available where light.sharesNode:
            "The update is for the whole device, “\(light.deviceName)”, with all its lights."
        case .waitingForDevice, .transferring:
            "Keep Lumen open until the device has the update."
        default:
            nil
        }
    }
}
