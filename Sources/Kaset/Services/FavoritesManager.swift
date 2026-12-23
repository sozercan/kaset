import CryptoKit
import Foundation
import Observation

@MainActor
@Observable
final class FavoritesManager {
    static let shared = FavoritesManager(
        storageDirectory: FavoritesManager.makeDefaultStorageDirectory(),
        persistsOwnerStateBackup: !(UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests)
    )
    private static let guestScopeID = "guest"

    private(set) var items: [FavoriteItem] = []
    private(set) var activeScopeID: String?
    private(set) var canMutate = false
    let storageDirectory: URL
    private let persistsOwnerStateBackup: Bool
    private var lastAccountScopeID: String?
    private var lastLegacyAccountID: String?

    init(storageDirectory: URL, persistsOwnerStateBackup: Bool = true) {
        self.storageDirectory = storageDirectory
        self.persistsOwnerStateBackup = persistsOwnerStateBackup
        guard UITestConfig.isUITestMode,
              let json = UITestConfig.environmentValue(for: UITestConfig.mockFavoritesKey),
              let mockItems = try? JSONDecoder().decode([FavoriteItem].self, from: Data(json.utf8))
        else { return }
        self.items = mockItems
        _ = Self.write(mockItems, to: self.legacyGlobalURL)
    }

    private static func makeDefaultStorageDirectory() -> URL {
        if UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests {
            return FileManager.default.temporaryDirectory.appendingPathComponent("Kaset-\(UUID().uuidString)")
        }
        return URL.applicationSupportDirectory.appendingPathComponent("Kaset", isDirectory: true)
    }

    var isVisible: Bool {
        !self.items.isEmpty
    }

    func setActiveAccountScopeID(_ scopeID: String?, legacyAccountID: String? = nil) {
        self.setDeferredAccountScopeID(scopeID, legacyAccountID: legacyAccountID)
        guard self.activeScopeID != Self.guestScopeID || scopeID == nil else { return }
        self.switchScope(to: scopeID, legacyAccountID: legacyAccountID)
    }

    func setDeferredAccountScopeID(_ scopeID: String?, legacyAccountID: String? = nil) {
        self.lastAccountScopeID = scopeID
        self.lastLegacyAccountID = scopeID == nil ? nil : legacyAccountID
    }

    func enterGuestMode() {
        self.switchScope(to: Self.guestScopeID, legacyAccountID: nil)
    }

    func exitGuestMode() {
        self.switchScope(to: self.lastAccountScopeID, legacyAccountID: self.lastLegacyAccountID)
    }

    func recoverLegacyAccountFavorites(accountID: String, toScopeID scopeID: String) {
        guard let legacyURL = self.legacyAccountURL(accountID: accountID) else { return }
        self.migrateLegacyFile(legacyURL, into: scopeID)
        if self.activeScopeID == scopeID {
            self.load(scopeID)
        }
    }

    func prepareAccountScopeMerge(fromOwnerID: String, intoOwnerID: String, accountIDs: [String]) -> Bool {
        self.scopePairs(fromOwnerID, intoOwnerID, accountIDs).allSatisfy { source, target in
            (try? self.read(source)) != nil && (try? self.read(target)) != nil
        }
    }

    func commitAccountScopeMerge(fromOwnerID: String, intoOwnerID: String, accountIDs: [String]) -> Bool {
        for (source, target) in self.scopePairs(fromOwnerID, intoOwnerID, accountIDs) {
            guard let sourceItems = try? self.read(source), let targetItems = try? self.read(target) else { return false }
            guard !sourceItems.isEmpty else { continue }
            guard Self.write(Self.merging(targetItems, sourceItems), to: self.fileURL(for: target)) else { return false }
            if self.activeScopeID == target {
                self.load(target)
            }
        }
        return true
    }

    @discardableResult
    func finalizeAccountScopeMerge(fromOwnerID: String, intoOwnerID: String, accountIDs: [String]) -> Bool {
        var didCleanUp = true
        for (source, target) in self.scopePairs(fromOwnerID, intoOwnerID, accountIDs) {
            let targetExists = FileManager.default.fileExists(atPath: self.fileURL(for: target).path)
            guard (try? self.read(target)) != nil, targetExists || (try? self.read(source))?.isEmpty == true else { return false }
            let sourceURL = self.fileURL(for: source)
            if FileManager.default.fileExists(atPath: sourceURL.path) {
                didCleanUp = (try? FileManager.default.removeItem(at: sourceURL)) != nil && didCleanUp
            }
            if self.lastAccountScopeID == source {
                self.lastAccountScopeID = target
            }
            if self.activeScopeID == source || self.activeScopeID == target {
                self.activeScopeID = target
                self.load(target)
            }
        }
        return didCleanUp
    }

    func loadOwnerStateBackup() -> Data? {
        guard self.persistsOwnerStateBackup else { return nil }
        return try? Data(contentsOf: self.ownerStateBackupURL)
    }

    @discardableResult
    func saveOwnerStateBackup(_ data: Data) -> Bool {
        guard self.persistsOwnerStateBackup else { return true }
        do {
            try FileManager.default.createDirectory(at: self.storageDirectory, withIntermediateDirectories: true)
            try data.write(to: self.ownerStateBackupURL, options: .atomic)
            return true
        } catch {
            DiagnosticsLogger.ui.error("Failed to save favorites owner-state backup: \(error.localizedDescription)")
            return false
        }
    }

    func isPinned(contentId: String) -> Bool {
        self.items.contains { $0.contentId == contentId }
    }

    func add(_ item: FavoriteItem) {
        guard !self.isPinned(contentId: item.contentId) else { return }
        self.mutate { $0.insert(item, at: 0) }
    }

    func remove(contentId: String) {
        self.mutate { $0.removeAll { $0.contentId == contentId } }
    }

    func toggle(_ item: FavoriteItem) {
        if self.isPinned(contentId: item.contentId) {
            self.remove(contentId: item.contentId)
        } else {
            self.add(item)
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        self.mutate { $0.move(fromOffsets: source, toOffset: destination) }
    }

    func moveToTop(contentId: String) {
        guard let index = self.items.firstIndex(where: { $0.contentId == contentId }) else { return }
        self.move(from: [index], to: 0)
    }

    func moveToEnd(contentId: String) {
        guard let index = self.items.firstIndex(where: { $0.contentId == contentId }) else { return }
        self.move(from: [index], to: self.items.count)
    }

    func reset(with items: [FavoriteItem]) {
        self.mutate { $0 = items }
    }

    static func identityID(for identity: String) -> String {
        self.hashID(for: Data(identity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8))
    }

    static func opaqueIdentityID(for identity: String) -> String {
        self.hashID(for: Data(identity.utf8))
    }

    static func accountScopeID(ownerID: String, accountID: String) -> String {
        self.hashID(for: Data(ownerID.utf8) + [0] + Data(accountID.utf8))
    }

    private static func hashID(for data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private func mutate(_ change: (inout [FavoriteItem]) -> Void) {
        guard self.canMutate, let activeScopeID else { return }
        change(&self.items)
        Self.write(self.items, to: self.fileURL(for: activeScopeID))
    }

    private func switchScope(to scopeID: String?, legacyAccountID: String?) {
        self.activeScopeID = scopeID
        guard let scopeID else {
            self.items = []
            self.canMutate = false
            return
        }
        if scopeID != Self.guestScopeID {
            self.migrateLegacyFile(self.legacyGlobalURL, into: scopeID)
            if let legacyURL = legacyAccountID.flatMap(self.legacyAccountURL) {
                self.migrateLegacyFile(legacyURL, into: scopeID)
            }
        }
        self.load(scopeID)
    }

    private func load(_ scopeID: String) {
        let items = try? self.read(scopeID)
        self.items = items ?? []
        self.canMutate = items != nil
    }

    private func migrateLegacyFile(_ legacyURL: URL, into scopeID: String) {
        let targetURL = self.fileURL(for: scopeID)
        guard legacyURL != targetURL else { return }
        let sourceID = Self.hashID(for: Data(legacyURL.lastPathComponent.utf8))
        let claimURL = self.storageDirectory.appendingPathComponent(".favorites-legacy-claim-\(scopeID)-\(sourceID).json")
        if !FileManager.default.fileExists(atPath: claimURL.path) {
            try? FileManager.default.moveItem(at: legacyURL, to: claimURL)
        }
        guard let claimData = try? Data(contentsOf: claimURL),
              let legacyItems = try? JSONDecoder().decode([FavoriteItem].self, from: claimData),
              let targetItems = try? self.read(scopeID),
              Self.write(Self.merging(targetItems, legacyItems), to: targetURL)
        else { return }
        try? FileManager.default.removeItem(at: claimURL)
    }

    private func read(_ scopeID: String) throws -> [FavoriteItem] {
        let url = self.fileURL(for: scopeID)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        do {
            return try Self.merging([], JSONDecoder().decode([FavoriteItem].self, from: Data(contentsOf: url)))
        } catch {
            DiagnosticsLogger.ui.error("Failed to load favorites: \(error.localizedDescription)")
            throw error
        }
    }

    private func scopePairs(_ fromOwnerID: String, _ intoOwnerID: String, _ accountIDs: [String]) -> [(String, String)] {
        guard fromOwnerID != intoOwnerID else { return [] }
        return Set(accountIDs).sorted().map { accountID in
            (Self.accountScopeID(ownerID: fromOwnerID, accountID: accountID),
             Self.accountScopeID(ownerID: intoOwnerID, accountID: accountID))
        }
    }

    private func fileURL(for scopeID: String) -> URL {
        self.storageDirectory.appendingPathComponent("favorites-\(scopeID).json")
    }

    private var legacyGlobalURL: URL {
        self.storageDirectory.appendingPathComponent("favorites.json")
    }

    private var ownerStateBackupURL: URL {
        self.storageDirectory.appendingPathComponent(".favorites-owner-state.json")
    }

    private func legacyAccountURL(accountID: String) -> URL? {
        guard accountID.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else { return nil }
        return self.storageDirectory.appendingPathComponent("favorites-\(accountID).json")
    }

    private static func merging(_ preferred: [FavoriteItem], _ additional: [FavoriteItem]) -> [FavoriteItem] {
        var seen = Set(preferred.map(\.contentId))
        return preferred + additional.filter { seen.insert($0.contentId).inserted }
    }

    @discardableResult
    private static func write(_ items: [FavoriteItem], to url: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: url, options: .atomic)
            return true
        } catch {
            DiagnosticsLogger.ui.error("Failed to save favorites: \(error.localizedDescription)")
            return false
        }
    }
}
