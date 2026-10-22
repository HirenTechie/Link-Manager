import CoreData
import Foundation
import Testing
@testable import Link_Manager

@MainActor
struct LinkFormattingTests {
    let calendar = LinkFormattingTests.calendar(locale: "en_US")
    let indiaCalendar = LinkFormattingTests.calendar(locale: "en_IN")

    static func calendar(locale: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        c.locale = Locale(identifier: locale)
        return c
    }

    func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }

    @Test func listTimeMatchesTheCanvas() {
        let now = date(10, 22, 15)
        #expect(LinkFormatting.listTime(for: date(10, 22, 14, 59), now: now, calendar: calendar) == "1m")
        #expect(LinkFormatting.listTime(for: now, now: now, calendar: calendar) == "now")
        #expect(LinkFormatting.listTime(for: date(10, 22, 13), now: now, calendar: calendar) == "2h")
        #expect(LinkFormatting.listTime(for: date(10, 21, 20), now: now, calendar: calendar) == "1d")
        #expect(LinkFormatting.listTime(for: date(10, 19, 9), now: now, calendar: calendar) == "Mon")
        // Older dates follow the user's region: "Oct 3" in the US, "3 Oct" in India.
        #expect(LinkFormatting.listTime(for: date(10, 3, 9), now: now, calendar: calendar) == "Oct 3")
        #expect(LinkFormatting.listTime(for: date(10, 3, 9), now: now, calendar: indiaCalendar) == "3 Oct")
        #expect(LinkFormatting.listTime(for: date(12, 30, 9, year: 2025), now: now, calendar: indiaCalendar) == "30 Dec 2025")
        #expect(LinkFormatting.listTime(for: nil, now: now, calendar: calendar) == "")
    }

    @Test func savedAtReadsNaturally() {
        let now = date(10, 22, 15)
        #expect(plain(LinkFormatting.savedAt(for: date(10, 22, 9, 12), now: now, calendar: calendar)) == "Saved today, 9:12 AM")
        #expect(plain(LinkFormatting.savedAt(for: date(10, 21, 21, 5), now: now, calendar: calendar)) == "Saved yesterday, 9:05 PM")
        #expect(LinkFormatting.savedAt(for: date(10, 12, 9), now: now, calendar: indiaCalendar) == "Saved 12 Oct 2026")
        #expect(LinkFormatting.savedAt(for: date(10, 12, 9), now: now, calendar: calendar) == "Saved Oct 12, 2026")
    }
}

@MainActor
struct LinkQueryTests {
    let env = TestStore()

    func link(_ title: String?, _ url: String, note: String? = nil, category: Category? = nil, age: Double) -> Content {
        let item = env.makeLink(url, category: category, created: Date(timeIntervalSince1970: 1_800_000_000 - age))
        item.title = title
        item.subtitle = note
        item.domainName = URL(string: url).flatMap(MetadataService.displayDomain(for:))
        return item
    }

    @Test func searchLooksInTitleUrlNoteSiteAndCategory() throws {
        let recipes = try #require(try CategoryStore(context: env.context).create(name: "Recipes", symbol: "fork.knife", color: .green))
        let a = link("Paneer tikka", "https://youtube.com/watch?v=1", note: "for Sunday", category: recipes, age: 1)
        let b = link("Café guide", "https://example.in/goa", age: 2)
        let all = [a, b]

        #expect(LinkQuery.apply(all, search: "paneer", field: .date, ascending: false) == [a])
        #expect(LinkQuery.apply(all, search: "SUNDAY", field: .date, ascending: false) == [a])
        #expect(LinkQuery.apply(all, search: "youtube", field: .date, ascending: false) == [a])
        #expect(LinkQuery.apply(all, search: "recipes", field: .date, ascending: false) == [a])
        #expect(LinkQuery.apply(all, search: "cafe", field: .date, ascending: false) == [b])   // ignores accents
        #expect(LinkQuery.apply(all, search: "goa example", field: .date, ascending: false) == [b]) // all words must match
        #expect(LinkQuery.apply(all, search: "   ", field: .date, ascending: false) == all)
        #expect(LinkQuery.apply(all, search: "zzz", field: .date, ascending: false).isEmpty)
    }

    @Test func sortsByDateTitleAndWebsite() {
        let newest = link("Banana", "https://b.com/1", age: 1)
        let middle = link("apple", "https://c.com/1", age: 2)
        let oldest = link("Cherry", "https://a.com/1", age: 3)
        let incoming = [newest, middle, oldest] // fetched newest first

        #expect(LinkQuery.apply(incoming, search: "", field: .date, ascending: false) == [newest, middle, oldest])
        #expect(LinkQuery.apply(incoming, search: "", field: .date, ascending: true) == [oldest, middle, newest])
        #expect(LinkQuery.apply(incoming, search: "", field: .title, ascending: true) == [middle, newest, oldest])
        #expect(LinkQuery.apply(incoming, search: "", field: .title, ascending: false) == [oldest, newest, middle])
        #expect(LinkQuery.apply(incoming, search: "", field: .website, ascending: true) == [oldest, newest, middle])
    }

    @Test func equalKeysKeepTheIncomingOrder() {
        let first = link("Same", "https://a.com/1", age: 1)
        let second = link("Same", "https://a.com/2", age: 2)
        #expect(LinkQuery.apply([first, second], search: "", field: .title, ascending: true) == [first, second])
        #expect(LinkQuery.apply([first, second], search: "", field: .title, ascending: false) == [first, second])
    }

    @Test func titleFallsBackToSiteThenLink() {
        let withTitle = link("Hello", "https://a.com/x", age: 1)
        let noTitle = link(nil, "https://www.b.com/y", age: 2)
        let blank = link("  ", "https://c.com/z", age: 3)
        #expect(withTitle.displayTitle == "Hello")
        #expect(noTitle.displayTitle == "b.com")
        #expect(blank.displayTitle == "c.com")
        noTitle.domainName = nil
        #expect(noTitle.displayTitle == "https://www.b.com/y")
    }

    @Test func orderNamesReadPerField() {
        #expect(LinkSortField.date.orderName(ascending: false) == "Newest first")
        #expect(LinkSortField.date.orderName(ascending: true) == "Oldest first")
        #expect(LinkSortField.title.orderName(ascending: true) == "A to Z")
        #expect(LinkSortField.website.orderName(ascending: false) == "Z to A")
        #expect(LinkSortField.date.defaultAscending == false)
        #expect(LinkSortField.title.defaultAscending == true)
    }
}

struct CategoryColorTests {
    @Test func suggestedPicksTheLeastUsedColor() {
        #expect(CategoryColor.suggested(avoiding: []) == .red)
        #expect(CategoryColor.suggested(avoiding: [.red, .red, .orange]) == .yellow)
        let everyColorOnce = CategoryColor.allCases + [.red]
        #expect(CategoryColor.suggested(avoiding: everyColorOnce) == .orange)
    }
}
