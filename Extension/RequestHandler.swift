import LumenKit
import MatterSupport

/// Lumen's handler for the system Matter accessory setup flow.
///
/// macOS finds the accessory, checks its setup code and puts it on the home's Thread
/// network. Lumen then commissions it onto its own fabric and records the name the
/// person chose.
final class RequestHandler: MatterAddDeviceExtensionRequestHandler {
    @MainActor private static let commissioner = SystemSetupCommissioner()

    override func validateDeviceCredential(_ deviceCredential: DeviceCredential) async throws {
        // Attestation is verified during commissioning, against Lumen's PAA roots.
    }

    override func selectWiFiNetwork(from wifiScanResults: [WiFiScanResult]) async throws -> WiFiNetworkAssociation {
        .defaultSystemNetwork
    }

    override func selectThreadNetwork(from threadScanResults: [ThreadScanResult]) async throws
        -> ThreadNetworkAssociation
    {
        .defaultSystemNetwork
    }

    override func commissionDevice(
        in home: MatterAddDeviceRequest.Home?, onboardingPayload: String, commissioningID: UUID
    ) async throws {
        try await Self.commissioner.commission(onboardingPayload: onboardingPayload)
    }

    override func rooms(in home: MatterAddDeviceRequest.Home?) async -> [MatterAddDeviceRequest.Room] {
        []
    }

    override func configureDevice(named name: String, in room: MatterAddDeviceRequest.Room?) async {
        await Self.commissioner.nameLastCommissionedLight(name)
    }
}
