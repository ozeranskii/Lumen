import AppKit
import LumenKit
import Matter
import SwiftUI

/// A sheet with everything the light's device reports: a summary of its diagnostic
/// clusters, then every endpoint, cluster and attribute.
///
/// Nothing here is specific to a model. The summary shows a card only for a cluster the
/// device has, and the full list is built from what the device reports.
struct DiagnosticsView: View {
    @Environment(\.dismiss) private var dismiss
    let light: LightAccessory

    @State private var snapshot: DeviceSnapshot?
    @State private var readDate: Date?
    @State private var isReading = false
    @State private var errorMessage: String?
    @State private var readTask: Task<Void, Never>?

    private var diagnostics: DeviceDiagnostics? { snapshot.map(DeviceDiagnostics.init(snapshot:)) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    header
                        .padding(.bottom, Spacing.xSmall)
                    if let errorMessage {
                        ErrorCard(message: errorMessage)
                    }
                    if let diagnostics {
                        SummaryCards(diagnostics: diagnostics)
                    }
                    if let snapshot {
                        ClusterTree(snapshot: snapshot)
                    }
                }
                .padding(Spacing.large)
            }
            .scrollIndicators(.automatic)

            actionBar
        }
        .frame(width: Layout.diagnosticsSheetSize.width, height: Layout.diagnosticsSheetSize.height)
        .background { StageLighting(sources: [.init(color: .accent, intensity: 0.15)], height: 0) }
        .presentationBackground(.canvas)
        .onAppear { snapshot = light.cachedDiagnostics() }
        .onDisappear { readTask?.cancel() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            SheetBadge(systemImage: "stethoscope")
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text("Diagnostics")
                    .font(TypeScale.title)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(light.deviceName)
                    .font(TypeScale.bodyEmphasized)
                    .foregroundStyle(.textSecondary)
                Group {
                    if let readDate {
                        Text("Read from the device at \(readDate, format: .dateTime.hour().minute().second()).")
                    } else {
                        Text("What Lumen last received from the device. Refresh to read it again.")
                    }
                }
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var actionBar: some View {
        SheetActionBar {
            Button("Copy Report", action: copyReport)
                .buttonStyle(PillButtonStyle())
                .disabled(snapshot == nil)
                .help("Copies every value as text, without serial numbers or certificates, for a bug report.")
            Button(action: read) {
                if isReading {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Refresh")
                }
            }
            .buttonStyle(PillButtonStyle())
            .disabled(isReading || !light.isReachable)
            .accessibilityLabel("Refresh")
            .help("Reads every value from the device again.")
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
        }
    }

    private func read() {
        isReading = true
        errorMessage = nil
        readTask = Task {
            do {
                snapshot = try await light.readDiagnostics()
                readDate = .now
            } catch is CancellationError {
                // Closing the sheet cancels the read; that isn't an error.
            } catch {
                errorMessage = error.localizedDescription
            }
            isReading = false
        }
    }

    private func copyReport() {
        guard let snapshot else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(snapshot.reportText, forType: .string)
    }
}

// MARK: - Summary

/// A card for each diagnostic cluster the device has.
private struct SummaryCards: View {
    let diagnostics: DeviceDiagnostics

    var body: some View {
        if let product = diagnostics.product {
            SummaryCard(title: "Device") {
                OptionalRow("Manufacturer", product.vendorName)
                OptionalRow("Vendor ID", product.vendorID.map { MatterFormat.hex($0) }, isMonospaced: true)
                OptionalRow("Model", product.productName)
                OptionalRow("Product ID", product.productID.map { MatterFormat.hex($0) }, isMonospaced: true)
                OptionalRow("Hardware", product.hardwareVersion, isMonospaced: true)
                OptionalRow("Firmware", product.softwareVersion, isMonospaced: true)
                OptionalRow("Manufactured", product.manufacturingDate.map(Format.manufacturingDate))
                OptionalRow("Matter Version", product.specificationVersion, isMonospaced: true)
                OptionalRow("Serial Number", product.serialNumber, isMonospaced: true)
            }
        }
        if let general = diagnostics.general {
            SummaryCard(title: "System") {
                OptionalRow("Uptime", general.uptime.map(Format.duration))
                OptionalRow(
                    "Operating Time",
                    general.totalOperationalHours.map { Format.duration(.seconds(Double($0) * 3600)) })
                OptionalRow("Reboots", general.rebootCount?.formatted())
                OptionalRow("Last Boot", general.bootReason.map(Format.bootReason))
                ForEach(general.interfaces, id: \.self) { interface in
                    DetailRow(
                        title: "Interface \(interface.name)",
                        value: Format.interface(interface)
                    )
                }
            }
        }
        if let thread = diagnostics.thread {
            SummaryCard(title: "Thread") {
                OptionalRow("Role", thread.role.map(Format.role))
                OptionalRow("Network", thread.networkName)
                OptionalRow("Channel", thread.channel?.formatted(), isMonospaced: true)
                OptionalRow("PAN ID", thread.panID.map { MatterFormat.hex($0) }, isMonospaced: true)
                OptionalRow(
                    "Extended PAN ID", thread.extendedPanID.map { MatterFormat.hex($0, digits: 16) }, isMonospaced: true
                )
                ForEach(thread.neighbors, id: \.self) { neighbor in
                    DetailRow(
                        title: neighborTitle(neighbor, in: thread),
                        value: Format.signal(neighbor),
                        isMonospaced: true
                    )
                }
                OptionalRow("Parent Changes", thread.parentChangeCount?.formatted())
                OptionalRow("Attach Attempts", thread.attachAttemptCount?.formatted())
                OptionalRow("Frames Sent", thread.transmittedCount?.formatted())
                OptionalRow("Retries", thread.transmitRetryCount?.formatted())
                OptionalRow("Frames Received", thread.receivedCount?.formatted())
            }
        }
        if let software = diagnostics.software {
            SummaryCard(title: "Memory") {
                OptionalRow("Free", software.heapFree.map(Format.bytes))
                OptionalRow("Used", software.heapUsed.map(Format.bytes))
                OptionalRow("Peak", software.heapHighWatermark.map(Format.bytes))
                OptionalRow("Threads", software.threadCount?.formatted())
            }
        }
        if let fabrics = diagnostics.fabrics {
            SummaryCard(title: "Controllers") {
                if let commissioned = fabrics.commissioned {
                    DetailRow(
                        title: "Connected",
                        value: fabrics.supported.map { String(localized: "\(commissioned) of \($0)") }
                            ?? commissioned.formatted()
                    )
                }
                ForEach(fabrics.fabrics, id: \.self) { fabric in
                    DetailRow(
                        title: fabric.isCurrent ? "Lumen" : "Controller \(fabric.index ?? 0)",
                        value: Format.fabric(fabric),
                        isMonospaced: true
                    )
                }
            }
        }
    }

    private func neighborTitle(_ neighbor: DeviceDiagnostics.Neighbor, in thread: DeviceDiagnostics.Thread)
        -> LocalizedStringKey
    {
        let address =
            neighbor.rloc16.map { MatterFormat.hex($0) } ?? MatterFormat.hex(neighbor.extendedAddress, digits: 16)
        if neighbor.isChild { return "Child \(address)" }
        return thread.isAttachedAsChild ? "Parent \(address)" : "Neighbor \(address)"
    }
}

private struct SummaryCard<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow(title)
            DetailList { content }
        }
        .card(padding: Spacing.medium)
    }
}

/// A detail row shown only when the device reported the value.
private struct OptionalRow: View {
    let title: LocalizedStringKey
    let value: String?
    var isMonospaced = false

    init(_ title: LocalizedStringKey, _ value: String?, isMonospaced: Bool = false) {
        self.title = title
        self.value = value
        self.isMonospaced = isMonospaced
    }

    var body: some View {
        if let value {
            DetailRow(title: title, value: value, isMonospaced: isMonospaced)
        }
    }
}

// MARK: - Every cluster

/// Every endpoint, cluster and attribute the device reports, named by Matter.framework.
private struct ClusterTree: View {
    let snapshot: DeviceSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Eyebrow("All Clusters")
            ForEach(snapshot.endpoints) { endpoint in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                        ForEach(endpoint.clusters) { cluster in
                            ClusterSection(cluster: cluster)
                        }
                    }
                    .padding(.top, Spacing.xxSmall)
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.xxxSmall) {
                        Text("Endpoint \(endpoint.id)")
                            .font(TypeScale.bodyEmphasized)
                            .foregroundStyle(.textPrimary)
                        Text(verbatim: endpoint.deviceTypes.map(\.name).joined(separator: ", "))
                            .font(TypeScale.callout)
                            .foregroundStyle(.textSecondary)
                    }
                }
            }
        }
        .card(padding: Spacing.medium)
    }
}

private struct ClusterSection: View {
    let cluster: DeviceSnapshot.Cluster

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(cluster.attributes) { attribute in
                    AttributeRow(name: attribute.name, value: attribute.value.description)
                }
                if !cluster.acceptedCommands.isEmpty {
                    AttributeRow(
                        name: String(localized: "Commands"),
                        value: cluster.acceptedCommands.joined(separator: ", "),
                        isMonospaced: false
                    )
                }
            }
        } label: {
            HStack(spacing: Spacing.xSmall) {
                Text(verbatim: cluster.name)
                    .font(TypeScale.body)
                    .foregroundStyle(.textPrimary)
                Spacer(minLength: Spacing.xSmall)
                if let revision = cluster.revision {
                    Text("rev \(revision)")
                        .font(TypeScale.readout)
                        .foregroundStyle(.textSecondary)
                }
            }
        }
    }
}

/// An attribute: its Matter name and its value, which can be selected and copied.
private struct AttributeRow: View {
    let name: String
    let value: String
    var isMonospaced = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxxSmall) {
            Text(verbatim: name)
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
            Text(verbatim: value)
                .font(isMonospaced ? TypeScale.readout : TypeScale.callout)
                .foregroundStyle(.textPrimary)
                .lineLimit(Format.valueLineLimit)
                .truncationMode(.tail)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.xxSmall)
        // Combining the children would leave out the selectable value text.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(value)
        .accessibilityAddTraits(.isStaticText)
    }
}

private struct ErrorCard: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(TypeScale.callout)
            .foregroundStyle(.caution)
            .card(padding: Spacing.medium)
    }
}

// MARK: - Formatting

private enum Format {
    /// The most lines an attribute value takes before it's shortened; select it to see all.
    static let valueLineLimit = 6

    static func duration(_ duration: Duration) -> String {
        duration.formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
    }

    static func bytes(_ count: UInt64) -> String {
        Int64(clamping: count).formatted(.byteCount(style: .memory))
    }

    /// `ManufacturingDate` starts with the date as `YYYYMMDD`; the rest is the
    /// manufacturer's own.
    static func manufacturingDate(_ value: String) -> String {
        guard
            let date = try? Date(
                String(value.prefix(8)),
                strategy: .fixed(
                    format: "\(year: .padded(4))\(month: .twoDigits)\(day: .twoDigits)",
                    timeZone: .gmt))
        else { return value }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
    }

    static func signal(_ neighbor: DeviceDiagnostics.Neighbor) -> String {
        var parts: [String] = []
        if let rssi = neighbor.averageRSSI ?? neighbor.lastRSSI {
            parts.append(String(localized: "\(rssi) dBm"))
        }
        if let quality = neighbor.linkQuality {
            parts.append(String(localized: "LQI \(quality)"))
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    static func interface(_ interface: DeviceDiagnostics.NetworkInterface) -> String {
        let state = interface.isOperational ? String(localized: "Up") : String(localized: "Down")
        guard let type = interface.type else { return state }
        return "\(interfaceType(type)) · \(state)"
    }

    static func fabric(_ fabric: DeviceDiagnostics.Fabric) -> String {
        let vendor = fabric.vendorID.map { String(localized: "Vendor \(MatterFormat.hex($0))") }
        return [fabric.label, vendor].compactMap(\.self).joined(separator: " · ")
    }

    static func role(_ role: MTRThreadNetworkDiagnosticsRoutingRole) -> String {
        switch role {
        case .unassigned: String(localized: "Unassigned")
        case .sleepyEndDevice: String(localized: "Sleepy End Device")
        case .endDevice: String(localized: "End Device")
        case .REED: String(localized: "Router-Eligible End Device")
        case .router: String(localized: "Router")
        case .leader: String(localized: "Leader")
        default: String(localized: "Unspecified")
        }
    }

    static func bootReason(_ reason: MTRGeneralDiagnosticsBootReason) -> String {
        switch reason {
        case .powerOnReboot: String(localized: "Power On")
        case .brownOutReset: String(localized: "Brownout Reset")
        case .softwareWatchdogReset: String(localized: "Software Watchdog")
        case .hardwareWatchdogReset: String(localized: "Hardware Watchdog")
        case .softwareUpdateCompleted: String(localized: "Software Update")
        case .softwareReset: String(localized: "Software Reset")
        default: String(localized: "Unspecified")
        }
    }

    static func interfaceType(_ type: MTRGeneralDiagnosticsInterfaceType) -> String {
        switch type {
        case .wiFi: String(localized: "Wi-Fi")
        case .ethernet: String(localized: "Ethernet")
        case .cellular: String(localized: "Cellular")
        case .thread: String(localized: "Thread")
        default: String(localized: "Unspecified")
        }
    }
}
