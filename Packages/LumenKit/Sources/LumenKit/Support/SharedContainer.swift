import Foundation

/// Storage shared by the app and its MatterSupport extension.
enum SharedContainer {
    /// The App Group identifier.
    ///
    /// Each target's Info.plist carries it under `LumenAppGroup`, set at build time so it
    /// always has the signing team's prefix.
    static var groupIdentifier: String? {
        Bundle.main.object(forInfoDictionaryKey: "LumenAppGroup") as? String
    }

    /// The identifier that names Lumen's keychain service and logging subsystem.
    ///
    /// Each target's Info.plist carries it under `LumenIdentifier`, set from the
    /// `LUMEN_BUNDLE_ID` build setting, so the app and its setup extension share it although
    /// their bundle identifiers differ. Falls back to the process's bundle identifier, as in
    /// tests.
    static let identifier: String =
        Bundle.main.object(forInfoDictionaryKey: "LumenIdentifier") as? String
        ?? Bundle.main.bundleIdentifier ?? "LumenKit"

    /// The user defaults that both processes read and write.
    static var defaults: UserDefaults {
        groupIdentifier.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }
}

/// A record of the Matter nodes on Lumen's fabric and of Lumen's own data about their
/// lights, kept in the shared user defaults.
///
/// Either process can commission a node, so both record it here. The order of
/// ``lightIDs`` is the order Lumen lists the lights in. Rooms are Lumen's own, as are the
/// names of lights that share a node: Matter has no attribute for either. Names chosen in
/// the system setup flow wait here until the app writes them to the nodes.
struct LightRegistry {
    private let defaults: UserDefaults
    private static let nodesKey = "knownNodeIDs"
    private static let pendingNamesKey = "pendingNodeLabels"
    private static let lightsKey = "lightIDs"
    private static let roomsKey = "lightRooms"
    private static let namesKey = "lightNames"

    init(defaults: UserDefaults = SharedContainer.defaults) {
        self.defaults = defaults
    }

    // MARK: - Nodes

    var nodeIDs: [UInt64] {
        (defaults.stringArray(forKey: Self.nodesKey) ?? []).compactMap { UInt64($0) }
    }

    func add(_ nodeID: UInt64) {
        let ids = nodeIDs
        guard !ids.contains(nodeID) else { return }
        defaults.set((ids + [nodeID]).map(String.init), forKey: Self.nodesKey)
    }

    /// Forgets a node and everything Lumen stores about its lights.
    func remove(_ nodeID: UInt64) {
        defaults.set(nodeIDs.filter { $0 != nodeID }.map(String.init), forKey: Self.nodesKey)
        let lights = lightIDs.filter { $0.nodeID == nodeID }
        defaults.set(lightIDs.filter { $0.nodeID != nodeID }.map(\.description), forKey: Self.lightsKey)
        for id in lights {
            setRoom(nil, for: id)
            setName(nil, for: id)
        }
        setPendingName(nil, for: nodeID)
    }

    func removeAll() {
        for key in [Self.nodesKey, Self.pendingNamesKey, Self.lightsKey, Self.roomsKey, Self.namesKey] {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Lights

    /// The lights Lumen has seen, in the order it lists them.
    var lightIDs: [LightID] {
        (defaults.stringArray(forKey: Self.lightsKey) ?? []).compactMap(LightID.init)
    }

    /// Records a light the first time Lumen sees it, after the lights it already knows.
    func adopt(_ id: LightID) {
        let ids = lightIDs
        guard !ids.contains(id) else { return }
        defaults.set((ids + [id]).map(\.description), forKey: Self.lightsKey)
    }

    /// Stores a new order for the lights.
    ///
    /// Lights missing from `order` keep their relative order after the ones in it.
    func setOrder(_ order: [LightID]) {
        let rest = lightIDs.filter { !order.contains($0) }
        defaults.set((order + rest).map(\.description), forKey: Self.lightsKey)
    }

    /// The room of each light that has one.
    var rooms: [LightID: String] {
        decoded(Self.roomsKey)
    }

    /// Puts a light in a room, or takes it out of its room when `room` is `nil` or blank.
    func setRoom(_ room: String?, for id: LightID) {
        update(Self.roomsKey) { $0[id.description] = Self.trimmed(room) }
    }

    /// The names Lumen keeps for lights that share a node.
    var names: [LightID: String] {
        decoded(Self.namesKey)
    }

    /// Stores a light's name, or clears it when `name` is `nil` or blank.
    func setName(_ name: String?, for id: LightID) {
        update(Self.namesKey) { $0[id.description] = Self.trimmed(name) }
    }

    // MARK: - Pending names

    /// Names chosen during system setup that haven't been written to the nodes yet.
    var pendingNames: [UInt64: String] {
        let raw = defaults.dictionary(forKey: Self.pendingNamesKey) as? [String: String] ?? [:]
        return Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in UInt64(key).map { ($0, value) } })
    }

    /// Stores a name to write to a node, or clears it when `name` is `nil`.
    func setPendingName(_ name: String?, for nodeID: UInt64) {
        update(Self.pendingNamesKey) { $0[String(nodeID)] = name }
    }

    // MARK: - Storage

    private static func trimmed(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    // Property lists need string keys, so light IDs are stored in their string form.
    private func decoded(_ key: String) -> [LightID: String] {
        let raw = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        return Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in LightID(key).map { ($0, value) } })
    }

    private func update(_ key: String, _ change: (inout [String: String]) -> Void) {
        var raw = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        change(&raw)
        defaults.set(raw, forKey: key)
    }
}
