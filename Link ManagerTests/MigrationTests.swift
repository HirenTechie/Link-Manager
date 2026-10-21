import CoreData
import Foundation
import Testing
@testable import Link_Manager

@MainActor
struct MigrationTests {
    let folder: URL
    let storeURL: URL
    let defaults = UserDefaults(suiteName: "MigrationTests-\(UUID().uuidString)")!

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        storeURL = folder.appendingPathComponent("LinkManager.sqlite")
    }

    /// A real v1 SQLite store, written the way the old app wrote it, opened by the current app.
    @Test func v1StoreUpgradesWithoutLosingLinks() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeV1Store(at: storeURL)

        let context = PersistenceController(storeURL: storeURL, defaults: defaults).container.viewContext

        let links = try context.fetch(Content.fetchRequest())
        func link(_ url: String) throws -> Content { try #require(links.first { $0.savedLinkUrl == url }) }

        #expect(links.count == 5)
        #expect(try link("https://a.com").category?.displayName == "Fun")
        #expect(try link("https://b.com").category?.displayName == "Fun")
        // Group "recipes" joins the built-in Recipes instead of making a duplicate.
        #expect(try link("https://d.com").category?.builtInKey == "recipes")
        // Only had a domain category: now Unsorted.
        #expect(try link("https://c.com").category == nil)
        // A group with an unknown symbol becomes a custom category with the fallback icon.
        #expect(try link("https://e.com").category?.symbol == CategorySymbol.fallback)

        let a = try link("https://a.com")
        #expect(a.isFavorite && a.favoritedAt == a.creationDate)
        #expect(a.title == "A title")
        #expect(a.thumbIconUrl == "file:///old/thumb_a.png")
        #expect(a.domainName == "a.com")

        let categories = CategoryStore(context: context).orderedCategories()
        #expect(!categories.contains { $0.symbolName == nil })            // domain categories gone
        #expect(categories.filter { $0.builtInKey != nil }.count == 7)    // built-ins added
        #expect(categories.filter { $0.displayName == "Recipes" }.count == 1)
        #expect(categories.map(\.displayName).suffix(2) == ["Fun", "Side project"])
        #expect(try context.count(for: LinkGroup.fetchRequest()) == 0)
    }

    @Test func reopeningAMigratedStoreChangesNothing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeV1Store(at: storeURL)
        let first = PersistenceController(storeURL: storeURL, defaults: defaults)
        let count = CategoryStore(context: first.container.viewContext).orderedCategories().count
        for store in first.container.persistentStoreCoordinator.persistentStores {
            try first.container.persistentStoreCoordinator.remove(store)
        }

        #expect(try LegacyStoreMigrator.migrateIfNeeded(storeURL: storeURL, to: PersistenceController.model, defaults: defaults) == false)
        let second = PersistenceController(storeURL: storeURL, defaults: defaults)
        #expect(CategoryStore(context: second.container.viewContext).orderedCategories().count == count)
        #expect(try second.container.viewContext.count(for: Content.fetchRequest()) == 5)
    }

    @Test func freshInstallGetsBuiltInsOnce() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = PersistenceController(storeURL: storeURL, defaults: defaults)
        #expect(CategoryStore(context: first.container.viewContext).orderedCategories().count == 7)
        let second = PersistenceController(storeURL: storeURL, defaults: defaults)
        #expect(CategoryStore(context: second.container.viewContext).orderedCategories().count == 7)
    }

    // MARK: - v1 fixture

    private func writeV1Store(at url: URL) throws {
        let momd = try #require(Bundle(for: PersistenceController.self).url(forResource: "LinkManager", withExtension: "momd"))
        let v1 = try #require(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("LinkManager.mom")))
        #expect(v1.entitiesByName["Category"]?.attributesByName["sortOrder"] == nil, "fixture must use the v1 schema")
        for entity in v1.entities { entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self) }

        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: v1)
        try coordinator.addPersistentStore(type: .sqlite, at: url)
        let ctx = NSManagedObjectContext(.mainQueue)
        ctx.persistentStoreCoordinator = coordinator

        func insert(_ entity: String, _ values: [String: Any]) -> NSManagedObject {
            let object = NSEntityDescription.insertNewObject(forEntityName: entity, into: ctx)
            object.setValuesForKeys(values)
            return object
        }
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        func link(_ letter: String, _ offset: Double, favorite: Bool = false) -> NSManagedObject {
            insert("Content", ["id": UUID(), "savedLinkUrl": "https://\(letter).com", "domainName": letter.capitalized,
                               "creationDate": base.addingTimeInterval(offset), "isFavorite": favorite])
        }
        let instagram = insert("Category", ["id": UUID(), "name": "Instagram", "thumbIcon": "https://example.com/i.png"])
        let youtube = insert("Category", ["id": UUID(), "name": "Youtube"])
        let a = link("a", 0, favorite: true)
        a.setValuesForKeys(["title": "A title", "thumbIconUrl": "file:///old/thumb_a.png"])
        let b = link("b", 10), c = link("c", 20), d = link("d", 30), e = link("e", 40)
        for item in [a, b] { item.setValue(instagram, forKey: "category") }
        for item in [c, d, e] { item.setValue(youtube, forKey: "category") }

        let fun = insert("LinkGroup", ["id": UUID(), "name": "Fun", "creationDate": base])
        let recipes = insert("LinkGroup", ["id": UUID(), "name": "recipes", "creationDate": base.addingTimeInterval(5)])
        let side = insert("LinkGroup", ["id": UUID(), "name": "Side project", "symbol": "not.a.symbol", "creationDate": base.addingTimeInterval(6)])
        // v1 stored one group per link (see LegacyStoreMigrator), exactly as the old app did.
        fun.mutableSetValue(forKey: "links").addObjects(from: [a, b])
        recipes.mutableSetValue(forKey: "links").add(d)
        side.mutableSetValue(forKey: "links").add(e)
        try ctx.save()
        for store in coordinator.persistentStores { try coordinator.remove(store) }
    }
}
