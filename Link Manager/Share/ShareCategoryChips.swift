import CoreData
import SwiftUI

/// Category chips for the share sheet. Same look as New link, without "New": making a category
/// is done in the app, so the extension stays light and fast.
struct ShareCategoryChips: View {
    @Binding var selection: CategoryChoice

    @FetchRequest(sortDescriptors: [
        NSSortDescriptor(keyPath: \Category.sortOrder, ascending: true),
        NSSortDescriptor(keyPath: \Category.createdAt, ascending: true),
    ])
    private var categories: FetchedResults<Category>

    var body: some View {
        FlowLayout(spacing: 8) {
            chip(.unsorted, name: "Unsorted", dot: .gray)
            ForEach(categories) { category in
                chip(.category(category), name: category.displayName, dot: category.categoryColor.color)
            }
        }
    }

    private func chip(_ choice: CategoryChoice, name: String, dot: Color) -> some View {
        let isSelected = selection == choice
        return Button {
            selection = choice
        } label: {
            HStack(spacing: 6) {
                Circle().fill(isSelected ? Color.white : dot).frame(width: 8, height: 8)
                Text(name)
            }
            .font(.subheadline)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(isSelected ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
