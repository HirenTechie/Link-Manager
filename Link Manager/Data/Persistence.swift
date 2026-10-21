import CoreData

class PersistenceController {
    static let shared = PersistenceController()
    let container: NSPersistentCloudKitContainer
    // MARK: - App Group Identifier
    // REPLACE WITH YOUR ACTUAL APP GROUP ID
    static let appGroupIdentifier = "group.com.hiren.LinkManager"

    /// Settings shared by the app and the Share Extension (last used category, one-time setup flags).
    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    /// Loaded once and shared by every container, so tests that open several stores
    /// don't end up with two models claiming the same NSManagedObject subclasses.
    static let model: NSManagedObjectModel = {
        // Explicitly load the model to ensure it works in both App and Extension targets
        let bundle = Bundle(for: PersistenceController.self)

        // Try to find the compiled model path (momd for versioned, mom for unversioned)
        guard let modelURL = bundle.url(forResource: "LinkManager", withExtension: "momd") ??
                             bundle.url(forResource: "LinkManager", withExtension: "mom") else {
            fatalError("Error: Could not find 'LinkManager.momd' OR 'LinkManager.mom' in bundle: \(bundle.bundlePath). \n\nCRITICAL FIX: Open Xcode, select 'LinkManager.xcdatamodeld' (or .xcdatamodel), and in the File Inspector (Right Side), CHECK 'ShareExtension' under Target Membership.")
        }

        guard let model = NSManagedObjectModel(contentsOf: modelURL) else {
            fatalError("Error: Could not load NSManagedObjectModel from \(modelURL)")
        }
        return model
    }()

    /// - Parameters:
    ///   - inMemory: Use a throwaway store (previews, tests).
    ///   - storeURL: Open the store at this location instead of the App Group (migration tests).
    ///   - defaults: Where one-time setup flags live (tests pass their own).
    init(inMemory: Bool = false, storeURL: URL? = nil, defaults: UserDefaults = PersistenceController.sharedDefaults) {
        container = NSPersistentCloudKitContainer(name: "LinkManager", managedObjectModel: Self.model)

        // Configure the container to use an App Group location
        if let storeURL = storeURL ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PersistenceController.appGroupIdentifier)?.appendingPathComponent("LinkManager.sqlite") {
             let storeDescription = NSPersistentStoreDescription(url: storeURL)
             // Enable cloud kit sync if needed, or just local sharing
             // storeDescription.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: "iCloud.com.hiren.LinkManager")
             // Model versions only add fields, so Core Data can migrate the store by itself.
             storeDescription.shouldMigrateStoreAutomatically = true
             storeDescription.shouldInferMappingModelAutomatically = true
             container.persistentStoreDescriptions = [storeDescription]
        }
        if inMemory {
            container.persistentStoreDescriptions.first!.url = URL(fileURLWithPath: "/dev/null")
        } else if let url = container.persistentStoreDescriptions.first?.url {
            // Must run before loading: Core Data can't upgrade a v1 store by itself.
            MainActor.assumeIsolated {
                do {
                    try LegacyStoreMigrator.migrateIfNeeded(storeURL: url, to: Self.model, defaults: defaults)
                } catch {
                    print("CORE DATA ERROR: Failed to migrate the v1 store: \(error)")
                }
            }
        }

        container.loadPersistentStores(completionHandler: { (storeDescription, error) in
            if let error = error as NSError? {
                // fatalError("Unresolved error \(error), \(error.userInfo)")
                print("CORE DATA ERROR: Failed to load persistent stores: \(error), \(error.userInfo)")
            }
        })

        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy

        if !inMemory {
            let context = container.viewContext
            MainActor.assumeIsolated {
                do {
                    try CategoryStore(context: context).seedBuiltInsIfNeeded(defaults: defaults)
                } catch {
                    print("CORE DATA ERROR: Failed to add built-in categories: \(error)")
                }
            }
        }
    }

    func save(context: NSManagedObjectContext) {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            print("CoreData save failed: \(error)")
        }
    }
}
