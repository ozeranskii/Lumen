import Foundation
import LumenKit

/// How Lumen writes Matter identifiers, the way Matter tools show them.
enum MatterFormat {
    /// An identifier in hexadecimal, padded to `digits`, such as `0x0A1B`.
    static func hex(_ value: some BinaryInteger, digits: Int = 4) -> String {
        let text = String(value, radix: 16, uppercase: true)
        return "0x" + String(repeating: "0", count: max(digits - text.count, 0)) + text
    }

    /// A node ID: 16 hexadecimal digits.
    static func nodeID(_ value: UInt64) -> String {
        hex(value, digits: 16)
    }

    /// A vendor and product ID pair, such as `VID 0xFFF1 · PID 0x8000`.
    static func vendorProduct(vendorID: UInt16, productID: UInt16) -> String {
        "VID \(hex(vendorID)) · PID \(hex(productID))"
    }
}

@MainActor
extension Collection<LightAccessory> {
    /// The number of lights that are on.
    var onCount: Int { count { $0.isOn } }

    /// The number of lights that are on out of all of them, such as "2/3".
    var onCountText: String { "\(onCount)/\(count)" }

    /// The same count in words, such as "2 of 3 on", for headers and VoiceOver.
    var onSummary: LocalizedStringResource { "\(onCount) of \(count) on" }
}
