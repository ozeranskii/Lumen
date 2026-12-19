import Foundation
import Matter

/// A value decoded from a Matter.framework data-value dictionary, whatever its type.
///
/// Diagnostics show every attribute a device reports, so values are decoded by their
/// data-value type (`MTRTypeKey`) rather than by knowing each attribute in advance.
public enum MatterValue: Sendable, Hashable {
    case null
    case boolean(Bool)
    case signed(Int64)
    case unsigned(UInt64)
    case floatingPoint(Double)
    case string(String)
    case bytes(Data)
    /// A structure's fields, in the order the device sent them.
    case structure([Field])
    case array([MatterValue])

    /// A structure field, identified by its context tag.
    public struct Field: Sendable, Hashable {
        public let tag: UInt64
        public let value: MatterValue

        public init(tag: UInt64, value: MatterValue) {
            self.tag = tag
            self.value = value
        }
    }

    /// Decodes a data-value dictionary; `nil` if its type is unknown.
    public init?(dataValue: [String: Any]) {
        guard let type = dataValue[MTRTypeKey] as? String else { return nil }
        let value = dataValue[MTRValueKey]
        switch type {
        case MTRNullValueType:
            self = .null
        case MTRBooleanValueType:
            guard let number = value as? NSNumber else { return nil }
            self = .boolean(number.boolValue)
        case MTRSignedIntegerValueType:
            guard let number = value as? NSNumber else { return nil }
            self = .signed(number.int64Value)
        case MTRUnsignedIntegerValueType:
            guard let number = value as? NSNumber else { return nil }
            self = .unsigned(number.uint64Value)
        case MTRFloatValueType, MTRDoubleValueType:
            guard let number = value as? NSNumber else { return nil }
            self = .floatingPoint(number.doubleValue)
        case MTRUTF8StringValueType:
            guard let string = value as? String else { return nil }
            self = .string(string)
        case MTROctetStringValueType:
            guard let data = value as? Data else { return nil }
            self = .bytes(data)
        case MTRStructureValueType:
            guard let items = value as? [[String: Any]] else { return nil }
            self = .structure(
                items.compactMap { item in
                    guard let tag = item[MTRContextTagKey] as? NSNumber,
                        let data = item[MTRDataKey] as? [String: Any],
                        let decoded = MatterValue(dataValue: data)
                    else { return nil }
                    return Field(tag: tag.uint64Value, value: decoded)
                })
        case MTRArrayValueType:
            guard let items = value as? [[String: Any]] else { return nil }
            self = .array(
                items.compactMap { item in
                    (item[MTRDataKey] as? [String: Any]).flatMap(MatterValue.init(dataValue:))
                })
        default:
            return nil
        }
    }

    /// The value of the structure field with the given context tag.
    public subscript(tag: UInt64) -> MatterValue? {
        guard case .structure(let fields) = self else { return nil }
        return fields.first { $0.tag == tag }?.value
    }

    /// The value as an unsigned integer, if it is a non-negative integer.
    public var unsignedValue: UInt64? {
        switch self {
        case .unsigned(let value): value
        case .signed(let value) where value >= 0: UInt64(value)
        default: nil
        }
    }

    /// The value as a signed integer, if it is an integer that fits.
    public var signedValue: Int64? {
        switch self {
        case .signed(let value): value
        case .unsigned(let value): Int64(exactly: value)
        default: nil
        }
    }

    public var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    public var boolValue: Bool? {
        guard case .boolean(let value) = self else { return nil }
        return value
    }

    public var arrayValue: [MatterValue]? {
        guard case .array(let values) = self else { return nil }
        return values
    }

    public var bytesValue: Data? {
        guard case .bytes(let value) = self else { return nil }
        return value
    }
}

extension MatterValue: CustomStringConvertible {
    /// A compact, single-line rendering, such as `[{0: 0x0100, 1: 3}]` for a device type list.
    ///
    /// Integers show in decimal, and other numbers with a decimal point whatever the
    /// locale; byte strings in hexadecimal, shortened when long.
    public var description: String {
        switch self {
        case .null: "null"
        case .boolean(let value): value ? "true" : "false"
        case .signed(let value): String(value)
        case .unsigned(let value): String(value)
        case .floatingPoint(let value):
            // Always with a decimal point: a decimal comma would read as a field separator.
            value.formatted(.number.precision(.significantDigits(1...6)).locale(Locale(identifier: "en_US_POSIX")))
        case .string(let value): "\"\(value)\""
        case .bytes(let data): Self.hex(data)
        case .structure(let fields): "{" + fields.map { "\($0.tag): \($0.value)" }.joined(separator: ", ") + "}"
        case .array(let values): "[" + values.map(\.description).joined(separator: ", ") + "]"
        }
    }

    /// The number of bytes shown before a byte string is shortened.
    static let shownByteCount = 16

    static func hex(_ data: Data) -> String {
        let shown = data.prefix(shownByteCount).map { String(format: "%02X", $0) }.joined()
        return data.count > shownByteCount ? "0x\(shown)… (\(data.count) bytes)" : "0x\(shown)"
    }
}
