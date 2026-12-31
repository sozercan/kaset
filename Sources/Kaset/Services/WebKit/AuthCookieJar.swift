import Foundation
import WebKit

enum CookieRestoreResult: Equatable, Sendable {
    case ready
    case unavailable
    case failed
}

@MainActor
final class AuthCookieJar {
    enum State {
        case restoring(Task<CookieRestoreResult, Never>)
        case settled(CookieRestoreResult)
        case login(baseline: [HTTPCookie])
        case clearing(Task<Bool, Never>)
    }

    static let backupDelay: Duration = .seconds(5)

    private(set) var state: State = .settled(.ready)
    private let dataStore: WKWebsiteDataStore
    private let archive: CookieArchive
    private var backupTask: Task<Void, Never>?
    private let logger = DiagnosticsLogger.webKit

    init(dataStore: WKWebsiteDataStore, store: CredentialStore) {
        self.dataStore = dataStore
        self.archive = CookieArchive(store: store)
    }

    func allCookies() async -> [HTTPCookie] {
        await self.dataStore.httpCookieStore.allCookies()
    }

    func startRestore() {
        guard case .settled = self.state else { return }
        self.state = .restoring(Task { @MainActor in
            let result = await self.restore()
            if case .restoring = self.state {
                self.state = .settled(result)
            }
            return result
        })
    }

    func waitForRestore() async -> CookieRestoreResult {
        switch self.state {
        case let .restoring(task):
            return await task.value
        case .settled(.unavailable):
            self.startRestore()
            return await self.waitForRestore()
        case let .settled(result):
            return result
        case .login:
            return .ready
        case let .clearing(task):
            return await task.value ? .ready : .failed
        }
    }

    func cookiesChanged() {
        guard case .settled(.ready) = self.state else { return }
        self.backupTask?.cancel()
        self.backupTask = Task {
            try? await Task.sleep(for: Self.backupDelay)
            guard !Task.isCancelled else { return }
            await self.backup()
        }
    }

    func backup() async {
        let cookies = await self.allCookies()
        guard !Task.isCancelled, case .settled(.ready) = self.state else { return }
        guard let data = AuthCookies.encodeArchive(cookies) else {
            self.logger.notice("Live cookies have no primary YouTube session; keeping the last archive")
            return
        }
        _ = await self.archive.save(data)
    }

    func invalidateRestoration() async -> Bool {
        await self.cancelBackup()
        return await self.archive.denyRestore()
    }

    func clearAll() async -> Bool {
        switch self.state {
        case let .clearing(task):
            return await task.value
        case let .restoring(task):
            task.cancel()
            _ = await task.value
            return await self.clearAll()
        case .settled, .login:
            if self.backupTask != nil {
                await self.cancelBackup()
                return await self.clearAll()
            }
            let task = Task { @MainActor in
                self.logger.notice("Clearing all WebKit data and the saved archive")
                let invalidated = await self.archive.invalidate()
                await self.dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
                return await !self.allCookies().contains(where: AuthCookies.isLoginDomainCookie) && invalidated
            }
            self.state = .clearing(task)
            let cleared = await task.value
            self.state = .settled(cleared ? .ready : .failed)
            return cleared
        }
    }

    func beginLogin(clearingSession: Bool) async -> Bool {
        guard await self.waitForRestore() == .ready else { return false }
        await self.cancelBackup()
        let baseline = await self.allCookies().filter(AuthCookies.isLoginDomainCookie)
        guard case .settled(.ready) = self.state else { return false }
        self.state = .login(baseline: baseline)
        guard clearingSession else { return true }
        self.logger.notice("Clearing live login cookies for reauthentication")
        guard await self.deleteLoginSessionCookies() else {
            _ = await self.cancelLogin()
            return false
        }
        return true
    }

    func readyLoginSession() async -> String? {
        guard case let .login(baseline) = self.state else { return nil }
        let first = await AuthCookies.validAuthCookies(self.allCookies())
        let names = Set(first.map(\.name))
        guard AuthCookies.sapisid(in: first) != nil,
              !names.isDisjoint(with: ["SID", "__Secure-3PSID"]),
              AuthCookies.fingerprint(first) != AuthCookies.fingerprint(AuthCookies.validAuthCookies(baseline))
        else { return nil }
        try? await Task.sleep(for: .milliseconds(50))
        let second = await AuthCookies.validAuthCookies(self.allCookies())
        guard case .login = self.state, AuthCookies.fingerprint(first) == AuthCookies.fingerprint(second) else { return nil }
        return AuthCookies.sapisid(in: second)
    }

    func commitLogin() async -> String? {
        let cookies = await self.allCookies()
        guard case .login = self.state, let data = AuthCookies.encodeArchive(cookies), await self.archive.allowRestore(), await self.archive.save(data), case .login = self.state else { return nil }
        self.state = .settled(.ready)
        return AuthCookies.sapisid(in: AuthCookies.decodeArchive(data))
    }

    func cancelLogin() async -> Bool {
        guard case let .login(baseline) = self.state else { return true }
        let now = Date()
        let expected = baseline.filter { !AuthCookies.isExpired($0, now: now) }
        for cookie in await self.allCookies() where AuthCookies.isLoginDomainCookie(cookie) {
            await self.dataStore.httpCookieStore.deleteCookie(cookie)
        }
        for cookie in expected {
            await self.dataStore.httpCookieStore.setCookie(cookie)
        }
        let restored = await self.allCookies().filter { AuthCookies.isLoginDomainCookie($0) && !AuthCookies.isExpired($0, now: now) }
        let didRestore = AuthCookies.fingerprint(restored) == AuthCookies.fingerprint(expected)
        guard case .login = self.state else { return didRestore }
        self.state = .settled(didRestore ? .ready : .failed)
        return didRestore
    }

    private func cancelBackup() async {
        let task = self.backupTask
        self.backupTask = nil
        task?.cancel()
        await task?.value
    }

    private func restore() async -> CookieRestoreResult {
        switch await self.archive.decision() {
        case .unavailable:
            self.logger.error("Saved sign-in data is unreadable; preserving cookies for retry")
            return .unavailable
        case .denied:
            self.logger.notice("Cookie restoration is denied; clearing the archive and live login cookies")
            let invalidated = await self.archive.invalidate()
            return await self.deleteLoginSessionCookies() && invalidated ? .ready : .failed
        case .allowed(nil):
            return .ready
        case let .allowed(data?):
            return await self.restoreArchive(data)
        }
    }

    private func restoreArchive(_ data: Data) async -> CookieRestoreResult {
        let archived = AuthCookies.validAuthCookies(AuthCookies.decodeArchive(data))
        guard let sapisid = AuthCookies.sapisid(in: archived) else { return await self.quarantine() }
        let isSameAccount = await AuthCookies.sapisid(in: self.allCookies()) == sapisid
        let replaced = isSameAccount ? AuthCookies.isAuthCookie : AuthCookies.isLoginSessionCookie
        guard await self.deleteCookies(where: replaced) else { return .failed }
        self.logger.notice("Replacing live login cookies with \(archived.count) archived cookies")
        for cookie in archived {
            await self.dataStore.httpCookieStore.setCookie(cookie)
        }
        let live = await AuthCookies.validAuthCookies(self.allCookies())
        guard AuthCookies.fingerprint(live) == AuthCookies.fingerprint(archived) else { return await self.quarantine() }
        return .ready
    }

    private func quarantine() async -> CookieRestoreResult {
        self.logger.error("Cookie archive is not restorable; denying restoration")
        _ = await self.archive.denyRestore()
        _ = await self.deleteLoginSessionCookies()
        return .failed
    }

    private func deleteLoginSessionCookies() async -> Bool {
        await self.deleteCookies(where: AuthCookies.isLoginSessionCookie)
    }

    private func deleteCookies(where matches: (HTTPCookie) -> Bool) async -> Bool {
        for _ in 0 ..< 3 {
            let cookies = await self.allCookies().filter(matches)
            guard !cookies.isEmpty else { return true }
            for cookie in cookies {
                await self.dataStore.httpCookieStore.deleteCookie(cookie)
            }
        }
        return await !self.allCookies().contains(where: matches)
    }
}
