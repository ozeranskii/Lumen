import Foundation
import Matter

/// Builders and readers for Matter.framework data-value dictionaries (`MTRTypeKey`, `MTRValueKey`).
enum DataValue {
    static func unsigned(_ value: some BinaryInteger) -> [String: Any] {
        [MTRTypeKey: MTRUnsignedIntegerValueType, MTRValueKey: NSNumber(value: UInt64(value))]
    }

    static func boolean(_ value: Bool) -> [String: Any] {
        [MTRTypeKey: MTRBooleanValueType, MTRValueKey: NSNumber(value: value)]
    }

    static func utf8String(_ value: String) -> [String: Any] {
        [MTRTypeKey: MTRUTF8StringValueType, MTRValueKey: value]
    }

    /// An array of data values.
    static func array(_ items: [[String: Any]]) -> [String: Any] {
        [MTRTypeKey: MTRArrayValueType, MTRValueKey: items.map { [MTRDataKey: $0] }]
    }

    /// A structure whose fields have the given context tags, in the order of their tags.
    static func structure(_ fields: [UInt8: [String: Any]]) -> [String: Any] {
        [
            MTRTypeKey: MTRStructureValueType,
            MTRValueKey: fields.sorted { $0.key < $1.key }.map {
                [MTRContextTagKey: NSNumber(value: $0.key), MTRDataKey: $0.value]
            },
        ]
    }

    /// Returns the field of a structure value that has the given context tag.
    static func field(_ id: UInt64, of structure: [String: Any]?) -> [String: Any]? {
        let fields = structure?[MTRValueKey] as? [[String: Any]] ?? []
        return fields.first { ($0[MTRContextTagKey] as? NSNumber)?.uint64Value == id }?[MTRDataKey] as? [String: Any]
    }

    static var null: [String: Any] {
        [MTRTypeKey: MTRNullValueType]
    }

    static func isNull(_ dict: [String: Any]?) -> Bool {
        (dict?[MTRTypeKey] as? String) == MTRNullValueType
    }

    static func number(_ dict: [String: Any]?) -> NSNumber? {
        dict?[MTRValueKey] as? NSNumber
    }

    static func string(_ dict: [String: Any]?) -> String? {
        dict?[MTRValueKey] as? String
    }

    /// Returns the elements of an array value, such as the Descriptor cluster's server list, as numbers.
    static func numberArray(_ dict: [String: Any]?) -> [NSNumber] {
        guard let items = dict?[MTRValueKey] as? [[String: Any]] else { return [] }
        return items.compactMap { number($0[MTRDataKey] as? [String: Any]) }
    }

    /// Returns the fields of each structure in an array value, keyed by context tag, such
    /// as the Descriptor cluster's device type list.
    static func structArray(_ dict: [String: Any]?) -> [[UInt64: [String: Any]]] {
        guard let items = dict?[MTRValueKey] as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let fields = (item[MTRDataKey] as? [String: Any])?[MTRValueKey] as? [[String: Any]] else {
                return nil
            }
            var result: [UInt64: [String: Any]] = [:]
            for field in fields {
                guard let tag = field[MTRContextTagKey] as? NSNumber, let data = field[MTRDataKey] as? [String: Any]
                else { continue }
                result[tag.uint64Value] = data
            }
            return result
        }
    }

    /// Returns an expected-value entry that updates the `MTRDevice` cache before the device reports.
    static func expected(
        endpoint: UInt16, cluster: MTRClusterIDType, attribute: MTRAttributeIDType, value: [String: Any]
    ) -> [String: Any] {
        [
            MTRAttributePathKey: MTRAttributePath(
                endpointID: NSNumber(value: endpoint),
                clusterID: NSNumber(value: cluster.rawValue),
                attributeID: NSNumber(value: attribute.rawValue)
            ),
            MTRDataKey: value,
        ]
    }
}
