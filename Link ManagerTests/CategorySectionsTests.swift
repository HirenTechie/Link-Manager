import CoreData
import Foundation
import Testing
@testable import Link_Manager

@MainActor
struct CategorySectionsTests {
    let env = TestStore()

    private func category(_ name: String, order: Int32) -> Category {
        let category = CategoryStore(context: env.context).makeCategory(name: name, symbol: "folder", color: .blue, builtInKey: nil)
        category.sortOrder = order
        return category
    }

    @Test func sectionsFollowYourCategoryOrderWithUnsortedLast() {
        let news = category("News", order: 0)
        let recipes = category("Recipes", order: 1)
        let unsorted = env.makeLink("https://loose.com")
        let dal = env.makeLink("https://dal.com", category: recipes)
        let paper = env.makeLink("https://paper.com", category: news)

        let sections = LinkCategorySections.sections([unsorted, dal, paper])

        #expect(sections.map(\.title) == ["News", "Recipes", "Unsorted"])
        #expect(sections.map(\.items) == [[paper], [dal], [unsorted]])
    }

    @Test func emptyCategoriesHaveNoSection() {
        _ = category("Empty", order: 0)
        let news = category("News", order: 1)
        let link = env.makeLink("https://paper.com", category: news)
        #expect(LinkCategorySections.sections([link]).map(\.title) == ["News"])
    }

    @Test func linksKeepTheirOrderInsideASection() {
        let news = category("News", order: 0)
        let newer = env.makeLink("https://new.com", category: news)
        let older = env.makeLink("https://old.com", category: news)
        #expect(LinkCategorySections.sections([newer, older]).first?.items == [newer, older])
        #expect(LinkCategorySections.sections([older, newer]).first?.items == [older, newer])
    }

    @Test func categoryIsASortChoiceWithDateOrder() {
        #expect(LinkSortField.allCases.contains(.category))
        #expect(LinkSortField.category.name == "Category")
        #expect(LinkSortField.category.orderName(ascending: false) == "Newest first")
        #expect(!LinkSortField.category.defaultAscending)
    }
}
