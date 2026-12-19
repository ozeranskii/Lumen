import Foundation
import Matter

/// A step in adding a light to Lumen's fabric, for showing progress.
public enum CommissioningEvent: Sendable, Equatable {
    /// Lumen is finding the light and establishing a secure session with its setup code.
    case connecting
    /// The light proved it's a certified Matter device.
    case attestationVerified(vendorID: UInt16, productID: UInt16)
    /// The light's attestation failed, with the reason Matter.framework gave.
    case attestationFailed(vendorID: UInt16, productID: UInt16, reason: String)
    /// Commissioning continues despite failed attestation, as Settings allow.
    case continuingUnverified
    /// The light joined Lumen's fabric.
    case succeeded
}

/// A commissioning attempt that Matter.framework runs, reporting to a delegate.
@MainActor
protocol CommissioningOperation: AnyObject {
    func start(with controller: MTRDeviceController)
    @discardableResult func stop() -> Bool
}

extension MTRCommissioningOperation: CommissioningOperation {}

/// An object that runs one commissioning attempt as a single asynchronous call.
///
/// Commissioning is over IP ("on-network"): the light is already on a Thread network and
/// has an open commissioning window, opened either by its current administrator (Matter
/// Multi-Admin) or by macOS during the MatterSupport setup flow. Lumen adds the light to
/// its own fabric with `MTRCommissioningOperation` and reaches it through the Thread
/// border router.
@MainActor
final class Commissioner: NSObject {
    /// Receives progress for the person adding the light.
    var onEvent: ((CommissioningEvent) -> Void)?

    /// How long commissioning may take before Lumen abandons it.
    static let defaultTimeout: Duration = .seconds(180)

    /// Makes the operation for a setup code, reporting to the commissioner, or returns
    /// `nil` if the code isn't valid.
    typealias MakeOperation = @MainActor (SetupCode, Commissioner) -> (any CommissioningOperation)?

    private let makeOperation: MakeOperation
    private var operation: (any CommissioningOperation)?
    private var continuation: CheckedContinuation<UInt64, any Error>?
    private var allowUnverifiedDevices = false

    /// Creates a commissioner.
    ///
    /// - Parameter makeOperation: Makes each attempt's operation; by default, an
    ///   `MTRCommissioningOperation` that calls back on the main queue. Tests play the
    ///   device's side.
    init(makeOperation: MakeOperation? = nil) {
        self.makeOperation =
            makeOperation ?? { setupCode, delegate in
                MTRCommissioningOperation(
                    parameters: MTRCommissioningParameters(), setupPayload: setupCode.payload, delegate: delegate,
                    queue: .main)
            }
    }

    /// Commissions the device that a setup code describes onto the controller's fabric.
    ///
    /// - Parameters:
    ///   - controller: The controller whose fabric the device joins.
    ///   - setupCode: The device's onboarding payload.
    ///   - allowUnverifiedDevices: Whether to continue when device attestation fails.
    ///   - timeout: How long to wait before giving up.
    /// - Returns: The node ID the device received.
    /// - Throws: ``LumenError/commissioningInProgress``,
    ///   ``LumenError/commissioningTimedOut``, ``LumenError/attestationFailed``,
    ///   `CancellationError`, or the error Matter.framework reports.
    func commission(
        controller: MTRDeviceController,
        setupCode: SetupCode,
        allowUnverifiedDevices: Bool,
        timeout: Duration = defaultTimeout
    ) async throws -> UInt64 {
        guard operation == nil else { throw LumenError.commissioningInProgress }
        guard let operation = makeOperation(setupCode, self) else { throw LumenError.invalidSetupCode }
        // Claim the attempt before the first suspension, so no other call starts one.
        self.operation = operation
        self.allowUnverifiedDevices = allowUnverifiedDevices
        defer { self.operation = nil }

        return try await withTimeout(timeout, throwing: LumenError.commissioningTimedOut) { @MainActor in
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    guard !Task.isCancelled else { return continuation.resume(throwing: CancellationError()) }
                    self.continuation = continuation
                    self.onEvent?(.connecting)
                    operation.start(with: controller)
                }
            } onCancel: {
                Task { @MainActor in self.stop(with: CancellationError()) }
            }
        }
    }

    private func stop(with error: any Error) {
        operation?.stop()
        finish(.failure(error))
    }

    private func finish(_ result: Result<UInt64, any Error>) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }

    // MARK: - Progress

    /// Handles the result of checking the device's attestation.
    ///
    /// - Returns: Whether commissioning goes on: when the attempt is still under way and
    ///   attestation succeeded, or failed and unverified devices are allowed.
    func attestationCompleted(vendorID: UInt16, productID: UInt16, error: (any Error)?) -> Bool {
        // An attempt that already ended, by a timeout or cancellation, doesn't go on.
        guard continuation != nil else { return false }
        guard let error else {
            onEvent?(.attestationVerified(vendorID: vendorID, productID: productID))
            return true
        }
        onEvent?(.attestationFailed(vendorID: vendorID, productID: productID, reason: error.localizedDescription))
        guard allowUnverifiedDevices else {
            stop(with: LumenError.attestationFailed)
            return false
        }
        onEvent?(.continuingUnverified)
        return true
    }

    /// Ends the attempt with the error Matter.framework reports.
    func failed(with error: any Error) {
        finish(.failure(error))
    }

    /// Ends the attempt with the node ID the device received. A device that answers after
    /// the attempt ended changes nothing: the person has been told it failed.
    func succeeded(nodeID: UInt64) {
        guard continuation != nil else { return }
        onEvent?(.succeeded)
        finish(.success(nodeID))
    }
}

// The delegate queue is the main queue, so the conformance is main-actor isolated (SE-0470).
extension Commissioner: @MainActor MTRCommissioningDelegate {
    func commissioning(
        _ commissioning: MTRCommissioningOperation,
        completedDeviceAttestation info: MTRDeviceAttestationDeviceInfo,
        error: (any Error)?,
        completion: @escaping () -> Void
    ) {
        let proceeds = attestationCompleted(
            vendorID: info.basicInformationVendorID.uint16Value, productID: info.basicInformationProductID.uint16Value,
            error: error)
        if proceeds { completion() }
    }

    func commissioning(
        _ commissioning: MTRCommissioningOperation, failedWithError error: any Error, metrics: MTRMetrics
    ) {
        failed(with: error)
    }

    func commissioning(
        _ commissioning: MTRCommissioningOperation, succeededForNodeID nodeID: NSNumber, metrics: MTRMetrics
    ) {
        succeeded(nodeID: nodeID.uint64Value)
    }
}
