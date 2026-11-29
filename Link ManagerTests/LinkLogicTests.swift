import CoreData
import Foundation
import Testing
@testable import Link_Manager

@MainActor
struct URLExtractorTests {
    @Test func findsNothingInPlainText() {
        #expect(URLExtractor.urls(in: "Check this out, so good").isEmpty)
    }

    @Test func findsOneLink() {
        let urls = URLExtractor.urls(in: "Watch https://www.youtube.com/watch?v=abc now")
        #expect(urls.map(\.absoluteString) == ["https://www.youtube.com/watch?v=abc"])
    }

    @Test func findsManyInOrderWithoutDuplicates() {
        let text = """
        1. https://a.com/one
        2. https://b.com/two and again https://a.com/one
        3. http://c.com
        """
        #expect(URLExtractor.urls(in: text).map(\.absoluteString) == ["https://a.com/one", "https://b.com/two", "http://c.com"])
    }

    @Test func ignoresNonWebLinks() {
        #expect(URLExtractor.urls(in: "mail me@example.com or call tel:12345").isEmpty)
    }
}

@MainActor
struct LinkDayTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }()

    func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    @Test func bucketsAroundMidnight() {
        let now = date(22, 0, 5) // 00:05 on the 22nd
        #expect(LinkDay.day(for: date(22, 0, 1), now: now, calendar: calendar) == .today)
        #expect(LinkDay.day(for: date(21, 23, 59), now: now, calendar: calendar) == .yesterday)
        #expect(LinkDay.day(for: date(21, 0, 0), now: now, calendar: calendar) == .yesterday)
        #expect(LinkDay.day(for: date(20, 23, 59), now: now, calendar: calendar) == .thisWeek)
        #expect(LinkDay.day(for: date(16, 0, 0), now: now, calendar: calendar) == .thisWeek)
        #expect(LinkDay.day(for: date(15, 23, 59), now: now, calendar: calendar) == .earlier)
        #expect(LinkDay.day(for: nil, now: now, calendar: calendar) == .earlier)
    }

    @Test func respectsTheCalendarsTimeZone() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        // 03:00 on the 22nd in India is 21:30 on the 21st in UTC.
        let now = date(22, 3)
        let lateLastNight = date(21, 23) // 17:30 UTC on the 21st
        #expect(LinkDay.day(for: lateLastNight, now: now, calendar: calendar) == .yesterday)
        #expect(LinkDay.day(for: lateLastNight, now: now, calendar: utc) == .today)
    }

    let india = Locale(identifier: "en_IN")

    func sections(_ items: [Date?], now: Date) -> [LinkDaySection<Date?>] {
        LinkDay.sections(items, date: { $0 }, now: now, calendar: calendar, locale: india)
    }

    @Test func sectionsKeepOrderAndSkipEmptyDays() {
        let now = date(22, 12)
        let result = sections([date(22, 11), date(22, 9), date(18, 10), date(1, 10)], now: now)
        #expect(result.map(\.title) == ["Today", "Sun", "1 Oct"])
        #expect(result[0].items == [date(22, 11), date(22, 9)])
    }

    // The founder's choice: one section per day, titled like the row times they liked
    // ("Thu", "Wed", "Nov 17"), not "This week" and "Earlier". 22 Oct 2026 is a Thursday.
    @Test func thisWeekShowsTheWeekdayThenTheDate() {
        let now = date(22, 12)
        let result = sections([date(22, 8), date(21, 23), date(20, 10), date(20, 9), date(16, 10), date(15, 10)], now: now)
        #expect(result.map(\.title) == ["Today", "Yesterday", "Tue", "Fri", "15 Oct"])
        #expect(result[2].items.count == 2)
    }

    @Test func anotherYearShowsTheYear() {
        let now = date(22, 12)
        let lastYear = calendar.date(from: DateComponents(year: 2025, month: 12, day: 31, hour: 10))!
        #expect(sections([lastYear], now: now).map(\.title) == ["31 Dec 2025"])
    }

    @Test func oldestFirstSortGivesOldestDayFirst() {
        let now = date(22, 12)
        #expect(sections([date(16, 10), date(21, 9), date(22, 8)], now: now).map(\.title)
                == ["Fri", "Yesterday", "Today"])
    }

    @Test func linksWithoutADateGoLast() {
        let now = date(22, 12)
        #expect(sections([nil, date(22, 8)], now: now).map(\.title) == ["Today", "Earlier"])
    }
}

@MainActor
struct LinkSaverTests {
    let env = TestStore()

    @Test func savesInGivenOrderWithCategoryNoteAndFavorite() throws {
        let category = try #require(try CategoryStore(context: env.context).create(name: "Recipes", symbol: "fork.knife", color: .green))
        let now = Date()
        let urls = [URL(string: "https://www.youtube.com/a")!, URL(string: "https://m.example.in/b")!]

        let saved = try LinkSaver(context: env.context).save(urls: urls, category: category, note: "  try this  ", favorite: true, now: now)

        #expect(saved.map(\.domainName) == ["youtube.com", "example.in"])
        #expect(saved.allSatisfy { $0.category == category && $0.subtitle == "try this" && $0.isFavorite && $0.favoritedAt == now })
        #expect(saved[0].creationDate! > saved[1].creationDate!)
        #expect(!env.context.hasChanges)
    }

    @Test func noCategoryMeansUnsorted() throws {
        try LinkSaver(context: env.context).save(urls: [URL(string: "https://a.com")!], category: nil, note: "   ")
        let link = try #require(try env.context.fetch(Content.fetchRequest()).first)
        #expect(link.category == nil)
        #expect(link.subtitle == nil)
        #expect(LinkStore(context: env.context).unsortedCount() == 1)
    }
}

@MainActor
struct LinkStoreTests {
    let env = TestStore()
    var store: LinkStore { LinkStore(context: env.context) }

    @Test func favoriteSetsAndClearsTheDate() throws {
        let link = env.makeLink("https://a.com")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try store.toggleFavorite(link, now: now)
        #expect(link.isFavorite && link.favoritedAt == now)
        try store.toggleFavorite(link)
        #expect(!link.isFavorite && link.favoritedAt == nil)
    }

    @Test func moveAndUnsort() throws {
        let category = try #require(try CategoryStore(context: env.context).create(name: "News", symbol: "newspaper.fill", color: .blue))
        let links = [env.makeLink("https://a.com"), env.makeLink("https://b.com")]
        try store.move(links, to: category)
        #expect(category.linkCount == 2)
        try store.move([links[0]], to: nil)
        #expect(store.unsortedCount() == 1)
    }

    @Test func updateRejectsBadURLAndRefreshesDomain() throws {
        let link = env.makeLink("https://a.com")
        #expect(try store.update(link, title: "T", urlString: "not a url", note: "") == false)
        #expect(link.savedLinkUrl == "https://a.com")

        #expect(try store.update(link, title: "  New title ", urlString: " https://www.b.com/x ", note: " n "))
        #expect(link.title == "New title")
        #expect(link.subtitle == "n")
        #expect(link.domainName == "b.com")
    }
}

@MainActor
struct ThumbnailStoreTests {
    @Test func resolvesFileNamesAndLegacyURLs() throws {
        let dir = URL(fileURLWithPath: "/tmp/group-container")
        #expect(ThumbnailStore.fileURL(forStored: "thumb_1.png", in: dir)?.path == "/tmp/group-container/thumb_1.png")
        #expect(ThumbnailStore.fileURL(forStored: "file:///private/old/path/thumb_2.png", in: dir)?.path == "/tmp/group-container/thumb_2.png")
        #expect(ThumbnailStore.fileURL(forStored: nil, in: dir) == nil)
        #expect(ThumbnailStore.fileURL(forStored: "", in: dir) == nil)
    }

    @Test func savesAndReturnsOnlyTheFileName() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let name = try #require(ThumbnailStore.save(Data([1, 2, 3]), name: "thumb_x", in: dir))
        #expect(name == "thumb_x.png")
        let url = try #require(ThumbnailStore.fileURL(forStored: name, in: dir))
        #expect(try Data(contentsOf: url) == Data([1, 2, 3]))
    }
}
