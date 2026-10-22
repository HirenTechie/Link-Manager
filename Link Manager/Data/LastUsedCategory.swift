import CoreData
import Foundation

/// The category picked for the last saved link. The app's New link sheet and the Share Extension
/// both start with it selected, so saving ten links to the same place takes one tap each.
enum LastUsedCategory {
    private static let key = "lastUsedCategoryID"

    /// nil when nothing was saved yet, the last link went to Unsorted, or the category was deleted.
    static func load(in context: NSManagedObjectContext, defaults: UserDefaults = PersistenceController.sharedDefaults) -> Category? {
        guard let text = defaults.string(forKey: key), let id = UUID(uuidString: text) else { return nil }
        let request = Category.fetchRequest()
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first
    }

    static func save(_ category: Category?, defaults: UserDefaults = PersistenceController.sharedDefaults) {
        if let id = category?.id {
            defaults.set(id.uuidString, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
