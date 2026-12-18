import Foundation
import Network
import Observation
import os

/// A Thread border router that advertises itself on the local network.
public struct ThreadBorderRouter: Identifiable, Sendable, Hashable {
    /// The DNS-SD service instance name, such as "Living Room".
    public let id: String
    /// The name of the Thread network the border router serves.
    public let networkName: String?

    /// Creates a border router from its MeshCoP service's TXT record.
    ///
    /// The Thread specification names the network in the `nn` key.
    public init(serviceName: String, txtRecord: NWTXTRecord) {
        id = serviceName
        networkName = txtRecord["nn"].nonEmpty
    }

    /// The names of the Thread networks the border routers serve, without duplicates,
    /// in alphabetical order.
    public static func networkNames(of routers: some Sequence<ThreadBorderRouter>) -> [String] {
        Set(routers.compactMap(\.networkName)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// Finds Thread border routers on the local network.
///
/// A Mac has no Thread radio, so it reaches Thread lights through a border router, such
/// as a smart speaker, TV or hub. Border routers advertise the `_meshcop._udp` DNS-SD
/// service, which this browser reads with Network.framework, so Lumen can tell people
/// whether their network has one before they add a light.
@MainActor
@Observable
public final class ThreadBorderRouterBrowser {
    /// How long to wait for the first answers before reporting an empty list, by default.
    public static let defaultInitialSearchDuration: Duration = .seconds(5)

    /// The border routers found so far, ordered by name.
    public private(set) var borderRouters: [ThreadBorderRouter] = []
    /// A Boolean value that indicates whether the browser is still waiting for its first
    /// answers, so an empty list doesn't mean there's no border router yet.
    public private(set) var isSearching = false

    private nonisolated static let serviceType = "_meshcop._udp"
    private let initialSearchDuration: Duration
    private var browsing: Task<Void, Never>?
    #if DEBUG
        /// The border routers a ``demo(networkName:)`` browser reports instead of browsing.
        private var demoRouters: [ThreadBorderRouter]?
    #endif

    /// Creates a browser.
    ///
    /// - Parameter initialSearchDuration: How long to wait for the first answers before
    ///   reporting an empty list.
    public init(initialSearchDuration: Duration = defaultInitialSearchDuration) {
        self.initialSearchDuration = initialSearchDuration
    }

    /// Starts browsing; does nothing if it already is.
    public func start() {
        #if DEBUG
            if let demoRouters {
                borderRouters = demoRouters
                return
            }
        #endif
        guard browsing == nil else { return }
        isSearching = true
        browsing = Task { [weak self, initialSearchDuration] in
            await Self.browse(
                searchingFor: initialSearchDuration,
                update: { [weak self] endpoints in self?.update(endpoints) },
                searchEnded: { [weak self] in self?.isSearching = false }
            )
        }
    }

    /// Browses until cancelled, and calls `searchEnded` once the initial search duration
    /// passes.
    private nonisolated static func browse(
        searchingFor duration: Duration,
        update: @escaping @MainActor ([Bonjour.Endpoint]) -> Void,
        searchEnded: @escaping @MainActor () -> Void
    ) async {
        await withDiscardingTaskGroup { group in
            group.addTask {
                do {
                    let browser = NetworkBrowser(for: .bonjour(serviceType, includeTxtRecord: true))
                    try await browser.run { endpoints in await update(endpoints) }
                } catch {
                    // Cancelling the browser ends `run` with an error of its own.
                    guard !Task.isCancelled else { return }
                    Log.matter.error(
                        "Thread border router browse failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            group.addTask {
                guard (try? await Task.sleep(for: duration)) != nil else { return }
                await searchEnded()
            }
        }
    }

    /// Stops browsing and empties ``borderRouters``.
    public func stop() {
        browsing?.cancel()
        browsing = nil
        isSearching = false
        borderRouters = []
    }

    private func update(_ endpoints: [Bonjour.Endpoint]) {
        // A service seen on several interfaces is one border router.
        let routers = Dictionary(endpoints.map { ($0.name, $0.txtRecord) }) { first, _ in first }
            .map { ThreadBorderRouter(serviceName: $0.key, txtRecord: $0.value) }
        borderRouters = routers.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        if !routers.isEmpty { isSearching = false }
    }
}

#if DEBUG
    extension ThreadBorderRouterBrowser {
        /// A browser that reports one made-up border router and never touches the network.
        public static func demo(networkName: String) -> ThreadBorderRouterBrowser {
            let browser = ThreadBorderRouterBrowser()
            browser.demoRouters = [
                ThreadBorderRouter(serviceName: "Demo Border Router", txtRecord: NWTXTRecord(["nn": networkName]))
            ]
            return browser
        }
    }
#endif

extension String? {
    /// The string, or `nil` if it's empty.
    fileprivate var nonEmpty: String? {
        guard let self, !self.isEmpty else { return nil }
        return self
    }
}
