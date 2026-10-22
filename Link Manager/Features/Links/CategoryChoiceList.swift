import CoreData
import SwiftUI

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

/// The category list used by "Move to" and by the Category row in Edit link (canvas: Move to category).
struct CategoryChoiceList: View {
    @Binding var selection: CategoryChoice?

    @FetchRequest(sortDescriptors: [
        NSSortDescriptor(keyPath: \Category.sortOrder, ascending: true),
        NSSortDescriptor(keyPath: \Category.createdAt, ascending: true),
    ])
    private var categories: FetchedResults<Category>

    @State private var isCreating = false

    var body: some View {
        List {
            Section {
                row(.unsorted, name: "Unsorted", icon: .unsorted())
                ForEach(categories) { category in
                    row(.category(category), name: category.displayName, icon: CategoryIcon(category: category))
                }
            }
            Section {
                Button {
                    isCreating = true
                } label: {
                    Label("New category", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $isCreating) {
            CategoryEditorSheet(mode: .create) { created in
                selection = .category(created)
            }
        }
    }

    private func row(_ choice: CategoryChoice, name: String, icon: CategoryIcon) -> some View {
        Button {
            selection = choice
        } label: {
            HStack(spacing: 12) {
                icon
                Text(name).foregroundStyle(.primary)
                Spacer()
                if selection == choice {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == choice ? .isSelected : [])
    }
}
