import Foundation
import Matter
import Security
import os

/// What an ``OTAProvider`` learns about a device's update.
enum OTAProviderEvent: Sendable, Equatable {
    /// The device asked for an image; `accepted` tells whether Lumen offered one.
    case queried(accepted: Bool)
    /// The device downloaded the given fraction of the image, from 0 to 1.
    case progress(Double)
    /// The download ended, with the reason if it failed.
    case transferEnded(error: String?)
    /// The device has the image and Lumen told it to install it.
    case applying
    /// The device restarted on the given version.
    case applied(softwareVersion: UInt32)
}

/// Lumen's OTA Software Update Provider: offers each device the image staged for it, then
/// sends it over a BDX transfer.
///
/// Matter.framework runs the Provider cluster on the controller and calls the delegate for
/// each request. A device only gets an image Lumen staged for it, and only if the image is
/// for its vendor and product and newer than the version it runs.
@MainActor
final class OTAProvider: NSObject {
    /// The answer to a device's `QueryImage`.
    struct Offer: Equatable {
        let designator: String
        let softwareVersion: UInt32
        let softwareVersionString: String
    }

    private struct Transfer {
        let handle: FileHandle
        let size: UInt64
        var offset: UInt64
    }

    /// The length, in bytes, of the update token Lumen gives a device; the specification
    /// allows 8 to 32.
    static let updateTokenLength = 16

    /// Called for each event, with the node it's about.
    var onEvent: ((UInt64, OTAProviderEvent) -> Void)?

    private var staged: [UInt64: FirmwareImage] = [:]
    private var transfers: [UInt64: Transfer] = [:]

    /// Offers an image to a node until ``unstage(nodeID:)``.
    func stage(_ image: FirmwareImage, for nodeID: UInt64) {
        staged[nodeID] = image
    }

    /// Stops offering an image to a node and ends its transfer.
    func unstage(nodeID: UInt64) {
        staged[nodeID] = nil
        try? transfers.removeValue(forKey: nodeID)?.handle.close()
    }

    // MARK: - Requests

    /// Answers a node's `QueryImage`, or returns `nil` if Lumen has no image for it.
    func offer(nodeID: UInt64, vendorID: UInt16, productID: UInt16, softwareVersion: UInt32, supportsBDX: Bool)
        -> Offer?
    {
        guard supportsBDX, let image = staged[nodeID],
            image.update.vendorID == vendorID, image.update.productID == productID,
            image.update.softwareVersion > softwareVersion
        else {
            onEvent?(nodeID, .queried(accepted: false))
            return nil
        }
        onEvent?(nodeID, .queried(accepted: true))
        return Offer(
            designator: image.designator, softwareVersion: image.update.softwareVersion,
            softwareVersionString: image.update.softwareVersionString)
    }

    /// Opens the staged image for a node's BDX transfer, starting at an offset.
    ///
    /// - Throws: ``FirmwareError/transferFailed(_:)`` if the node asks for a file Lumen
    ///   didn't offer it, or the image can't be read.
    func beginTransfer(nodeID: UInt64, designator: String, offset: UInt64) throws {
        guard let image = staged[nodeID], image.designator == designator else {
            throw FirmwareError.transferFailed("unknown file")
        }
        let handle = try FileHandle(forReadingFrom: image.file)
        try? transfers.removeValue(forKey: nodeID)?.handle.close()
        transfers[nodeID] = Transfer(handle: handle, size: image.size, offset: min(offset, image.size))
    }

    /// Reads a block of a node's transfer.
    ///
    /// Every block before the last is `blockSize` long, so the block starts at
    /// `blockSize × blockIndex` past the transfer's offset; `bytesToSkip` moves that offset
    /// for the rest of the transfer.
    ///
    /// - Returns: The block and whether it's the last, or `nil` if the transfer isn't open.
    func block(nodeID: UInt64, blockSize: UInt64, blockIndex: UInt64, bytesToSkip: UInt64) -> (Data, isEOF: Bool)? {
        guard var transfer = transfers[nodeID] else { return nil }
        let (skipped, overflow) = transfer.offset.addingReportingOverflow(bytesToSkip)
        transfer.offset = overflow ? .max : skipped
        transfers[nodeID] = transfer
        let (start, startOverflow) = blockSize.multipliedReportingOverflow(by: blockIndex)
        guard !startOverflow, transfer.offset < transfer.size, start < transfer.size - transfer.offset else {
            onEvent?(nodeID, .progress(1))
            return (Data(), true)
        }
        let position = transfer.offset + start
        do {
            try transfer.handle.seek(toOffset: position)
            let data = try transfer.handle.read(upToCount: Int(blockSize)) ?? Data()
            let end = position + UInt64(data.count)
            onEvent?(nodeID, .progress(Double(end) / Double(max(transfer.size, 1))))
            return (data, end >= transfer.size)
        } catch {
            return nil
        }
    }

    /// Closes a node's transfer.
    func endTransfer(nodeID: UInt64, error: (any Error)?) {
        try? transfers.removeValue(forKey: nodeID)?.handle.close()
        onEvent?(nodeID, .transferEnded(error: error?.localizedDescription))
    }

    /// Answers a node's `ApplyUpdateRequest`: whether it should install the image now.
    func shouldApply(nodeID: UInt64, newVersion: UInt32) -> Bool {
        guard let image = staged[nodeID], image.update.softwareVersion == newVersion else { return false }
        onEvent?(nodeID, .applying)
        return true
    }

    /// Records a node's `NotifyUpdateApplied`.
    func updateApplied(nodeID: UInt64, softwareVersion: UInt32) {
        onEvent?(nodeID, .applied(softwareVersion: softwareVersion))
    }

    static func makeUpdateToken() -> Data {
        var bytes = [UInt8](repeating: 0, count: updateTokenLength)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }
}

/// The delegate is registered on the main queue, so the conformance is main-actor
/// isolated (SE-0470).
extension OTAProvider: @MainActor MTROTAProviderDelegate {
    func handleQueryImage(
        forNodeID nodeID: NSNumber, controller _: MTRDeviceController,
        params: MTROTASoftwareUpdateProviderClusterQueryImageParams,
        completion: @escaping (MTROTASoftwareUpdateProviderClusterQueryImageResponseParams?, (any Error)?) -> Void
    ) {
        let response = MTROTASoftwareUpdateProviderClusterQueryImageResponseParams()
        let bdx = NSNumber(value: MTROTASoftwareUpdateProviderDownloadProtocol.bdxSynchronous.rawValue)
        if let offer = offer(
            nodeID: nodeID.uint64Value, vendorID: params.vendorID.uint16Value, productID: params.productID.uint16Value,
            softwareVersion: params.softwareVersion.uint32Value,
            supportsBDX: params.protocolsSupported.contains { ($0 as? NSNumber) == bdx })
        {
            response.status = NSNumber(value: MTROTASoftwareUpdateProviderStatus.updateAvailable.rawValue)
            response.imageURI = offer.designator
            response.softwareVersion = NSNumber(value: offer.softwareVersion)
            response.softwareVersionString = offer.softwareVersionString
            response.updateToken = Self.makeUpdateToken()
        } else {
            response.status = NSNumber(value: MTROTASoftwareUpdateProviderStatus.notAvailable.rawValue)
        }
        completion(response, nil)
    }

    func handleApplyUpdateRequest(
        forNodeID nodeID: NSNumber, controller _: MTRDeviceController,
        params: MTROTASoftwareUpdateProviderClusterApplyUpdateRequestParams,
        completion: @escaping (MTROTASoftwareUpdateProviderClusterApplyUpdateResponseParams?, (any Error)?) -> Void
    ) {
        let response = MTROTASoftwareUpdateProviderClusterApplyUpdateResponseParams()
        let proceed = shouldApply(nodeID: nodeID.uint64Value, newVersion: params.newVersion.uint32Value)
        let action: MTROTASoftwareUpdateProviderApplyUpdateAction = proceed ? .proceed : .discontinue
        response.action = NSNumber(value: action.rawValue)
        response.delayedActionTime = 0
        completion(response, nil)
    }

    func handleNotifyUpdateApplied(
        forNodeID nodeID: NSNumber, controller _: MTRDeviceController,
        params: MTROTASoftwareUpdateProviderClusterNotifyUpdateAppliedParams,
        completion: @escaping MTRStatusCompletion
    ) {
        updateApplied(nodeID: nodeID.uint64Value, softwareVersion: params.softwareVersion.uint32Value)
        completion(nil)
    }

    func handleBDXTransferSessionBegin(
        forNodeID nodeID: NSNumber, controller _: MTRDeviceController, fileDesignator: String, offset: NSNumber,
        completion: @escaping MTRStatusCompletion
    ) {
        do {
            try beginTransfer(nodeID: nodeID.uint64Value, designator: fileDesignator, offset: offset.uint64Value)
            completion(nil)
        } catch {
            Log.matter.error("OTA transfer refused: \(error.localizedDescription, privacy: .public)")
            completion(error)
        }
    }

    func handleBDXTransferSessionEnd(
        forNodeID nodeID: NSNumber, controller _: MTRDeviceController, metrics: MTRMetrics, error: (any Error)?
    ) {
        endTransfer(nodeID: nodeID.uint64Value, error: error)
    }

    func handleBDXQuery(
        forNodeID nodeID: NSNumber, controller _: MTRDeviceController, blockSize: NSNumber, blockIndex: NSNumber,
        bytesToSkip: NSNumber, completion: @escaping (Data?, Bool) -> Void
    ) {
        let block = block(
            nodeID: nodeID.uint64Value, blockSize: blockSize.uint64Value, blockIndex: blockIndex.uint64Value,
            bytesToSkip: bytesToSkip.uint64Value)
        completion(block?.0, block?.isEOF ?? false)
    }
}
