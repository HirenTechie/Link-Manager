import CoreData
import Foundation
import Testing
import UIKit
@testable import Link_Manager

@MainActor
struct ShareModelTests {
    let env = TestStore()

    let pictures = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")

    func model(urls: [String], picture: Data? = nil, fetched: Data? = nil, fetchDelay: Duration = .zero) -> ShareModel {
        try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        return ShareModel(
            context: env.context,
            closeDelay: .milliseconds(1),
            pictureDirectory: pictures,
            loader: { SharedItems(urls: urls.compactMap(URL.init(string:)), title: nil, picture: picture) },
            fetchPicture: { _ in
                if fetchDelay > .zero { try? await Task.sleep(for: fetchDelay) }
                return fetched
            },
            finish: {},
            cancel: {}
        )
    }

    /// Apps like Safari send only the address, so the card fetches the picture while you pick.
    @Test func aMissingPictureIsFetchedWithoutHoldingUpTheCard() async throws {
        let png = try #require(UIImage(systemName: "star")?.pngData())
        let m = model(urls: ["https://a.com/x"], fetched: png, fetchDelay: .milliseconds(50))
        await m.start()
        #expect(m.phase == .picking)
        #expect(m.sharedPicture == nil)
        await m.waitForPicture()
        #expect(m.sharedPicture == png)
        await m.save()
        let saved = try #require(try env.context.fetch(Content.fetchRequest()).first)
        #expect(saved.thumbIconUrl != nil)
    }

    @Test func savingBeforeThePictureArrivesStillSaves() async throws {
        let png = try #require(UIImage(systemName: "star")?.pngData())
        let m = model(urls: ["https://a.com/x"], fetched: png, fetchDelay: .seconds(5))
        await m.start()
        await m.save()
        #expect(m.phase == .saved)
        #expect(try env.context.fetch(Content.fetchRequest()).count == 1)
    }

    @Test func aPictureThatArrivesDuringSavedStillGoesWithTheLink() async throws {
        let png = try #require(UIImage(systemName: "star")?.pngData())
        let m = model(urls: ["https://a.com/x"], fetched: png, fetchDelay: .milliseconds(700))
        await m.start()
        await m.save()
        await m.waitForPicture()
        let saved = try #require(try env.context.fetch(Content.fetchRequest()).first)
        #expect(saved.thumbIconUrl != nil)
    }

    @Test func severalLinksFetchNoPicture() async throws {
        let png = try #require(UIImage(systemName: "star")?.pngData())
        let m = model(urls: ["https://a.com/1", "https://b.com/2"], fetched: png)
        await m.start()
        await m.waitForPicture()
        #expect(m.sharedPicture == nil)
    }

    @Test func aPictureTheAppSentIsNotFetchedAgain() async throws {
        let sent = try #require(UIImage(systemName: "star")?.pngData())
        let other = try #require(UIImage(systemName: "moon")?.pngData())
        let m = model(urls: ["https://a.com/x"], picture: sent, fetched: other)
        await m.start()
        await m.waitForPicture()
        #expect(m.sharedPicture == sent)
    }

    /// The picture the sharing app sent shows straight away and is kept, so the link has one at once.
    @Test func theSharedPictureIsKeptWithTheLink() async throws {
        let png = try #require(UIImage(systemName: "star")?.pngData())
        let m = model(urls: ["https://a.com/x"], picture: png)
        await m.start()
        #expect(m.sharedPicture == png)
        await m.save()
        let saved = try #require(try env.context.fetch(Content.fetchRequest()).first)
        #expect(ThumbnailStore.fileURL(forStored: saved.thumbIconUrl, in: pictures).map { FileManager.default.fileExists(atPath: $0.path) } == true)
    }

    @Test func withoutAPictureNothingIsWritten() async throws {
        let m = model(urls: ["https://a.com/x"])
        await m.start()
        await m.save()
        let saved = try #require(try env.context.fetch(Content.fetchRequest()).first)
        #expect(saved.thumbIconUrl == nil)
    }

    @Test func severalLinksDontShareOnePicture() async throws {
        let png = try #require(UIImage(systemName: "star")?.pngData())
        let m = model(urls: ["https://a.com/1", "https://b.com/2"], picture: png)
        await m.start()
        await m.save()
        let saved = try env.context.fetch(Content.fetchRequest())
        #expect(saved.allSatisfy { $0.thumbIconUrl == nil })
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
