import Foundation
import Network
import Observation

@MainActor
@Observable
final class Reachability {
    private var monitoredOnline: Bool = true
    #if DEBUG
    /// Test seam: pins connectivity regardless of what the path monitor reports.
    var onlineOverride: Bool?
    #endif
    var isOnline: Bool {
        #if DEBUG
        if let onlineOverride { return onlineOverride }
        #endif
        return monitoredOnline
    }
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "reachability.monitor")

    /// Emits `true`/`false` on each connectivity change. First value is the current state.
    nonisolated let changes: AsyncStream<Bool>
    private let continuation: AsyncStream<Bool>.Continuation

    init() {
        var cont: AsyncStream<Bool>.Continuation!
        changes = AsyncStream { cont = $0 }
        continuation = cont
        monitor.pathUpdateHandler = { [continuation, weak self] path in
            let online = path.status == .satisfied
            continuation.yield(online)
            Task { @MainActor [weak self] in
                self?.monitoredOnline = online
            }
        }
        monitor.start(queue: queue)
    }

    nonisolated deinit { monitor.cancel(); continuation.finish() }
}
