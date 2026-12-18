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

    private var operation: MTRCommissioningOperation?
    private var continuation: CheckedContinuation<UInt64, any Error>?
    private var allowUnverifiedDevices = false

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
        guard
            let operation = MTRCommissioningOperation(
                parameters: MTRCommissioningParameters(),
                setupPayload: setupCode.payload,
                delegate: self,
                queue: .main
            )
        else { throw LumenError.invalidSetupCode }

        return try await withTimeout(timeout, throwing: LumenError.commissioningTimedOut) { @MainActor in
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    self.continuation = continuation
                    self.operation = operation
                    self.allowUnverifiedDevices = allowUnverifiedDevices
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
        operation = nil
        continuation.resume(with: result)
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
        let vendorID = info.basicInformationVendorID.uint16Value
        let productID = info.basicInformationProductID.uint16Value
        guard let error else {
            onEvent?(.attestationVerified(vendorID: vendorID, productID: productID))
            completion()
            return
        }
        onEvent?(.attestationFailed(vendorID: vendorID, productID: productID, reason: error.localizedDescription))
        guard allowUnverifiedDevices else {
            stop(with: LumenError.attestationFailed)
            return
        }
        onEvent?(.continuingUnverified)
        completion()
    }

    func commissioning(
        _ commissioning: MTRCommissioningOperation, failedWithError error: any Error, metrics: MTRMetrics
    ) {
        finish(.failure(error))
    }

    func commissioning(
        _ commissioning: MTRCommissioningOperation, succeededForNodeID nodeID: NSNumber, metrics: MTRMetrics
    ) {
        onEvent?(.succeeded)
        finish(.success(nodeID.uint64Value))
    }
}
