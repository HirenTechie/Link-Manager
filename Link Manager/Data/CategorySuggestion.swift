import CoreData
import Foundation

// AI category suggestion (canvas: AI category suggestion · proposal, spec board).
// When a link is saved, pick one of the person's own categories for it: their habit for that
// site first, then Apple Intelligence reading the title, else nothing (last used stays).
// Shared with the Share Extension.

/// The decisions, kept apart from Core Data and the model so they can be tested directly.
nonisolated enum CategorySuggester {
    /// A habit needs at least this many saves from the site to one category or another.
    static let minimumSaves = 3
    /// ...and this share of them in the same category.
    static let habitShare = 0.8
    /// The model gets this long; after that last used stays, never a late jump.
    static let modelTimeout: Duration = .milliseconds(1500)

    /// The category most links from one site went to, when it's a clear habit.
    /// `categoryIDs` has one entry per saved link from the site; nil is Unsorted and doesn't count.
    static func habit(_ categoryIDs: [String?]) -> String? {
        let sorted = categoryIDs.compactMap { $0 }
        guard sorted.count >= minimumSaves else { return nil }
        let counts = Dictionary(sorted.map { ($0, 1) }, uniquingKeysWith: +)
        guard let top = counts.max(by: { $0.value < $1.value }),
              Double(top.value) / Double(sorted.count) >= habitShare else { return nil }
        return top.key
    }

    /// The model's answer when it names one of the person's categories, spelled as they spell it.
    static func modelPick(_ answer: String?, from names: [String]) -> String? {
        guard let answer = answer?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty else { return nil }
        return names.first { $0.compare(answer, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    /// One link at a time, and only with the switch on. Several links rarely share one category.
    static func shouldSuggest(enabled: Bool, linkCount: Int) -> Bool {
        enabled && linkCount == 1
    }

    /// `work`'s result, or nil when it takes longer than `limit`.
    static func withTimeout<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

/// Settings › Saving › Suggest Categories. In the App Group, so the Share Extension reads it too.
nonisolated enum CategorySuggestionSettings {
    static let key = "suggestCategories"

    /// On until the person turns it off.
    static func isEnabled(_ defaults: UserDefaults = PersistenceController.sharedDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    static func setEnabled(_ isOn: Bool, defaults: UserDefaults = PersistenceController.sharedDefaults) {
        defaults.set(isOn, forKey: key)
    }
}

/// Where the Share sheet and New link stand while a suggestion is on its way.
nonisolated enum SuggestionStatus: Equatable, Sendable {
    /// Last used is selected and a suggestion may still come: "Suggesting…".
    case suggesting
    /// The suggestion is selected: "✦ Suggested".
    case suggested
    /// The person picked something else; the sparkle stays on the suggested chip.
    case changed
    /// Nothing was sure (or suggestions are off): "Last used is selected", as before.
    case lastUsed

    /// After the person taps a chip.
    static func afterPick(_ picked: Category?, suggestion: Category?, current: SuggestionStatus) -> SuggestionStatus {
        if let suggestion { return picked == suggestion ? .suggested : .changed }
        return current == .suggesting ? .changed : current
    }
}

/// Reads a link's title and picks one of the given category names, or none.
protocol CategoryModel: Sendable {
    nonisolated func pick(title: String, site: String, from names: [String]) async -> String?
}

/// Suggests a category for one link. The real one is `CategorySuggestionService`; tests use fakes.
@MainActor
protocol CategorySuggesting {
    var isEnabled: Bool { get }
    func suggest(for url: URL, title: String?, in context: NSManagedObjectContext) async -> Category?
}

@MainActor
final class CategorySuggestionService: CategorySuggesting {
    private let defaults: UserDefaults
    private let model: CategoryModel?

    init(defaults: UserDefaults = PersistenceController.sharedDefaults,
         model: CategoryModel? = AppleIntelligenceCategoryModel()) {
        self.defaults = defaults
        self.model = model
    }

    var isEnabled: Bool { CategorySuggestionSettings.isEnabled(defaults) }

    func suggest(for url: URL, title: String?, in context: NSManagedObjectContext) async -> Category? {
        guard isEnabled, let site = MetadataService.displayDomain(for: url) else { return nil }
        let categories = CategoryStore(context: context).orderedCategories()
        guard !categories.isEmpty else { return nil }

        // 1 · Your habit for this site.
        if let id = CategorySuggester.habit(history(for: site, in: context)),
           let category = categories.first(where: { $0.id?.uuidString == id }) {
            return category
        }

        // 2 · Apple Intelligence reads the title.
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let model, !cleanTitle.isEmpty else { return nil }
        let names = categories.map(\.displayName)
        let answer = await CategorySuggester.withTimeout(CategorySuggester.modelTimeout) {
            await model.pick(title: cleanTitle, site: site, from: names)
        }
        guard let name = CategorySuggester.modelPick(answer, from: names) else { return nil }
        return categories.first { $0.displayName == name }
    }

    /// One entry per saved link from `site`: its category's id, or nil for Unsorted.
    private func history(for site: String, in context: NSManagedObjectContext) -> [String?] {
        let request = Content.fetchRequest()
        request.predicate = NSPredicate(format: "savedLinkUrl CONTAINS[c] %@", site)
        let links = (try? context.fetch(request)) ?? []
        return links
            .filter { link in
                link.savedLinkUrl.flatMap(URL.init(string:)).flatMap(MetadataService.displayDomain(for:)) == site
            }
            .map { link in
                guard let category = link.category, !category.isDeleted else { return nil }
                return category.id?.uuidString
            }
    }
}
