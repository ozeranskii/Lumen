import Foundation
import os

/// Checks for and installs firmware updates on Matter nodes.
///
/// A check asks the Distributed Compliance Ledger for a newer version of the node's
/// product. An update downloads that image, verifies it, stages it with Lumen's
/// ``OTAProvider`` and announces Lumen to the node, which then downloads the image from
/// Lumen and installs it the way its manufacturer designed.
@MainActor
final class FirmwareUpdater {
    let provider = OTAProvider()
    private let catalog: FirmwareCatalog
    private let directory: URL
    /// How long Lumen waits for a node to ask for an image after Lumen announces it.
    private let deviceQueryTimeout: Duration
    private let node: (UInt64) -> MatterNode?
    private var watchdogs: [UInt64: Task<Void, Never>] = [:]

    /// - Parameters:
    ///   - directory: Where downloaded images wait for their nodes. Anything already in it
    ///     is left from an earlier launch and is removed.
    ///   - deviceQueryTimeout: How long to wait for a node to ask for the image after Lumen
    ///     announces it, before the update fails.
    ///   - node: Finds a node on Lumen's fabric by its node ID.
    init(
        catalog: FirmwareCatalog = FirmwareCatalog(), directory: URL, deviceQueryTimeout: Duration = .seconds(90),
        node: @escaping (UInt64) -> MatterNode?
    ) {
        self.catalog = catalog
        self.directory = directory
        self.deviceQueryTimeout = deviceQueryTimeout
        self.node = node
        try? FileManager.default.removeItem(at: directory)
        provider.onEvent = { [weak self] nodeID, event in self?.handle(event, from: nodeID) }
    }

    // MARK: - Checking

    /// Looks for a newer firmware version for the node and records the answer in its
    /// ``MatterNode/firmware``.
    func check(_ node: MatterNode) async {
        guard !node.firmware.isInProgress else { return }
        guard let product = node.product, let vendorID = product.vendorID, let productID = product.productID,
            let installed = product.softwareVersion
        else {
            node.firmware = .failed(FirmwareError.versionUnknown.localizedDescription)
            return
        }
        node.firmware = .checking
        do {
            let update = try await latestUpdate(vendorID: vendorID, productID: productID, installed: installed)
            node.firmware = update.map(FirmwareStatus.available) ?? .upToDate
        } catch {
            node.firmware = .failed(error.localizedDescription)
        }
    }

    private func latestUpdate(vendorID: UInt16, productID: UInt16, installed: UInt32) async throws -> FirmwareUpdate? {
        #if DEBUG
            // A local image for emulated test devices, when a debug build is launched with one.
            if let development = DevelopmentFirmware.load() {
                return development.update(vendorID: vendorID, productID: productID, installedVersion: installed)
            }
        #endif
        return try await catalog.latestUpdate(vendorID: vendorID, productID: productID, installedVersion: installed)
    }

    // MARK: - Installing

    /// Downloads the update, offers it to the node and announces Lumen as the node's
    /// provider; the node's ``MatterNode/firmware`` follows the update from there.
    ///
    /// - Parameters:
    ///   - providerNodeID: The node ID of Lumen's controller, which the node downloads from.
    ///   - vendorID: The vendor ID of Lumen's fabric.
    func install(_ update: FirmwareUpdate, on node: MatterNode, providerNodeID: UInt64, vendorID: UInt16) async {
        guard !node.firmware.isInProgress else { return }
        let nodeID = node.nodeID
        node.firmware = .downloading(update)
        do {
            let image = try await FirmwareImage.download(update, into: directory.appending(path: "\(nodeID)"))
            provider.stage(image, for: nodeID)
            node.firmware = .waitingForDevice(update)
            startWatchdog(for: nodeID)
            try await node.announceOTAProvider(providerNodeID: providerNodeID, vendorID: vendorID)
        } catch {
            Log.matter.error("Firmware update failed: \(error.localizedDescription, privacy: .public)")
            fail(nodeID, error)
        }
    }

    /// Stops offering an update to a node, as when it leaves Lumen.
    func cancel(nodeID: UInt64) {
        watchdogs.removeValue(forKey: nodeID)?.cancel()
        provider.unstage(nodeID: nodeID)
        try? FileManager.default.removeItem(at: directory.appending(path: "\(nodeID)"))
    }

    /// Fails the update if the node doesn't start downloading in time.
    private func startWatchdog(for nodeID: UInt64) {
        watchdogs[nodeID]?.cancel()
        watchdogs[nodeID] = Task { [weak self, deviceQueryTimeout] in
            try? await Task.sleep(for: deviceQueryTimeout)
            guard !Task.isCancelled, let self, case .waitingForDevice = self.node(nodeID)?.firmware else { return }
            self.fail(nodeID, FirmwareError.deviceDidNotAsk)
        }
    }

    private func fail(_ nodeID: UInt64, _ error: any Error) {
        cancel(nodeID: nodeID)
        node(nodeID)?.firmware = .failed(error.localizedDescription)
    }

    // MARK: - Provider events

    private func handle(_ event: OTAProviderEvent, from nodeID: UInt64) {
        guard let node = node(nodeID), let update = node.firmware.update, node.firmware.isInProgress else { return }
        switch event {
        case .queried(accepted: true):
            break
        case .queried(accepted: false):
            fail(nodeID, FirmwareError.deviceDeclined)
        case .progress(let fraction):
            watchdogs.removeValue(forKey: nodeID)?.cancel()
            node.firmware = .transferring(update, fraction)
        case .transferEnded(let error?):
            fail(nodeID, FirmwareError.transferFailed(error))
        case .transferEnded(error: .none):
            // The device checks the image, then asks to install it.
            node.firmware = .transferring(update, 1)
        case .applying:
            node.firmware = .installing(update)
        case .applied(let version) where version >= update.softwareVersion:
            cancel(nodeID: nodeID)
            node.firmware = .updated(update)
        case .applied:
            fail(nodeID, FirmwareError.deviceDeclined)
        }
    }
}
