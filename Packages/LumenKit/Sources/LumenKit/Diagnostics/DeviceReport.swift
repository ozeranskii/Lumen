import Foundation
import Matter

extension DeviceSnapshot {
    /// The snapshot as plain text, one line per endpoint, cluster and attribute, for
    /// pasting into a bug report.
    ///
    /// Values that identify the physical device or carry its credentials are replaced with
    /// `redacted`; see ``isRedacted(attribute:in:)``.
    public var reportText: String {
        var lines: [String] = []
        for endpoint in endpoints {
            let types = endpoint.deviceTypes.map { type in
                type.revision.map { "\(type.name) (rev \($0))" } ?? type.name
            }
            lines.append("Endpoint \(endpoint.id): " + types.joined(separator: ", "))
            for cluster in endpoint.clusters {
                var header = "  \(cluster.name) [\(Self.hexID(cluster.id))]"
                if let revision = cluster.revision { header += " rev \(revision)" }
                if let featureMap = cluster.featureMap { header += " features " + String(format: "0x%X", featureMap) }
                lines.append(header)
                for attribute in cluster.attributes {
                    let value =
                        Self.isRedacted(attribute: attribute.id, in: cluster.id)
                        ? "redacted" : attribute.value.description
                    lines.append("    \(attribute.name): \(value)")
                }
                if !cluster.acceptedCommands.isEmpty {
                    lines.append("    Commands: " + cluster.acceptedCommands.joined(separator: ", "))
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// A Boolean value that indicates whether the report leaves out the attribute's value:
    /// serial numbers and unique IDs, which identify the physical device, and operational
    /// certificates.
    public static func isRedacted(attribute: UInt32, in cluster: UInt32) -> Bool {
        redactedAttributes[cluster]?.contains(attribute) ?? false
    }

    private static let redactedAttributes: [UInt32: Set<UInt32>] = [
        MTRClusterIDType.basicInformationID.rawValue: [
            MTRAttributeIDType.clusterBasicInformationAttributeSerialNumberID.rawValue,
            MTRAttributeIDType.clusterBasicInformationAttributeUniqueIDID.rawValue,
        ],
        MTRClusterIDType.bridgedDeviceBasicInformationID.rawValue: [
            MTRAttributeIDType.clusterBridgedDeviceBasicInformationAttributeSerialNumberID.rawValue,
            MTRAttributeIDType.clusterBridgedDeviceBasicInformationAttributeUniqueIDID.rawValue,
        ],
        MTRClusterIDType.operationalCredentialsID.rawValue: [
            MTRAttributeIDType.clusterOperationalCredentialsAttributeNOCsID.rawValue,
            MTRAttributeIDType.clusterOperationalCredentialsAttributeTrustedRootCertificatesID.rawValue,
        ],
    ]
}
