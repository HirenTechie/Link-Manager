import CoreData
import SwiftUI

/// New category / Edit name and icon (canvas: New category). Live preview on top, then name,
/// 12 colors and 18 symbols.
struct CategoryEditorSheet: View {
    enum Mode {
        case create
        case edit(Category)
    }

    let mode: Mode
    var onSave: (Category) -> Void = { _ in }

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @FetchRequest(sortDescriptors: []) private var existing: FetchedResults<Category>

    @State private var name = ""
    @State private var color: CategoryColor = .blue
    @State private var symbol = "star.fill"
    @State private var didLoad = false
    @State private var saveFailed = false
    @FocusState private var nameFocused: Bool

    private let columns = Array(repeating: GridItem(.flexible(minimum: 44), spacing: 12), count: 6)

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 16) {
                        CategoryIcon(symbol: symbol, color: color.color, size: 88)
                        TextField("Category name", text: $name)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(color.color)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 12)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .onSubmit(save)
                    }
                    .padding(.vertical, 6)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                }

                Section("Color") {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(CategoryColor.allCases) { option in
                            Button { color = option } label: {
                                Circle()
                                    .fill(option.color)
                                    .frame(width: 34, height: 34)
                                    .padding(4)
                                    .overlay {
                                        if option == color {
                                            Circle().strokeBorder(Color(.systemGray3), lineWidth: 3)
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(option.displayName)
                            .accessibilityAddTraits(option == color ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Icon") {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(CategorySymbol.all, id: \.self) { option in
                            Button { symbol = option } label: {
                                Image(systemName: option)
                                    .font(.system(size: 20))
                                    .foregroundStyle(.primary)
                                    .frame(width: 44, height: 44)
                                    .background(
                                        option == symbol ? Color(.systemGray4) : Color(.tertiarySystemFill),
                                        in: Circle()
                                    )
                                    .overlay {
                                        if option == symbol {
                                            Circle().strokeBorder(Color(.systemGray3), lineWidth: 3)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(symbolName(option))
                            .accessibilityAddTraits(option == symbol ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm, action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Couldn't save the category", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again in a moment.")
            }
        }
        .presentationDetents([.large])
        .onAppear(perform: load)
    }

    private var title: String {
        if case .edit = mode { "Edit category" } else { "New category" }
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        switch mode {
        case .create:
            color = .suggested(avoiding: existing.map(\.categoryColor))
            nameFocused = true
        case .edit(let category):
            name = category.displayName
            color = category.categoryColor
            symbol = CategorySymbol.all.contains(category.symbol) ? category.symbol : CategorySymbol.all[0]
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let store = CategoryStore(context: context)
        do {
            switch mode {
            case .create:
                guard let created = try store.create(name: trimmed, symbol: symbol, color: color) else { return }
                onSave(created)
            case .edit(let category):
                try store.update(category, name: trimmed, symbol: symbol, color: color)
                onSave(category)
            }
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }

    /// "person.2.fill" → "Person 2" for VoiceOver.
    private func symbolName(_ symbol: String) -> String {
        symbol.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " ").capitalized
    }
}
