import CoreData
import SwiftUI

/// Where a push from the Categories tab goes.
enum CategoryRoute: Hashable {
    case allLinks
    case unsorted
    case category(Category)
    case account
}

/// The Categories tab: its own navigation stack, so a category opens inside it.
struct CategoriesTab: View {
    @State private var path: [CategoryRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            CategoriesView(path: $path)
                .navigationDestination(for: CategoryRoute.self) { route in
                    switch route {
                    case .allLinks: LinksListView(scope: .all, title: "All links")
                    case .unsorted: LinksListView(scope: .unsorted, title: "Unsorted")
                    case .category(let category): LinksListView(scope: .category(category), title: category.displayName)
                    case .account: AccountView()
                    }
                }
        }
    }
}

/// Categories (canvas: Categories, Edit categories). Two smart tiles, then "My categories".
/// Edit mode adds drag to reorder, delete, and a Suggested list that brings built-ins back.
struct CategoriesView: View {
    @Binding var path: [CategoryRoute]

    @Environment(\.managedObjectContext) private var context
    @FetchRequest(sortDescriptors: [
        NSSortDescriptor(keyPath: \Category.sortOrder, ascending: true),
        NSSortDescriptor(keyPath: \Category.createdAt, ascending: true),
    ])
    private var categories: FetchedResults<Category>
    @FetchRequest(sortDescriptors: []) private var allLinks: FetchedResults<Content>
    @FetchRequest(sortDescriptors: [], predicate: NSPredicate(format: "category == nil"))
    private var unsortedLinks: FetchedResults<Content>

    @State private var editMode: EditMode = .inactive
    @State private var editorMode: EditorRequest?
    @State private var pendingDelete: Category?
    @State private var failed = false

    private struct EditorRequest: Identifiable {
        let id = UUID()
        let mode: CategoryEditorSheet.Mode
    }

    private var isEditing: Bool { editMode.isEditing }

    private var suggested: [BuiltInCategory] {
        let present = Set(categories.compactMap(\.builtInKey))
        return BuiltInCategory.all.filter { !present.contains($0.key) }
    }

    var body: some View {
        List {
            if !isEditing {
                Section {
                    HStack(spacing: 10) {
                        tile(.allLinks, title: "All links", count: allLinks.count, icon: CategoryIcon(symbol: "link", color: .black, size: 30))
                        tile(.unsorted, title: "Unsorted", count: unsortedLinks.count, icon: .unsorted())
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }

            Section {
                ForEach(categories) { category in
                    row(category)
                }
                .onMove { source, destination in
                    do { try CategoryStore(context: context).move(fromOffsets: source, toOffset: destination) } catch { failed = true }
                }
                .onDelete { offsets in
                    pendingDelete = offsets.first.map { categories[$0] }
                }
            } header: {
                if !isEditing { Text("My categories") }
            } footer: {
                if isEditing {
                    Text("Drag to reorder. When you delete a category, you choose what happens to its links.")
                }
            }
            .headerProminence(.increased)

            if isEditing && !suggested.isEmpty {
                Section {
                    ForEach(suggested) { item in
                        Button {
                            do { try CategoryStore(context: context).restore(item) } catch { failed = true }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title2)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .green)
                                CategoryIcon(symbol: item.symbol, color: item.color.color)
                                Text(item.name).foregroundStyle(.primary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .deleteDisabled(true)
                        .moveDisabled(true)
                        .accessibilityLabel("Add \(item.name)")
                    }
                } header: {
                    Text("Suggested")
                }
                .headerProminence(.increased)
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .navigationTitle("Categories")
        .toolbar {
            if isEditing {
                ToolbarItem(placement: .topBarLeading) {
                    Button { editorMode = EditorRequest(mode: .create) } label: { Label("New", systemImage: "plus") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", role: .confirm) { withAnimation { editMode = .inactive } }
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { withAnimation { editMode = .active } }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button { path.append(.account) } label: { AccountToolbarLabel() }
                }
            }
        }
        .hidesTabBar(isEditing)
        .sheet(item: $editorMode) { request in
            CategoryEditorSheet(mode: request.mode)
        }
        .deleteCategoryDialog($pendingDelete, context: context)
        .alert("Couldn't update categories", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try again in a moment.")
        }
    }

    // MARK: - Pieces

    private func tile(_ route: CategoryRoute, title: String, count: Int, icon: CategoryIcon) -> some View {
        Button {
            path.append(route)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    icon
                    Spacer()
                    Text("\(count)")
                        .font(.title.weight(.bold))
                        .foregroundStyle(.primary)
                }
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(count)")
    }

    private func row(_ category: Category) -> some View {
        NavigationLink(value: CategoryRoute.category(category)) {
            HStack(spacing: 12) {
                CategoryIcon(category: category)
                Text(category.displayName)
                Spacer()
                Text("\(category.linkCount)")
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel("\(category.displayName), \(category.linkCount) links")
        .contextMenu {
            Button { path.append(.category(category)) } label: { Label("Open", systemImage: "folder") }
            Button { editorMode = EditorRequest(mode: .edit(category)) } label: { Label("Edit Name and Icon", systemImage: "pencil") }
            Divider()
            Button(role: .destructive) { pendingDelete = category } label: { Label("Delete Category…", systemImage: "trash") }
        }
    }
}
