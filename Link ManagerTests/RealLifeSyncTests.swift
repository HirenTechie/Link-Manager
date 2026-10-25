import CoreData
import Foundation
import Testing
@testable import Link_Manager

// MARK: - Two iPhones and one account

/// The account's data in "Firestore", shared by every device signed in to it.
@MainActor
final class FakeCloud {
    var links: [UUID: SyncLink] = [:]
    var deletedLinkIDs: Set<UUID> = []
    var categories: [String: SyncCategory] = [:]
    var deletedCategoryKeys: Set<String> = []
    var devices: [FakeDeviceRemote] = []

    var snapshot: SyncSnapshot {
        SyncSnapshot(links: Array(links.values), categories: Array(categories.values),
                     deletedLinkIDs: deletedLinkIDs, deletedCategoryKeys: deletedCategoryKeys)
    }
}

/// One device's connection to the cloud. Offline, writes fail and live updates are missed;
/// coming back online catches up, as Firestore's listener does.
@MainActor
final class FakeDeviceRemote: RemoteSyncStore {
    let cloud: FakeCloud
    var isOnline = true {
        didSet { if isOnline && !oldValue { listener?(cloud.snapshot) } }
    }
    private var listener: (@MainActor (SyncSnapshot) -> Void)?

    init(cloud: FakeCloud) {
        self.cloud = cloud
        cloud.devices.append(self)
    }

    func fetchAll(userID: String) async throws -> SyncSnapshot {
        guard isOnline else { throw URLError(.notConnectedToInternet) }
        return cloud.snapshot
    }

    func push(userID: String, changes: SyncLedger.Changes) async throws {
        guard isOnline else { throw URLError(.notConnectedToInternet) }
        for link in changes.upsertLinks { cloud.links[link.id] = link; cloud.deletedLinkIDs.remove(link.id) }
        for id in changes.deletedLinkIDs { cloud.links[id] = nil; cloud.deletedLinkIDs.insert(id) }
        for category in changes.upsertCategories { cloud.categories[category.key] = category; cloud.deletedCategoryKeys.remove(category.key) }
        for key in changes.deletedCategoryKeys { cloud.categories[key] = nil; cloud.deletedCategoryKeys.insert(key) }
        let update = SyncSnapshot(links: changes.upsertLinks, categories: changes.upsertCategories,
                                  deletedLinkIDs: Set(changes.deletedLinkIDs), deletedCategoryKeys: Set(changes.deletedCategoryKeys))
        for other in cloud.devices where other !== self && other.isOnline { other.listener?(update) }
    }

    func startListening(userID: String, onChange: @escaping @MainActor (SyncSnapshot) -> Void) { listener = onChange }
    func stopListening() { listener = nil }
}

/// One iPhone: its own database, settings and sync engine.
@MainActor
final class Phone {
    let env = TestStore()
    let remote: FakeDeviceRemote
    let defaults = UserDefaults(suiteName: "Phone-\(UUID().uuidString)")!
    private(set) lazy var engine = SyncEngine(local: LocalSyncStore(context: env.context), remote: remote, defaults: defaults)

    init(cloud: FakeCloud) {
        remote = FakeDeviceRemote(cloud: cloud)
        try? CategoryStore(context: env.context).seedBuiltInsIfNeeded(defaults: defaults)
    }

    var context: NSManagedObjectContext { env.context }

    func signIn(_ userID: String = "hiren") async { await engine.start(userID: userID) }

    /// Saves like the New link sheet, then lets sync react as the app does after a save.
    @discardableResult
    func save(_ url: String, category: Category? = nil) async throws -> Content {
        let link = try LinkSaver(context: context).save(urls: [URL(string: url)!], category: category).first!
        await engine.localDidChange()
        return link
    }

    func link(_ url: String) -> Content? {
        links.first { URLKey.make($0.savedLinkUrl ?? "") == URLKey.make(url) }
    }

    var links: [Content] { (try? context.fetch(Content.fetchRequest())) ?? [] }
    var urls: [String] { links.compactMap(\.savedLinkUrl).sorted() }

    func category(_ name: String) -> Category? {
        CategoryStore(context: context).orderedCategories().first { $0.name == name }
    }

    func changed() async { await engine.localDidChange() }

    func goOffline() {
        remote.isOnline = false
        engine.connectionChanged(to: .offline)
    }

    func goOnline() async {
        remote.isOnline = true
        engine.connectionChanged(to: .online)
        await engine.syncNow()
    }
}

// MARK: - Real-life cases

@MainActor
struct RealLifeSyncTests {
    let cloud = FakeCloud()

    private func twoPhones() async -> (Phone, Phone) {
        let a = Phone(cloud: cloud), b = Phone(cloud: cloud)
        await a.signIn()
        await b.signIn()
        return (a, b)
    }

    // Everyday use

    @Test func savedOnOnePhoneShowsOnTheOther() async throws {
        let (a, b) = await twoPhones()
        try await a.save("https://news.com/story")
        #expect(b.urls == ["https://news.com/story"])
    }

    @Test func deletedOnOnePhoneGoesFromTheOther() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://news.com/story")
        try LinkStore(context: a.context).delete([link])
        await a.changed()
        #expect(b.urls.isEmpty)
    }

    @Test func renamedOnOnePhoneIsRenamedOnTheOther() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://news.com/story")
        _ = try LinkStore(context: a.context).update(link, title: "Read later", urlString: "https://news.com/story", note: "for Sunday")
        await a.changed()
        #expect(b.link("https://news.com/story")?.title == "Read later")
        #expect(b.link("https://news.com/story")?.subtitle == "for Sunday")
    }

    @Test func favoriteOnOnePhoneIsFavoriteOnTheOther() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://news.com/story")
        try LinkStore(context: a.context).toggleFavorite(link)
        await a.changed()
        #expect(b.link("https://news.com/story")?.isFavorite == true)
    }

    @Test func movedToACategoryOnTheOtherPhoneToo() async throws {
        let (a, b) = await twoPhones()
        let link = try await a.save("https://recipe.com/dal")
        try LinkStore(context: a.context).move([link], to: a.category("Recipes"))
        await a.changed()
        #expect(b.link("https://recipe.com/dal")?.category?.name == "Recipes")
    }

    @Test func newCategoryAndItsLinkArriveTogether() async throws {
        let (a, b) = await twoPhones()
        let trips = try #require(try CategoryStore(context: a.context).create(name: "Goa Trip", symbol: "airplane", color: .teal))
        try await a.save("https://beach.com", category: trips)
        #expect(b.link("https://beach.com")?.category?.name == "Goa Trip")
    }

    @Test func deletingACategoryKeepsItsLinksInUnsortedOnBothPhones() async throws {
        let (a, b) = await twoPhones()
        let work = try #require(a.category("Work"))
        try await a.save("https://jira.com", category: work)
        try CategoryStore(context: a.context).delete(work, keepLinks: true)
        await a.changed()
        #expect(b.category("Work") == nil)
        #expect(b.link("https://jira.com") != nil)
        #expect(b.link("https://jira.com")?.category == nil)
    }

    @Test func categoryNamesWithSlashesSync() async throws {
        let (a, b) = await twoPhones()
        let odd = try #require(try CategoryStore(context: a.context).create(name: "AC/DC 50%", symbol: "music.note", color: .red))
        try await a.save("https://band.com", category: odd)
        #expect(b.link("https://band.com")?.category?.name == "AC/DC 50%")
        #expect(FirestoreSyncStore.documentID(for: "name:ac/dc 50%") == "name:ac%2Fdc 50%25")
    }

    // Duplicates

    @Test func sameLinkSavedOnBothPhonesOfflineEndsUpOnce() async throws {
        let (a, b) = await twoPhones()
        a.goOffline(); b.goOffline()
        try await a.save("https://same.com/page")
        try await b.save("https://same.com/page/")
        await a.goOnline()
        await b.goOnline()
        await a.goOnline()
        #expect(a.links.count == 1)
        #expect(b.links.count == 1)
        #expect(cloud.links.count == 1)
    }

    @Test func sameLinkSavedTwiceOnOnePhoneIsOneLinkInTheAccount() async throws {
        let (a, b) = await twoPhones()
        try await a.save("https://twice.com")
        try await a.save("https://twice.com")
        #expect(cloud.links.count == 1)
        #expect(b.links.count == 1)
        #expect(a.links.count == 1)
    }

    @Test func savingAgainMovesItToTheTopAndKeepsYourEdits() async throws {
        let (a, _) = await twoPhones()
        let first = try await a.save("https://again.com")
        _ = try LinkStore(context: a.context).update(first, title: "My name", urlString: "https://again.com", note: "keep me")
        try LinkStore(context: a.context).toggleFavorite(first)
        let older = try #require(first.creationDate)

        let again = try LinkSaver(context: a.context).save(urls: [URL(string: "https://AGAIN.com/")!], category: a.category("News"),
                                                           now: older.addingTimeInterval(60)).first
        #expect(again == first)
        #expect(first.title == "My name")
        #expect(first.subtitle == "keep me")
        #expect(first.isFavorite)
        #expect(first.category?.name == "News")
        #expect(first.creationDate! > older)
    }

    // Offline

    @Test func linksSavedOfflineSyncWhenBackOnline() async throws {
        let (a, b) = await twoPhones()
        a.goOffline()
        try await a.save("https://plane.com/1")
        try await a.save("https://plane.com/2")
        #expect(b.links.isEmpty)
        #expect(a.engine.pendingChanges == 2)
        await a.goOnline()
        #expect(b.urls == ["https://plane.com/1", "https://plane.com/2"])
        #expect(a.engine.pendingChanges == 0)
    }

    @Test func phoneThatWasOfflineCatchesUpOnEverything() async throws {
        let (a, b) = await twoPhones()
        let old = try await a.save("https://old.com")
        b.goOffline()
        try await a.save("https://new.com")
        try LinkStore(context: a.context).delete([old])
        await a.changed()
        await b.goOnline()
        #expect(b.urls == ["https://new.com"])
    }

    @Test func bothPhonesAddWhileApartAndKeepEverything() async throws {
        let (a, b) = await twoPhones()
        a.goOffline(); b.goOffline()
        try await a.save("https://a1.com"); try await a.save("https://a2.com")
        try await b.save("https://b1.com"); try await b.save("https://b2.com"); try await b.save("https://b3.com")
        await a.goOnline(); await b.goOnline(); await a.goOnline()
        #expect(a.links.count == 5)
        #expect(b.links.count == 5)
    }

    /// One phone deletes, the other (offline) renames the same link: the delete wins.
    @Test func deleteBeatsAnOfflineEdit() async throws {
        let (a, b) = await twoPhones()
        try await a.save("https://fight.com")
        b.goOffline()
        try LinkStore(context: a.context).delete([a.link("https://fight.com")!])
        await a.changed()
        _ = try LinkStore(context: b.context).update(b.link("https://fight.com")!, title: "Mine", urlString: "https://fight.com", note: "")
        await b.changed()
        await b.goOnline()
        #expect(b.links.isEmpty)
        #expect(cloud.links.isEmpty)
    }

    @Test func serverErrorKeepsTheChangeAndRetries() async throws {
        let (a, b) = await twoPhones()
        a.remote.isOnline = false          // the server refuses, though the phone thinks it's online
        try await a.save("https://retry.com")
        #expect(a.engine.status.tone == .problem)
        a.remote.isOnline = true
        await a.engine.syncNow()
        #expect(b.urls == ["https://retry.com"])
        #expect(a.engine.status.tone == .good)
    }

    // Signing out and in

    @Test func signOutKeepingLinksThenBackInLosesNothingAndAddsNoCopies() async throws {
        let (a, _) = await twoPhones()
        try await a.save("https://keep.com")
        try a.engine.signOut(keepingLinks: true)
        try await a.save("https://while-signed-out.com")
        await a.signIn()
        #expect(a.links.count == 2)
        #expect(cloud.links.count == 2)
    }

    @Test func signOutRemovingLinksThenBackInBringsThemAll() async throws {
        let (a, b) = await twoPhones()
        try await a.save("https://one.com")
        try await b.save("https://two.com")
        try a.engine.signOut(keepingLinks: false)
        #expect(a.links.isEmpty)
        #expect(b.links.count == 2)               // the other phone is untouched
        await a.signIn()
        #expect(a.urls == ["https://one.com", "https://two.com"])
    }

    @Test func signingInOnANewPhoneMergesWithoutCopies() async throws {
        let a = Phone(cloud: cloud)
        await a.signIn()
        try await a.save("https://shared.com")
        try await a.save("https://only-in-account.com")

        let newPhone = Phone(cloud: cloud)
        try await newPhone.save("https://shared.com")     // saved before signing in
        try await newPhone.save("https://only-here.com")
        await newPhone.signIn()

        #expect(newPhone.links.count == 3)
        #expect(cloud.links.count == 3)
    }

    @Test func autoSyncOffKeepsChangesUntilSyncNow() async throws {
        let (a, b) = await twoPhones()
        await a.engine.setAutoSync(false)
        try await a.save("https://later.com")
        #expect(b.links.isEmpty)
        await a.engine.syncNow()
        #expect(b.urls == ["https://later.com"])
    }

    // Categories

    @Test func renamingACustomCategoryKeepsItsLinksInItOnTheOtherPhone() async throws {
        let (a, b) = await twoPhones()
        let trip = try #require(try CategoryStore(context: a.context).create(name: "Goa Trip", symbol: "airplane", color: .teal))
        try await a.save("https://beach.com", category: trip)
        try CategoryStore(context: a.context).update(trip, name: "Goa 2026", symbol: "airplane", color: .teal)
        await a.changed()
        #expect(b.category("Goa Trip") == nil)
        #expect(b.link("https://beach.com")?.category?.name == "Goa 2026")
    }

    @Test func renamingABuiltInCategorySyncs() async throws {
        let (a, b) = await twoPhones()
        let news = try #require(a.category("News"))
        try await a.save("https://paper.com", category: news)
        try CategoryStore(context: a.context).update(news, name: "Headlines", symbol: "newspaper", color: .blue)
        await a.changed()
        #expect(b.category("News") == nil)
        #expect(b.link("https://paper.com")?.category?.name == "Headlines")
    }

    @Test func deletingACategoryWithItsLinksDeletesThemOnBothPhones() async throws {
        let (a, b) = await twoPhones()
        let shop = try #require(a.category("Shopping"))
        try await a.save("https://shoes.com", category: shop)
        try await a.save("https://bag.com", category: shop)
        try await a.save("https://keep.com")
        try CategoryStore(context: a.context).delete(shop, keepLinks: false)
        await a.changed()
        #expect(b.urls == ["https://keep.com"])
        #expect(b.category("Shopping") == nil)
    }

    // The app closes before it could send

    @Test func appClosedWhileOfflineSendsOnNextLaunch() async throws {
        let (a, b) = await twoPhones()
        a.goOffline()
        try await a.save("https://unsent.com")
        a.engine.stop()                                   // the app is closed

        let reopened = SyncEngine(local: LocalSyncStore(context: a.context), remote: a.remote, defaults: a.defaults)
        a.remote.isOnline = true
        await reopened.start(userID: "hiren")
        #expect(b.urls == ["https://unsent.com"])
        #expect(reopened.pendingChanges == 0)
    }

    // Another account on the same iPhone

    /// Signs Hiren out (keeping links), then signs Priya in on the same iPhone.
    private func hirenThenPriya() async throws -> (Phone, FakeCloud, SyncEngine) {
        let a = Phone(cloud: cloud)
        await a.signIn("hiren")
        try await a.save("https://hirens-private.com")
        try a.engine.signOut(keepingLinks: true)

        let priyasCloud = FakeCloud()
        let engine = SyncEngine(local: LocalSyncStore(context: a.context), remote: FakeDeviceRemote(cloud: priyasCloud), defaults: a.defaults)
        await engine.start(userID: "priya")
        return (a, priyasCloud, engine)
    }

    @Test func anotherAccountIsAskedFirstAndNothingIsSent() async throws {
        let (_, priyasCloud, engine) = try await hirenThenPriya()
        #expect(engine.otherAccountLinkCount == 1)
        #expect(priyasCloud.links.isEmpty)
        await engine.localDidChange()
        #expect(priyasCloud.links.isEmpty)
    }

    @Test func addingThemPutsThemInTheNewAccount() async throws {
        let (_, priyasCloud, engine) = try await hirenThenPriya()
        await engine.resolveOtherAccountLinks(addToAccount: true)
        #expect(priyasCloud.links.values.map(\.url) == ["https://hirens-private.com"])
        #expect(engine.otherAccountLinkCount == nil)
        #expect(engine.isRunning)
    }

    @Test func removingThemClearsThisIPhoneOnlyAndBringsTheNewAccountsLinks() async throws {
        let (a, priyasCloud, _) = try await hirenThenPriya()
        let priyasLink = SyncLink(id: UUID(), url: "https://priya.com", title: nil, categoryKey: nil, isFavorite: false, savedAt: Date())
        priyasCloud.links[priyasLink.id] = priyasLink
        let engine = SyncEngine(local: LocalSyncStore(context: a.context), remote: FakeDeviceRemote(cloud: priyasCloud), defaults: a.defaults)
        await engine.start(userID: "priya")

        await engine.resolveOtherAccountLinks(addToAccount: false)

        #expect(a.urls == ["https://priya.com"])
        #expect(priyasCloud.links.count == 1)
        #expect(cloud.links.count == 1)                 // Hiren's account still has his link
    }

    @Test func sameAccountAgainIsNotAsked() async throws {
        let a = Phone(cloud: cloud)
        await a.signIn("hiren")
        try await a.save("https://mine.com")
        try a.engine.signOut(keepingLinks: true)
        await a.signIn("hiren")
        #expect(a.engine.otherAccountLinkCount == nil)
    }

    @Test func linksSavedBeforeEverSigningInAreNotAsked() async throws {
        let a = Phone(cloud: cloud)
        try await a.save("https://before.com")
        await a.signIn("hiren")
        #expect(a.engine.otherAccountLinkCount == nil)
        #expect(cloud.links.count == 1)
    }

    @Test func afterRemovingOnSignOutAnotherAccountIsNotAsked() async throws {
        let a = Phone(cloud: cloud)
        await a.signIn("hiren")
        try await a.save("https://mine.com")
        try a.engine.signOut(keepingLinks: false)
        try await a.save("https://saved-signed-out.com")
        await a.signIn("priya")
        #expect(a.engine.otherAccountLinkCount == nil)
    }
}

// MARK: - Pasted and shared text

@MainActor
struct LinkInputTests {
    @Test func findsLinksWithoutHttps() {
        #expect(URLExtractor.urls(in: "look at www.apple.com/iphone").map(\.host) == ["www.apple.com"])
    }

    @Test func findsSeveralLinksOnceEach() {
        let text = "https://a.com and https://b.com, again https://a.com"
        #expect(URLExtractor.urls(in: text).map(\.absoluteString) == ["https://a.com", "https://b.com"])
    }

    @Test func ignoresTextThatIsNotALink() {
        #expect(URLExtractor.urls(in: "hello brother, see you at 5").isEmpty)
    }

    @Test func ignoresMailPhoneAndScriptLinks() {
        #expect(URLExtractor.urls(in: "mailto:me@x.com tel:+911234567890 javascript:alert(1)").isEmpty)
    }

    @Test func findsLinksInsideAShareFromInstagram() {
        let shared = "Check out this reel! https://www.instagram.com/reel/DAbc123/?igsh=MWx0 #recipe"
        #expect(URLExtractor.urls(in: shared).first?.host == "www.instagram.com")
    }

    @Test func linkTypedWithoutHttpsIsSavedAsHttps() {
        #expect(URLExtractor.urls(in: "www.apple.com/iphone").first?.scheme == "https")
        #expect(URLExtractor.urls(in: "http://old-site.com").first?.scheme == "http")   // typed http stays
    }

    @Test func httpAndWwwDontMakeADifferentLink() {
        #expect(URLKey.make("http://www.apple.com/iphone") == URLKey.make("https://apple.com/iphone/"))
    }

    @Test func savingTheSameLinkTypedTwoWaysKeepsOne() throws {
        let env = TestStore()
        try LinkSaver(context: env.context).save(urls: URLExtractor.urls(in: "www.apple.com/iphone"), category: nil)
        try LinkSaver(context: env.context).save(urls: URLExtractor.urls(in: "https://www.Apple.com/iphone/"), category: nil)
        #expect(env.count(Content.self) == 1)
    }

    @Test func sameLinkWithDifferentCaseOrSlashIsTheSameLink() {
        #expect(URLKey.make("https://Apple.com/iPhone/") == URLKey.make("https://apple.com/iPhone"))
        #expect(URLKey.make("https://apple.com/a#top") == URLKey.make("https://apple.com/a"))
        #expect(URLKey.make("https://apple.com/a") != URLKey.make("https://apple.com/b"))
    }
}

// MARK: - Many links

@MainActor
struct ManyLinksTests {
    let cloud = FakeCloud()

    @Test func aThousandLinksSyncToANewPhone() async throws {
        let a = Phone(cloud: cloud)
        await a.signIn()
        let urls = (0..<1000).map { URL(string: "https://bulk.com/\($0)")! }
        try LinkSaver(context: a.context).save(urls: urls, category: nil)
        await a.changed()
        let b = Phone(cloud: cloud)
        await b.signIn()
        #expect(b.links.count == 1000)
    }
}
