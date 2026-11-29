import CoreData
import SwiftUI

/// "Category" chips in New link: Unsorted, every category, and a dashed New chip (canvas: New link sheet).
struct CategoryChipPicker: View {
    @Binding var selection: CategoryChoice?
    /// Gets a small sparkle (canvas: AI category suggestion).
    var suggested: Category? = nil

    @FetchRequest(sortDescriptors: [
        NSSortDescriptor(keyPath: \Category.sortOrder, ascending: true),
        NSSortDescriptor(keyPath: \Category.createdAt, ascending: true),
    ])
    private var categories: FetchedResults<Category>

    @State private var isCreating = false

    var body: some View {
        FlowLayout(spacing: 8) {
            chip(.unsorted, name: "Unsorted", dot: .gray)
            ForEach(categories) { category in
                chip(.category(category), name: category.displayName, dot: category.tint.color)
            }
            Button {
                isCreating = true
            } label: {
                // Same 6 pt gap as the dot and name in the other chips; a Label leaves a wide one.
                HStack(spacing: 6) {
                    Image(systemName: "plus").fontWeight(.semibold)
                    Text("New")
                }
                    .font(.subheadline)
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New category")
        }
        .sheet(isPresented: $isCreating) {
            CategoryEditorSheet(mode: .create) { created in
                selection = .category(created)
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
                if isSuggested(choice) {
                    Image(systemName: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                }
            }
            .font(.subheadline)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(isSelected ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSuggested(choice) ? "\(name), suggested" : name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func isSuggested(_ choice: CategoryChoice) -> Bool {
        suggested != nil && choice.category == suggested
    }
}
