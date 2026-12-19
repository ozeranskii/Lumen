import Foundation
import Matter
import os

/// A Matter device that's advertising that it can be commissioned.
public struct CommissionableDevice: Identifiable, Sendable, Hashable {
    /// The DNS-SD instance name, a random 64-bit value in hexadecimal.
    public let id: String
    public let vendorID: UInt16
    public let productID: UInt16
    /// The 12-bit discriminator that tells apart devices of the same product.
    public let discriminator: UInt16
    /// A Boolean value that indicates whether the device has a commissioning window open.
    public let isInCommissioningMode: Bool
}

extension CommissionableDevice {
    init(_ result: MTRCommissionableBrowserResult) {
        self.init(
            id: result.instanceName, vendorID: result.vendorID.uint16Value, productID: result.productID.uint16Value,
            discriminator: result.discriminator.uint16Value, isInCommissioningMode: result.commissioningMode)
    }
}

/// Browses for commissionable devices: `MTRDeviceController`'s browse.
@MainActor
protocol CommissionableBrowsing: AnyObject {
    func startBrowse(forCommissionables delegate: any MTRCommissionableBrowserDelegate, queue: DispatchQueue) -> Bool
    @discardableResult func stopBrowseForCommissionables() -> Bool
}

extension MTRDeviceController: CommissionableBrowsing {}

/// Finds Matter devices on the local network that are ready to be commissioned.
///
/// Uses `MTRDeviceController`'s commissionable browse, which reads the `_matterc._udp`
/// DNS-SD service. Lumen has no Bluetooth access, so it doesn't list devices that only
/// advertise over Bluetooth; new and reset lights go through the system setup flow.
@MainActor
final class CommissionableBrowser {
    /// The instance name Matter.framework gives every result found over Bluetooth LE, as
    /// `MTRCommissionableBrowserResult.instanceName` documents.
    private nonisolated static let bluetoothInstanceName = "BLE"

    private let controller: any CommissionableBrowsing
    private var delegate: BrowserDelegate?

    /// Called on the main actor whenever the set of devices changes.
    var onChange: (([CommissionableDevice]) -> Void)?
    private var devices: [String: CommissionableDevice] = [:]

    init(controller: any CommissionableBrowsing) {
        self.controller = controller
    }

    /// Starts browsing; does nothing if it already is.
    func start() {
        guard delegate == nil else { return }
        let delegate = BrowserDelegate(owner: self)
        guard controller.startBrowse(forCommissionables: delegate, queue: .main) else {
            Log.matter.error("Couldn't start browsing for commissionable devices")
            return
        }
        self.delegate = delegate
    }

    func stop() {
        guard delegate != nil else { return }
        controller.stopBrowseForCommissionables()
        delegate = nil
        devices = [:]
        onChange?([])
    }

    /// Adds or updates a device that's advertising, unless it was found over Bluetooth LE.
    func found(_ device: CommissionableDevice) {
        // Bluetooth results can't be commissioned here.
        guard device.id != Self.bluetoothInstanceName else { return }
        devices[device.id] = device
        publish()
    }

    /// Forgets a device that stopped advertising.
    func removed(_ device: CommissionableDevice) {
        devices[device.id] = nil
        publish()
    }

    private func publish() {
        onChange?(devices.values.sorted { ($0.vendorID, $0.productID, $0.id) < ($1.vendorID, $1.productID, $1.id) })
    }
}

/// The browse delegate, called on the main queue, so its conformance is main-actor
/// isolated (SE-0470).
@MainActor
private final class BrowserDelegate: NSObject, @MainActor MTRCommissionableBrowserDelegate {
    weak var owner: CommissionableBrowser?

    init(owner: CommissionableBrowser) {
        self.owner = owner
    }

    func controller(
        _ controller: MTRDeviceController, didFindCommissionableDevice device: MTRCommissionableBrowserResult
    ) {
        owner?.found(CommissionableDevice(device))
    }

    func controller(
        _ controller: MTRDeviceController, didRemoveCommissionableDevice device: MTRCommissionableBrowserResult
    ) {
        owner?.removed(CommissionableDevice(device))
    }
}
