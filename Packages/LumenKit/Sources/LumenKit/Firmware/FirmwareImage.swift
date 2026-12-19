import CryptoKit
import Foundation
import Matter

/// A verified OTA image on disk, ready for a device to download.
struct FirmwareImage: Sendable, Equatable {
    let update: FirmwareUpdate
    let file: URL
    let size: UInt64

    /// The name devices ask for the image by in the BDX transfer. A BDX file designator
    /// holds at most 255 bytes, so it's the image's identity rather than its path.
    var designator: String { "\(update.vendorID)-\(update.productID)-\(update.softwareVersion).ota" }

    /// Downloads the update's image into a directory and verifies it.
    ///
    /// - Parameter session: The session for an image on the web; by default an ephemeral
    ///   one, which keeps no cookies or cache.
    /// - Throws: ``FirmwareError/registryUnavailable`` if the download fails, or
    ///   ``FirmwareError/imageMismatch`` if the image isn't the one published.
    static func download(
        _ update: FirmwareUpdate, into directory: URL, session: URLSession = URLSession(configuration: .ephemeral)
    ) async throws -> FirmwareImage {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "\(update.vendorID)-\(update.productID)-\(update.softwareVersion).ota")
        try? FileManager.default.removeItem(at: file)
        if update.imageURL.isFileURL {
            try FileManager.default.copyItem(at: update.imageURL, to: file)
        } else {
            let downloaded: URL
            do {
                let (location, response) = try await session.download(from: update.imageURL)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw FirmwareError.registryUnavailable }
                downloaded = location
            } catch let error as FirmwareError {
                throw error
            } catch {
                throw FirmwareError.registryUnavailable
            }
            try FileManager.default.moveItem(at: downloaded, to: file)
        }
        do {
            return try verify(file, against: update)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    /// Checks an image file against the published update: its size, its SHA-256 digest,
    /// and the vendor, product and version in its OTA header.
    ///
    /// - Throws: ``FirmwareError/imageMismatch`` if any of them differ.
    static func verify(_ file: URL, against update: FirmwareUpdate) throws -> FirmwareImage {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard update.fileSize.map({ $0 == data.count }) ?? true,
            Data(SHA256.hash(data: data)) == update.sha256,
            let header = MTROTAHeader.parse(data),
            header.vendorID.uint16Value == update.vendorID,
            header.productID.uint16Value == update.productID,
            header.softwareVersion.uint32Value == update.softwareVersion
        else { throw FirmwareError.imageMismatch }
        return FirmwareImage(update: update, file: file, size: UInt64(data.count))
    }
}

extension MTROTAHeader {
    /// The Matter OTA image file identifier, 0x1BEEF11E, as it starts an image (little-endian).
    private static let fileIdentifier: [UInt8] = [0x1E, 0xF1, 0xEE, 0x1B]

    /// Parses the header of a Matter OTA image, or returns `nil` if the data isn't one.
    ///
    /// `init(data:)` returns `nil` for data that isn't an image, which Swift doesn't
    /// expect of it, so the file identifier is checked first and the result is read as
    /// optional.
    static func parse(_ data: Data) -> MTROTAHeader? {
        guard data.count > fileIdentifier.count, data.prefix(fileIdentifier.count).elementsEqual(fileIdentifier)
        else { return nil }
        let header: MTROTAHeader? = MTROTAHeader(data: data)
        return header
    }
}
