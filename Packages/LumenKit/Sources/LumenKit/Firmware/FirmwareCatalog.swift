import Foundation

/// Finds published firmware for Matter devices in the CSA Distributed Compliance Ledger.
///
/// Manufacturers record each certified software version of a product in the ledger's model
/// versions, with the image's address (`otaUrl`), size and checksum when they publish it
/// for updates over the air. Lumen reads the public REST interface of the ledger's
/// observer nodes and sends nothing but the product's vendor ID, product ID and version
/// numbers, only when the person asks Lumen to check.
struct FirmwareCatalog: Sendable {
    /// The ledger's public REST interface for model information.
    static let ledger = URL(string: "https://on.dcl.csa-iot.org/dcl/model")!
    /// How many of the newest versions Lumen looks at before giving up.
    static let versionsToTry = 5

    /// Fetches a URL; returns the body and the HTTP status code.
    typealias Fetch = @Sendable (URL) async throws -> (Data, Int)

    private let fetch: Fetch

    init(fetch: @escaping Fetch = FirmwareCatalog.fetchFromNetwork) {
        self.fetch = fetch
    }

    /// Returns the newest published version that applies to the installed one, or `nil`
    /// if the ledger has no newer version with an image.
    ///
    /// A version counts only if the ledger marks it valid, gives an HTTPS image address
    /// with a SHA-256 checksum, and its applicable range includes the installed version.
    ///
    /// - Throws: ``FirmwareError/registryUnavailable`` if the ledger can't be read.
    func latestUpdate(vendorID: UInt16, productID: UInt16, installedVersion: UInt32) async throws -> FirmwareUpdate? {
        let product = Self.ledger.appending(path: "versions/\(vendorID)/\(productID)")
        guard let list: VersionList = try await decode(product) else { return nil }
        let newer = list.modelVersions.softwareVersions.filter { $0 > installedVersion }.sorted(by: >)
        for version in newer.prefix(Self.versionsToTry) {
            guard let entry: VersionEntry = try await decode(product.appending(path: "\(version)")) else { continue }
            if let update = entry.modelVersion.update(vendorID: vendorID, productID: productID, from: installedVersion)
            {
                return update
            }
        }
        return nil
    }

    /// Decodes a ledger answer, or returns `nil` when the ledger has no such record.
    private func decode<Value: Decodable>(_ url: URL) async throws -> Value? {
        let (data, status) = try await fetch(url)
        if status == 404 { return nil }
        guard status == 200 else { throw FirmwareError.registryUnavailable }
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            throw FirmwareError.registryUnavailable
        }
    }

    /// Fetches over an ephemeral session, which keeps no cookies or cache.
    static let fetchFromNetwork = fetch(with: URLSession(configuration: .ephemeral))

    /// Returns a fetch that asks for JSON over the given session.
    ///
    /// - Throws: ``FirmwareError/registryUnavailable`` when the request fails.
    static func fetch(with session: URLSession) -> Fetch {
        { url in
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            do {
                let (data, response) = try await session.data(for: request)
                return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
            } catch {
                throw FirmwareError.registryUnavailable
            }
        }
    }

    // MARK: - Ledger records

    private struct VersionList: Decodable {
        struct Versions: Decodable { let softwareVersions: [UInt32] }
        let modelVersions: Versions
    }

    private struct VersionEntry: Decodable {
        let modelVersion: ModelVersion
    }

    /// A model version as the ledger stores it; `otaFileSize` is a string there.
    struct ModelVersion: Decodable {
        let softwareVersion: UInt32
        let softwareVersionString: String
        let softwareVersionValid: Bool
        let otaUrl: String?
        let otaFileSize: String?
        let otaChecksum: String?
        let otaChecksumType: Int?
        let minApplicableSoftwareVersion: UInt32?
        let maxApplicableSoftwareVersion: UInt32?
        let releaseNotesUrl: String?

        /// The checksum type the ledger uses for SHA-256, from the IANA Named Information
        /// Hash Algorithm Registry.
        static let sha256ChecksumType = 1

        /// Returns the update the version offers to a device on the installed version, or
        /// `nil` if it offers none Lumen can verify.
        func update(vendorID: UInt16, productID: UInt16, from installed: UInt32) -> FirmwareUpdate? {
            guard softwareVersionValid, softwareVersion > installed,
                let otaUrl, let url = URL(string: otaUrl), url.scheme == "https",
                otaChecksumType == Self.sha256ChecksumType,
                let otaChecksum, let sha256 = Data(base64Encoded: otaChecksum), sha256.count == 32,
                (minApplicableSoftwareVersion ?? 0) <= installed,
                installed <= (maxApplicableSoftwareVersion ?? .max)
            else { return nil }
            return FirmwareUpdate(
                vendorID: vendorID, productID: productID, softwareVersion: softwareVersion,
                softwareVersionString: softwareVersionString, imageURL: url,
                fileSize: otaFileSize.flatMap(Int.init), sha256: sha256,
                releaseNotesURL: releaseNotesUrl.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil })
        }
    }
}
