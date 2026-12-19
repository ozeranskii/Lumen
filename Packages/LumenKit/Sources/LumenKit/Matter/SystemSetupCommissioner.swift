import Foundation
import Matter
import os

/// The commissioning that Lumen's MatterSupport extension performs.
///
/// During `MatterAddDeviceRequest`, macOS discovers the accessory, joins it to the
/// Thread network and opens a commissioning window; it then hands the extension an
/// onboarding payload for that window. This type adds the accessory to Lumen's fabric
/// with the extension's own controller identity and records it in the shared
/// registry, where the app picks it up.
@MainActor
public final class SystemSetupCommissioner {
    private let keyStore: KeyStore
    private let paths: AppPaths
    private let registry: LightRegistry
    private let settings: UserDefaults
    private let makeOperation: Commissioner.MakeOperation?
    private var lastNodeID: UInt64?

    public convenience init() {
        self.init(keyStore: KeyStore(), paths: .default, registry: LightRegistry(), settings: SharedContainer.defaults)
    }

    init(
        keyStore: KeyStore, paths: AppPaths, registry: LightRegistry, settings: UserDefaults,
        makeOperation: Commissioner.MakeOperation? = nil
    ) {
        self.keyStore = keyStore
        self.paths = paths
        self.registry = registry
        self.settings = settings
        self.makeOperation = makeOperation
    }

    /// Commissions the accessory that an onboarding payload describes.
    ///
    /// - Returns: The node ID the accessory received.
    /// - Throws: ``LumenError/invalidSetupCode``, ``LumenError/fabricMissing`` if the app
    ///   hasn't created Lumen's fabric yet, or a commissioning error.
    @discardableResult
    public func commission(onboardingPayload: String) async throws -> UInt64 {
        guard let setupCode = SetupCode(onboardingPayload) else { throw LumenError.invalidSetupCode }
        let lumenController = try LumenController.start(role: .setupExtension, keyStore: keyStore, paths: paths)
        defer { lumenController.shutdown() }

        let commissioner = Commissioner(makeOperation: makeOperation)
        commissioner.onEvent = { event in Log.matter.info("Setup: \(String(describing: event), privacy: .public)") }
        let nodeID = try await commissioner.commission(
            controller: lumenController.controller,
            setupCode: setupCode,
            allowUnverifiedDevices: settings.bool(forKey: LumenSettings.allowUnverifiedDevices)
        )
        registry.add(nodeID)
        lastNodeID = nodeID
        return nodeID
    }

    /// Records the name chosen in the system setup flow for the last commissioned light.
    ///
    /// The app writes it to the light's `NodeLabel` the next time it loads its lights.
    public func nameLastCommissionedLight(_ name: String) {
        guard let lastNodeID, !name.isEmpty else { return }
        registry.setPendingName(name, for: lastNodeID)
    }
}
