import Foundation
import Observation

/// Where synced data lives. `FirestoreSyncStore` in the app, a fake in tests.
@MainActor
protocol RemoteSyncStore: AnyObject {
    func fetchAll(userID: String) async throws -> SyncSnapshot
    func push(userID: String, changes: SyncLedger.Changes) async throws
    /// Calls back with changes made on other devices, as they happen.
    func startListening(userID: String, onChange: @escaping @MainActor (SyncSnapshot) -> Void)
    func stopListening()
}

/// Keeps this iPhone's links in step with the signed-in account.
///
/// Sign-in merges both sides (`SyncMerger`). After that, with Sync automatically on, every change
/// is sent straight away and changes from other devices arrive as they happen. With it off,
/// changes wait for Sync now. A link changed here and elsewhere keeps this iPhone's version
/// until it is sent; a delete anywhere wins.
@MainActor
@Observable
final class SyncEngine {
    private(set) var autoSync: Bool
    private(set) var pendingChanges = 0
    private(set) var isRunning = false
    private(set) var isSyncing = false
    private(set) var connection: SyncConnection = .online

    private var lastPushFailed = false
    private var triedWhileOffline = false
    private var ledger = SyncLedger()
    private var userID: String?

    private let local: LocalSyncStore
    private let remote: RemoteSyncStore
    private let defaults: UserDefaults

    private static let autoSyncKey = "sync.automatic"

    init(local: LocalSyncStore, remote: RemoteSyncStore, defaults: UserDefaults = PersistenceController.sharedDefaults) {
        self.local = local
        self.remote = remote
        self.defaults = defaults
        self.autoSync = defaults.object(forKey: Self.autoSyncKey) as? Bool ?? true
    }

    /// The line under "Sync automatically" on the Account screen.
    var status: SyncStatus {
        SyncStatus.make(autoSync: autoSync, connection: lastPushFailed ? .serverError : connection,
                        pendingChanges: pendingChanges, lastSynced: ledger.lastSynced,
                        triedWhileOffline: triedWhileOffline)
    }

    // MARK: - Signing in and out

    /// Set while this iPhone holds another account's links and is waiting for the person to
    /// choose (canvas: Links from another account). Nothing syncs until they do.
    private(set) var otherAccountLinkCount: Int?

    /// The account this iPhone's links came from, so another account's sign-in can ask first.
    private static let localOwnerKey = "sync.localOwner"

    /// First sync after sign-in: bring both sides together, then keep listening. If this
    /// iPhone's links belong to another account, ask before anything is sent.
    func start(userID: String) async {
        guard self.userID != userID else { return }
        stop()
        self.userID = userID
        ledger = SyncLedger.load(for: userID, from: defaults)

        let owner = defaults.string(forKey: Self.localOwnerKey)
        let count = local.snapshot().links.count
        if let owner, owner != userID, count > 0 {
            otherAccountLinkCount = count
            return
        }
        await firstSync(userID: userID)
    }

    /// The answer to "This iPhone has links from another account".
    func resolveOtherAccountLinks(addToAccount: Bool) async {
        guard let userID, otherAccountLinkCount != nil else { return }
        otherAccountLinkCount = nil
        if !addToAccount {
            do { try local.removeAll() } catch { lastPushFailed = true }
        }
        await firstSync(userID: userID)
    }

    private func firstSync(userID: String) async {
        isRunning = true
        isSyncing = true
        do {
            let account = try await remote.fetchAll(userID: userID)
            let here = local.snapshot()
            let accountLinks = account.links.filter { !account.deletedLinkIDs.contains($0.id) }
            try local.delete(linkIDs: Set(here.links.map(\.id)).intersection(account.deletedLinkIDs), categoryKeys: [])

            let merged = SyncMerger.merge(local: here.links.filter { !account.deletedLinkIDs.contains($0.id) },
                                          remote: accountLinks,
                                          localCategories: here.categories, remoteCategories: account.categories)
            try local.apply(links: merged.links, categories: merged.categories)

            // Send whatever the account doesn't have yet: always on the first sign-in on this
            // iPhone, otherwise only with Sync automatically on (off, it waits for Sync now).
            let after = local.snapshot()
            let isFirstSync = ledger.lastSynced == nil
            if autoSync || isFirstSync {
                var accountState = SyncLedger()
                accountState.record(links: accountLinks, categories: account.categories, at: Date())
                var missing = accountState.changes(links: after.links, categories: after.categories)
                missing.deletedLinkIDs = []
                missing.deletedCategoryKeys = []
                if missing.count > 0 { try await remote.push(userID: userID, changes: missing) }
                ledger.record(links: after.links, categories: after.categories, at: Date())
            } else {
                // What came down from the account is in step; this iPhone's own changes still wait.
                ledger.mark(account, at: Date())
            }
            ledger.save(for: userID, in: defaults)
            defaults.set(userID, forKey: Self.localOwnerKey)
            lastPushFailed = false
            connection = .online
        } catch {
            lastPushFailed = true
        }
        isSyncing = false
        refreshPending()

        remote.startListening(userID: userID) { [weak self] changes in
            self?.receive(changes)
        }
    }

    /// Stops syncing first, so removing links here never reaches the account.
    func signOut(keepingLinks: Bool) throws {
        let userID = self.userID
        stop()
        guard !keepingLinks else { return }
        try local.removeAll()
        defaults.removeObject(forKey: Self.localOwnerKey)
        if let userID { SyncLedger.forget(for: userID, in: defaults) }
    }

    /// Stops syncing; this iPhone's links stay as they are.
    func stop() {
        remote.stopListening()
        isRunning = false
        userID = nil
        otherAccountLinkCount = nil
        pendingChanges = 0
        lastPushFailed = false
        triedWhileOffline = false
    }

    // MARK: - Changes

    /// Something changed on this iPhone (the app, the Share Extension, or coming back to the app).
    func localDidChange() async {
        guard isRunning else { return }
        refreshPending()
        if autoSync, pendingChanges > 0 { await push() }
    }

    /// The Sync now button.
    func syncNow() async {
        guard isRunning else { return }
        guard connection != .offline else {
            triedWhileOffline = true
            return
        }
        triedWhileOffline = false
        await push()
    }

    func setAutoSync(_ isOn: Bool) async {
        autoSync = isOn
        defaults.set(isOn, forKey: Self.autoSyncKey)
        triedWhileOffline = false
        refreshPending()
        if SyncStatus.shouldSyncWhenToggled(isOn: isOn, pendingChanges: pendingChanges) { await push() }
    }

    func connectionChanged(to connection: SyncConnection) {
        self.connection = connection
        if connection == .online {
            triedWhileOffline = false
            if autoSync, isRunning { Task { await push() } }
        }
    }

    // MARK: - Private

    private func push() async {
        guard let userID, !isSyncing else { return }
        let here = local.snapshot()
        let changes = ledger.changes(links: here.links, categories: here.categories)
        guard changes.count > 0 else { return refreshPending() }

        isSyncing = true
        defer { isSyncing = false }
        do {
            try await remote.push(userID: userID, changes: changes)
            ledger.record(links: here.links, categories: here.categories, at: Date())
            ledger.save(for: userID, in: defaults)
            lastPushFailed = false
            connection = .online // the server took it, whatever the network monitor thinks
        } catch {
            lastPushFailed = true
        }
        refreshPending()
    }

    /// Changes from another device. This iPhone's unsent edits to the same link win for now.
    private func receive(_ changes: SyncSnapshot) {
        guard isRunning, let userID else { return }
        let here = local.snapshot()
        let unsent = ledger.changes(links: here.links, categories: here.categories)
        let unsentLinks = Set(unsent.upsertLinks.map(\.id))
        let unsentCategories = Set(unsent.upsertCategories.map(\.key))

        let accepted = SyncSnapshot(
            links: changes.links.filter { !unsentLinks.contains($0.id) },
            categories: changes.categories.filter { !unsentCategories.contains($0.key) },
            deletedLinkIDs: changes.deletedLinkIDs,
            deletedCategoryKeys: changes.deletedCategoryKeys)
        do {
            try local.delete(linkIDs: accepted.deletedLinkIDs, categoryKeys: accepted.deletedCategoryKeys)
            try local.apply(links: accepted.links, categories: accepted.categories)
            ledger.mark(accepted, at: Date())
            ledger.save(for: userID, in: defaults)
        } catch {
            lastPushFailed = true
        }
        refreshPending()
    }

    private func refreshPending() {
        guard isRunning else { pendingChanges = 0; return }
        let here = local.snapshot()
        pendingChanges = ledger.changes(links: here.links, categories: here.categories).count
    }
}
