import Foundation
import CoreData

@objc(Category)
public class Category: NSManagedObject {

}

extension Category {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<Category> {
        return NSFetchRequest<Category>(entityName: "Category")
    }

    @NSManaged public var id: UUID?
    @NSManaged public var name: String?
    @NSManaged public var thumbIcon: String? // v1 only: domain icon URL, no longer used
    @NSManaged public var symbolName: String?
    @NSManaged public var colorName: String?
    @NSManaged public var sortOrder: Int32
    @NSManaged public var builtInKey: String?
    @NSManaged public var createdAt: Date?
    @NSManaged public var contents: NSSet?

}

// MARK: Generated accessors for contents
extension Category {

    @objc(addContentsObject:)
    @NSManaged public func addToContents(_ value: Content)

    @objc(removeContentsObject:)
    @NSManaged public func removeFromContents(_ value: Content)

    @objc(addContents:)
    @NSManaged public func addToContents(_ values: NSSet)

    @objc(removeContents:)
    @NSManaged public func removeFromContents(_ values: NSSet)

}

extension Category : Identifiable {

}
