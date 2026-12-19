import CryptoKit
import Foundation
import Testing

@testable import LumenKit

/// Answers a session's requests in the process, as Foundation's URL loading system lets
/// a `URLProtocol` do, so the tests reach no server.
private final class StubProtocol: URLProtocol {
    /// How the server answers: a status and a body, or an error for a failed request.
    enum Answer {
        case response(status: Int, body: Data)
        case failure(URLError.Code)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var answer: (URLRequest) -> Answer = { _ in .failure(.badServerResponse) }
    nonisolated(unsafe) private static var received: [URLRequest] = []

    /// Answers requests with the given function until the next call, and forgets earlier requests.
    static func answer(with answer: @escaping (URLRequest) -> Answer) {
        lock.withLock {
            self.answer = answer
            received = []
        }
    }

    static var requests: [URLRequest] { lock.withLock { received } }

    /// A session whose requests this protocol answers.
    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let answer = Self.lock.withLock {
            Self.received.append(request)
            return Self.answer(request)
        }
        switch answer {
        case .response(let status, let body):
            let response = HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }

    override func stopLoading() {}
}

/// Lumen's requests to the Distributed Compliance Ledger and to manufacturers' image
/// servers, over URLSession, answered by the test. One answer function serves them all, so
/// the tests run one at a time.
@Suite("Network", .serialized)
struct NetworkTests {
    private let image = Bundle.module.url(forResource: "test-image", withExtension: "ota")!

    private func ledgerVersion(_ version: UInt32, image: Data) -> Data {
        let checksum = Data(SHA256.hash(data: image)).base64EncodedString()
        return Data(
            #"""
            {"modelVersion":{"vid":65521,"pid":32769,"softwareVersion":\#(version),
            "softwareVersionString":"\#(version).0","softwareVersionValid":true,
            "otaUrl":"https://images.example.com/\#(version).ota","otaFileSize":"\#(image.count)",
            "otaChecksum":"\#(checksum)","otaChecksumType":1}}
            """#.utf8)
    }

    // MARK: Ledger

    @Test("Lumen asks the ledger for JSON and reads its answer, whatever the status")
    func fetchesFromTheLedger() async throws {
        StubProtocol.answer { _ in .response(status: 404, body: Data("{}".utf8)) }
        let fetch = FirmwareCatalog.fetch(with: StubProtocol.session)

        let (body, status) = try await fetch(FirmwareCatalog.ledger.appending(path: "versions/65521/32769"))

        #expect(status == 404)
        #expect(body == Data("{}".utf8))
        let request = try #require(StubProtocol.requests.first)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.url?.path() == "/dcl/model/versions/65521/32769")
        #expect(request.timeoutInterval == 20)
    }

    @Test(
        "A ledger that can't be reached is unavailable",
        arguments: [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost])
    func failsWithoutTheLedger(code: URLError.Code) async {
        StubProtocol.answer { _ in .failure(code) }
        let fetch = FirmwareCatalog.fetch(with: StubProtocol.session)
        await #expect(throws: FirmwareError.registryUnavailable) {
            _ = try await fetch(FirmwareCatalog.ledger)
        }
    }

    @Test("The newest valid version in the ledger is found over the network")
    func findsAnUpdate() async throws {
        let data = try Data(contentsOf: image)
        StubProtocol.answer { request in
            switch request.url?.path() {
            case "/dcl/model/versions/65521/32769":
                .response(status: 200, body: Data(#"{"modelVersions":{"softwareVersions":[1,2,3]}}"#.utf8))
            case "/dcl/model/versions/65521/32769/3": .response(status: 404, body: Data())
            case "/dcl/model/versions/65521/32769/2": .response(status: 200, body: ledgerVersion(2, image: data))
            default: .failure(.fileDoesNotExist)
            }
        }
        let catalog = FirmwareCatalog(fetch: FirmwareCatalog.fetch(with: StubProtocol.session))

        let update = try #require(
            try await catalog.latestUpdate(vendorID: 0xFFF1, productID: 0x8001, installedVersion: 1))

        #expect(update.softwareVersion == 2)
        #expect(update.imageURL == URL(string: "https://images.example.com/2.ota"))
        #expect(update.fileSize == data.count)
        // Version 3 has no record yet; version 1 is installed and not asked for.
        #expect(StubProtocol.requests.compactMap { $0.url?.lastPathComponent } == ["32769", "3", "2"])
    }

    // MARK: Images

    private func update(for data: Data) -> FirmwareUpdate {
        FirmwareUpdate(
            vendorID: 0xFFF1, productID: 0x8001, softwareVersion: 2, softwareVersionString: "2.0",
            imageURL: URL(string: "https://images.example.com/2.ota")!, fileSize: data.count,
            sha256: Data(SHA256.hash(data: data)), releaseNotesURL: nil)
    }

    private func withDirectory(_ body: (URL) async throws -> Void) async rethrows {
        let directory = URL.temporaryDirectory.appending(path: "LumenKitTests-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory)
    }

    @Test("An image from the web is downloaded, verified and kept by its identity")
    func downloadsAnImage() async throws {
        let data = try Data(contentsOf: image)
        StubProtocol.answer { _ in .response(status: 200, body: data) }
        try await withDirectory { (directory: URL) async throws in
            let image = try await FirmwareImage.download(
                update(for: data), into: directory, session: StubProtocol.session)

            #expect(image.file.lastPathComponent == "65521-32769-2.ota")
            #expect(try Data(contentsOf: image.file) == data)
            #expect(image.size == UInt64(data.count))
        }
    }

    @Test("An image the server doesn't serve isn't kept", arguments: [404, 500])
    func needsTheImage(status: Int) async throws {
        let data = try Data(contentsOf: image)
        StubProtocol.answer { _ in .response(status: status, body: Data("Not here".utf8)) }
        try await withDirectory { (directory: URL) async throws in
            await #expect(throws: FirmwareError.registryUnavailable) {
                _ = try await FirmwareImage.download(
                    self.update(for: data), into: directory, session: StubProtocol.session)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path()).isEmpty)
        }
    }

    @Test("A download that breaks off fails")
    func failsWhenTheDownloadBreaks() async throws {
        let data = try Data(contentsOf: image)
        StubProtocol.answer { _ in .failure(.networkConnectionLost) }
        try await withDirectory { (directory: URL) async throws in
            await #expect(throws: FirmwareError.registryUnavailable) {
                _ = try await FirmwareImage.download(
                    self.update(for: data), into: directory, session: StubProtocol.session)
            }
        }
    }

    @Test("An image that isn't the published one is deleted")
    func deletesAnImageThatDoesntMatch() async throws {
        let data = try Data(contentsOf: image)
        var tampered = data
        tampered[tampered.count - 1] ^= 0xFF
        StubProtocol.answer { _ in .response(status: 200, body: tampered) }
        try await withDirectory { (directory: URL) async throws in
            await #expect(throws: FirmwareError.imageMismatch) {
                _ = try await FirmwareImage.download(
                    self.update(for: data), into: directory, session: StubProtocol.session)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path()).isEmpty)
        }
    }
}
