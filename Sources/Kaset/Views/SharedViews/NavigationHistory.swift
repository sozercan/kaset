import AppKit
import SwiftUI

enum NavigationDirection: Equatable, Sendable {
    case back
    case forward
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
@Observable
final class NavigationPathHistoryController {
    private var history = NavigationForwardHistory<NavigationPath>()
    private var pendingDeletions: [String: NavigationPath] = [:]

    var canGoForward: Bool {
        self.history.canGoForward && !self.pendingDeletions.values.contains(where: self.containsDestination)
    }

    func beginDeletion(_ playlist: Playlist) {
        self.pendingDeletions[LibraryContentIdentity.playlistKey(for: playlist)] = NavigationPath([LibraryPlaylistRoute(playlist: playlist)])
    }

    private func containsDestination(_ destination: NavigationPath) -> Bool {
        self.history.forwardStack.contains { snapshot in
            guard !snapshot.isEmpty else { return false }
            var root = snapshot
            root.removeLast(root.count - 1)
            return root == destination
        }
    }

    func finishDeletion(_ id: String, succeeded: Bool, path: NavigationPath) {
        let key = LibraryContentIdentity.playlistKey(for: id)
        guard let destination = self.pendingDeletions.removeValue(forKey: key), succeeded, self.containsDestination(destination) else { return }
        self.history.clear(currentPath: path)
    }

    func syncInitial(_ path: NavigationPath) {
        self.history.syncInitial(path)
    }

    func recordExternalChange(from oldPath: NavigationPath, to newPath: NavigationPath) {
        if let discardedPath {
            self.discardedPath = nil
            if discardedPath == newPath { return }
        }
        if newPath.count + 1 == oldPath.count {
            var parent = oldPath
            parent.removeLast()
            if parent != newPath {
                self.reset(to: newPath)
                return
            }
        }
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

    func discardCurrent(path: Binding<NavigationPath>) {
        guard !path.wrappedValue.isEmpty else { return }
        path.wrappedValue.removeLast()
        self.history.clear(currentPath: path.wrappedValue)
        self.discardedPath = path.wrappedValue
    }

    private var discardedPath: NavigationPath?

    func goForward(path: Binding<NavigationPath>) {
        guard self.canGoForward, let nextPath = self.history.popForward() else { return }
        path.wrappedValue = nextPath
    }

    func reset(to path: NavigationPath) {
        self.discardedPath = nil
        self.pendingDeletions.removeAll()
        self.history.clear(currentPath: path)
    }
}

extension EnvironmentValues {
    @Entry var navigationAccount: MusicAccountMutationOwner?
}

extension FocusedValues {
    @Entry var kasetNavigation: NavigationMenuActions?
}

struct NavigationMenuActions: Equatable {
    let stack: ObjectIdentifier
    let canGoBack: Bool
    let canGoForward: Bool
    let action: NavigationSwipeBackAction

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.stack == rhs.stack && lhs.canGoBack == rhs.canGoBack && lhs.canGoForward == rhs.canGoForward
    }
}

private struct NavigationPathSyncState: Equatable {
    let path: NavigationPath
    let resetID: AnyHashable?
    let account: MusicAccountMutationOwner?
}

struct NavigationHistoryModifier: ViewModifier {
    @Binding var path: NavigationPath
    let resetID: AnyHashable?

    @Environment(\.navigationSwipeBackSuspended) private var isSuspended
    @Environment(\.navigationAccount) private var account
    @State private var historyController: NavigationPathHistoryController

    init(path: Binding<NavigationPath>, resetID: AnyHashable?, historyController: NavigationPathHistoryController = NavigationPathHistoryController()) {
        self._path = path
        self.resetID = resetID
        self._historyController = State(initialValue: historyController)
    }

    private var action: NavigationSwipeBackAction {
        let pathBinding = self.$path
        let controller = self.historyController
        return NavigationSwipeBackAction(
            canGoBack: { !pathBinding.wrappedValue.isEmpty },
            goBack: { controller.goBack(path: pathBinding) },
            canGoForward: { controller.canGoForward },
            goForward: { controller.goForward(path: pathBinding) },
            discardCurrent: { controller.discardCurrent(path: pathBinding) }
        )
    }

    func body(content: Content) -> some View {
        let action = self.action
        content
            .environment(\.navigationSwipeBackAction, action)
            .focusedSceneValue(\.kasetNavigation, self.isSuspended ? nil : NavigationMenuActions(
                stack: ObjectIdentifier(self.historyController),
                canGoBack: !self.path.isEmpty,
                canGoForward: self.historyController.canGoForward,
                action: action
            ))
            .background {
                if !self.isSuspended {
                    NavigationSwipeTarget(
                        action: action,
                        isStackRoot: true,
                        onProgress: nil
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onChange(
                of: NavigationPathSyncState(path: self.path, resetID: self.resetID, account: self.account),
                initial: true
            ) { oldState, newState in
                if oldState == newState {
                    self.historyController.syncInitial(newState.path)
                } else if oldState.resetID != newState.resetID || oldState.account != newState.account {
                    self.historyController.reset(to: newState.path)
                } else {
                    self.historyController.recordExternalChange(from: oldState.path, to: newState.path)
                }
            }
    }
}
