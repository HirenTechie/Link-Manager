import CoreData
import SwiftUI

extension View {
    /// "Delete category" with the two choices from the design: keep the links in Unsorted, or
    /// delete them with the category. Set `category` to show it.
    func deleteCategoryDialog(
        _ category: Binding<Category?>,
        context: NSManagedObjectContext,
        onDeleted: @escaping () -> Void = {}
    ) -> some View {
        confirmationDialog(
            category.wrappedValue.map { "Delete “\($0.displayName)”?" } ?? "",
            isPresented: Binding(get: { category.wrappedValue != nil }, set: { if !$0 { category.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: category.wrappedValue
        ) { target in
            let count = target.linkCount
            if count == 0 {
                Button("Delete Category", role: .destructive) {
                    deleteCategory(target, keepLinks: true, context: context, onDeleted: onDeleted)
                }
            } else {
                Button("Delete Category, Keep Links in Unsorted", role: .destructive) {
                    deleteCategory(target, keepLinks: true, context: context, onDeleted: onDeleted)
                }
                Button("Delete Category and \(count == 1 ? "1 Link" : "\(count) Links")", role: .destructive) {
                    deleteCategory(target, keepLinks: false, context: context, onDeleted: onDeleted)
                }
            }
        } message: { target in
            let count = target.linkCount
            Text(count == 0 ? "This category has no links." : "Choose what happens to its \(count == 1 ? "1 link" : "\(count) links").")
        }
    }
}

private func deleteCategory(_ target: Category, keepLinks: Bool, context: NSManagedObjectContext, onDeleted: () -> Void) {
    do {
        try CategoryStore(context: context).delete(target, keepLinks: keepLinks)
        onDeleted()
    } catch {
        context.rollback()
    }
}
