import CoreData
import Foundation
import Testing
@testable import Link_Manager

/// An in-memory stand-in for the user's Firestore data.
@MainActor
final class FakeRemote: RemoteSyncStore {
    var links: [UUID: SyncLink] = [:]
    var categories: [String: SyncCategory] = [:]
    var deletedLinkIDs: Set<UUID> = []
    var failNextPush = false
    private(set) var pushCount = 0
    private var listener: (@MainActor (SyncSnapshot) -> Void)?

    func fetchAll(userID: String) async throws -> SyncSnapshot {
        SyncSnapshot(links: Array(links.values), categories: Array(categories.values), deletedLinkIDs: deletedLinkIDs)
    }

    func push(userID: String, changes: SyncLedger.Changes) async throws {
        if failNextPush { failNextPush = false; throw URLError(.badServerResponse) }
        pushCount += 1
        for link in changes.upsertLinks { links[link.id] = link }
        for id in changes.deletedLinkIDs { links[id] = nil; deletedLinkIDs.insert(id) }
        for category in changes.upsertCategories { categories[category.key] = category }
        for key in changes.deletedCategoryKeys { categories[key] = nil }
    }

    func startListening(userID: String, onChange: @escaping @MainActor (SyncSnapshot) -> Void) { listener = onChange }
    func stopListening() { listener = nil }

    /// Another device changed something.
    func sendFromOtherDevice(_ snapshot: SyncSnapshot) { listener?(snapshot) }
}

private func link(_ url: String, id: UUID = UUID(), title: String? = nil, category: String? = nil,
                  favorite: Bool = false, saved: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> SyncLink {
    SyncLink(id: id, url: url, title: title, categoryKey: category, isFavorite: favorite, savedAt: saved)
}

// MARK: - What changed since the last sync

@MainActor
struct SyncLedgerTests {
    let a = link("https://a.com", title: "A")
    let b = link("https://b.com")

    @Test func nothingChangedRightAfterASync() {
        var ledger = SyncLedger()
        ledger.record(links: [a, b], categories: [], at: Date())
        #expect(ledger.changes(links: [a, b], categories: []).count == 0)
    }

    @Test func editedLinkIsOneChange() {
        var ledger = SyncLedger()
        ledger.record(links: [a], categories: [], at: Date())
        var edited = a
        edited.title = "Renamed"
        let changes = ledger.changes(links: [edited], categories: [])
        #expect(changes.upsertLinks == [edited])
        #expect(changes.count == 1)
    }

    @Test func newLinkIsOneChange() {
        var ledger = SyncLedger()
        ledger.record(links: [a], categories: [], at: Date())
        #expect(ledger.changes(links: [a, b], categories: []).upsertLinks == [b])
    }

    @Test func deletedLinkIsOneChange() {
        var ledger = SyncLedger()
        ledger.record(links: [a, b], categories: [], at: Date())
        let changes = ledger.changes(links: [a], categories: [])
        #expect(changes.deletedLinkIDs == [b.id])
        #expect(changes.count == 1)
    }

    @Test func categoryChangesCountToo() {
        var ledger = SyncLedger()
        let fitness = SyncCategory(key: "name:fitness", name: "Fitness")
        ledger.record(links: [], categories: [fitness], at: Date())
        var renamed = fitness
        renamed.colorName = "green"
        #expect(ledger.changes(links: [], categories: [renamed]).upsertCategories == [renamed])
        #expect(ledger.changes(links: [], categories: []).deletedCategoryKeys == ["name:fitness"])
    }

    @Test func savesAndLoadsPerAccount() {
        let defaults = UserDefaults(suiteName: "SyncLedgerTests-\(UUID().uuidString)")!
        var ledger = SyncLedger()
        ledger.record(links: [a], categories: [], at: Date(timeIntervalSince1970: 5))
        ledger.save(for: "hiren", in: defaults)

        #expect(SyncLedger.load(for: "hiren", from: defaults) == ledger)
        #expect(SyncLedger.load(for: "priya", from: defaults) == SyncLedger())
    }
}

// MARK: - Reading and writing this iPhone's links

@MainActor
struct LocalSyncStoreTests {
    let env = TestStore()
    var store: LocalSyncStore { LocalSyncStore(context: env.context) }

    @Test func snapshotDescribesLinksAndCategories() throws {
        let recipes = CategoryStore(context: env.context).makeCategory(name: "Recipes", symbol: "fork.knife", color: .green, builtInKey: "recipes")
        let saved = env.makeLink("https://dal.com", category: recipes)
        saved.title = "Dal makhani"
        saved.isFavorite = true
        try env.context.save()

        let snapshot = store.snapshot()

        #expect(snapshot.links.count == 1)
        #expect(snapshot.links[0].url == "https://dal.com")
        #expect(snapshot.links[0].title == "Dal makhani")
        #expect(snapshot.links[0].isFavorite)
        #expect(snapshot.links[0].categoryKey == "builtin:recipes")
        #expect(snapshot.categories.map(\.key) == ["builtin:recipes"])
        #expect(snapshot.categories[0].colorName == "green")
    }

    @Test func applyAddsLinksAndTheirCategories() throws {
        let travel = SyncCategory(key: "name:travel", name: "Travel", symbolName: "airplane", colorName: "teal")
        try store.apply(links: [link("https://goa.com", title: "Goa", category: travel.key)], categories: [travel])

        let snapshot = store.snapshot()
        #expect(snapshot.links.first?.title == "Goa")
        #expect(snapshot.links.first?.categoryKey == "name:travel")
        #expect(snapshot.categories.first?.symbolName == "airplane")
    }

    @Test func applyUpdatesTheSameLinkInsteadOfDuplicating() throws {
        let id = UUID()
        try store.apply(links: [link("https://a.com", id: id, title: "Old")], categories: [])
        try store.apply(links: [link("https://a.com", id: id, title: "New")], categories: [])

        #expect(store.snapshot().links.map(\.title) == ["New"])
    }

    @Test func applyAdoptsTheAccountIDForTheSameAddress() throws {
        env.makeLink("https://a.com")
        try env.context.save()
        let accountID = UUID()

        try store.apply(links: [link("https://a.com/", id: accountID)], categories: [])

        #expect(store.snapshot().links.map(\.id) == [accountID])
    }

    @Test func deleteRemovesLinksByID() throws {
        let id = UUID()
        try store.apply(links: [link("https://a.com", id: id), link("https://b.com")], categories: [])
        try store.delete(linkIDs: [id], categoryKeys: [])

        #expect(store.snapshot().links.map(\.url) == ["https://b.com"])
    }

    @Test func deletingACategoryKeepsItsLinksInUnsorted() throws {
        let work = SyncCategory(key: "name:work", name: "Work")
        try store.apply(links: [link("https://a.com", category: work.key)], categories: [work])
        try store.delete(linkIDs: [], categoryKeys: [work.key])

        #expect(store.snapshot().links.first?.categoryKey == nil)
        #expect(store.snapshot().categories.isEmpty)
    }
}

// MARK: - The engine: sign-in, automatic sync, Sync now

@MainActor
struct SyncEngineTests {
    let env = TestStore()
    let remote = FakeRemote()
    let defaults = UserDefaults(suiteName: "SyncEngineTests-\(UUID().uuidString)")!

    func makeEngine() -> SyncEngine {
        SyncEngine(local: LocalSyncStore(context: env.context), remote: remote, defaults: defaults)
    }

    @Test func firstSignInUploadsThisIPhonesLinks() async throws {
        env.makeLink("https://a.com")
        try env.context.save()
        let engine = makeEngine()

        await engine.start(userID: "hiren")

        #expect(remote.links.values.map(\.url) == ["https://a.com"])
        #expect(engine.pendingChanges == 0)
    }

    @Test func firstSignInBringsDownTheAccountsLinks() async {
        remote.links = Dictionary(uniqueKeysWithValues: (1...3).map { i in
            let l = link("https://site.com/\(i)")
            return (l.id, l)
        })
        let engine = makeEngine()

        await engine.start(userID: "hiren")

        #expect(env.count(Content.self) == 3)
    }

    @Test func sameAddressOnBothSidesBecomesOneLink() async throws {
        env.makeLink("https://a.com")
        try env.context.save()
        let remoteLink = link("https://a.com", favorite: true)
        remote.links[remoteLink.id] = remoteLink
        let engine = makeEngine()

        await engine.start(userID: "hiren")

        #expect(env.count(Content.self) == 1)
        #expect(remote.links.count == 1)
    }

    @Test func automaticSyncSendsChangesStraightAway() async throws {
        let engine = makeEngine()
        await engine.start(userID: "hiren")

        env.makeLink("https://new.com")
        try env.context.save()
        await engine.localDidChange()

        #expect(remote.links.values.contains { $0.url == "https://new.com" })
        #expect(engine.pendingChanges == 0)
    }

    @Test func withAutomaticSyncOffChangesWait() async throws {
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        await engine.setAutoSync(false)

        env.makeLink("https://new.com")
        try env.context.save()
        await engine.localDidChange()

        #expect(remote.links.isEmpty)
        #expect(engine.pendingChanges == 1)
        #expect(engine.status.action == .syncNow)
    }

    @Test func syncNowSendsWaitingChanges() async throws {
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        await engine.setAutoSync(false)
        env.makeLink("https://new.com")
        try env.context.save()
        await engine.localDidChange()

        await engine.syncNow()

        #expect(remote.links.count == 1)
        #expect(engine.pendingChanges == 0)
    }

    @Test func turningAutomaticSyncBackOnSendsWaitingChanges() async throws {
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        await engine.setAutoSync(false)
        env.makeLink("https://new.com")
        try env.context.save()
        await engine.localDidChange()

        await engine.setAutoSync(true)

        #expect(remote.links.count == 1)
    }

    /// Reopening the app with Sync automatically off must not send changes; they wait for Sync now.
    @Test func reopeningWithAutomaticSyncOffDoesNotSend() async throws {
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        await engine.setAutoSync(false)
        env.makeLink("https://waiting.com")
        try env.context.save()
        engine.stop()

        let reopened = makeEngine()
        await reopened.start(userID: "hiren")

        #expect(remote.links.isEmpty)
        #expect(reopened.pendingChanges == 1)
    }

    @Test func firstSignInSendsEvenWithAutomaticSyncOff() async throws {
        env.makeLink("https://a.com")
        try env.context.save()
        let engine = makeEngine()
        await engine.setAutoSync(false)

        await engine.start(userID: "hiren")

        #expect(remote.links.count == 1)
    }

    @Test func automaticSyncSettingIsRemembered() async {
        let engine = makeEngine()
        await engine.setAutoSync(false)
        #expect(!makeEngine().autoSync)
    }

    @Test func changesFromAnotherDeviceArrive() async {
        let engine = makeEngine()
        await engine.start(userID: "hiren")

        remote.sendFromOtherDevice(SyncSnapshot(links: [link("https://ipad.com", title: "From iPad")], categories: []))

        #expect(LocalSyncStore(context: env.context).snapshot().links.map(\.title) == ["From iPad"])
        #expect(engine.pendingChanges == 0)
    }

    @Test func deleteOnAnotherDeviceRemovesItHere() async throws {
        let id = UUID()
        remote.links[id] = link("https://a.com", id: id)
        let engine = makeEngine()
        await engine.start(userID: "hiren")

        remote.sendFromOtherDevice(SyncSnapshot(links: [], categories: [], deletedLinkIDs: [id]))

        #expect(env.count(Content.self) == 0)
        #expect(engine.pendingChanges == 0)
    }

    @Test func deletingHereDeletesInTheAccount() async throws {
        env.makeLink("https://a.com")
        try env.context.save()
        let engine = makeEngine()
        await engine.start(userID: "hiren")

        try LinkStore(context: env.context).delete(try env.context.fetch(Content.fetchRequest()))
        await engine.localDidChange()

        #expect(remote.links.isEmpty)
        #expect(remote.deletedLinkIDs.count == 1)
    }

    @Test func serverErrorIsShownAndKeepsTheChange() async throws {
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        remote.failNextPush = true

        env.makeLink("https://new.com")
        try env.context.save()
        await engine.localDidChange()

        #expect(engine.pendingChanges == 1)
        #expect(engine.status.action == .tryNow)
    }

    @Test func offlineStatusWhileAutomatic() async {
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        engine.connectionChanged(to: .offline)
        #expect(engine.status.text.hasPrefix("Waiting for internet"))
    }

    /// The network monitor can be wrong (the Simulator often is); a write the server took is proof.
    @Test func successfulSendMeansOnlineEvenIfTheMonitorSaysOffline() async throws {
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        engine.connectionChanged(to: .offline)

        env.makeLink("https://new.com")
        try env.context.save()
        await engine.localDidChange()

        #expect(engine.connection == .online)
        #expect(engine.status.tone == .good)
    }

    @Test func signOutKeepingLinksLeavesThemHere() async throws {
        env.makeLink("https://a.com")
        try env.context.save()
        let engine = makeEngine()
        await engine.start(userID: "hiren")

        try engine.signOut(keepingLinks: true)

        #expect(env.count(Content.self) == 1)
        #expect(!engine.isRunning)
    }

    /// Removing links from this iPhone must never delete them from the account.
    @Test func signOutRemovingLinksClearsThisIPhoneOnly() async throws {
        env.makeLink("https://a.com")
        try env.context.save()
        let engine = makeEngine()
        await engine.start(userID: "hiren")

        try engine.signOut(keepingLinks: false)
        await engine.localDidChange()

        #expect(env.count(Content.self) == 0)
        #expect(remote.links.count == 1)
        #expect(remote.deletedLinkIDs.isEmpty)
        #expect(env.count(Category.self) == BuiltInCategory.seededOnFirstLaunch.count)
    }

    @Test func signingInAgainAfterRemovingBringsLinksBack() async throws {
        env.makeLink("https://a.com")
        try env.context.save()
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        try engine.signOut(keepingLinks: false)

        await engine.start(userID: "hiren")

        #expect(env.count(Content.self) == 1)
        #expect(remote.deletedLinkIDs.isEmpty)
    }

    @Test func signingOutStopsListening() async {
        let engine = makeEngine()
        await engine.start(userID: "hiren")
        engine.stop()

        remote.sendFromOtherDevice(SyncSnapshot(links: [link("https://late.com")], categories: []))

        #expect(env.count(Content.self) == 0)
        #expect(!engine.isRunning)
    }
}
