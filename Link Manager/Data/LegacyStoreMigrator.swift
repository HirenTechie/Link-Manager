import CoreData
import Foundation

/// Converts a store written by the first version of the app (model v1) to the current model.
///
/// Core Data can't upgrade v1 on its own: v1's `Content.groups` / `LinkGroup.links` pair has
/// wrong inverses, and the automatic migration crashes on it ("Unsupported relationship
/// migration"). So the old store is read with the v1 model, written fresh with the current
/// model, and swapped in place. While copying:
/// - categories that v1 made from website domains are dropped, so those links become Unsorted;
/// - the built-in categories are added;
/// - each group becomes a category (or joins a built-in with the same name), oldest group first.
///   Because of the wrong inverse, v1 stored at most one group per link.
@MainActor
enum LegacyStoreMigrator {
    enum MigrationError: Error {
        case unknownStoreVersion
        case legacyModelMissing
    }

    /// Returns true when a v1 store was converted; false when there was nothing to do.
    @discardableResult
    static func migrateIfNeeded(storeURL: URL, to model: NSManagedObjectModel, defaults: UserDefaults) throws -> Bool {
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return false }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: storeURL)
        if model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) { return false }

        guard let legacyModel = loadLegacyModel() else { throw MigrationError.legacyModelMissing }
        guard legacyModel.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) else {
            throw MigrationError.unknownStoreVersion
        }

        let legacy = try readLegacyStore(at: storeURL, model: legacyModel)

        let tempURL = storeURL.deletingLastPathComponent()
            .appendingPathComponent("LinkManager-migrating-\(UUID().uuidString).sqlite")
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(type: .sqlite, at: tempURL)
        let context = NSManagedObjectContext(.mainQueue)
        context.persistentStoreCoordinator = coordinator
        try write(legacy, into: context)
        for store in coordinator.persistentStores { try coordinator.remove(store) }

        try coordinator.replacePersistentStore(at: storeURL, withPersistentStoreFrom: tempURL, type: .sqlite)
        try coordinator.destroyPersistentStore(at: tempURL, type: .sqlite)
        defaults.set(true, forKey: CategoryStore.seededKey)
        return true
    }

    // MARK: - Reading v1

    private struct LegacyGroup {
        let name: String
        let symbol: String?
    }

    private struct LegacyLink {
        let values: [String: Any]
        let groupIndex: Int?
    }

    private struct LegacyStore {
        let groups: [LegacyGroup]
        let links: [LegacyLink]
    }

    private static let copiedLinkKeys = [
        "id", "title", "subtitle", "thumbIconUrl", "savedLinkUrl", "domainIconUrl", "isFavorite", "creationDate",
    ]

    private static func loadLegacyModel() -> NSManagedObjectModel? {
        guard let momd = Bundle(for: PersistenceController.self).url(forResource: "LinkManager", withExtension: "momd"),
              let model = NSManagedObjectModel(contentsOf: momd.appendingPathComponent("LinkManager.mom"))
        else { return nil }
        // Plain NSManagedObject, so this model doesn't also claim the app's subclasses.
        for entity in model.entities { entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self) }
        return model
    }

    private static func readLegacyStore(at url: URL, model: NSManagedObjectModel) throws -> LegacyStore {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(type: .sqlite, at: url, options: [NSReadOnlyPersistentStoreOption: true])
        defer { for store in coordinator.persistentStores { try? coordinator.remove(store) } }
        let context = NSManagedObjectContext(.mainQueue)
        context.persistentStoreCoordinator = coordinator

        let groupRequest = NSFetchRequest<NSManagedObject>(entityName: "LinkGroup")
        groupRequest.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let groups = try context.fetch(groupRequest)

        var groupIndexByLink: [NSManagedObjectID: Int] = [:]
        for (index, group) in groups.enumerated() {
            for case let link as NSManagedObject in (group.value(forKey: "links") as? Set<NSManagedObject>) ?? [] {
                if groupIndexByLink[link.objectID] == nil { groupIndexByLink[link.objectID] = index }
            }
        }

        let links = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "Content")).map { link in
            LegacyLink(
                values: link.dictionaryWithValues(forKeys: copiedLinkKeys).filter { !($0.value is NSNull) },
                groupIndex: groupIndexByLink[link.objectID]
            )
        }
        return LegacyStore(
            groups: groups.map {
                LegacyGroup(name: ($0.value(forKey: "name") as? String) ?? "", symbol: $0.value(forKey: "symbol") as? String)
            },
            links: links
        )
    }

    // MARK: - Writing the current model

    private static func write(_ legacy: LegacyStore, into context: NSManagedObjectContext) throws {
        let store = CategoryStore(context: context)
        for item in BuiltInCategory.seededOnFirstLaunch {
            store.makeCategory(name: item.name, symbol: item.symbol, color: item.color, builtInKey: item.key)
        }

        var categoryForGroup: [Int: Category] = [:]
        for (index, group) in legacy.groups.enumerated() {
            let name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            categoryForGroup[index] = store.orderedCategories().first {
                $0.displayName.compare(name, options: .caseInsensitive) == .orderedSame
            } ?? store.makeCategory(
                name: name,
                symbol: group.symbol.flatMap { CategorySymbol.all.contains($0) ? $0 : nil } ?? CategorySymbol.fallback,
                color: .fallback,
                builtInKey: nil
            )
        }

        for item in legacy.links {
            let link = Content(context: context)
            link.setValuesForKeys(item.values)
            if link.id == nil { link.id = UUID() }
            link.domainName = link.savedLinkUrl.flatMap(URL.init(string:)).flatMap(MetadataService.displayDomain(for:))
            link.favoritedAt = link.isFavorite ? link.creationDate : nil
            link.category = item.groupIndex.flatMap { categoryForGroup[$0] }
        }
        try context.save()
    }
}
