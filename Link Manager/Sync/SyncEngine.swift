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
    /// Goes up on every stop, so work that finishes after a sign-out can't touch what follows.
    private var session = 0
    /// The first sync hasn't succeeded yet, so nothing else may send or listen.
    private var needsFirstSync = false
    /// Links that arrived before their category. Links and categories are separate listeners,
    /// so either can come first; these get their category when it arrives.
    private var parkedLinks: [SyncLink] = []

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
        if self.userID == userID, isRunning || otherAccountLinkCount != nil { return }
        stop()
        self.userID = userID

        // What the ledger remembers is only true of links this account left here. Used with
        // anyone else's links, everything "missing" would look deleted and be deleted for real.
        let owner = defaults.string(forKey: Self.localOwnerKey)
        ledger = owner == userID ? SyncLedger.load(for: userID, from: defaults) : SyncLedger()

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

    /// Brings both sides together. When this iPhone has synced before, a change it hasn't sent
    /// yet wins over the account, and everything else comes from the account; the first time,
    /// `SyncMerger` combines them. A delete in the account always wins. If this fails, the next
    /// change, return to the app, Try Now or reconnect runs it again.
    private func firstSync(userID: String) async {
        let current = session
        isRunning = true
        isSyncing = true
        needsFirstSync = true
        do {
            let account = try await remote.fetchAll(userID: userID)
            guard session == current else { return }

            let here = local.snapshot()
            let hasSynced = ledger.lastSynced != nil
            let unsent = hasSynced ? ledger.changes(links: here.links, categories: here.categories) : SyncLedger.Changes()
            let editedIDs = Set(unsent.upsertLinks.map(\.id))
            let goneIDs = Set(unsent.deletedLinkIDs)
            let editedKeys = Set(unsent.upsertCategories.map(\.key))
            let goneKeys = Set(unsent.deletedCategoryKeys)

            try local.delete(linkIDs: Set(here.links.map(\.id)).intersection(account.deletedLinkIDs),
                             categoryKeys: Set(here.categories.map(\.key)).intersection(account.deletedCategoryKeys))

            let accountLinks = account.links.filter { !account.deletedLinkIDs.contains($0.id) }
            let accountIDs = Set(accountLinks.map(\.id))
            let accountKeys = Set(account.categories.map(\.key))
            let merged = SyncMerger.merge(
                local: here.links.filter { link in
                    !account.deletedLinkIDs.contains(link.id)
                        && (!hasSynced || editedIDs.contains(link.id) || !accountIDs.contains(link.id))
                },
                remote: accountLinks.filter { !editedIDs.contains($0.id) && !goneIDs.contains($0.id) },
                localCategories: here.categories.filter { category in
                    !account.deletedCategoryKeys.contains(category.key)
                        && (!hasSynced || editedKeys.contains(category.key) || !accountKeys.contains(category.key))
                },
                remoteCategories: account.categories.filter { !editedKeys.contains($0.key) && !goneKeys.contains($0.key) })
            try local.apply(links: merged.links, categories: merged.categories)

            // Send what the account doesn't have yet: always on the first sign-in on this
            // iPhone, otherwise only with Sync automatically on (off, it waits for Sync now).
            let after = local.snapshot()
            if autoSync || !hasSynced {
                var accountState = SyncLedger()
                accountState.record(links: accountLinks, categories: account.categories, at: Date())
                var missing = accountState.changes(links: after.links, categories: after.categories)
                missing.deletedLinkIDs = unsent.deletedLinkIDs
                missing.deletedCategoryKeys = unsent.deletedCategoryKeys
                if missing.count > 0 { try await remote.push(userID: userID, changes: missing) }
                guard session == current else { return }
                ledger.record(links: after.links, categories: after.categories, at: Date())
            } else {
                // What came down from the account is in step; this iPhone's own changes still wait.
                ledger.mark(account, at: Date())
            }
            ledger.save(for: userID, in: defaults)
            defaults.set(userID, forKey: Self.localOwnerKey)
            needsFirstSync = false
            lastPushFailed = false
            connection = .online
        } catch {
            guard session == current else { return }
            lastPushFailed = true
        }
        isSyncing = false
        refreshPending()

        if !needsFirstSync {
            remote.startListening(userID: userID) { [weak self] changes in
                self?.receive(changes)
            }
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
        session += 1
        remote.stopListening()
        isRunning = false
        isSyncing = false
        needsFirstSync = false
        parkedLinks = []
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
        if await retryFirstSync() { return }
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
        if await retryFirstSync() { return }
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
            if isRunning {
                Task {
                    if await retryFirstSync() { return }
                    if autoSync { await push() }
                }
            }
        }
    }

    // MARK: - Private

    /// Runs a failed first sync again. Returns true when one was needed.
    private func retryFirstSync() async -> Bool {
        guard needsFirstSync, let userID else { return false }
        if !isSyncing { await firstSync(userID: userID) }
        return true
    }

    /// Sends what's changed, and keeps going while Sync automatically is on, so changes made
    /// during a slow send don't wait for the next save.
    private func push() async {
        guard let userID, !isSyncing, !needsFirstSync else { return }
        let current = session
        isSyncing = true
        while true {
            let here = local.snapshot()
            let changes = ledger.changes(links: here.links, categories: here.categories)
            guard changes.count > 0 else { break }
            do {
                try await remote.push(userID: userID, changes: changes)
                guard session == current else { return }
                // Only what was sent: other devices' changes may have arrived during the send.
                ledger.mark(SyncSnapshot(links: changes.upsertLinks, categories: changes.upsertCategories,
                                         deletedLinkIDs: Set(changes.deletedLinkIDs),
                                         deletedCategoryKeys: Set(changes.deletedCategoryKeys)), at: Date())
                ledger.save(for: userID, in: defaults)
                lastPushFailed = false
                connection = .online // the server took it, whatever the network monitor thinks
            } catch {
                guard session == current else { return }
                lastPushFailed = true
                break
            }
            if !autoSync { break }
        }
        isSyncing = false
        refreshPending()
    }

    /// Changes from another device. A delete from the account always wins. Otherwise this
    /// iPhone's unsent edits, and links it deleted but hasn't told the account about, stay.
    private func receive(_ changes: SyncSnapshot) {
        guard isRunning, let userID else { return }
        let here = local.snapshot()
        let unsent = ledger.changes(links: here.links, categories: here.categories)
        let keptLinks = Set(unsent.upsertLinks.map(\.id)).union(unsent.deletedLinkIDs)
        let keptCategories = Set(unsent.upsertCategories.map(\.key)).union(unsent.deletedCategoryKeys)

        let categories = changes.categories.filter { !keptCategories.contains($0.key) }
        let knownKeys = Set(here.categories.map(\.key)).subtracting(changes.deletedCategoryKeys).union(categories.map(\.key))
        let newIDs = Set(changes.links.map(\.id))
        let waiting = parkedLinks.filter { !newIDs.contains($0.id) && !changes.deletedLinkIDs.contains($0.id) }
        let links = (changes.links + waiting).filter { !keptLinks.contains($0.id) }
        parkedLinks = links.filter { link in link.categoryKey.map { !knownKeys.contains($0) } ?? false }

        do {
            try local.delete(linkIDs: changes.deletedLinkIDs, categoryKeys: changes.deletedCategoryKeys)
            try local.apply(links: links, categories: categories)
            // Everything now here came from the account or is untouched, so none of it is a
            // change to send, even a link that's briefly without its category.
            let after = local.snapshot()
            ledger.mark(SyncSnapshot(links: after.links.filter { !keptLinks.contains($0.id) },
                                     categories: after.categories.filter { !keptCategories.contains($0.key) },
                                     deletedLinkIDs: changes.deletedLinkIDs,
                                     deletedCategoryKeys: changes.deletedCategoryKeys), at: Date())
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
