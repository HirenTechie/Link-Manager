import CoreData
import Foundation

/// Every change to categories goes through here: first-launch seeding, create, edit,
/// reorder, delete and bringing a built-in back from Suggested.
@MainActor
final class CategoryStore {
    static let seededKey = "builtInCategoriesSeeded"

    let context: NSManagedObjectContext

    init(context: NSManagedObjectContext) {
        self.context = context
    }

    /// Categories in the user's order.
    func orderedCategories() -> [Category] {
        let request = Category.fetchRequest()
        request.sortDescriptors = [
            NSSortDescriptor(keyPath: \Category.sortOrder, ascending: true),
            NSSortDescriptor(keyPath: \Category.createdAt, ascending: true),
        ]
        return (try? context.fetch(request)) ?? []
    }

    /// Adds the built-in set once. Later launches never re-add a built-in the user deleted.
    func seedBuiltInsIfNeeded(defaults: UserDefaults) throws {
        guard !defaults.bool(forKey: Self.seededKey) else { return }
        let existingKeys = Set(orderedCategories().compactMap(\.builtInKey))
        for item in BuiltInCategory.seededOnFirstLaunch where !existingKeys.contains(item.key) {
            makeCategory(name: item.name, symbol: item.symbol, color: item.color, builtInKey: item.key)
        }
        try save()
        defaults.set(true, forKey: Self.seededKey)
    }

    /// Returns nil when the name is blank.
    @discardableResult
    func create(name: String, symbol: String, color: CategoryColor) throws -> Category? {
        try create(name: name, symbol: symbol, tint: .palette(color))
    }

    /// Returns nil when the name is blank.
    @discardableResult
    func create(name: String, symbol: String, tint: CategoryTint) throws -> Category? {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let category = makeCategory(name: cleaned, symbol: symbol, color: .fallback, builtInKey: nil)
        category.colorName = tint.stored
        try save()
        return category
    }

    func update(_ category: Category, name: String, symbol: String, color: CategoryColor) throws {
        try update(category, name: name, symbol: symbol, tint: .palette(color))
    }

    func update(_ category: Category, name: String, symbol: String, tint: CategoryTint) throws {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        category.name = cleaned
        category.symbolName = symbol
        category.colorName = tint.stored
        try save()
    }

    /// Same contract as SwiftUI's `onMove`: offsets and destination refer to `orderedCategories()`.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) throws {
        var items = orderedCategories()
        let moving = source.map { items[$0] }
        for index in source.sorted(by: >) { items.remove(at: index) }
        let insertAt = destination - source.filter { $0 < destination }.count
        items.insert(contentsOf: moving, at: insertAt)
        for (index, category) in items.enumerated() { category.sortOrder = Int32(index) }
        try save()
    }

    /// `keepLinks` moves the links to Unsorted; otherwise they are deleted with the category.
    func delete(_ category: Category, keepLinks: Bool) throws {
        let links = (category.contents?.allObjects as? [Content]) ?? []
        for link in links {
            if keepLinks { link.category = nil } else { context.delete(link) }
        }
        context.delete(category)
        try save()
    }

    /// Built-ins that aren't in the list right now, in their original order.
    func suggestedBuiltIns() -> [BuiltInCategory] {
        let present = Set(orderedCategories().compactMap(\.builtInKey))
        return BuiltInCategory.all.filter { !present.contains($0.key) }
    }

    @discardableResult
    func restore(_ builtIn: BuiltInCategory) throws -> Category {
        if let existing = orderedCategories().first(where: { $0.builtInKey == builtIn.key }) {
            return existing
        }
        let category = makeCategory(name: builtIn.name, symbol: builtIn.symbol, color: builtIn.color, builtInKey: builtIn.key)
        try save()
        return category
    }

    /// Inserts at the end of the list without saving.
    @discardableResult
    func makeCategory(name: String, symbol: String, color: CategoryColor, builtInKey: String?) -> Category {
        let order = nextSortOrder()
        let category = Category(context: context)
        category.id = UUID()
        category.name = name
        category.symbolName = symbol
        category.colorName = color.rawValue
        category.builtInKey = builtInKey
        category.createdAt = Date()
        category.sortOrder = order
        return category
    }

    private func nextSortOrder() -> Int32 {
        let all = (try? context.fetch(Category.fetchRequest())) ?? []
        return (all.map(\.sortOrder).max() ?? -1) + 1
    }

    private func save() throws {
        guard context.hasChanges else { return }
        try context.save()
    }
}
