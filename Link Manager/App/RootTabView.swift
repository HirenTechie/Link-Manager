import CoreData
import SwiftUI

/// Home · Categories · Favorites, plus the floating glass + button (canvas: Main tabs).
///
/// The + is a fourth tab with `role: .search`: iOS 26 draws that role as the separate glass
/// circle next to the tab bar. Selecting it never shows a tab; it opens the New link sheet and
/// returns to the tab the user was on.
struct RootTabView: View {
    enum AppTab: Hashable {
        case home, categories, favorites, newLink
    }

    @StateObject private var viewModel: LinkViewModel
    @State private var selectedTab: AppTab = .home
    @State private var lastContentTab: AppTab = .home
    @State private var isShowingNewLink = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let context = PersistenceController.shared.container.viewContext
        _viewModel = StateObject(wrappedValue: LinkViewModel(context: context))
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "link", value: AppTab.home) {
                NavigationStack { LinksListView(scope: .all, title: "Links") }
            }

            Tab("Categories", systemImage: "folder", value: AppTab.categories) {
                CategoriesPlaceholderView()
            }

            Tab("Favorites", systemImage: "heart", value: AppTab.favorites) {
                NavigationStack { LinksListView(scope: .favorites, title: "Favorites") }
            }

            Tab("New link", systemImage: "plus", value: AppTab.newLink, role: .search) {
                Color.clear
            }
        }
        .environmentObject(viewModel)
        .environment(\.presentNewLink) { isShowingNewLink = true }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .newLink {
                selectedTab = lastContentTab
                isShowingNewLink = true
            } else {
                lastContentTab = newTab
            }
        }
        .task { await viewModel.refresh() }
        .onChange(of: scenePhase) { _, phase in
            // Pick up links saved by the Share Extension while the app was in the background.
            if phase == .active { Task { await viewModel.refresh() } }
        }
        .sheet(isPresented: $isShowingNewLink) {
            AddLinkView(viewModel: viewModel)
        }
    }
}

/// Stand-in until the Categories tab is built (plan P4).
private struct CategoriesPlaceholderView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Categories",
                systemImage: "folder",
                description: Text("Your categories will show here.")
            )
            .navigationTitle("Categories")
        }
    }
}
