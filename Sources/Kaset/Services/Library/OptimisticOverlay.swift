import Foundation

struct OptimisticOverlay<Item> {
    enum Change {
        case added(Item)
        case removed(Set<String>)
    }

    enum Membership {
        case added
        case removed
    }

    private struct Entry {
        let change: Change
        var agreements = 0
    }

    private var entries: [Entry] = []
    let identity: (Item) -> Set<String>

    init(identity: @escaping (Item) -> Set<String>) {
        self.identity = identity
    }

    var changes: [Change] {
        self.entries.map(\.change)
    }

    var isEmpty: Bool {
        self.entries.isEmpty
    }

    mutating func add(_ item: Item) {
        self.record(.added(item))
    }

    mutating func remove(_ keys: Set<String>) {
        self.record(.removed(keys))
    }

    mutating func discard(_ keys: Set<String>) {
        let identity = self.identity
        self.entries.removeAll { !Self.keys(of: $0.change, identity).isDisjoint(with: keys) }
    }

    mutating func discardAll(except keys: Set<String> = []) {
        let identity = self.identity
        self.entries.removeAll { Self.keys(of: $0.change, identity).isDisjoint(with: keys) }
    }

    mutating func confirm(against backend: [Item]) {
        guard !self.isEmpty else { return }
        let identity = self.identity
        let present = Set(backend.flatMap(identity))
        for index in self.entries.indices {
            let agrees = switch self.entries[index].change {
            case let .added(item): !identity(item).isDisjoint(with: present)
            case let .removed(keys): keys.isDisjoint(with: present)
            }
            self.entries[index].agreements = agrees ? self.entries[index].agreements + 1 : 0
        }
        self.entries.removeAll { $0.agreements >= 2 }
    }

    func membership(of keys: Set<String>) -> Membership? {
        let identity = self.identity
        return self.changes.last { !Self.keys(of: $0, identity).isDisjoint(with: keys) }.map { change in
            if case .added = change {
                return .added
            }
            return .removed
        }
    }

    func apply(to backend: [Item]) -> [Item] {
        guard !self.isEmpty else { return backend }
        let removed = self.changes.reduce(into: Set<String>()) { keys, change in
            if case let .removed(removedKeys) = change {
                keys.formUnion(removedKeys)
            }
        }
        var visible = backend.filter { self.identity($0).isDisjoint(with: removed) }
        for change in self.changes {
            guard case let .added(item) = change else { continue }
            let keys = self.identity(item)
            if let index = visible.firstIndex(where: { !self.identity($0).isDisjoint(with: keys) }) {
                visible[index] = item
            } else {
                visible.insert(item, at: 0)
            }
        }
        return visible
    }

    private mutating func record(_ change: Change) {
        self.discard(Self.keys(of: change, self.identity))
        self.entries.append(Entry(change: change))
    }

    private static func keys(of change: Change, _ identity: (Item) -> Set<String>) -> Set<String> {
        switch change {
        case let .added(item): identity(item)
        case let .removed(keys): keys
        }
    }
}
