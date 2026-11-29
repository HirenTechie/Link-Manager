import CoreData
import Foundation
import Testing
@testable import Link_Manager

// Canvas: AI category suggestion (spec board, "Tests to write first").

@MainActor
struct CategorySuggesterTests {
    @Test func aClearHabitIsSuggested() {
        // 1 · 3+ saves and 80% the same category.
        #expect(CategorySuggester.habit(["shop", "shop", "shop"]) == "shop")
        #expect(CategorySuggester.habit(["shop", "shop", "shop", "shop", "news"]) == "shop")
    }

    @Test func aWeakHabitIsNot() {
        #expect(CategorySuggester.habit(["shop", "shop"]) == nil)                   // only 2 saves
        #expect(CategorySuggester.habit(["shop", "shop", "shop", "news", "news"]) == nil) // 60%
        #expect(CategorySuggester.habit([]) == nil)
    }

    @Test func unsortedSavesDontCountTowardsAHabit() {
        // nil = saved to Unsorted. Unsorted is never suggested and doesn't dilute a habit.
        #expect(CategorySuggester.habit([nil, nil, nil]) == nil)
        #expect(CategorySuggester.habit(["shop", nil, "shop", nil, "shop"]) == "shop")
    }

    @Test func theModelMustNameOneOfYourCategories() {
        // 2 · an unknown name or "none" is no suggestion.
        let names = ["Recipes", "Travel", "Social media"]
        #expect(CategorySuggester.modelPick("Recipes", from: names) == "Recipes")
        #expect(CategorySuggester.modelPick("  recipes ", from: names) == "Recipes")
        #expect(CategorySuggester.modelPick("Cooking", from: names) == nil)
        #expect(CategorySuggester.modelPick("none", from: names) == nil)
        #expect(CategorySuggester.modelPick(nil, from: names) == nil)
    }

    @Test func onlyOneLinkAtATimeAndOnlyWhenSwitchedOn() {
        // 5, 6 · setting off or several links: no suggestion.
        #expect(CategorySuggester.shouldSuggest(enabled: true, linkCount: 1))
        #expect(!CategorySuggester.shouldSuggest(enabled: false, linkCount: 1))
        #expect(!CategorySuggester.shouldSuggest(enabled: true, linkCount: 3))
        #expect(!CategorySuggester.shouldSuggest(enabled: true, linkCount: 0))
    }

    @Test func slowAnswersAreDropped() async {
        // 4 · no answer within the limit → nil, so last used stays.
        let late = await CategorySuggester.withTimeout(.milliseconds(50)) { () async -> String? in
            try? await Task.sleep(for: .seconds(2))
            return "Recipes"
        }
        #expect(late == nil)
        let quick = await CategorySuggester.withTimeout(.seconds(2)) { () async -> String? in "Recipes" }
        #expect(quick == "Recipes")
    }

    @Test func theSwitchIsOnUntilTurnedOff() {
        let defaults = UserDefaults(suiteName: "suggest-\(UUID().uuidString)")!
        #expect(CategorySuggestionSettings.isEnabled(defaults))
        CategorySuggestionSettings.setEnabled(false, defaults: defaults)
        #expect(!CategorySuggestionSettings.isEnabled(defaults))
    }
}

/// Answers like Apple Intelligence would, without the model.
struct FakeCategoryModel: CategoryModel {
    var answer: String?
    var delay: Duration = .zero
    func pick(title: String, site: String, from names: [String]) async -> String? {
        if delay > .zero { try? await Task.sleep(for: delay) }
        return answer
    }
}

@MainActor
struct CategorySuggestionServiceTests {
    let env = TestStore()

    func service(model: CategoryModel? = nil, enabled: Bool = true) -> CategorySuggestionService {
        CategorySuggestionSettings.setEnabled(enabled, defaults: env.defaults)
        return CategorySuggestionService(defaults: env.defaults, model: model)
    }

    func category(_ name: String) throws -> Category {
        try #require(try CategoryStore(context: env.context).create(name: name, symbol: "star.fill", color: .blue))
    }

    @Test func yourHabitWinsOverTheModel() async throws {
        let shopping = try category("Shopping")
        _ = try category("Travel")
        for path in ["a", "b", "c"] { env.makeLink("https://www.myntra.com/\(path)", category: shopping) }
        let picked = await service(model: FakeCategoryModel(answer: "Travel"))
            .suggest(for: URL(string: "https://myntra.com/shoes")!, title: "Running shoes", in: env.context)
        #expect(picked == shopping)
    }

    @Test func withoutAHabitTheTitleDecides() async throws {
        _ = try category("Learning")
        let recipes = try category("Recipes")
        let picked = await service(model: FakeCategoryModel(answer: "Recipes"))
            .suggest(for: URL(string: "https://youtube.com/watch?v=1")!, title: "Paneer tikka in 10 minutes", in: env.context)
        #expect(picked == recipes)
    }

    @Test func noTitleNoModelOrSwitchedOffMeansNoSuggestion() async throws {
        _ = try category("Recipes")
        let url = URL(string: "https://youtube.com/watch?v=1")!
        #expect(await service(model: FakeCategoryModel(answer: "Recipes")).suggest(for: url, title: nil, in: env.context) == nil)
        #expect(await service(model: nil).suggest(for: url, title: "Paneer tikka", in: env.context) == nil)
        #expect(await service(model: FakeCategoryModel(answer: "Recipes"), enabled: false)
            .suggest(for: url, title: "Paneer tikka", in: env.context) == nil)
    }

    @Test func aDeletedCategoryIsNeverSuggested() async throws {
        // 5 · the habit pointed at a category that's gone.
        let gone = try category("Old")
        for path in ["a", "b", "c"] { env.makeLink("https://myntra.com/\(path)", category: gone) }
        try CategoryStore(context: env.context).delete(gone, keepLinks: true)
        let picked = await service(model: FakeCategoryModel(answer: "Old"))
            .suggest(for: URL(string: "https://myntra.com/x")!, title: "Shoes", in: env.context)
        #expect(picked == nil)
    }
}

@MainActor
struct ShareSuggestionTests {
    let env = TestStore()

    struct FixedSuggester: CategorySuggesting {
        var category: Category?
        var delay: Duration = .zero
        var isEnabled: Bool { true }
        func suggest(for url: URL, title: String?, in context: NSManagedObjectContext) async -> Category? {
            if delay > .zero { try? await Task.sleep(for: delay) }
            return category
        }
    }

    func model(_ urls: [String], suggester: CategorySuggesting) -> ShareModel {
        ShareModel(context: env.context, closeDelay: .milliseconds(1),
                   loader: { (urls.compactMap(URL.init(string:)), "Paneer tikka") },
                   finish: {}, cancel: {}, suggester: suggester)
    }

    @Test func theSuggestionIsSelectedWhenYouHaventTapped() async throws {
        let recipes = try #require(try CategoryStore(context: env.context).create(name: "Recipes", symbol: "fork.knife", color: .green))
        let m = model(["https://youtube.com/1"], suggester: FixedSuggester(category: recipes))
        await m.start()
        #expect(m.suggestionStatus == .suggesting)
        await m.waitForSuggestion()
        #expect(m.choice == .category(recipes))
        #expect(m.suggestion == recipes)
        #expect(m.suggestionStatus == .suggested)
    }

    @Test func yourTapBeforeTheAnswerWins() async throws {
        // 3 · a tap before the answer → the answer never moves the choice.
        let store = CategoryStore(context: env.context)
        let recipes = try #require(try store.create(name: "Recipes", symbol: "fork.knife", color: .green))
        let travel = try #require(try store.create(name: "Travel", symbol: "airplane", color: .cyan))
        let m = model(["https://youtube.com/1"], suggester: FixedSuggester(category: recipes, delay: .milliseconds(80)))
        await m.start()
        m.pick(.category(travel))
        await m.waitForSuggestion()
        #expect(m.choice == .category(travel))
        #expect(m.suggestionStatus == .changed)
    }

    @Test func pickingAnotherChipAfterwardsShowsChanged() async throws {
        let store = CategoryStore(context: env.context)
        let recipes = try #require(try store.create(name: "Recipes", symbol: "fork.knife", color: .green))
        let m = model(["https://youtube.com/1"], suggester: FixedSuggester(category: recipes))
        await m.start()
        await m.waitForSuggestion()
        m.pick(.unsorted)
        #expect(m.suggestionStatus == .changed)
        m.pick(.category(recipes))
        #expect(m.suggestionStatus == .suggested)
    }

    @Test func nothingSureKeepsLastUsed() async {
        LastUsedCategory.save(nil, defaults: PersistenceController.sharedDefaults)
        let m = model(["https://x.com/1"], suggester: FixedSuggester(category: nil))
        await m.start()
        await m.waitForSuggestion()
        #expect(m.choice == .unsorted)
        #expect(m.suggestionStatus == .lastUsed)
    }

    @Test func severalLinksGetNoSuggestion() async throws {
        // 6 · "3 links found" keeps last used.
        let recipes = try #require(try CategoryStore(context: env.context).create(name: "Recipes", symbol: "fork.knife", color: .green))
        let m = model(["https://a.com/1", "https://b.com/2"], suggester: FixedSuggester(category: recipes))
        await m.start()
        await m.waitForSuggestion()
        #expect(m.suggestion == nil)
        #expect(m.suggestionStatus == .lastUsed)
    }
}
