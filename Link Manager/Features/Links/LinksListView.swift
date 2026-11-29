import CoreData
import SwiftUI

/// What a links list shows.
enum LinkScope: Equatable {
    case all
    case favorites
    case category(Category)
    case unsorted

    var predicate: NSPredicate? {
        switch self {
        case .all: nil
        case .favorites: NSPredicate(format: "isFavorite == YES")
        case .category(let category): NSPredicate(format: "category == %@", category)
        case .unsorted: NSPredicate(format: "category == nil")
        }
    }
}

/// The links list behind Home, Favorites and (later) category screens: day sections, search,
/// sort, swipe actions, long-press menu and select mode. Put it inside a NavigationStack.
struct LinksListView: View {
    let scope: LinkScope
    let title: String
    /// Home and Favorites show the Settings button; lists pushed from Categories don't.
    var showsSettings = false

    @FetchRequest private var fetched: FetchedResults<Content>
    @Environment(\.managedObjectContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.presentNewLink) private var presentNewLink
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: LinkViewModel
    @Environment(SyncEngine.self) private var sync

    @AppStorage("linksSortField") private var sortField: LinkSortField = .date
    @AppStorage("linksSortAscending") private var sortAscending = false

    @State private var search = ""
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<NSManagedObjectID>()
    @State private var preselect: NSManagedObjectID?
    @State private var detail: Content?
    @State private var editing: Content?
    @State private var moving: MoveRequest?
    @State private var pendingDelete: [Content] = []
    @State private var failedAction: String?
    @State private var editingCategory: Category?
    @State private var categoryToDelete: Category?

    init(scope: LinkScope, title: String, showsSettings: Bool = false) {
        self.scope = scope
        self.title = title
        self.showsSettings = showsSettings
        _fetched = FetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \Content.creationDate, ascending: false)],
            predicate: scope.predicate,
            animation: .default
        )
    }

    private struct MoveRequest: Identifiable {
        let id = UUID()
        let links: [Content]
    }

    private var isSelecting: Bool { editMode.isEditing }

    private var scopeCategory: Category? {
        if case .category(let category) = scope { category } else { nil }
    }

    /// Home and Favorites group by day, or by category when sorted by it; a category is one
    /// flat list (canvas: Category detail).
    private var groupsByDay: Bool { offersCategorySort && sortField == .date }
    private var groupsByCategory: Bool { offersCategorySort && sortField == .category }

    /// Sorting by category only makes sense on lists that mix categories.
    private var offersCategorySort: Bool {
        switch scope {
        case .all, .favorites: true
        case .category, .unsorted: false
        }
    }

    private var links: [Content] {
        LinkQuery.apply(Array(fetched), search: search, field: sortField, ascending: sortAscending)
    }

    private var selectedLinks: [Content] { links.filter { selection.contains($0.objectID) } }

    var body: some View {
        listView
            .sheet(item: $editing) { link in
                EditLinkSheet(link: link) { delete([link], confirm: false) }
            }
            .sheet(item: $moving) { request in
                MoveToCategorySheet(links: request.links) { exitSelection() }
            }
            .sheet(item: $editingCategory) { category in
                CategoryEditorSheet(mode: .edit(category))
            }
            .deleteCategoryDialog($categoryToDelete, context: context) { dismiss() }
            .alert(
                pendingDelete.count == 1 ? "Delete this link?" : "Delete \(pendingDelete.count) links?",
                isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } })
            ) {
                Button(pendingDelete.count == 1 ? "Delete Link" : "Delete Links", role: .destructive) {
                    delete(pendingDelete, confirm: false)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone.")
            }
            .alert(failedAction ?? "", isPresented: Binding(get: { failedAction != nil }, set: { if !$0 { failedAction = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again in a moment.")
            }
    }

    private var listView: some View {
        let shown = links
        return List(selection: $selection) {
            if let category = scopeCategory {
                categoryHeader(category)
            }
            if groupsByDay {
                ForEach(LinkDay.sections(shown, date: \.creationDate), id: \.id) { section in
                    Section {
                        ForEach(section.items, id: \.objectID, content: row)
                    } header: {
                        Text(section.title)
                    }
                    .headerProminence(.increased)
                }
            } else if groupsByCategory {
                ForEach(LinkCategorySections.sections(shown)) { section in
                    Section {
                        ForEach(section.items, id: \.objectID, content: row)
                    } header: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(section.category?.tint.color ?? .gray)
                                .frame(width: 10, height: 10)
                                .accessibilityHidden(true)
                            Text(section.title)
                        }
                    }
                    .headerProminence(.increased)
                }
            } else {
                Section {
                    ForEach(shown, id: \.objectID, content: row)
                }
            }
        }
        .scrollIndicators(.hidden)
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .overlay { emptyState(shownCount: shown.count) }
        .navigationTitle(isSelecting ? "\(selection.count) selected" : (scopeCategory == nil ? title : ""))
        // Select mode (canvas: Select links): the count is the large title and Back steps aside for
        // Select All, so the top bar is just Select All and Done.
        .navigationBarTitleDisplayMode(isSelecting || scopeCategory == nil ? .large : .inline)
        .navigationBarBackButtonHidden(isSelecting)
        .searchable(text: $search, prompt: searchPrompt)
        // One toolbar for both modes, so iOS morphs the buttons when selection turns on or off
        // instead of removing one set and inserting another.
        .toolbar { headerToolbar(shown) }
        .hidesTabBar(isSelecting)
        .navigationDestination(item: $detail) { LinkDetailView(link: $0) }
        .refreshable { await pullToRefresh() }
        .animation(.smooth(duration: 0.35), value: isSelecting)
        .onChange(of: isSelecting) { _, selecting in
            // List clears its selection while it switches to edit mode, so set the pick afterwards.
            guard selecting, let id = preselect else { return }
            preselect = nil
            DispatchQueue.main.async { selection = [id] }
        }
    }

    // MARK: - Rows

    private func row(_ link: Content) -> some View {
        Button {
            if !isSelecting { detail = link }
        } label: {
            LinkRow(link: link, showsCategory: scopeCategory == nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // In select mode the tap belongs to the list, which ticks the row; the button would eat it.
        .allowsHitTesting(!isSelecting)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                setFavorite([link], to: !link.isFavorite)
            } label: {
                Label(link.isFavorite ? "Unfavorite" : "Favorite", systemImage: link.isFavorite ? "heart.slash" : "heart")
            }
            .tint(link.isFavorite ? .gray : .pink)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // The first button sits next to the screen edge, so Delete is last in reading order.
            Button(role: .destructive) {
                pendingDelete = [link]
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                moving = MoveRequest(links: [link])
            } label: {
                Label("Move", systemImage: "folder")
            }
            .tint(.blue)
        }
        .contextMenu {
            contextMenu(for: link)
        } preview: {
            LinkPreviewCard(link: link)
        }
    }

    /// Order from the Menus board: Open, Copy, Share | Favorite, Move, Edit | Select | Delete.
    @ViewBuilder
    private func contextMenu(for link: Content) -> some View {
        if let url = link.url {
            Button { openURL(url) } label: { Label("Open", systemImage: "arrow.up.right.square") }
            Button { UIPasteboard.general.string = url.absoluteString } label: { Label("Copy Link", systemImage: "doc.on.doc") }
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
            Divider()
        }
        Button { setFavorite([link], to: !link.isFavorite) } label: {
            Label(link.isFavorite ? "Unfavorite" : "Favorite", systemImage: link.isFavorite ? "heart.slash" : "heart")
        }
        Button { moving = MoveRequest(links: [link]) } label: { Label("Move to Category", systemImage: "folder") }
        Button { editing = link } label: { Label("Edit", systemImage: "pencil") }
        Divider()
        Button { beginSelecting(with: link) } label: { Label("Select", systemImage: "checkmark.circle") }
        Divider()
        Button(role: .destructive) { pendingDelete = [link] } label: { Label("Delete", systemImage: "trash") }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private func headerToolbar(_ shown: [Content]) -> some ToolbarContent {
        if isSelecting {
            selectionToolbar(shown)
        } else if scopeCategory != nil {
            categoryToolbar
        } else {
            // Settings always comes last, in its own glass.
            if !fetched.isEmpty { sortToolbar }
            if showsSettings { SettingsToolbarItem(spacedFromOthers: !fetched.isEmpty) }
        }
    }

    @ToolbarContentBuilder
    private func selectionToolbar(_ shown: [Content]) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            let allSelected = !shown.isEmpty && selection.count == shown.count
            Button(allSelected ? "Deselect All" : "Select All") {
                selection = allSelected ? [] : Set(shown.map(\.objectID))
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Done", role: .confirm, action: exitSelection)
        }
        // Same layout as Link detail: a side action on each edge in its own glass circle, and Move
        // in the middle with its name, in the same plain glass (the founder wants no blue here).
        ToolbarItem(placement: .bottomBar) {
            let picked = selectedLinks
            let allFavorite = !picked.isEmpty && picked.allSatisfy(\.isFavorite)
            Button { setFavorite(picked, to: !allFavorite) } label: {
                Label(allFavorite ? "Unfavorite" : "Favorite", systemImage: allFavorite ? "heart.slash" : "heart")
            }
            .disabled(picked.isEmpty)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button { moving = MoveRequest(links: selectedLinks) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                    Text("Move")
                }
                .font(.headline)
                .padding(.horizontal, 14)
            }
            .accessibilityLabel("Move")
            .disabled(selection.isEmpty)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button(role: .destructive) { pendingDelete = selectedLinks } label: {
                Label("Delete", systemImage: "trash")
            }
            .tint(.red)
            .disabled(selection.isEmpty)
        }
    }

    @ToolbarContentBuilder
    private var sortToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { beginSelecting(with: nil) } label: { Label("Select", systemImage: "checklist") }
            Menu {
                Picker("Sort by", selection: $sortField) {
                    ForEach(LinkSortField.allCases.filter { $0 != .category || offersCategorySort }) { Text($0.name).tag($0) }
                }
                Picker("Order", selection: $sortAscending) {
                    Text(sortField.orderName(ascending: false)).tag(false)
                    Text(sortField.orderName(ascending: true)).tag(true)
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .onChange(of: sortField) { _, field in sortAscending = field.defaultAscending }
        }
    }

    @ToolbarContentBuilder
    private var categoryToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if !fetched.isEmpty {
                Button { beginSelecting(with: nil) } label: { Label("Select", systemImage: "checklist") }
            }
            if let category = scopeCategory {
                Menu {
                    categoryMenu(category)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
    }

    @ViewBuilder
    private func categoryMenu(_ category: Category) -> some View {
        Button { editingCategory = category } label: { Label("Edit Category", systemImage: "pencil") }
        Button { beginSelecting(with: nil) } label: { Label("Select Links", systemImage: "checklist") }
            .disabled(fetched.isEmpty)
        Divider()
        Picker("Sort by", selection: categorySort) {
            Text("Newest first").tag(CategorySort.newest)
            Text("Oldest first").tag(CategorySort.oldest)
            Text("Title").tag(CategorySort.title)
        }
        Divider()
        Button(role: .destructive) { categoryToDelete = category } label: { Label("Delete Category", systemImage: "trash") }
    }

    // MARK: - Category screen

    private enum CategorySort: Hashable { case newest, oldest, title }

    /// The category menu offers three sorts in one list; they map onto the shared sort settings.
    private var categorySort: Binding<CategorySort> {
        Binding {
            switch (sortField, sortAscending) {
            case (.date, false), (.category, false): .newest
            case (.date, true), (.category, true): .oldest
            default: .title
            }
        } set: { choice in
            switch choice {
            case .newest: sortField = .date; sortAscending = false
            case .oldest: sortField = .date; sortAscending = true
            case .title: sortField = .title; sortAscending = true
            }
        }
    }

    @ViewBuilder
    private func categoryHeader(_ category: Category) -> some View {
        if !(category.isDeleted || category.managedObjectContext == nil) {
            Section {
                HStack(spacing: 14) {
                    CategoryIcon(category: category, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.displayName)
                            .font(.largeTitle.weight(.bold))
                            .lineLimit(2)
                        Text(category.linkCount == 1 ? "1 link" : "\(category.linkCount) links")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
                .listRowBackground(Color.clear)
            }
        }
    }

    // MARK: - Empty states

    private var searchPrompt: String {
        switch scope {
        case .favorites: "Search favorites"
        case .category(let category): "Search in \(category.displayName)"
        default: "Search links"
        }
    }

    @ViewBuilder
    private func emptyState(shownCount: Int) -> some View {
        if shownCount == 0 {
            if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                switch scope {
                case .favorites:
                    ContentUnavailableView(
                        "No favorites yet",
                        systemImage: "heart",
                        description: Text("Tap the heart on a link to keep it here.")
                    )
                case .unsorted:
                    ContentUnavailableView(
                        "Nothing unsorted",
                        systemImage: "tray",
                        description: Text("Every link has a category.")
                    )
                case .category:
                    ContentUnavailableView(
                        "No links yet",
                        systemImage: "link",
                        description: Text("Links you move here will show up.")
                    )
                case .all:
                    ContentUnavailableView {
                        Label("No links yet", systemImage: "link")
                    } description: {
                        Text("Share a link from any app, or tap + to paste one.")
                    } actions: {
                        Button("Add your first link", action: presentNewLink)
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.large)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    /// Picks up links from the Share Extension and sends waiting changes. Page details load
    /// afterwards, so the spinner doesn't wait on websites, and it stays long enough to settle
    /// back smoothly instead of snapping away.
    private func pullToRefresh() async {
        let started = ContinuousClock.now
        await viewModel.refresh()
        await sync.syncNow()
        let minimum = Duration.milliseconds(600)
        let elapsed = ContinuousClock.now - started
        if elapsed < minimum { try? await Task.sleep(for: minimum - elapsed) }
    }

    private func beginSelecting(with link: Content?) {
        selection = []
        preselect = link?.objectID
        withAnimation(.smooth(duration: 0.35)) { editMode = .active }
    }

    private func exitSelection() {
        withAnimation(.smooth(duration: 0.35)) { editMode = .inactive }
        selection = []
    }

    private func setFavorite(_ links: [Content], to value: Bool) {
        do {
            try LinkStore(context: context).setFavorite(links, to: value)
            if isSelecting { exitSelection() }
        } catch {
            context.rollback()
            failedAction = "Couldn't update favorites"
        }
    }

    private func delete(_ links: [Content], confirm: Bool) {
        do {
            try LinkStore(context: context).delete(links)
            pendingDelete = []
            if isSelecting { exitSelection() }
        } catch {
            context.rollback()
            failedAction = "Couldn't delete the links"
        }
    }
}
