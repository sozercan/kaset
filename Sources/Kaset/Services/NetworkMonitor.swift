import Network
import Observation

@MainActor
@Observable
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    private(set) var isConnected = true

    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        self.monitor.pathUpdateHandler = { path in
            let isConnected = path.status == .satisfied
            Task { @MainActor in
                NetworkMonitor.shared.isConnected = isConnected
            }
        }
        self.monitor.start(queue: DispatchQueue(label: "com.kaset.networkMonitor", qos: .utility))
    }
}
