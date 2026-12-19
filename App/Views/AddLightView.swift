import LumenKit
import SwiftUI

/// A sheet that adds a light from another app (Matter Multi-Admin) with the pairing code
/// that app shows.
///
/// New or reset lights use the system setup flow instead.
struct AddLightView: View {
    @Environment(MatterStack.self) private var stack
    @Environment(\.dismiss) private var dismiss

    let onAdded: (LightAccessory) -> Void

    @State private var code = ""
    @State private var errorMessage: String?
    @State private var task: Task<Void, Never>?

    private var setupCode: SetupCode? { SetupCode(code) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    header
                        .padding(.bottom, Spacing.xSmall)

                    if stack.isDemo { SampleLightsCard() }

                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Eyebrow("Thread Network")
                        ThreadNetworkStatus()
                    }
                    .card(padding: Spacing.medium)

                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Eyebrow("How to Get a Code")
                        Step(
                            number: 1,
                            text: "Open the app the light is already set up in.")
                        Step(
                            number: 2,
                            text:
                                "Turn on pairing mode in the light’s settings. Apps may also call it sharing with another app or service."
                        )
                        Step(number: 3, text: "Copy the setup code that the app shows and paste it below.")
                    }
                    .card(padding: Spacing.medium)

                    codeCard

                    NearbyDevicesCard(setupCode: setupCode)

                    if stack.isCommissioning || !stack.commissioningEvents.isEmpty || errorMessage != nil {
                        progressCard
                    }
                }
                .padding(Spacing.large)
            }
            .scrollIndicators(.never)

            actionBar
        }
        .frame(width: Layout.sheetSize.width, height: Layout.sheetSize.height)
        .background { StageLighting(sources: [.init(color: .accent, intensity: 0.15)], height: 0) }
        .presentationBackground(.canvas)
        .onAppear { stack.startBrowsingForDevices() }
        .onDisappear { stack.stopBrowsingForDevices() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            SheetBadge(systemImage: "link")
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text("Add Light from Another App")
                    .font(TypeScale.title)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(
                    "Lumen joins the light as an additional controller over Matter. The light keeps working in the app you use now."
                )
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow("Setup Code")
            TextField("Setup Code", text: $code, prompt: Text(verbatim: "1234-567-8901 · MT:…"))
                .fieldWell()
                .accessibilityLabel(Text("Setup Code"))
                .font(TypeScale.entry)
                .frame(minHeight: Layout.entryHeight)
                .disabled(stack.isCommissioning)
                .onSubmit(start)
            if let problem = SetupCode.problem(with: code) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
                    StatusDot(status: .caution)
                    Text(problem.message)
                        .foregroundStyle(.caution)
                }
                .font(TypeScale.callout)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(
                    "Enter an 11- or 21-digit code or the contents of a Matter QR code. The pairing window usually stays open for 15 minutes."
                )
                .font(TypeScale.callout)
                .foregroundStyle(.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: Spacing.medium)
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Eyebrow("Progress")
            ForEach(Array(stack.commissioningEvents.enumerated()), id: \.offset) { _, event in
                Text(event.message)
                    .font(TypeScale.callout)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if stack.isCommissioning {
                ProgressView()
                    .controlSize(.small)
            }
            if let errorMessage {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
                    StatusDot(status: .caution)
                    Text(errorMessage)
                        .font(TypeScale.callout)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card(padding: Spacing.medium)
    }

    /// Cancel and Add, at the bottom trailing edge.
    private var actionBar: some View {
        SheetActionBar {
            Spacer()
            Button("Cancel") {
                task?.cancel()
                dismiss()
            }
            .buttonStyle(PillButtonStyle())
            .keyboardShortcut(.cancelAction)
            Button("Add", action: start)
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(setupCode == nil || stack.isCommissioning || stack.isDemo)
        }
    }

    private func start() {
        guard let setupCode, !stack.isCommissioning else { return }
        errorMessage = nil
        task = Task {
            do {
                if let light = try await stack.addLight(setupCode: setupCode) {
                    onAdded(light)
                }
                dismiss()
            } catch is CancellationError {
                // Closing the sheet cancels the attempt; that isn't an error.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Devices on the network whose pairing window is open, so the person can see that the
/// other app's pairing mode took effect and which device a code belongs to.
private struct NearbyDevicesCard: View {
    @Environment(MatterStack.self) private var stack
    let setupCode: SetupCode?

    private var devices: [CommissionableDevice] {
        stack.nearbyDevices.filter(\.isInCommissioningMode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow("Ready to Pair Nearby")
            if devices.isEmpty {
                HStack(spacing: Spacing.xSmall) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Looking for devices in pairing mode…")
                        .font(TypeScale.callout)
                        .foregroundStyle(.textSecondary)
                }
            } else {
                ForEach(devices) { device in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: Spacing.xxxSmall) {
                            Text("Matter Device")
                                .font(TypeScale.bodyEmphasized)
                                .foregroundStyle(.textPrimary)
                            Text(device.identifiers)
                                .font(TypeScale.readout)
                                .foregroundStyle(.textSecondary)
                        }
                        Spacer()
                        if let setupCode, setupCode.matches(discriminator: device.discriminator) {
                            HStack(spacing: Spacing.xxSmall) {
                                StatusDot(status: .positive)
                                Text("Matches the Code")
                                    .font(TypeScale.callout)
                                    .foregroundStyle(.positive)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Lumen lists devices on this network whose pairing mode is on. A code is still needed to add one.")
                .font(TypeScale.callout)
                .foregroundStyle(.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: Spacing.medium)
    }
}

/// A numbered step, with its number in SF Mono like a label on a device.
private struct Step: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(number, format: .number.precision(.integerLength(2)))
                .font(TypeScale.readout)
                .foregroundStyle(Color.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(TypeScale.callout)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Step \(number): \(Text(text))"))
    }
}

extension SetupCode.Problem {
    /// An explanation of what's wrong with the input and what to enter instead.
    var message: LocalizedStringKey {
        switch self {
        case .notMatterCode:
            "This isn’t a Matter setup code. Model and serial numbers won’t work: use the code next to the Matter logo, which has 11 digits, or its QR code."
        case .wrongDigitCount(let count):
            "A setup code has 11 or 21 digits; this one has \(count)."
        case .invalid:
            "This code doesn’t pass the Matter check. Look for a mistyped digit."
        }
    }
}

extension CommissionableDevice {
    /// The device's vendor, product and discriminator, as Matter tools show them.
    var identifiers: String {
        "\(MatterFormat.vendorProduct(vendorID: vendorID, productID: productID)) · D \(discriminator)"
    }
}

extension CommissioningEvent {
    /// The progress line shown for the event.
    var message: LocalizedStringResource {
        switch self {
        case .connecting:
            "Finding the light on the network and establishing a secure session…"
        case .attestationVerified(let vendorID, let productID):
            "Authenticity verified: certified Matter device (\(MatterFormat.vendorProduct(vendorID: vendorID, productID: productID)))."
        case .attestationFailed(let vendorID, let productID, let reason):
            "Authenticity not verified (\(MatterFormat.vendorProduct(vendorID: vendorID, productID: productID))): \(reason)"
        case .continuingUnverified:
            "Continuing: unverified devices are allowed in Settings."
        case .succeeded:
            "Done: light added."
        }
    }
}
