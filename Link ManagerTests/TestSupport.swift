import CoreData
import Foundation
@testable import Link_Manager

/// The app's entity, not the Objective-C runtime's `Category` type.
typealias Category = Link_Manager.Category

/// A fresh in-memory store and an isolated UserDefaults for each test.
@MainActor
struct TestStore {
    let persistence = PersistenceController(inMemory: true)
    let defaults = UserDefaults(suiteName: "LinkManagerTests-\(UUID().uuidString)")!

    var context: NSManagedObjectContext { persistence.container.viewContext }

    @discardableResult
    func makeLink(_ url: String, category: Category? = nil, created: Date = Date()) -> Content {
        let link = Content(context: context)
        link.id = UUID()
        link.savedLinkUrl = url
        link.creationDate = created
        link.category = category
        return link
    }

    func count<T: NSManagedObject>(_ type: T.Type, _ predicate: NSPredicate? = nil) -> Int {
        let request = NSFetchRequest<T>(entityName: String(describing: type))
        request.predicate = predicate
        return (try? context.count(for: request)) ?? -1
    }
}
