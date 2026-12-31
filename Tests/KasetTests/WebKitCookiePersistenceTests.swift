import Foundation
import Testing
import WebKit
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct WebKitCookiePersistenceTests {
    @Test func committedLoginRestoresOnRelaunch() async {
        let store = CredentialStore.inMemory()
        let first = WebKitManager.makeTestInstance(credentialStore: store)
        #expect(await first.beginLogin(clearingSession: false))
        await Self.set(TestCookies.session(), in: first)

        #expect(await first.readyLoginSession() == "mock-sapisid")
        #expect(await first.commitLogin() == "mock-sapisid")

        let relaunched = await Self.relaunch(store)
        #expect(relaunched.result == .ready)
        #expect(await relaunched.manager.getSAPISID() == "mock-sapisid")
        #expect(store.read(.restorePolicy) == .data(Data([1])))
    }

    @Test func relaunchKeepsGoogleSessionOfArchivedAccount() async throws {
        let google = TestCookies.make("LSID", "mock-lsid", domain: "accounts.google.com")
        let store = try Self.storeWithSession(extra: [google])

        let relaunched = await Self.relaunch(store, liveCookies: TestCookies.session() + [google])

        #expect(relaunched.result == .ready)
        #expect(await relaunched.manager.cookieJar.allCookies().contains { $0.name == "LSID" && $0.value == "mock-lsid" })
    }

    @Test func matchingYouTubeSessionDoesNotPreserveChangedGoogleLogin() async throws {
        let original = TestCookies.make("LSID", "mock-original", domain: "accounts.google.com")
        let store = try Self.storeWithSession(extra: [original])
        let changed = TestCookies.make("LSID", "mock-changed", domain: "accounts.google.com")
        let relaunched = await Self.relaunch(store, liveCookies: TestCookies.session() + [changed])
        #expect(relaunched.result == .ready)
        #expect(await !relaunched.manager.cookieJar.allCookies().contains { $0.name == "LSID" })
    }

    @Test func relaunchDropsGoogleSessionOfOtherAccount() async throws {
        let store = try Self.storeWithSession()
        let google = TestCookies.make("LSID", "mock-lsid", domain: "accounts.google.com")

        let relaunched = await Self.relaunch(store, liveCookies: TestCookies.session("mock-other") + [google])

        #expect(relaunched.result == .ready)
        #expect(await relaunched.manager.getSAPISID() == "mock-sapisid")
        #expect(await !relaunched.manager.cookieJar.allCookies().contains { $0.name == "LSID" })
    }

    @Test func signOutTombstonePreventsResurrection() async throws {
        let store = try Self.storeWithSession()
        let manager = WebKitManager.makeTestInstance(credentialStore: store)
        #expect(await manager.invalidateAuthCookieRestoration())

        let relaunched = await Self.relaunch(store, liveCookies: TestCookies.session("mock-stale"))

        #expect(relaunched.result == .ready)
        #expect(await relaunched.manager.getSAPISID() == nil)
        #expect(store.read(.archive) == .missing)
        #expect(store.read(.tombstone) != .missing)
    }

    @Test func cancelledReauthenticationRestoresPreviousSession() async throws {
        let store = try Self.storeWithSession()
        let manager = WebKitManager.makeTestInstance(credentialStore: store)
        await Self.set(TestCookies.session(), in: manager)
        let archive = store.read(.archive)

        #expect(await manager.beginLogin(clearingSession: true))
        #expect(await manager.getSAPISID() == nil)
        await Self.set(TestCookies.session("mock-other"), in: manager)
        #expect(await manager.cancelLogin())

        #expect(await manager.getSAPISID() == "mock-sapisid")
        #expect(store.read(.archive) == archive)
        #expect(await manager.commitLogin() == nil)
    }

    @Test func loginWithoutChangedCookiesIsNotReady() async {
        let manager = WebKitManager.makeTestInstance()
        await Self.set(TestCookies.session(), in: manager)
        #expect(await manager.beginLogin(clearingSession: false))
        #expect(await manager.readyLoginSession() == nil)
    }

    @Test func unreadableStorageIsUnavailableAndKeepsLiveSession() async {
        let store = CredentialStore(read: { _ in .unreadable }, write: { _, _ in true }, delete: { _ in true })
        let relaunched = await Self.relaunch(store, liveCookies: TestCookies.session())
        #expect(relaunched.result == .unavailable)
        #expect(await relaunched.manager.getSAPISID() == "mock-sapisid")
    }

    @Test func corruptArchiveFailsAndDeniesRestore() async {
        let store = CredentialStore.inMemory()
        _ = store.write(.restorePolicy, Data([1]))
        _ = store.write(.archive, Data("not-an-archive".utf8))

        let relaunched = await Self.relaunch(store, liveCookies: TestCookies.session())

        #expect(relaunched.result == .failed)
        #expect(await relaunched.manager.getSAPISID() == nil)
        #expect(store.read(.restorePolicy) == .data(Data([0])))
    }

    @Test func missingPolicyAndLegacyArchiveMigrate() async throws {
        let archive = try #require(AuthCookies.encodeArchive(TestCookies.session()))
        let legacyStore = CredentialStore.inMemory()
        _ = legacyStore.write(.legacyArchive, archive)
        let policyStore = CredentialStore.inMemory()
        _ = policyStore.write(.archive, archive)

        #expect(await Self.relaunch(legacyStore).result == .ready)
        #expect(legacyStore.read(.legacyArchive) == .missing)
        guard case let .data(migrated) = legacyStore.read(.archive) else {
            Issue.record("Legacy archive was not migrated")
            return
        }
        #expect(AuthCookies.isRestorableArchive(migrated))
        #expect(await Self.relaunch(policyStore).result == .ready)
        #expect(policyStore.read(.restorePolicy) == .data(Data([1])))
    }

    @Test func clearAllDataRemovesCookiesAndArchive() async throws {
        let store = try Self.storeWithSession()
        let manager = WebKitManager.makeTestInstance(credentialStore: store)
        await Self.set(TestCookies.session(), in: manager)

        #expect(await manager.clearAllData())

        #expect(await manager.getSAPISID() == nil)
        #expect(store.read(.archive) == .missing)
        #expect(store.read(.restorePolicy) == .data(Data([0])))
    }

    @Test func backupKeepsLastArchiveWithoutPrimarySession() async throws {
        let store = try Self.storeWithSession()
        let manager = WebKitManager.makeTestInstance(credentialStore: store)
        let archive = store.read(.archive)
        await Self.set([TestCookies.make("PREF")], in: manager)

        await manager.cookieJar.backup()
        #expect(store.read(.archive) == archive)

        await Self.set(TestCookies.session("mock-rotated"), in: manager)
        await manager.cookieJar.backup()
        #expect(store.read(.archive) != archive)
    }

    @Test func tombstoneKeysMatchStorageMode() {
        #expect(CredentialStore.tombstoneKey(usesDebugFileStorage: false) == "authCookieBackupInvalidated")
        #expect(CredentialStore.tombstoneKey(usesDebugFileStorage: true) == "authCookieBackupInvalidated.debugFileStorage")
    }

    private static func storeWithSession(extra: [HTTPCookie] = []) throws -> CredentialStore {
        let store = CredentialStore.inMemory()
        _ = store.write(.restorePolicy, Data([1]))
        _ = try store.write(.archive, #require(AuthCookies.encodeArchive(TestCookies.session() + extra)))
        return store
    }

    private static func relaunch(
        _ store: CredentialStore,
        liveCookies: [HTTPCookie] = []
    ) async -> (manager: WebKitManager, result: CookieRestoreResult) {
        let manager = WebKitManager.makeTestInstance(credentialStore: store)
        await Self.set(liveCookies, in: manager)
        manager.cookieJar.startRestore()
        return await (manager, manager.waitForInitialCookieRestore())
    }

    private static func set(_ cookies: [HTTPCookie], in manager: WebKitManager) async {
        for cookie in cookies {
            await manager.dataStore.httpCookieStore.setCookie(cookie)
        }
    }
}
