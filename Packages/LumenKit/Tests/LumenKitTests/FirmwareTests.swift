import CryptoKit
import Foundation
import Testing

@testable import LumenKit

/// The test OTA image: vendor 0xFFF1, product 0x8001, version 2.
private let testImage = Bundle.module.url(forResource: "test-image", withExtension: "ota")!

private func testUpdate(sha256: Data? = nil, fileSize: Int? = nil, version: UInt32 = 2) throws -> FirmwareUpdate {
    let data = try Data(contentsOf: testImage)
    return FirmwareUpdate(
        vendorID: 0xFFF1, productID: 0x8001, softwareVersion: version, softwareVersionString: "2.0",
        imageURL: testImage, fileSize: fileSize ?? data.count, sha256: sha256 ?? Data(SHA256.hash(data: data)),
        releaseNotesURL: nil)
}

@Suite("Firmware catalog")
struct FirmwareCatalogTests {
    /// A ledger with versions 1, 2 and 3 of product 4874/80; each test describes version 3.
    private func catalog(version3: String, requests: Requests = Requests()) -> FirmwareCatalog {
        FirmwareCatalog { url in
            requests.append(url.path())
            switch url.path() {
            case "/dcl/model/versions/4874/80":
                return (Data(#"{"modelVersions":{"vid":4874,"pid":80,"softwareVersions":[1,2,3]}}"#.utf8), 200)
            case "/dcl/model/versions/4874/80/3":
                return (Data(#"{"modelVersion":{\#(version3)}}"#.utf8), 200)
            default:
                return (Data(#"{"code":5,"message":"not found"}"#.utf8), 404)
            }
        }
    }

    private static let checksum = Data(repeating: 7, count: 32).base64EncodedString()

    private static func version3(_ extra: String = "") -> String {
        """
        "vid":4874,"pid":80,"softwareVersion":3,"softwareVersionString":"3.0","cdVersionNumber":1,
        "softwareVersionValid":true,"otaUrl":"https://example.com/3.ota","otaFileSize":"1024",
        "otaChecksum":"\(checksum)","otaChecksumType":1,"releaseNotesUrl":"https://example.com/notes"\(extra)
        """
    }

    @Test func findsTheNewestApplicableVersion() async throws {
        let update = try #require(
            try await catalog(version3: Self.version3()).latestUpdate(
                vendorID: 4874, productID: 80, installedVersion: 1))
        #expect(update.softwareVersion == 3)
        #expect(update.softwareVersionString == "3.0")
        #expect(update.imageURL == URL(string: "https://example.com/3.ota"))
        #expect(update.fileSize == 1024)
        #expect(update.sha256 == Data(repeating: 7, count: 32))
        #expect(update.releaseNotesURL == URL(string: "https://example.com/notes"))
    }

    @Test func reportsNothingForTheNewestInstalledVersion() async throws {
        let requests = Requests()
        let update = try await catalog(version3: Self.version3(), requests: requests)
            .latestUpdate(vendorID: 4874, productID: 80, installedVersion: 3)
        #expect(update == nil)
        #expect(requests.paths == ["/dcl/model/versions/4874/80"])
    }

    @Test(arguments: [
        #","minApplicableSoftwareVersion":2"#,
        #","maxApplicableSoftwareVersion":0"#,
    ])
    func skipsAVersionThatDoesNotApplyToTheInstalledOne(range: String) async throws {
        // Version 2 has no record, so nothing applies to version 1.
        let update = try await catalog(version3: Self.version3(range))
            .latestUpdate(vendorID: 4874, productID: 80, installedVersion: 1)
        #expect(update == nil)
    }

    @Test(arguments: [
        Self.version3().replacingOccurrences(
            of: #""softwareVersionValid":true"#, with: #""softwareVersionValid":false"#),
        Self.version3().replacingOccurrences(of: "https://example.com/3.ota", with: "http://example.com/3.ota"),
        Self.version3().replacingOccurrences(of: #""otaChecksumType":1"#, with: #""otaChecksumType":7"#),
    ])
    func skipsAVersionLumenCannotVerify(record: String) async throws {
        let update = try await catalog(version3: record).latestUpdate(
            vendorID: 4874, productID: 80, installedVersion: 1)
        #expect(update == nil)
    }

    @Test func reportsAnUnknownProductAsUpToDate() async throws {
        let update = try await catalog(version3: Self.version3()).latestUpdate(
            vendorID: 1, productID: 2, installedVersion: 1)
        #expect(update == nil)
    }

    @Test func failsWhenTheLedgerFails() async {
        let catalog = FirmwareCatalog { _ in (Data(), 503) }
        await #expect(throws: FirmwareError.registryUnavailable) {
            try await catalog.latestUpdate(vendorID: 4874, productID: 80, installedVersion: 1)
        }
    }
}

/// The paths a fake ledger was asked for.
private final class Requests: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    var paths: [String] { lock.withLock { stored } }
    func append(_ path: String) { lock.withLock { stored.append(path) } }
}

@Suite("Firmware images")
struct FirmwareImageTests {
    @Test func acceptsTheImageThatWasPublished() throws {
        let image = try FirmwareImage.verify(testImage, against: try testUpdate())
        #expect(image.size == 3077)
        #expect(image.designator == "65521-32769-2.ota")
    }

    @Test func refusesAnImageWithAnotherChecksum() throws {
        #expect(throws: FirmwareError.imageMismatch) {
            try FirmwareImage.verify(testImage, against: try testUpdate(sha256: Data(repeating: 0, count: 32)))
        }
    }

    @Test func refusesAnImageOfAnotherSize() throws {
        #expect(throws: FirmwareError.imageMismatch) {
            try FirmwareImage.verify(testImage, against: try testUpdate(fileSize: 10))
        }
    }

    @Test func refusesAnImageWhoseHeaderNamesAnotherVersion() throws {
        #expect(throws: FirmwareError.imageMismatch) {
            try FirmwareImage.verify(testImage, against: try testUpdate(version: 3))
        }
    }

    @Test func refusesAFileThatIsNotAnImage() throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).ota")
        let data = Data("not an image".utf8)
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let update = FirmwareUpdate(
            vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 2, softwareVersionString: "2.0", imageURL: file,
            fileSize: nil, sha256: Data(SHA256.hash(data: data)), releaseNotesURL: nil)
        #expect(throws: FirmwareError.imageMismatch) { try FirmwareImage.verify(file, against: update) }
    }

    @Test func copiesALocalImageAndVerifiesIt() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = try await FirmwareImage.download(try testUpdate(), into: directory)
        #expect(image.file.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL)
        #expect(try Data(contentsOf: image.file) == Data(contentsOf: testImage))
    }
}

@Suite("OTA provider")
@MainActor
struct OTAProviderTests {
    private let nodeID: UInt64 = 42
    private let provider = OTAProvider()
    private let events = Events()

    init() throws {
        let events = events
        provider.onEvent = { _, event in events.append(event) }
        provider.stage(try FirmwareImage.verify(testImage, against: try testUpdate()), for: nodeID)
    }

    @Test func offersTheStagedImageToItsNode() {
        let offer = provider.offer(
            nodeID: nodeID, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 1, supportsBDX: true)
        #expect(offer == .init(designator: "65521-32769-2.ota", softwareVersion: 2, softwareVersionString: "2.0"))
        #expect(events.list == [.queried(accepted: true)])
    }

    @Test(arguments: [
        (UInt64(42), UInt16(0xFFF1), UInt16(0x8001), UInt32(2), true), // already on version 2
        (UInt64(42), UInt16(0xFFF1), UInt16(0x8002), UInt32(1), true), // another product
        (UInt64(42), UInt16(0xFFF2), UInt16(0x8001), UInt32(1), true), // another vendor
        (UInt64(42), UInt16(0xFFF1), UInt16(0x8001), UInt32(1), false), // no BDX
        (UInt64(7), UInt16(0xFFF1), UInt16(0x8001), UInt32(1), true), // another node
    ])
    func offersNothingElse(nodeID: UInt64, vendorID: UInt16, productID: UInt16, version: UInt32, bdx: Bool) {
        let offer = provider.offer(
            nodeID: nodeID, vendorID: vendorID, productID: productID, softwareVersion: version, supportsBDX: bdx)
        #expect(offer == nil)
        #expect(events.list == [.queried(accepted: false)])
    }

    @Test func refusesATransferOfAnotherFile() {
        #expect(throws: FirmwareError.self) {
            try provider.beginTransfer(nodeID: nodeID, designator: "/etc/hosts", offset: 0)
        }
    }

    @Test func sendsTheWholeImageInBlocks() throws {
        try provider.beginTransfer(nodeID: nodeID, designator: "65521-32769-2.ota", offset: 0)
        var received = Data()
        for index in 0... {
            let block = try #require(
                provider.block(nodeID: nodeID, blockSize: 1024, blockIndex: UInt64(index), bytesToSkip: 0))
            received += block.0
            if block.isEOF { break }
            #expect(block.0.count == 1024)
        }
        #expect(received == (try Data(contentsOf: testImage)))
        #expect(events.list.last == .progress(1))
    }

    @Test func resumesFromAnOffsetAndSkipsBytes() throws {
        let image = try Data(contentsOf: testImage)
        try provider.beginTransfer(nodeID: nodeID, designator: "65521-32769-2.ota", offset: 1000)
        let first = try #require(provider.block(nodeID: nodeID, blockSize: 100, blockIndex: 0, bytesToSkip: 0))
        #expect(first.0 == image[1000..<1100])
        let skipped = try #require(provider.block(nodeID: nodeID, blockSize: 100, blockIndex: 1, bytesToSkip: 50))
        #expect(skipped.0 == image[1150..<1250])
        let last = try #require(provider.block(nodeID: nodeID, blockSize: 4096, blockIndex: 0, bytesToSkip: 0))
        #expect(last.isEOF)
        #expect(last.0 == image[1050...])
    }

    @Test func endsAtTheEndOfTheImage() throws {
        try provider.beginTransfer(nodeID: nodeID, designator: "65521-32769-2.ota", offset: 0)
        let past = try #require(provider.block(nodeID: nodeID, blockSize: 1024, blockIndex: 10, bytesToSkip: 0))
        #expect(past.0.isEmpty)
        #expect(past.isEOF)
    }

    @Test func appliesOnlyTheStagedVersion() {
        #expect(!provider.shouldApply(nodeID: nodeID, newVersion: 3))
        #expect(provider.shouldApply(nodeID: nodeID, newVersion: 2))
        #expect(events.list == [.applying])
    }

    @Test func stopsOfferingAnUnstagedImage() throws {
        provider.unstage(nodeID: nodeID)
        #expect(
            provider.offer(nodeID: nodeID, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 1, supportsBDX: true)
                == nil)
        #expect(provider.block(nodeID: nodeID, blockSize: 1024, blockIndex: 0, bytesToSkip: 0) == nil)
    }
}

@MainActor
private final class Events {
    private(set) var list: [OTAProviderEvent] = []
    func append(_ event: OTAProviderEvent) { list.append(event) }
}
