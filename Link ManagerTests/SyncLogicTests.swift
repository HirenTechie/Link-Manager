import Foundation
import Testing
@testable import Link_Manager

private func day(_ d: Int, _ hour: Int = 9) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c.date(from: DateComponents(year: 2026, month: 10, day: d, hour: hour))!
}

private func link(_ url: String, saved: Date = day(1), title: String? = nil, category: String? = nil,
                  favorite: Bool = false, id: UUID = UUID()) -> SyncLink {
    SyncLink(id: id, url: url, title: title, categoryKey: category, isFavorite: favorite, savedAt: saved)
}

// U-M: merging this iPhone with the account when someone signs in.
@MainActor
struct SyncMergerTests {
    let recipes = SyncCategory(key: SyncCategory.key(builtInKey: "recipes", name: "Recipes"), name: "Recipes")

    @Test func emptyAccountTakesAllLocalLinks() {
        let local = (1...62).map { link("https://a.com/\($0)") }
        let merged = SyncMerger.merge(local: local, remote: [])
        #expect(merged.links.count == 62)
    }

    @Test func emptyPhoneTakesAllAccountLinks() {
        let remote = (1...1200).map { link("https://a.com/\($0)") }
        let merged = SyncMerger.merge(local: [], remote: remote)
        #expect(merged.links.count == 1200)
    }

    @Test func sameURLBecomesOneLink() {
        let merged = SyncMerger.merge(local: [link("https://a.com", saved: day(5))],
                                      remote: [link("https://a.com", saved: day(1))])
        #expect(merged.links.count == 1)
    }

    @Test func mergedLinkKeepsOlderDate() {
        let merged = SyncMerger.merge(local: [link("https://a.com", saved: day(5))],
                                      remote: [link("https://a.com", saved: day(1))])
        #expect(merged.links.first?.savedAt == day(1))
    }

    @Test func mergedLinkIsFavoriteIfEitherWas() {
        let merged = SyncMerger.merge(local: [link("https://a.com", favorite: true)],
                                      remote: [link("https://a.com", favorite: false)])
        #expect(merged.links.first?.isFavorite == true)
    }

    @Test func mergedLinkKeepsTheAccountID() {
        let accountID = UUID()
        let merged = SyncMerger.merge(local: [link("https://a.com")], remote: [link("https://a.com", id: accountID)])
        #expect(merged.links.first?.id == accountID)
    }

    @Test func urlsCompareAfterNormalising() {
        let merged = SyncMerger.merge(local: [link("https://Example.com/a/")], remote: [link("https://example.com/a")])
        #expect(merged.links.count == 1)
    }

    @Test func differentPathsStaySeparate() {
        let merged = SyncMerger.merge(local: [link("https://a.com/one")], remote: [link("https://a.com/two")])
        #expect(merged.links.count == 2)
    }

    @Test func sameCategoryNameBecomesOneCategory() {
        let local = SyncCategory(key: SyncCategory.key(builtInKey: nil, name: "Fitness "), name: "Fitness ")
        let remote = SyncCategory(key: SyncCategory.key(builtInKey: nil, name: "fitness"), name: "fitness")
        let merged = SyncMerger.merge(local: [], remote: [], localCategories: [local], remoteCategories: [remote])
        #expect(merged.categories.count == 1)
    }

    @Test func builtInsMatchByKeyNotName() {
        let renamed = SyncCategory(key: SyncCategory.key(builtInKey: "recipes", name: "Cooking"), name: "Cooking")
        let merged = SyncMerger.merge(local: [], remote: [], localCategories: [renamed], remoteCategories: [recipes])
        #expect(merged.categories.count == 1)
    }

    @Test func mergeIsIdempotent() {
        let once = SyncMerger.merge(local: [link("https://a.com"), link("https://b.com")],
                                    remote: [link("https://a.com"), link("https://c.com")],
                                    localCategories: [recipes], remoteCategories: [recipes])
        let twice = SyncMerger.merge(local: once.links, remote: once.links,
                                     localCategories: once.categories, remoteCategories: once.categories)
        #expect(twice == once)
    }

    @Test func linkWithoutKnownCategoryGoesToUnsorted() {
        let merged = SyncMerger.merge(local: [], remote: [link("https://a.com", category: "name:gone")])
        #expect(merged.links.first?.categoryKey == nil)
    }

    @Test func linkKeepsItsKnownCategory() {
        let merged = SyncMerger.merge(local: [], remote: [link("https://a.com", category: recipes.key)],
                                      remoteCategories: [recipes])
        #expect(merged.links.first?.categoryKey == recipes.key)
    }
}

// U-C: the same link changed on two devices.
@MainActor
struct ConflictResolverTests {
    func version(title: String? = "Old", titleAt: Date = day(1), favorite: Bool = false, favoriteAt: Date = day(1),
                 category: String? = nil, categoryAt: Date = day(1), deletedAt: Date? = nil) -> LinkVersion {
        LinkVersion(title: Stamped(title, at: titleAt), isFavorite: Stamped(favorite, at: favoriteAt),
                    categoryKey: Stamped(category, at: categoryAt), deletedAt: deletedAt)
    }

    @Test func latestEditWinsPerField() {
        let phone = version(title: "From iPhone", titleAt: day(2, 10))
        let iPad = version(title: "From iPad", titleAt: day(2, 11))
        #expect(ConflictResolver.resolve(phone, iPad)?.title.value == "From iPad")
    }

    @Test func differentFieldsBothSurvive() {
        let phone = version(title: "Renamed", titleAt: day(3))
        let iPad = version(favorite: true, favoriteAt: day(3))
        let result = ConflictResolver.resolve(phone, iPad)
        #expect(result?.title.value == "Renamed")
        #expect(result?.isFavorite.value == true)
    }

    @Test func deleteBeatsEdit() {
        let phone = version(deletedAt: day(2))
        let iPad = version(title: "Edited later", titleAt: day(5))
        #expect(ConflictResolver.resolve(phone, iPad) == nil)
    }

    @Test func linkInDeletedCategoryMovesToUnsorted() {
        let result = ConflictResolver.resolve(version(category: "name:trip", categoryAt: day(4)), version(),
                                              existingCategoryKeys: [])
        #expect(result?.categoryKey.value == nil)
    }

    @Test func tieGoesToTheServerCopy() {
        let local = version(title: "Local", titleAt: day(2))
        let server = version(title: "Server", titleAt: day(2))
        #expect(ConflictResolver.resolve(local, server)?.title.value == "Server")
    }
}

// U-S: the status line under "Sync automatically" on the Account screen.
@MainActor
struct SyncStatusTests {
    let now = day(10, 12)

    func status(auto: Bool = true, _ connection: SyncConnection = .online, pending: Int = 0,
                lastSynced: Date? = nil, tried: Bool = false) -> SyncStatus {
        SyncStatus.make(autoSync: auto, connection: connection, pendingChanges: pending,
                        lastSynced: lastSynced ?? now.addingTimeInterval(-120), now: now, triedWhileOffline: tried)
    }

    @Test func upToDate() {
        #expect(status() == SyncStatus(text: "Up to date · synced 2 min ago", tone: .good, action: nil))
    }

    @Test func autoSyncWaitsForInternet() {
        let s = status(.offline, pending: 3)
        #expect(s.text == "Waiting for internet. Changes sync when you’re back online.")
        #expect(s.action == nil)
    }

    @Test func autoSyncServerErrorOffersTryNow() {
        let s = status(.serverError, pending: 3)
        #expect(s.text == "Couldn’t sync. Trying again in a few minutes.")
        #expect(s.action == .tryNow)
    }

    @Test func autoSyncOffCountsChanges() {
        #expect(status(auto: false, pending: 5) == SyncStatus(text: "5 changes not synced", tone: .attention, action: .syncNow))
    }

    @Test func autoSyncOffNothingPending() {
        let s = status(auto: false, pending: 0, lastSynced: now.addingTimeInterval(-10))
        #expect(s == SyncStatus(text: "Synced just now", tone: .good, action: nil))
    }

    @Test func syncNowWhileOfflineExplains() {
        let s = status(auto: false, .offline, pending: 5, tried: true)
        #expect(s == SyncStatus(text: "You’re offline. Try again when connected.", tone: .waiting, action: .tryAgain))
    }

    @Test func oneChangeIsSingular() {
        #expect(status(auto: false, pending: 1).text == "1 change not synced")
    }

    @Test func autoSyncWithPendingShowsProgress() {
        #expect(status(pending: 4).text == "Syncing 4 changes…")
    }

    @Test func turningAutoSyncOnSyncsRightAway() {
        #expect(SyncStatus.shouldSyncWhenToggled(isOn: true, pendingChanges: 5))
        #expect(!SyncStatus.shouldSyncWhenToggled(isOn: true, pendingChanges: 0))
        #expect(!SyncStatus.shouldSyncWhenToggled(isOn: false, pendingChanges: 5))
    }

    @Test(arguments: [(30.0, "just now"), (120.0, "2 min ago"), (7200.0, "2 h ago"), (172_800.0, "2 days ago")])
    func syncedAgoText(seconds: Double, expected: String) {
        #expect(SyncStatus.ago(now.addingTimeInterval(-seconds), now: now) == expected)
    }
}
