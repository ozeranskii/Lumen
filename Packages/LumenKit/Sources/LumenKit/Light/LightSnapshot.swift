import Foundation
import os

/// A light's state and capabilities at one moment, for processes that don't run the
/// Matter controller, such as widgets.
///
/// The app writes snapshots to ``LightSnapshotStore`` whenever a light changes; they carry
/// only what the light itself reported.
public struct LightSnapshot: Codable, Sendable, Hashable, Identifiable {
    public let id: LightID
    public var name: String
    public var room: String?
    public var kind: LightKind
    public var capabilities: LightCapabilities
    public var isOn: Bool
    public var isReachable: Bool
    public var level: UInt8
    public var levelRange: ClosedRange<UInt8>
    public var mireds: UInt16
    public var miredsRange: ClosedRange<UInt16>
    public var colorMode: LightColorMode
    public var color: LightColor

    public init(
        id: LightID, name: String, room: String? = nil, kind: LightKind = .light,
        capabilities: LightCapabilities = [], isOn: Bool = false, isReachable: Bool = true,
        level: UInt8 = LightMath.defaultLevelRange(lighting: true).upperBound,
        levelRange: ClosedRange<UInt8> = LightMath.defaultLevelRange(lighting: true),
        mireds: UInt16 = LightMath.defaultMiredsRange.lowerBound,
        miredsRange: ClosedRange<UInt16> = LightMath.defaultMiredsRange,
        colorMode: LightColorMode = .colorTemperature, color: LightColor = LightColor(hue: 0, saturation: 0)
    ) {
        self.id = id
        self.name = name
        self.room = room
        self.kind = kind
        self.capabilities = capabilities
        self.isOn = isOn
        self.isReachable = isReachable
        self.level = level
        self.levelRange = levelRange
        self.mireds = mireds
        self.miredsRange = miredsRange
        self.colorMode = colorMode
        self.color = color
    }

    /// The brightness from 0 to 1.
    public var brightness: Double { LightMath.fraction(fromLevel: level, in: levelRange) }
    /// Where the white lies between warm (0) and cool (1).
    public var coolness: Double { LightMath.coolness(mireds: mireds, in: miredsRange) }
    /// A Boolean value that indicates whether the light currently shows a color rather than a white.
    public var showsColor: Bool { capabilities.supportsColor && colorMode == .color }

    /// Returns the snapshot after a command, as the light reports it once it has applied it.
    public func applying(_ command: LightCommand) -> LightSnapshot {
        var result = self
        switch command {
        case .power(let on):
            result.isOn = on
        case .brightness(let fraction) where capabilities.contains(.brightness):
            result.level = LightMath.level(fromFraction: fraction, in: levelRange)
            result.isOn = true
        case .kelvin(let kelvin) where capabilities.contains(.colorTemperature):
            result.mireds = LightMath.mireds(fromKelvin: kelvin, clampedTo: miredsRange)
            result.colorMode = .colorTemperature
        case .color(let color) where capabilities.supportsColor:
            result.color = color
            result.colorMode = .color
        default:
            break
        }
        return result
    }
}

extension LightSnapshot {
    @MainActor
    public init(_ light: LightAccessory) {
        self.init(
            id: light.id, name: light.name, room: light.room, kind: light.kind, capabilities: light.capabilities,
            isOn: light.isOn, isReachable: light.isReachable, level: light.level, levelRange: light.levelRange,
            mireds: light.mireds, miredsRange: light.miredsRange, colorMode: light.colorMode, color: light.color)
    }
}

/// The light snapshots in the shared user defaults, in the order Lumen lists the lights.
public struct LightSnapshotStore: Sendable {
    private let suiteName: String?
    private let key: String

    /// Creates the store of the person's lights in the App Group's user defaults.
    public init() {
        self.init(suiteName: SharedContainer.groupIdentifier)
    }

    init(suiteName: String?, key: String = "lightSnapshots") {
        self.suiteName = suiteName
        self.key = key
    }

    /// The store that widgets and controls show: the person's lights, or in a Debug build
    /// the demo's made-up lights while ``DemoWidgets`` is active.
    public static var current: LightSnapshotStore {
        #if DEBUG
            DemoWidgets().activeStore() ?? LightSnapshotStore()
        #else
            LightSnapshotStore()
        #endif
    }

    private var defaults: UserDefaults { suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    public var snapshots: [LightSnapshot] {
        guard let data = defaults.data(forKey: key) else { return [] }
        do {
            return try JSONDecoder().decode([LightSnapshot].self, from: data)
        } catch {
            Log.storage.error("Unreadable light snapshots: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    public func snapshot(for id: LightID) -> LightSnapshot? {
        snapshots.first { $0.id == id }
    }

    /// Stores the snapshots; returns `false` if they're the ones already stored.
    @discardableResult
    public func store(_ snapshots: [LightSnapshot]) -> Bool {
        guard snapshots != self.snapshots else { return false }
        do {
            defaults.set(try JSONEncoder().encode(snapshots), forKey: key)
            return true
        } catch {
            Log.storage.error("Couldn’t store light snapshots: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Replaces the stored snapshots of the given lights, keeping their order.
    public func update(_ changed: [LightSnapshot]) {
        let byID = Dictionary(changed.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        store(snapshots.map { byID[$0.id] ?? $0 })
    }

    public func removeAll() {
        defaults.removeObject(forKey: key)
    }
}
