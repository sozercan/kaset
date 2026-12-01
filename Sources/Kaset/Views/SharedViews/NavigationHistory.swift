import AppKit
import SwiftUI

enum NavigationDirection: Equatable, Sendable {
    case back
    case forward
}

enum NavigationTargetPriority: Int, Comparable, Sendable {
    case stackRoot = 0
    case pushedPage = 1
    case presentedOverride = 2

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum NavigationMouseButton {
    static let backButtonNumber = 3
    static let forwardButtonNumber = 4
    static let blockingModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    static func direction(
        buttonNumber: Int,
        modifierFlags: NSEvent.ModifierFlags
    ) -> NavigationDirection? {
        guard modifierFlags.isDisjoint(with: self.blockingModifiers) else {
            return nil
        }
        switch buttonNumber {
        case self.backButtonNumber:
            return .back
        case self.forwardButtonNumber:
            return .forward
        default:
            return nil
        }
    }
}

struct NavigationMouseTargetCandidate: Equatable {
    let index: Int
    let priority: NavigationTargetPriority
    let containsPointer: Bool

    static func preferredIndex(from candidates: [Self]) -> Int? {
        candidates.max { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority < rhs.priority
            }
            if lhs.containsPointer != rhs.containsPointer {
                return !lhs.containsPointer && rhs.containsPointer
            }
            return lhs.index < rhs.index
        }?.index
    }
}

struct NavigationForwardHistory<Snapshot: Equatable> {
    static var maxDepth: Int {
        50
    }

    private(set) var forwardStack: [Snapshot] = []
    private var lastSyncedPath: Snapshot?
    private var pendingPath: Snapshot?

    var canGoForward: Bool {
        !self.forwardStack.isEmpty
    }

    mutating func syncInitial(_ path: Snapshot) {
        self.lastSyncedPath = path
    }

    mutating func recordBack(from oldPath: Snapshot, to newPath: Snapshot) {
        self.appendForward(oldPath)
        self.pendingPath = newPath == self.lastSyncedPath ? nil : newPath
    }

    mutating func popForward() -> Snapshot? {
        guard let nextPath = self.forwardStack.popLast() else {
            return nil
        }
        self.pendingPath = nextPath == self.lastSyncedPath ? nil : nextPath
        return nextPath
    }

    mutating func recordExternalChange(
        from oldPath: Snapshot,
        oldCount: Int,
        to newPath: Snapshot,
        newCount: Int
    ) {
        self.lastSyncedPath = newPath
        guard oldPath != newPath else { return }

        if let pendingPath = self.pendingPath {
            self.pendingPath = nil
            if pendingPath == newPath {
                return
            }
        }

        if newCount == oldCount - 1 {
            self.appendForward(oldPath)
        } else {
            self.forwardStack.removeAll()
        }
    }

    mutating func clear(currentPath: Snapshot? = nil) {
        self.forwardStack.removeAll()
        self.pendingPath = nil
        if let currentPath {
            self.lastSyncedPath = currentPath
        }
    }

    private mutating func appendForward(_ snapshot: Snapshot) {
        self.forwardStack.append(snapshot)
        let overflow = self.forwardStack.count - Self.maxDepth
        if overflow > 0 {
            self.forwardStack.removeFirst(overflow)
        }
    }
}

@MainActor
final class NavigationPathHistoryController {
    private var history = NavigationForwardHistory<NavigationPath>()

    var canGoForward: Bool {
        self.history.canGoForward
    }

    func syncInitial(_ path: NavigationPath) {
        self.history.syncInitial(path)
    }

    func recordExternalChange(from oldPath: NavigationPath, to newPath: NavigationPath) {
        self.history.recordExternalChange(
            from: oldPath,
            oldCount: oldPath.count,
            to: newPath,
            newCount: newPath.count
        )
    }

    func goBack(path: Binding<NavigationPath>) {
        guard !path.wrappedValue.isEmpty else { return }
        let previousPath = path.wrappedValue
        path.wrappedValue.removeLast()
        self.history.recordBack(from: previousPath, to: path.wrappedValue)
    }

    func goForward(path: Binding<NavigationPath>) {
        guard let nextPath = self.history.popForward() else { return }
        path.wrappedValue = nextPath
    }

    func reset(to path: NavigationPath) {
        self.history.clear(currentPath: path)
    }
}
