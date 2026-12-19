import Foundation
import Matter
import MatterSupport
import Observation
import os

/// The app's Matter controller, the Matter nodes on Lumen's fabric and their lights.
///
/// A node can have several lights, one per endpoint, as on a bridge or a light strip with
/// zones. Lumen lists each light on its own; commissioning and removal work on whole nodes.
@MainActor
@Observable
public final class MatterStack {
    /// The state of the app's Matter controller.
    public enum Status: Equatable, Sendable {
        case idle
        case starting
        case ready
        case failed(String)
    }

    public private(set) var status: Status = .idle
    /// Every light on every node, in Lumen's order.
    public private(set) var lights: [LightAccessory] = []
    /// Progress of the current or last setup-code commissioning attempt.
    public private(set) var commissioningEvents: [CommissioningEvent] = []
    public private(set) var isCommissioning = false
    public private(set) var usesSecureEnclave = false
    /// The app controller's node ID on the fabric, while the controller is running.
    public private(set) var controllerNodeID: UInt64?
    /// Devices on the local network that are ready to be commissioned, from
    /// ``startBrowsingForDevices()`` until ``stopBrowsingForDevices()``.
    public private(set) var nearbyDevices: [CommissionableDevice] = []

    /// The transition time, in seconds, for brightness, color temperature and color changes.
    public var transition: Double {
        didSet {
            settings.set(transition, forKey: LumenSettings.transition)
            for light in lights { light.transition = transition }
        }
    }

    /// A Boolean value that indicates whether lights that fail device attestation may join.
    ///
    /// The setting lives in the shared user defaults, so the setup extension follows it too.
    public var allowUnverifiedDevices: Bool {
        didSet { settings.set(allowUnverifiedDevices, forKey: LumenSettings.allowUnverifiedDevices) }
    }

    /// The nodes on Lumen's fabric, including any without lights.
    @ObservationIgnored private(set) var nodes: [MatterNode] = []
    @ObservationIgnored private var lumenController: LumenController?
    @ObservationIgnored private var browser: CommissionableBrowser?
    @ObservationIgnored private let keyStore: KeyStore
    @ObservationIgnored private let paths: AppPaths
    @ObservationIgnored private let registry: LightRegistry
    @ObservationIgnored private let settings: UserDefaults
    /// Makes the operation that adds a light with a setup code; by default, Matter.framework's.
    @ObservationIgnored var makeCommissioningOperation: Commissioner.MakeOperation?
    /// How long adding a light waits for the new node to describe its lights.
    @ObservationIgnored var lightDiscoveryTimeout: Duration = .seconds(15)
    @ObservationIgnored private lazy var firmwareUpdater = FirmwareUpdater(
        directory: paths.root.appending(path: "Firmware", directoryHint: .isDirectory),
        node: { [weak self] nodeID in self?.nodes.first { $0.nodeID == nodeID } })
    /// A Boolean value that indicates whether the stack shows the sample lights of
    /// ``demo()``, with no controller behind them.
    ///
    /// Such a stack never reaches a Matter fabric, the keychain or the network: it can't add
    /// lights, look up firmware in the Matter registry, or be reset.
    @ObservationIgnored public private(set) var isDemo = false

    public convenience init() {
        self.init(paths: .default, keyStore: KeyStore(), registry: LightRegistry(), settings: SharedContainer.defaults)
    }

    init(paths: AppPaths, keyStore: KeyStore, registry: LightRegistry, settings: UserDefaults) {
        self.paths = paths
        self.keyStore = keyStore
        self.registry = registry
        self.settings = settings
        transition = LumenSettings.transition(in: settings)
        allowUnverifiedDevices = settings.bool(forKey: LumenSettings.allowUnverifiedDevices)
    }

    // MARK: - Lifecycle

    /// Starts the controller and loads the lights; does nothing if it's already running.
    public func start() {
        switch status {
        case .starting, .ready: return
        case .idle, .failed: break
        }
        status = .starting
        do {
            let lumenController = try LumenController.start(
                role: .app, keyStore: keyStore, paths: paths, otaProvider: firmwareUpdater.provider)
            self.lumenController = lumenController
            usesSecureEnclave = lumenController.usesSecureEnclave
            controllerNodeID = lumenController.nodeID
            status = .ready
            reloadLights()
        } catch {
            Log.matter.error("Controller start failed: \(error.localizedDescription, privacy: .public)")
            status = .failed(error.localizedDescription)
        }
    }

    /// Stops the controller and saves its state, as the app quits.
    public func shutdown() {
        stopBrowsingForDevices()
        detachAll()
        lumenController?.shutdown()
        lumenController = nil
        controllerNodeID = nil
        status = .idle
    }

    /// How long a reset waits for nodes to leave Lumen's fabric before erasing it anyway.
    static let resetLeaveTimeout: Duration = .seconds(20)

    /// Erases Lumen's fabric, keys, certificates and cached devices, then starts afresh.
    ///
    /// Lumen first asks every node at once to remove its fabric, and waits up to
    /// `resetLeaveTimeout` for them, so lights that don't respond can't hold the reset up;
    /// nodes stay with their other administrators, such as Apple Home.
    public func resetEverything() async {
        guard !isDemo else { return }
        stopBrowsingForDevices()
        let leaving = nodes
        let answered = await runAll(
            leaving.map { node in { @MainActor in try? await node.leaveFabric() } },
            waitingAtMost: Self.resetLeaveTimeout)
        if answered < leaving.count {
            Log.matter.notice("Erasing the fabric; \(leaving.count - answered) nodes didn't answer in time")
        }
        for node in leaving { firmwareUpdater.cancel(nodeID: node.nodeID) }
        detachAll()
        lumenController?.shutdownAndErase()
        lumenController = nil
        keyStore.deleteAll()
        registry.removeAll()
        for role in ControllerRole.allCases {
            try? FileManager.default.removeItem(at: paths.controllerCache(for: role))
        }
        status = .idle
        start()
    }

    // MARK: - Adding lights

    /// A Boolean value that indicates whether this Mac can run the system's Matter
    /// accessory setup flow.
    public var supportsSystemSetup: Bool {
        if isDemo { return false }
        return MatterAddDeviceRequest.isSupported
    }

    /// Adds a light with the system's Matter accessory setup flow.
    ///
    /// macOS handles the QR code or setup code, Bluetooth discovery and Thread
    /// credentials, then Lumen's setup extension commissions the light onto Lumen's fabric.
    ///
    /// - Returns: The first light of the new node, or `nil` if the flow finished without
    ///   adding one or the node hasn't described its lights yet.
    /// - Throws: ``LumenError/sampleLightsOnly`` while the stack shows sample lights,
    ///   ``LumenError/controllerNotRunning``, or the error MatterSupport reports, including
    ///   when the person cancels.
    @discardableResult
    public func addLightWithSystemSetup() async throws -> LightAccessory? {
        guard !isDemo else { throw LumenError.sampleLightsOnly }
        guard status == .ready, supportsSystemSetup else { throw LumenError.controllerNotRunning }
        let known = Set(nodes.map(\.nodeID))
        let name = Self.appName
        let request = MatterAddDeviceRequest(topology: .init(ecosystemName: name, homes: [.init(displayName: name)]))
        try await request.perform()
        reloadLights()
        guard let node = nodes.first(where: { !known.contains($0.nodeID) }) else { return nil }
        return await firstLight(of: node)
    }

    /// Adds a light that's already on a Thread network with another administrator.
    ///
    /// The other administrator, such as Apple Home, shows the code after "Turn On
    /// Pairing Mode" (Matter Multi-Admin).
    ///
    /// - Returns: The first light of the new node, or `nil` if the node hasn't described
    ///   its lights yet; they appear in ``lights`` once it does.
    /// - Throws: ``LumenError/sampleLightsOnly`` while the stack shows sample lights,
    ///   ``LumenError/controllerNotRunning``, ``LumenError/commissioningInProgress``, or a
    ///   commissioning error.
    @discardableResult
    public func addLight(setupCode: SetupCode) async throws -> LightAccessory? {
        guard !isDemo else { throw LumenError.sampleLightsOnly }
        guard let lumenController else { throw LumenError.controllerNotRunning }
        guard !isCommissioning else { throw LumenError.commissioningInProgress }

        isCommissioning = true
        commissioningEvents = []
        defer { isCommissioning = false }

        let commissioner = Commissioner(makeOperation: makeCommissioningOperation)
        commissioner.onEvent = { [weak self] event in self?.commissioningEvents.append(event) }
        let nodeID = try await commissioner.commission(
            controller: lumenController.controller,
            setupCode: setupCode,
            allowUnverifiedDevices: allowUnverifiedDevices
        )
        registry.add(nodeID)
        let node = makeNode(nodeID: nodeID, controller: lumenController.controller)
        nodes.append(node)
        updateLights()
        return await firstLight(of: node)
    }

    /// Waits until a new node describes its lights, which takes a moment after
    /// commissioning while `MTRDevice` primes its cache.
    private func firstLight(of node: MatterNode) async -> LightAccessory? {
        try? await withTimeout(lightDiscoveryTimeout, throwing: CancellationError()) { @MainActor in
            for await light in Observations({ node.lights.first }) where light != nil { return light }
            return nil
        }
    }

    /// The app's name as the system shows it, for the ecosystem and home in the system
    /// setup flow.
    private static var appName: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleDisplayName"] as? String ?? info?[kCFBundleNameKey as String] as? String ?? "Lumen"
    }

    /// Starts filling ``nearbyDevices`` with devices on the network that are ready to be
    /// commissioned.
    public func startBrowsingForDevices() {
        guard let controller = lumenController?.controller else { return }
        let browser = browser ?? CommissionableBrowser(controller: controller)
        browser.onChange = { [weak self] devices in self?.nearbyDevices = devices }
        browser.start()
        self.browser = browser
    }

    /// Stops browsing and empties ``nearbyDevices``.
    public func stopBrowsingForDevices() {
        browser?.stop()
        browser = nil
    }

    // MARK: - Firmware

    /// Looks for a newer firmware version for the light's node in the Matter registry;
    /// ``LightAccessory/firmwareStatus`` has the answer.
    public func checkForFirmwareUpdate(_ light: LightAccessory) async {
        guard light.supportsFirmwareUpdates else { return }
        await checkForFirmwareUpdate(on: light.node)
    }

    func checkForFirmwareUpdate(on node: MatterNode) async {
        if isDemo { return await DemoFirmware.check(node) }
        await firmwareUpdater.check(node)
    }

    /// Installs the available firmware update on the light's node.
    ///
    /// Lumen downloads the image, checks it against the registry, and sends it to the node,
    /// which installs it and restarts. ``LightAccessory/firmwareStatus`` follows the update;
    /// Lumen needs to stay open until the node has the image.
    public func installFirmwareUpdate(_ light: LightAccessory) async {
        guard light.supportsFirmwareUpdates else { return }
        await installFirmwareUpdate(on: light.node)
    }

    func installFirmwareUpdate(on node: MatterNode) async {
        guard case .available(let update) = node.firmware else { return }
        if isDemo { return await DemoFirmware.install(update, on: node) }
        guard let lumenController else { return }
        await firmwareUpdater.install(
            update, on: node, providerNodeID: lumenController.nodeID, vendorID: FabricIdentity.vendorID)
    }

    /// The names of the devices whose firmware update is under way, each device once.
    ///
    /// Lumen sends the image to the device, so quitting Lumen stops these updates.
    public var devicesUpdatingFirmware: [String] {
        var nodes = Set<ObjectIdentifier>()
        return lights.filter { light in
            light.firmwareStatus.isInProgress && nodes.insert(ObjectIdentifier(light.node)).inserted
        }
        .map(\.deviceName)
    }

    // MARK: - Removing lights

    /// Removes Lumen's fabric from the light's node and forgets the node.
    ///
    /// The whole node leaves Lumen, with every light on it: Matter fabrics belong to
    /// nodes, not to endpoints. ``LightAccessory/siblings`` lists the other lights that go.
    ///
    /// - Parameters:
    ///   - light: A light on the node to remove.
    ///   - force: Whether to forget the node even if it doesn't confirm the removal,
    ///     which leaves Lumen's fabric on the node until it's reset.
    /// - Throws: The node's error if it doesn't confirm the removal and `force` is `false`.
    public func remove(_ light: LightAccessory, force: Bool = false) async throws {
        let node = light.node
        do {
            try await node.leaveFabric()
        } catch let error where force {
            Log.matter.error("RemoveFabric failed; forgetting anyway: \(error.localizedDescription, privacy: .public)")
        }
        firmwareUpdater.cancel(nodeID: node.nodeID)
        node.detach()
        lumenController?.controller.forgetDevice(withNodeID: NSNumber(value: node.nodeID))
        registry.remove(node.nodeID)
        nodes.removeAll { $0 === node }
        updateLights()
    }

    // MARK: - Loading lights

    /// Adds nodes that the setup extension commissioned since the last load, and applies
    /// the stored order, rooms and names.
    public func reloadLights() {
        guard let controller = lumenController?.controller else { return }
        for nodeID in controller.nodesWithStoredData.map(\.uint64Value).sorted() { registry.add(nodeID) }
        let known = Set(nodes.map(\.nodeID))
        for nodeID in registry.nodeIDs where !known.contains(nodeID) {
            nodes.append(makeNode(nodeID: nodeID, controller: controller))
        }
        updateLights()
    }

    /// Collects the lights of every node, records new ones and applies Lumen's order,
    /// rooms and names.
    private func updateLights() {
        let nodeOrder = registry.nodeIDs
        let all = nodes.sorted {
            (nodeOrder.firstIndex(of: $0.nodeID) ?? .max) < (nodeOrder.firstIndex(of: $1.nodeID) ?? .max)
        }
        .flatMap(\.lights)
        for light in all { registry.adopt(light.id) }
        let order = registry.lightIDs
        let rooms = registry.rooms
        let names = registry.names
        for light in all {
            light.room = rooms[light.id]
            light.customName = names[light.id]
            light.transition = transition
        }
        lights = all.sorted { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
    }

    private func detachAll() {
        for node in nodes { node.detach() }
        nodes = []
        lights = []
    }

    // MARK: - Names, order and rooms

    /// Renames a light.
    ///
    /// A light that has a node to itself stores the name in the node's `NodeLabel`, so
    /// every Matter controller shows it. Lumen keeps the names of lights that share a
    /// node, since Matter has no name per endpoint. A blank name restores the default.
    public func rename(_ light: LightAccessory, to name: String) {
        if light.sharesNode {
            registry.setName(name, for: light.id)
            light.customName = registry.names[light.id]
        } else {
            light.node.rename(name)
        }
    }

    /// The names of the rooms that have lights, in alphabetical order.
    public var rooms: [String] {
        Set(lights.compactMap(\.room)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The lights in a room, in Lumen's order.
    public func lights(in room: String) -> [LightAccessory] {
        lights.filter { $0.room == room }
    }

    /// Moves lights in the list, with the offsets that SwiftUI's `onMove` reports.
    public func moveLights(fromOffsets source: IndexSet, toOffset destination: Int) {
        lights.moveSubranges(RangeSet(source, within: lights), to: destination)
        registry.setOrder(lights.map(\.id))
    }

    /// Puts a light in a room, or takes it out of its room when `room` is `nil` or blank.
    public func setRoom(_ room: String?, for light: LightAccessory) {
        registry.setRoom(room, for: light.id)
        light.room = registry.rooms[light.id]
    }

    /// Writes the name chosen in the system setup flow to the node, and forgets it once
    /// the node reports it.
    private func applyPendingName(to node: MatterNode) {
        guard let name = registry.pendingNames[node.nodeID] else { return }
        if node.nodeLabel == name {
            registry.setPendingName(nil, for: node.nodeID)
        } else if node.reachability == .reachable {
            node.rename(name)
        }
    }

    private func makeNode(nodeID: UInt64, controller: MTRDeviceController) -> MatterNode {
        makeNode(MatterNode(nodeID: nodeID, controller: controller))
    }

    private func makeNode(_ node: MatterNode) -> MatterNode {
        node.onLightsChanged = { [weak self] in self?.updateLights() }
        node.onUpdate = { [weak self, weak node] in
            guard let self, let node else { return }
            applyPendingName(to: node)
        }
        return node
    }

    // MARK: - Group control

    /// A Boolean value that indicates whether at least one light is on.
    public var anyOn: Bool { lights.contains { $0.isOn } }

    public func light(withID id: LightID) -> LightAccessory? {
        lights.first { $0.id == id }
    }

    /// What at least one light, or one light in `room`, can do.
    public func capabilities(in room: String? = nil) -> LightCapabilities {
        (room.map(lights(in:)) ?? lights).capabilities
    }

    /// Turns every reachable light, or every reachable light in `room`, on or off.
    ///
    /// The commands go out concurrently. Matter.framework has no public API for group
    /// (multicast) commands, so each light gets its own.
    public func setAll(on: Bool, room: String? = nil) async {
        await withTaskGroup { group in
            for light in targets(room) { group.addTask { await light.setPower(on) } }
        }
    }

    /// Applies a scene to every reachable light, or every reachable light in `room`.
    public func applyToAll(_ scene: LightScene, room: String? = nil) async {
        await withTaskGroup { group in
            for light in targets(room) { group.addTask { await light.apply(scene) } }
        }
    }

    private func targets(_ room: String?) -> [LightAccessory] {
        (room.map(lights(in:)) ?? lights).filter(\.isReachable)
    }
}

extension MatterStack {
    /// A stack of made-up lights on simulated connections, for Lumen's sample lights,
    /// screenshots and previews; see ``DemoHome``.
    ///
    /// It never starts a Matter controller, so it reaches no network, fabric or keychain;
    /// ``isDemo`` is `true`. Lumen's order, rooms and settings for the demo live in a user
    /// defaults domain of their own, cleared each time, so the person's lights and settings
    /// stay as they were.
    public static func demo() -> MatterStack {
        let domain = "\(SharedContainer.identifier).demo"
        UserDefaults.standard.removePersistentDomain(forName: domain)
        let defaults = UserDefaults(suiteName: domain) ?? .standard
        let stack = MatterStack(
            paths: AppPaths(root: URL.temporaryDirectory.appending(path: domain, directoryHint: .isDirectory)),
            keyStore: KeyStore(service: domain),
            registry: LightRegistry(defaults: defaults),
            settings: defaults
        )
        stack.loadDemo()
        return stack
    }

    private func loadDemo() {
        isDemo = true
        status = .ready
        for (index, light) in DemoHome.lights.enumerated() {
            let nodeID = DemoHome.nodeID(at: index)
            registry.add(nodeID)
            nodes.append(
                makeNode(MatterNode(nodeID: nodeID, connection: DemoHome.connection(for: light, at: index))))
            registry.setRoom(light.room, for: LightID(nodeID: nodeID, endpoint: DemoHome.lightEndpointID))
        }
        updateLights()
    }
}

/// Keys of the settings that the app and the setup extension share.
enum LumenSettings {
    static let allowUnverifiedDevices = "allowUnverifiedDevices"
    static let transition = "transition"
    /// The transition time, in seconds, until the person chooses one.
    static let defaultTransition = TransitionPreset.standard.seconds

    /// The transition time the person chose, in seconds.
    static func transition(in settings: UserDefaults) -> Double {
        settings.object(forKey: transition) as? Double ?? defaultTransition
    }
}
