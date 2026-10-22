import Foundation

/// Where a link can go: Unsorted or one of the user's categories.
enum CategoryChoice: Hashable {
    case unsorted
    case category(Category)

    var category: Category? {
        if case .category(let category) = self { category } else { nil }
    }

    init(_ category: Category?) {
        self = category.map(CategoryChoice.category) ?? .unsorted
    }
}
