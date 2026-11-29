import Foundation
import Network
import Observation

/// Publishes whether the device is online. Online-only features (Open Food Facts,
/// link import) check it; everything else works offline. The shared library
/// folder works offline too: iCloud Drive uploads the files when the connection returns.
@MainActor
@Observable
final class ConnectivityMonitor {
    private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "NutiFit.Connectivity"))
    }

    deinit {
        monitor.cancel()
    }
}
