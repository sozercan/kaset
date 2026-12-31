import Foundation

@MainActor
struct AccountBoundary {
    let willBegin: () -> Void
    let didEnd: () -> Void
    let drain: () async -> Void

    func drained() async {
        self.willBegin()
        defer { self.didEnd() }
        await self.drain()
    }
}
