import CoreData
import SwiftUI

/// Category chips for the share sheet. Same look as New link, without "New": making a category
/// is done in the app, so the extension stays light and fast.
struct ShareCategoryChips: View {
    @Binding var selection: CategoryChoice
    /// Gets a small sparkle (canvas: AI category suggestion).
    var suggested: Category? = nil

    @FetchRequest(sortDescriptors: [
        NSSortDescriptor(keyPath: \Category.sortOrder, ascending: true),
        NSSortDescriptor(keyPath: \Category.createdAt, ascending: true),
    ])
    private var categories: FetchedResults<Category>

    var body: some View {
        FlowLayout(spacing: 8) {
            chip(.unsorted, name: "Unsorted", dot: .gray)
            ForEach(categories) { category in
                chip(.category(category), name: category.displayName, dot: category.tint.color)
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

/// The right side of the "Category" title in the Share sheet and New link: "Suggesting…",
/// "✦ Suggested", or "Last used is selected" (canvas: AI category suggestion).
struct SuggestionStatusLabel: View {
    var status: SuggestionStatus

    var body: some View {
        switch status {
        case .suggesting:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Suggesting…")
            }
            .foregroundStyle(.secondary)
        case .suggested:
            Label("Suggested", systemImage: "sparkles")
                .labelStyle(SuggestedLabelStyle())
                .fontWeight(.semibold)
                .foregroundStyle(.tint)
        case .changed:
            EmptyView()
        case .lastUsed:
            Text("Last used is selected").foregroundStyle(.secondary)
        }
    }
}

/// Icon and title 4 pt apart; a plain Label leaves a wider gap.
private struct SuggestedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}
