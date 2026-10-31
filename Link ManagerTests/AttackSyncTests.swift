import CoreData
import Foundation
import Testing
@testable import Link_Manager

// MARK: - A fake that behaves like real Firestore

/// Every account's data, keyed by user ID.
@MainActor
final class FakeAccounts {
    var clouds: [String: FakeCloud] = [:]
    var phones: [RealisticRemote] = []
    func cloud(_ userID: String) -> FakeCloud {
        if let cloud = clouds[userID] { return cloud }
        let cloud = FakeCloud()
        clouds[userID] = cloud
        return cloud
    }
}

/// Behaves like Firestore where it matters:
/// - offline, writes don't fail: they wait in a queue and go out when the internet is back
/// - offline, reads return what this phone last saw (its cache), not an error
/// - links and categories are two listeners, so their updates arrive separately, in either order
/// - a write never clears a tombstone (a later edit can't bring a deleted link back)
@MainActor
final class RealisticRemote: RemoteSyncStore {
    enum Order { case linksFirst, categoriesFirst }

    let accounts: FakeAccounts
    var order: Order = .linksFirst
    private(set) var isOnline = true
    /// The server answers reads with an error (not the same as being offline).
    var failFetch = false
    /// A slow network: reads or writes wait until released.
    var holdFetch = false
    var holdPushes = false

    private var cache: [String: SyncSnapshot] = [:]
    private var queued: [(userID: String, changes: SyncLedger.Changes, done: CheckedContinuation<Void, Never>)] = []
    private var heldFetches: [CheckedContinuation<Void, Never>] = []
    private var heldPushes: [CheckedContinuation<Void, Never>] = []
    private var listener: (userID: String, onChange: @MainActor (SyncSnapshot) -> Void)?

    init(accounts: FakeAccounts) {
        self.accounts = accounts
        accounts.phones.append(self)
    }

    func fetchAll(userID: String) async throws -> SyncSnapshot {
        if holdFetch { await withCheckedContinuation { heldFetches.append($0) } }
        if failFetch { throw URLError(.cannotConnectToHost) }
        if isOnline { cache[userID] = accounts.cloud(userID).snapshot }
        return cache[userID] ?? SyncSnapshot(links: [], categories: [])
    }

    func push(userID: String, changes: SyncLedger.Changes) async throws {
        if holdPushes { await withCheckedContinuation { heldPushes.append($0) } }
        if isOnline {
            send(userID: userID, changes)
        } else {
            await withCheckedContinuation { queued.append((userID, changes, $0)) }
        }
    }

    func startListening(userID: String, onChange: @escaping @MainActor (SyncSnapshot) -> Void) {
        listener = (userID, onChange)
    }

    func stopListening() { listener = nil }

    var isListening: Bool { listener != nil }

    // Controls

    func goOffline() { isOnline = false }

    /// Queued writes go out, then the listener catches up with everything on the server.
    func goOnline() {
        isOnline = true
        let waiting = queued
        queued = []
        for item in waiting {
            send(userID: item.userID, item.changes)
            item.done.resume()
        }
        if let listener {
            let everything = accounts.cloud(listener.userID).snapshot
            cache[listener.userID] = everything
            deliver(everything)
        }
    }

    func releaseFetches() {
        holdFetch = false
        heldFetches.forEach { $0.resume() }
        heldFetches = []
    }

    func releasePushes() {
        holdPushes = false
        heldPushes.forEach { $0.resume() }
        heldPushes = []
    }

    // Server

    private func send(userID: String, _ changes: SyncLedger.Changes) {
        let cloud = accounts.cloud(userID)
        for link in changes.upsertLinks where !cloud.deletedLinkIDs.contains(link.id) { cloud.links[link.id] = link }
        for id in changes.deletedLinkIDs { cloud.links[id] = nil; cloud.deletedLinkIDs.insert(id) }
        // A category's ID is its name, so making it again really does clear its tombstone.
        for category in changes.upsertCategories {
            cloud.categories[category.key] = category
            cloud.deletedCategoryKeys.remove(category.key)
        }
        for key in changes.deletedCategoryKeys { cloud.categories[key] = nil; cloud.deletedCategoryKeys.insert(key) }
        // A tombstoned doc stays deleted for everyone, so tell others it's deleted, not changed.
        let update = SyncSnapshot(
            links: changes.upsertLinks.filter { !cloud.deletedLinkIDs.contains($0.id) },
            categories: changes.upsertCategories,
            deletedLinkIDs: Set(changes.deletedLinkIDs).union(changes.upsertLinks.map(\.id).filter(cloud.deletedLinkIDs.contains)),
            deletedCategoryKeys: Set(changes.deletedCategoryKeys))
        cache[userID] = cloud.snapshot
        for other in accounts.phones where other !== self && other.isOnline && other.listener?.userID == userID {
            other.cache[userID] = cloud.snapshot
            other.deliver(update)
        }
    }

    private func deliver(_ snapshot: SyncSnapshot) {
        guard let onChange = listener?.onChange else { return }
        let links = SyncSnapshot(links: snapshot.links, categories: [], deletedLinkIDs: snapshot.deletedLinkIDs)
        let categories = SyncSnapshot(links: [], categories: snapshot.categories, deletedCategoryKeys: snapshot.deletedCategoryKeys)
        let parts = order == .linksFirst ? [links, categories] : [categories, links]
        for part in parts where !(part.links.isEmpty && part.categories.isEmpty && part.deletedLinkIDs.isEmpty && part.deletedCategoryKeys.isEmpty) {
            onChange(part)
        }
    }
}

/// An iPhone running the app against the realistic fake. Sync work runs the way the app runs
/// it (in tasks that may wait on the network), so a test never blocks on a queued write.
@MainActor
final class RealPhone {
    let env = TestStore()
    let remote: RealisticRemote
    let defaults = UserDefaults(suiteName: "RealPhone-\(UUID().uuidString)")!
    private(set) var engine: SyncEngine

    init(_ accounts: FakeAccounts) {
        remote = RealisticRemote(accounts: accounts)
        engine = SyncEngine(local: LocalSyncStore(context: env.context), remote: remote, defaults: defaults)
        try? CategoryStore(context: env.context).seedBuiltInsIfNeeded(defaults: defaults)
    }

    var context: NSManagedObjectContext { env.context }
    var links: [Content] { (try? context.fetch(Content.fetchRequest())) ?? [] }
    var urls: [String] { links.compactMap(\.savedLinkUrl).sorted() }
    func link(_ url: String) -> Content? { links.first { URLKey.make($0.savedLinkUrl ?? "") == URLKey.make(url) } }
    func category(_ name: String) -> Category? { CategoryStore(context: context).orderedCategories().first { $0.name == name } }

    /// Lets queued tasks run until they finish or wait on the network.
    func settle() async { for _ in 0..<60 { await Task.yield() } }

    func signIn(_ userID: String = "hiren") async {
        let engine = self.engine
        Task { await engine.start(userID: userID) }
        await settle()
    }

    /// Like the app after any save: sync is told, and may start sending.
    func changed() async {
        let engine = self.engine
        Task { await engine.localDidChange() }
        await settle()
    }

    @discardableResult
    func save(_ url: String, category: Category? = nil) async throws -> Content {
        let link = try LinkSaver(context: context).save(urls: [URL(string: url)!], category: category).first!
        await changed()
        return link
    }

    func goOffline() {
        remote.goOffline()
        engine.connectionChanged(to: .offline)
    }

    func goOnline() async {
        remote.goOnline()
        engine.connectionChanged(to: .online)
        await settle()
    }

    /// The app is closed and opened again: a new engine, the same database and settings.
    func relaunch(signedInAs userID: String = "hiren") async {
        engine.stop()
        engine = SyncEngine(local: LocalSyncStore(context: env.context), remote: remote, defaults: defaults)
        await signIn(userID)
    }
}

// MARK: - Trying to break it

@MainActor
struct AttackSyncTests {
    let accounts = FakeAccounts()
    var hirensCloud: FakeCloud { accounts.cloud("hiren") }

    private func twoPhones() async -> (RealPhone, RealPhone) {
        let a = RealPhone(accounts), b = RealPhone(accounts)
        await a.signIn()
        await b.signIn()
        return (a, b)
    }

    // Offline changes, then the app is closed and opened again

    @Test func renamedOfflineStaysRenamedAfterReopening() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://story.com")
        a.goOffline()
        _ = try LinkStore(context: a.context).update(link, title: "My title", urlString: "https://story.com", note: "")
        await a.changed()
        await a.relaunch()
        #expect(a.link("https://story.com")?.title == "My title")
        await a.goOnline()
        #expect(b.link("https://story.com")?.title == "My title")
    }

    @Test func deletedOfflineStaysDeletedAfterReopening() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://gone.com")
        a.goOffline()
        try LinkStore(context: a.context).delete([link])
        await a.changed()
        await a.relaunch()
        #expect(a.link("https://gone.com") == nil)
        await a.goOnline()
        #expect(b.link("https://gone.com") == nil)
    }

    @Test func unfavoritedOfflineStaysUnfavoritedAfterReopening() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://fav.com")
        try LinkStore(context: a.context).toggleFavorite(link)
        await a.changed()
        a.goOffline()
        try LinkStore(context: a.context).toggleFavorite(link)
        await a.changed()
        await a.relaunch()
        #expect(a.link("https://fav.com")?.isFavorite == false)
        await a.goOnline()
        #expect(b.link("https://fav.com")?.isFavorite == false)
    }

    /// "Sign out anyway" promises unsent changes stay and sync next time.
    @Test func signOutAnywayKeepsOfflineEditsForNextSignIn() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://promise.com")
        a.goOffline()
        _ = try LinkStore(context: a.context).update(link, title: "Edited offline", urlString: "https://promise.com", note: "")
        await a.changed()
        try a.engine.signOut(keepingLinks: true)
        await a.goOnline()
        await a.signIn()
        #expect(a.link("https://promise.com")?.title == "Edited offline")
        #expect(b.link("https://promise.com")?.title == "Edited offline")
    }

    // Another phone's change arrives while this phone has unsent changes

    @Test func anotherPhonesEditDoesNotBringBackALinkDeletedHere() async throws {
        let (a, b) = await twoPhones()
        try await a.save("https://x.com")
        await a.engine.setAutoSync(false)
        try LinkStore(context: a.context).delete([a.link("https://x.com")!])
        await a.changed()
        _ = try LinkStore(context: b.context).update(b.link("https://x.com")!, title: "B's edit", urlString: "https://x.com", note: "")
        await b.changed()
        #expect(a.link("https://x.com") == nil)
        await a.engine.syncNow()
        await a.settle()
        #expect(b.link("https://x.com") == nil)
    }

    // Real offline: writes wait in a queue instead of failing

    @Test func everythingSavedWhileWaitingForInternetIsSent() async throws {
        let (a, b) = await twoPhones()
        a.goOffline()
        try await a.save("https://one.com")
        try await a.save("https://two.com")
        try await a.save("https://three.com")
        await a.goOnline()
        #expect(b.urls == ["https://one.com", "https://three.com", "https://two.com"])
        #expect(a.engine.pendingChanges == 0)
    }

    @Test func deleteOnOnePhoneBeatsAQueuedEditFromTheOther() async throws {
        let (a, b) = await twoPhones()
        try await a.save("https://war.com")
        a.goOffline()
        _ = try LinkStore(context: a.context).update(a.link("https://war.com")!, title: "A edits", urlString: "https://war.com", note: "")
        await a.changed()
        try LinkStore(context: b.context).delete([b.link("https://war.com")!])
        await b.changed()
        await a.goOnline()
        #expect(hirensCloud.links.isEmpty)
        #expect(a.link("https://war.com") == nil)
        #expect(b.link("https://war.com") == nil)
    }

    @Test func linkUploadsNeverClearATombstone() {
        let link = SyncLink(id: UUID(), url: "https://a.com", title: nil, categoryKey: nil, isFavorite: false, savedAt: Date())
        #expect(FirestoreSyncStore.fields(link)["deleted"] == nil)
    }

    // Links and categories arrive separately

    @Test func newCategoryKeepsItsLinkWhenTheLinkArrivesFirst() async throws {
        let (a, b) = await twoPhones()
        b.remote.order = .linksFirst
        let trip = try #require(try CategoryStore(context: a.context).create(name: "Goa Trip", symbol: "airplane", color: .teal))
        try await a.save("https://beach.com", category: trip)
        await b.settle()
        #expect(b.link("https://beach.com")?.category?.name == "Goa Trip")
        await b.changed()                                 // B's own sync runs; it must not undo A
        #expect(a.link("https://beach.com")?.category?.name == "Goa Trip")
        #expect(hirensCloud.links.values.first?.categoryKey == "name:goa trip")
    }

    @Test func renamedCategoryKeepsItsLinksWhenTheCategoryArrivesFirst() async throws {
        let (a, b) = await twoPhones()
        b.remote.order = .categoriesFirst
        let trip = try #require(try CategoryStore(context: a.context).create(name: "Goa Trip", symbol: "airplane", color: .teal))
        try await a.save("https://beach.com", category: trip)
        try CategoryStore(context: a.context).update(trip, name: "Goa 2026", symbol: "airplane", color: .teal)
        await a.changed()
        await b.changed()
        #expect(b.link("https://beach.com")?.category?.name == "Goa 2026")
        #expect(a.link("https://beach.com")?.category?.name == "Goa 2026")
    }

    // Signing out or switching accounts in the middle of a sync

    @Test func signingOutDuringTheFirstSyncStaysSignedOut() async throws {
        let b = RealPhone(accounts)
        await b.signIn()
        try await b.save("https://in-account.com")

        let a = RealPhone(accounts)
        a.remote.holdFetch = true
        await a.signIn()                                   // slow network: still fetching
        try a.engine.signOut(keepingLinks: false)          // the person gives up and signs out
        a.remote.releaseFetches()
        await a.settle()

        #expect(a.links.isEmpty)
        #expect(!a.engine.isRunning)
        #expect(!a.remote.isListening)
        try await b.save("https://after.com")
        #expect(a.links.isEmpty)
    }

    @Test func switchingAccountsWhileSendingKeepsAccountsApart() async throws {
        let a = RealPhone(accounts)
        await a.signIn("hiren")
        a.remote.holdPushes = true
        try await a.save("https://hirens.com")             // Hiren's send is still in flight
        try a.engine.signOut(keepingLinks: false)
        await a.signIn("priya")
        a.remote.releasePushes()
        await a.settle()
        try await a.save("https://priyas.com")

        let priya = accounts.cloud("priya")
        #expect(priya.links.values.map(\.url) == ["https://priyas.com"])
        #expect(priya.deletedLinkIDs.isEmpty)
        #expect(accounts.cloud("hiren").links.values.map(\.url) == ["https://hirens.com"])
    }

    @Test func aFailedFirstSyncRecoversWithoutReopening() async throws {
        let b = RealPhone(accounts)
        await b.signIn()
        try await b.save("https://already-there.com")

        let a = RealPhone(accounts)
        a.remote.failFetch = true
        await a.signIn()
        #expect(a.engine.status.tone == .problem)
        a.remote.failFetch = false
        await a.engine.syncNow()
        await a.settle()
        #expect(a.urls == ["https://already-there.com"])
        #expect(a.engine.status.tone == .good)
        try await b.save("https://live.com")
        #expect(a.urls == ["https://already-there.com", "https://live.com"])
    }

    // Things found while fixing the above

    /// Delete on one phone while the other's app is closed: its favorite mustn't win it back.
    @Test func unfavoritedElsewhereStaysUnfavoritedAfterReopening() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://fav.com")
        try LinkStore(context: a.context).toggleFavorite(link)
        await a.changed()
        b.engine.stop()
        try LinkStore(context: a.context).toggleFavorite(link)
        await a.changed()
        await b.relaunch()
        #expect(b.link("https://fav.com")?.isFavorite == false)
        #expect(a.link("https://fav.com")?.isFavorite == false)
    }

    @Test func categoryDeletedElsewhereStaysDeletedAfterReopening() async throws {
        let (a, b) = await twoPhones()
        let work = try #require(a.category("Work"))
        b.engine.stop()
        try CategoryStore(context: a.context).delete(work, keepLinks: true)
        await a.changed()
        await b.relaunch()
        #expect(b.category("Work") == nil)
        #expect(a.category("Work") == nil)
    }

    /// Hiren → Priya → back to Hiren, removing what's on the phone: Hiren's account must survive.
    @Test func comingBackAfterAnotherAccountNeverDeletesFromTheAccount() async throws {
        let a = RealPhone(accounts)
        await a.signIn("hiren")
        try await a.save("https://hirens.com")
        try a.engine.signOut(keepingLinks: true)
        await a.signIn("priya")
        await a.engine.resolveOtherAccountLinks(addToAccount: false)
        try await a.save("https://priyas.com")
        try a.engine.signOut(keepingLinks: true)
        await a.signIn("hiren")
        await a.engine.resolveOtherAccountLinks(addToAccount: false)
        await a.settle()
        #expect(accounts.cloud("hiren").links.values.map(\.url) == ["https://hirens.com"])
        #expect(accounts.cloud("hiren").deletedLinkIDs.isEmpty)
        #expect(a.urls == ["https://hirens.com"])
    }

    /// A send that ends after sign-out must not write into the next person's records.
    @Test func aSendFinishingAfterSignOutLeavesTheNextAccountAlone() async throws {
        let a = RealPhone(accounts)
        await a.signIn("hiren")
        a.remote.holdPushes = true
        try await a.save("https://hirens.com")
        try a.engine.signOut(keepingLinks: true)
        await a.signIn("priya")
        let engine = a.engine
        Task { await engine.resolveOtherAccountLinks(addToAccount: false) }   // its send is held too
        await a.settle()
        a.remote.releasePushes()
        await a.settle()
        try await a.save("https://priyas.com")
        #expect(accounts.cloud("priya").links.values.map(\.url) == ["https://priyas.com"])
        #expect(a.engine.pendingChanges == 0)
    }

    @Test func changesMadeDuringASlowSendAreSentToo() async throws {
        let (a, b) = await twoPhones()
        a.remote.holdPushes = true
        try await a.save("https://first.com")
        try await a.save("https://second.com")
        a.remote.releasePushes()
        await a.settle()
        #expect(b.urls == ["https://first.com", "https://second.com"])
    }

    @Test func aFailedFirstSyncRetriesWhenYouComeBackToTheApp() async {
        let b = RealPhone(accounts)
        await b.signIn()
        let a = RealPhone(accounts)
        a.remote.failFetch = true
        await a.signIn()
        a.remote.failFetch = false
        await a.changed()
        #expect(a.engine.status.tone == .good)
        #expect(a.remote.isListening)
    }

    // Removing links on sign-out

    @Test func removeFromThisIPhoneAlsoDeletesTheirPictures() async throws {
        let a = RealPhone(accounts)
        await a.signIn()
        let link = try await a.save("https://private.com")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        link.thumbIconUrl = ThumbnailStore.save(Data([1, 2, 3]), name: "thumb_private", in: directory)
        try a.context.save()
        let file = try #require(ThumbnailStore.fileURL(forStored: link.thumbIconUrl, in: directory))
        #expect(FileManager.default.fileExists(atPath: file.path))

        try LocalSyncStore(context: a.context, thumbnails: directory).removeAll()

        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
