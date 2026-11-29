import CoreData
import Foundation
import Testing
@testable import Link_Manager

@MainActor
struct CategoryStoreTests {
    let env = TestStore()
    var store: CategoryStore { CategoryStore(context: env.context) }

    @Test func seedingAddsTheBuiltInSetOnce() throws {
        try store.seedBuiltInsIfNeeded(defaults: env.defaults)
        try store.seedBuiltInsIfNeeded(defaults: env.defaults)

        let names = store.orderedCategories().map(\.displayName)
        #expect(names == ["Social media", "News", "Recipes", "Learning", "Travel", "Shopping", "Work"])
    }

    @Test func deletedBuiltInIsNotSeededAgain() throws {
        try store.seedBuiltInsIfNeeded(defaults: env.defaults)
        let news = try #require(store.orderedCategories().first { $0.builtInKey == "news" })
        try store.delete(news, keepLinks: true)

        try store.seedBuiltInsIfNeeded(defaults: env.defaults)

        #expect(!store.orderedCategories().contains { $0.builtInKey == "news" })
    }

    @Test func createTrimsNameAndRejectsBlank() throws {
        let made = try store.create(name: "  Fitness  ", symbol: "dumbbell.fill", color: .green)
        #expect(made?.displayName == "Fitness")
        #expect(made?.categoryColor == .green)
        #expect(made?.symbol == "dumbbell.fill")
        #expect(try store.create(name: "   ", symbol: "star.fill", color: .red) == nil)
    }

    @Test func newCategoriesGoToTheEnd() throws {
        try store.seedBuiltInsIfNeeded(defaults: env.defaults)
        try store.create(name: "Fitness", symbol: "dumbbell.fill", color: .green)
        #expect(store.orderedCategories().last?.displayName == "Fitness")
    }

    @Test func moveFollowsOnMoveSemantics() throws {
        for name in ["A", "B", "C", "D"] {
            try store.create(name: name, symbol: "star.fill", color: .blue)
        }
        // Drag "A" below "C" (SwiftUI passes destination 3).
        try store.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(store.orderedCategories().map(\.displayName) == ["B", "C", "A", "D"])

        // Drag "D" to the top.
        try store.move(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        #expect(store.orderedCategories().map(\.displayName) == ["D", "B", "C", "A"])
    }

    @Test func reorderSurvivesAReload() throws {
        for name in ["A", "B", "C"] {
            try store.create(name: name, symbol: "star.fill", color: .blue)
        }
        try store.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        env.context.reset()
        #expect(CategoryStore(context: env.context).orderedCategories().map(\.displayName) == ["C", "A", "B"])
    }

    @Test func deleteKeepingLinksMovesThemToUnsorted() throws {
        let travel = try #require(try store.create(name: "Travel", symbol: "airplane", color: .cyan))
        env.makeLink("https://a.com", category: travel)
        env.makeLink("https://b.com", category: travel)
        try env.context.save()

        try store.delete(travel, keepLinks: true)

        #expect(env.count(Content.self) == 2)
        #expect(LinkStore(context: env.context).unsortedCount() == 2)
        #expect(env.count(Category.self) == 0)
    }

    @Test func deleteWithLinksRemovesThem() throws {
        let travel = try #require(try store.create(name: "Travel", symbol: "airplane", color: .cyan))
        let other = try #require(try store.create(name: "Other", symbol: "star.fill", color: .gray))
        env.makeLink("https://a.com", category: travel)
        env.makeLink("https://b.com", category: other)
        try env.context.save()

        try store.delete(travel, keepLinks: false)

        #expect(env.count(Content.self) == 1)
        #expect(env.count(Category.self) == 1)
    }

    @Test func deletedBuiltInShowsInSuggestedAndRestores() throws {
        try store.seedBuiltInsIfNeeded(defaults: env.defaults)
        #expect(store.suggestedBuiltIns().map(\.key) == ["entertainment", "health"])

        let recipes = try #require(store.orderedCategories().first { $0.builtInKey == "recipes" })
        try store.delete(recipes, keepLinks: true)
        #expect(store.suggestedBuiltIns().map(\.key) == ["recipes", "entertainment", "health"])

        let builtIn = try #require(BuiltInCategory.all.first { $0.key == "recipes" })
        let restored = try store.restore(builtIn)
        #expect(restored.builtInKey == "recipes")
        #expect(restored.displayName == "Recipes")
        #expect(store.orderedCategories().last == restored)
        #expect(store.suggestedBuiltIns().map(\.key) == ["entertainment", "health"])
    }

    @Test func restoringTwiceDoesNotDuplicate() throws {
        let health = try #require(BuiltInCategory.all.first { $0.key == "health" })
        let first = try store.restore(health)
        let second = try store.restore(health)
        #expect(first == second)
        #expect(env.count(Category.self) == 1)
    }

    @Test func updateChangesNameIconAndColor() throws {
        let made = try #require(try store.create(name: "Fun", symbol: "star.fill", color: .blue))
        try store.update(made, name: " Games ", symbol: "tv.fill", color: .pink)
        #expect(made.displayName == "Games")
        #expect(made.symbol == "tv.fill")
        #expect(made.categoryColor == .pink)
    }
}

// A category color is a palette name ("orange") or, picked with the color well, a hex code.
@MainActor
struct CategoryTintTests {
    let env = TestStore()
    var store: CategoryStore { CategoryStore(context: env.context) }

    @Test func paletteNamesStayPaletteColors() {
        #expect(CategoryTint(stored: "orange") == .palette(.orange))
        #expect(CategoryTint.palette(.orange).stored == "orange")
    }

    @Test func hexCodesAreCustomColorsInOneSpelling() {
        #expect(CategoryTint(stored: "#ff6b35") == .custom(hex: "#FF6B35"))
        #expect(CategoryTint(stored: "#FF6B35").stored == "#FF6B35")
    }

    @Test func anythingElseFallsBackToBlue() {
        for bad in [nil, "", "#12", "#GGGGGG", "zzz", "FF6B35"] as [String?] {
            #expect(CategoryTint(stored: bad) == .palette(.fallback))
        }
    }

    @Test func colorComponentsBecomeHex() {
        #expect(CategoryTint.hex(red: 1, green: 107.0 / 255, blue: 53.0 / 255) == "#FF6B35")
        #expect(CategoryTint.hex(red: -0.2, green: 1.3, blue: 0) == "#00FF00") // clamped (wide-gamut picks)
    }

    @Test func hexGivesBackItsComponents() throws {
        let parts = try #require(CategoryTint.components(hex: "#FF6B35"))
        #expect(parts.red == 1 && abs(parts.green - 107.0 / 255) < 0.0001 && abs(parts.blue - 53.0 / 255) < 0.0001)
    }

    @Test func aCustomColorIsSavedAndSyncsAsText() throws {
        let made = try #require(try store.create(name: "Gym", symbol: "dumbbell.fill", tint: .custom(hex: "#FF6B35")))
        #expect(made.colorName == "#FF6B35")
        #expect(made.tint == .custom(hex: "#FF6B35"))
        try store.update(made, name: "Gym", symbol: "dumbbell.fill", tint: .palette(.green))
        #expect(made.colorName == "green")
    }

    @Test func suggestingColorsIgnoresCustomOnes() {
        #expect(CategoryTint.custom(hex: "#FF6B35").paletteColor == nil)
        #expect(CategoryTint.palette(.mint).paletteColor == .mint)
    }
}
