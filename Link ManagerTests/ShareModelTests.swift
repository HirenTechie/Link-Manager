import CoreData
import Foundation
import Testing
@testable import Link_Manager

@MainActor
struct ShareModelTests {
    let env = TestStore()

    func model(urls: [String], defaultsKey: String? = nil) -> ShareModel {
        ShareModel(
            context: env.context,
            closeDelay: .milliseconds(1),
            loader: { (urls.compactMap(URL.init(string:)), nil) },
            finish: {},
            cancel: {}
        )
    }

    @Test func noLinkShowsNoLinkFound() async {
        let m = model(urls: [])
        await m.start()
        #expect(m.phase == .failed(.noLink))
    }

    @Test func oneLinkIsReadyToPickWithUnsortedWhenNothingSavedBefore() async {
        LastUsedCategory.save(nil, defaults: PersistenceController.sharedDefaults)
        let m = model(urls: ["https://a.com/x"])
        await m.start()
        #expect(m.phase == .picking)
        #expect(!m.isMultiple)
        #expect(m.choice == .unsorted)
    }

    @Test func saveWritesTheChosenLinksToTheChosenCategory() async throws {
        let category = try #require(try CategoryStore(context: env.context).create(name: "News", symbol: "newspaper.fill", color: .blue))
        let m = model(urls: ["https://a.com/1", "https://b.com/2", "https://c.com/3"])
        await m.start()
        #expect(m.isMultiple)
        m.skipped.insert(URL(string: "https://b.com/2")!)
        m.choice = .category(category)
        m.isFavorite = true

        await m.save()

        #expect(m.phase == .saved)
        let links = try env.context.fetch(Content.fetchRequest())
        #expect(Set(links.compactMap(\.savedLinkUrl)) == ["https://a.com/1", "https://c.com/3"])
        #expect(links.allSatisfy { $0.category == category && $0.isFavorite })
    }

    @Test func lastUsedCategoryIsSelectedNextTime() async throws {
        let category = try #require(try CategoryStore(context: env.context).create(name: "Recipes", symbol: "fork.knife", color: .green))
        let first = model(urls: ["https://a.com"])
        await first.start()
        first.choice = .category(category)
        await first.save()

        let second = model(urls: ["https://b.com"])
        await second.start()
        #expect(second.choice == .category(category))

        // Deleting the category falls back to Unsorted.
        try CategoryStore(context: env.context).delete(category, keepLinks: true)
        let third = model(urls: ["https://c.com"])
        await third.start()
        #expect(third.choice == .unsorted)
        LastUsedCategory.save(nil)
    }

    @Test func unsortedChoiceSavesWithoutACategory() async throws {
        let m = model(urls: ["https://a.com"])
        await m.start()
        m.choice = .unsorted
        await m.save()
        let link = try #require(try env.context.fetch(Content.fetchRequest()).first)
        #expect(link.category == nil)
    }
}
