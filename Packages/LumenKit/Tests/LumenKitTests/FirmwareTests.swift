import CryptoKit
import Foundation
import Matter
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

@Suite("Firmware status")
struct FirmwareStatusTests {
    private static let update = FirmwareUpdate(
        vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 2, softwareVersionString: "2.0",
        imageURL: URL(filePath: "/dev/null"), fileSize: nil, sha256: Data(count: 32), releaseNotesURL: nil)

    @Test(arguments: [
        (FirmwareStatus.unknown, false, false),
        (.checking, false, false),
        (.upToDate, false, false),
        (.failed("No network"), false, false),
        (.available(update), true, false),
        (.downloading(update), true, true),
        (.waitingForDevice(update), true, true),
        (.transferring(update, 0.5), true, true),
        (.installing(update), true, true),
        (.updated(update), true, false),
    ])
    func describesTheUpdate(status: FirmwareStatus, hasUpdate: Bool, isInProgress: Bool) {
        #expect((status.update == Self.update) == hasUpdate)
        #expect(status.isInProgress == isInProgress)
    }

    @Test(arguments: [
        FirmwareError.versionUnknown, .registryUnavailable, .imageMismatch, .deviceDidNotAsk, .deviceDeclined,
        .transferFailed("The connection closed"),
    ])
    func explainsEachError(error: FirmwareError) throws {
        let description = try #require(error.errorDescription)
        #expect(!description.isEmpty)
        if case .transferFailed(let reason) = error { #expect(description.contains(reason)) }
    }
}

#if DEBUG
    /// The updater with a made-up light whose product matches the test image: Lumen's real
    /// catalog client, image download and OTA provider, with the device's side of the update
    /// played through the provider's requests.
    @Suite("Firmware updater")
    @MainActor
    final class FirmwareUpdaterTests {
        /// "Hallway", the sample light whose vendor 0xFFF1 and product 0x8001 match the test image.
        private let node = MatterNode(
            nodeID: 42, connection: DemoHome.connection(for: DemoHome.lights[1], at: 1))
        private let directory = URL.temporaryDirectory.appending(path: "LumenFirmware-\(UUID())")

        deinit {
            try? FileManager.default.removeItem(at: directory)
        }

        private func makeUpdater(
            ledgerVersions: [UInt32] = [DemoFirmware.installed.version], timeout: Duration = .seconds(90)
        ) -> FirmwareUpdater {
            let node = node
            let catalog = FirmwareCatalog { url in
                let versions = ledgerVersions.map(String.init).joined(separator: ",")
                switch url.path() {
                case "/dcl/model/versions/65521/32769":
                    return (Data(#"{"modelVersions":{"softwareVersions":[\#(versions)]}}"#.utf8), 200)
                case "/dcl/model/versions/65521/32769/30000":
                    let checksum = Data(repeating: 1, count: 32).base64EncodedString()
                    return (
                        Data(
                            #"""
                            {"modelVersion":{"vid":65521,"pid":32769,"softwareVersion":30000,
                            "softwareVersionString":"3.0.0","softwareVersionValid":true,
                            "otaUrl":"https://example.com/3.ota","otaChecksum":"\#(checksum)","otaChecksumType":1}}
                            """#.utf8), 200
                    )
                default:
                    return (Data(), 503)
                }
            }
            return FirmwareUpdater(catalog: catalog, directory: directory, deviceQueryTimeout: timeout) {
                $0 == node.nodeID ? node : nil
            }
        }

        // MARK: Checking

        @Test("A newer version in the ledger is available")
        func findsAnUpdate() async {
            let updater = makeUpdater(ledgerVersions: [DemoFirmware.installed.version, 30000])
            await updater.check(node)
            #expect(node.firmware.update?.softwareVersion == 30000)
            #expect(node.firmware.update?.softwareVersionString == "3.0.0")
            #expect(!node.firmware.isInProgress)
        }

        @Test("A light on the newest version is up to date")
        func reportsUpToDate() async {
            await makeUpdater().check(node)
            #expect(node.firmware == .upToDate)
        }

        @Test("A ledger that can't be reached fails the check")
        func failsWithoutTheLedger() async {
            let updater = FirmwareUpdater(
                catalog: FirmwareCatalog { _ in throw URLError(.notConnectedToInternet) }, directory: directory
            ) { _ in nil }
            await updater.check(node)
            guard case .failed = node.firmware else {
                Issue.record("Expected a failure, got \(node.firmware)")
                return
            }
        }

        @Test("A light that hasn't reported its version can't be checked")
        func needsTheVersion() async {
            let unknown = MatterNode(nodeID: 7, connection: SimulatedConnection(values: [:]))
            await makeUpdater().check(unknown)
            #expect(unknown.firmware == .failed(FirmwareError.versionUnknown.localizedDescription))
        }

        @Test("A check waits until an update under way ends")
        func doesNotCheckDuringAnUpdate() async throws {
            let update = try testUpdate()
            node.firmware = .transferring(update, 0.5)
            await makeUpdater().check(node)
            #expect(node.firmware == .transferring(update, 0.5))
        }

        // MARK: Installing

        @Test("The light downloads the image from Lumen, installs it and reports the new version")
        func installsAnUpdate() async throws {
            let updater = makeUpdater()
            let update = try testUpdate()
            await updater.install(update, on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            #expect(node.firmware == .waitingForDevice(update))

            let provider = updater.provider
            let offer = try #require(
                provider.offer(nodeID: 42, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 1, supportsBDX: true))
            #expect(node.firmware == .waitingForDevice(update))
            try provider.beginTransfer(nodeID: 42, designator: offer.designator, offset: 0)
            let first = try #require(provider.block(nodeID: 42, blockSize: 1024, blockIndex: 0, bytesToSkip: 0))
            #expect(!first.isEOF)
            guard case .transferring(update, let fraction) = node.firmware else {
                Issue.record("Expected a transfer, got \(node.firmware)")
                return
            }
            #expect(fraction > 0 && fraction < 1)

            provider.endTransfer(nodeID: 42, error: nil)
            #expect(node.firmware == .transferring(update, 1))
            #expect(provider.shouldApply(nodeID: 42, newVersion: 2))
            #expect(node.firmware == .installing(update))
            provider.updateApplied(nodeID: 42, softwareVersion: 2)
            #expect(node.firmware == .updated(update))

            // The image is no longer offered, and its file is gone.
            #expect(
                provider.offer(nodeID: 42, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 1, supportsBDX: true)
                    == nil)
            #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "42").path()))
        }

        @Test("A light that declines the image fails the update")
        func failsWhenDeclined() async throws {
            let updater = makeUpdater()
            await updater.install(try testUpdate(), on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            // The light already runs the image's version, so Lumen offers it nothing.
            _ = updater.provider.offer(
                nodeID: 42, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 2, supportsBDX: true)
            #expect(node.firmware == .failed(FirmwareError.deviceDeclined.localizedDescription))
        }

        @Test("A transfer that stops fails the update with its reason")
        func failsWhenTheTransferStops() async throws {
            let updater = makeUpdater()
            await updater.install(try testUpdate(), on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            let error = CocoaError(.fileReadUnknown)
            updater.provider.endTransfer(nodeID: 42, error: error)
            #expect(
                node.firmware
                    == .failed(FirmwareError.transferFailed(error.localizedDescription).localizedDescription))
        }

        @Test("A light that restarts on an older version fails the update")
        func failsOnAnOlderVersion() async throws {
            let updater = makeUpdater()
            await updater.install(try testUpdate(), on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            updater.provider.updateApplied(nodeID: 42, softwareVersion: 1)
            #expect(node.firmware == .failed(FirmwareError.deviceDeclined.localizedDescription))
        }

        @Test("An image that doesn't match the ledger is never offered")
        func refusesAMismatchedImage() async throws {
            let updater = makeUpdater()
            await updater.install(
                try testUpdate(sha256: Data(count: 32)), on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            #expect(node.firmware == .failed(FirmwareError.imageMismatch.localizedDescription))
            #expect(
                updater.provider.offer(
                    nodeID: 42, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 1, supportsBDX: true) == nil)
        }

        @Test("An unreachable light fails the update when Lumen announces it")
        func failsForAnUnreachableLight() async throws {
            let unreachable = MatterNode(
                nodeID: 42, connection: DemoHome.connection(for: DemoHome.lights[5], at: 1))
            let updater = FirmwareUpdater(directory: directory) { $0 == 42 ? unreachable : nil }
            await updater.install(
                try testUpdate(), on: unreachable, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            guard case .failed = unreachable.firmware else {
                Issue.record("Expected a failure, got \(unreachable.firmware)")
                return
            }
        }

        @Test("A light that never asks for the image fails the update in time", .timeLimit(.minutes(1)))
        func failsWhenTheLightNeverAsks() async throws {
            let updater = makeUpdater(timeout: .milliseconds(50))
            await updater.install(try testUpdate(), on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            while node.firmware.isInProgress { try await Task.sleep(for: .milliseconds(10)) }
            #expect(node.firmware == .failed(FirmwareError.deviceDidNotAsk.localizedDescription))
        }

        @Test("A transfer under way outlasts the time to ask")
        func keepsATransferPastTheTimeout() async throws {
            let updater = makeUpdater(timeout: .milliseconds(50))
            let update = try testUpdate()
            await updater.install(update, on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            let provider = updater.provider
            let offer = try #require(
                provider.offer(nodeID: 42, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 1, supportsBDX: true))
            try provider.beginTransfer(nodeID: 42, designator: offer.designator, offset: 0)
            _ = provider.block(nodeID: 42, blockSize: 1024, blockIndex: 0, bytesToSkip: 0)
            try await Task.sleep(for: .milliseconds(200))
            guard case .transferring(update, _) = node.firmware else {
                Issue.record("Expected the transfer to go on, got \(node.firmware)")
                return
            }
        }

        @Test("Cancelling stops offering the image and removes it")
        func cancels() async throws {
            let updater = makeUpdater()
            await updater.install(try testUpdate(), on: node, providerNodeID: 1, vendorID: FabricIdentity.vendorID)
            #expect(FileManager.default.fileExists(atPath: directory.appending(path: "42").path()))
            updater.cancel(nodeID: 42)
            #expect(
                updater.provider.offer(
                    nodeID: 42, vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 1, supportsBDX: true) == nil)
            #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "42").path()))
        }

        @Test("Images left from an earlier launch are removed")
        func removesLeftoverImages() throws {
            let leftover = directory.appending(path: "7/old.ota")
            try FileManager.default.createDirectory(
                at: leftover.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: leftover)
            _ = makeUpdater()
            #expect(!FileManager.default.fileExists(atPath: directory.path()))
        }
    }
#endif

/// The OTA provider as Matter.framework calls it, with the requests that a light's OTA
/// Requestor sends during an update.
@Suite("OTA provider requests", .serialized)
@MainActor
final class OTAProviderRequestTests {
    private let nodeID: NSNumber = 42
    private let provider = OTAProvider()
    private let events = Events()
    private let state: StoredState
    private let controller: LumenController

    init() throws {
        state = try StoredState()
        controller = try state.startController(.app)
        let events = events
        provider.onEvent = { _, event in events.append(event) }
        provider.stage(try FirmwareImage.verify(testImage, against: try testUpdate()), for: 42)
    }

    isolated deinit {
        controller.shutdown()
    }

    private func queryImage(
        version: UInt32 = 1,
        protocols: [MTROTASoftwareUpdateProviderDownloadProtocol] = [
            .bdxSynchronous
        ]
    ) throws -> MTROTASoftwareUpdateProviderClusterQueryImageResponseParams {
        let params = MTROTASoftwareUpdateProviderClusterQueryImageParams()
        params.vendorID = 0xFFF1
        params.productID = 0x8001
        params.softwareVersion = NSNumber(value: version)
        params.protocolsSupported = protocols.map { NSNumber(value: $0.rawValue) }
        var response: MTROTASoftwareUpdateProviderClusterQueryImageResponseParams?
        provider.handleQueryImage(forNodeID: nodeID, controller: controller.controller, params: params) { answer, _ in
            response = answer
        }
        return try #require(response)
    }

    @Test("A light downloads the image over BDX and installs it when Lumen says so")
    func updatesALight() throws {
        let query = try queryImage()
        #expect(query.status == NSNumber(value: MTROTASoftwareUpdateProviderStatus.updateAvailable.rawValue))
        #expect(query.softwareVersion == 2)
        #expect(query.softwareVersionString == "2.0")
        #expect(query.updateToken?.count == OTAProvider.updateTokenLength)
        let designator = try #require(query.imageURI)

        var beginError: (any Error)? = CocoaError(.featureUnsupported)
        provider.handleBDXTransferSessionBegin(
            forNodeID: nodeID, controller: controller.controller, fileDesignator: designator, offset: 0
        ) { beginError = $0 }
        #expect(beginError == nil)

        var image = Data()
        var isEOF = false
        var index = 0
        while !isEOF, index < 1_000 {
            defer { index += 1 }
            provider.handleBDXQuery(
                forNodeID: nodeID, controller: controller.controller, blockSize: 1024,
                blockIndex: NSNumber(value: index), bytesToSkip: 0
            ) { data, last in
                image += data ?? Data()
                isEOF = last
            }
        }
        #expect(image == (try Data(contentsOf: testImage)))

        let apply = MTROTASoftwareUpdateProviderClusterApplyUpdateRequestParams()
        apply.updateToken = try #require(query.updateToken)
        apply.newVersion = 2
        var action: NSNumber?
        provider.handleApplyUpdateRequest(forNodeID: nodeID, controller: controller.controller, params: apply) {
            response, _ in action = response?.action
        }
        #expect(action == NSNumber(value: MTROTASoftwareUpdateProviderApplyUpdateAction.proceed.rawValue))

        let applied = MTROTASoftwareUpdateProviderClusterNotifyUpdateAppliedParams()
        applied.updateToken = apply.updateToken
        applied.softwareVersion = 2
        var notifyError: (any Error)? = CocoaError(.featureUnsupported)
        provider.handleNotifyUpdateApplied(forNodeID: nodeID, controller: controller.controller, params: applied) {
            notifyError = $0
        }
        #expect(notifyError == nil)
        #expect(events.list.first == .queried(accepted: true))
        #expect(events.list.suffix(2) == [.applying, .applied(softwareVersion: 2)])
    }

    @Test("A light that can't download over BDX gets no image")
    func needsBDX() throws {
        let query = try queryImage(protocols: [.HTTPS])
        #expect(query.status == NSNumber(value: MTROTASoftwareUpdateProviderStatus.notAvailable.rawValue))
        #expect(query.imageURI == nil)
    }

    @Test("A light asking for another file, or to apply another version, is refused")
    func refusesOtherRequests() throws {
        var beginError: (any Error)?
        provider.handleBDXTransferSessionBegin(
            forNodeID: nodeID, controller: controller.controller, fileDesignator: "/etc/hosts", offset: 0
        ) { beginError = $0 }
        #expect(beginError is FirmwareError)

        var data: Data? = Data([1])
        provider.handleBDXQuery(
            forNodeID: nodeID, controller: controller.controller, blockSize: 1024, blockIndex: 0, bytesToSkip: 0
        ) { block, _ in data = block }
        #expect(data == nil)

        let apply = MTROTASoftwareUpdateProviderClusterApplyUpdateRequestParams()
        apply.updateToken = OTAProvider.makeUpdateToken()
        apply.newVersion = 3
        var action: NSNumber?
        provider.handleApplyUpdateRequest(forNodeID: nodeID, controller: controller.controller, params: apply) {
            response, _ in action = response?.action
        }
        #expect(action == NSNumber(value: MTROTASoftwareUpdateProviderApplyUpdateAction.discontinue.rawValue))
    }

    @Test("Each update token is new")
    func makesFreshTokens() {
        #expect(OTAProvider.makeUpdateToken() != OTAProvider.makeUpdateToken())
    }
}

#if DEBUG
    /// The image that `just test-firmware` passes to a debug build for the SDK's example devices.
    @Suite("Development firmware")
    struct DevelopmentFirmwareTests {
        private let suiteName = "LumenKitTests.\(UUID().uuidString)"

        private func load(_ path: String?) throws -> DevelopmentFirmware? {
            let defaults = try #require(UserDefaults(suiteName: suiteName))
            defer { defaults.removePersistentDomain(forName: suiteName) }
            defaults.set(path, forKey: DevelopmentFirmware.key)
            return DevelopmentFirmware.load(from: defaults)
        }

        @Test("An OTA image named at launch is offered to older devices of its product")
        func offersTheImage() throws {
            let firmware = try #require(try load(testImage.path()))
            let data = try Data(contentsOf: testImage)
            #expect(firmware.size == data.count)
            #expect(firmware.sha256 == Data(SHA256.hash(data: data)))

            let update = try #require(firmware.update(vendorID: 0xFFF1, productID: 0x8001, installedVersion: 1))
            #expect(update.softwareVersion == 2)
            #expect(update.imageURL == firmware.file)
            #expect(update.fileSize == data.count)
            // It also verifies as any image from the ledger does.
            #expect(try FirmwareImage.verify(testImage, against: update).update == update)
        }

        @Test(
            "Other products, and devices already on its version, get nothing",
            arguments: [(UInt16(0xFFF1), UInt16(0x8002), UInt32(1)), (0xFFF2, 0x8001, 1), (0xFFF1, 0x8001, 2)])
        func offersNothingElse(vendorID: UInt16, productID: UInt16, version: UInt32) throws {
            let firmware = try #require(try load(testImage.path()))
            #expect(firmware.update(vendorID: vendorID, productID: productID, installedVersion: version) == nil)
        }

        @Test("Without a launch argument, or with a file that isn't an OTA image, there's no image")
        func needsAnOTAImage() throws {
            #expect(try load(nil) == nil)
            let notAnImage = Bundle.module.url(forResource: "test-image", withExtension: "ota")!
                .deletingLastPathComponent().path()
            #expect(try load(notAnImage) == nil)
        }
    }
#endif
