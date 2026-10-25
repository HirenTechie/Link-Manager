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
    @StateObject private var tabBar = TabBarVisibility()
    @State private var selectedTab: AppTab = .home
    @State private var lastContentTab: AppTab = .home
    @State private var isShowingNewLink = false
    @State private var isShowingSettings = false
    @State private var pendingMetadata: Task<Void, Never>?
    @AppStorage("hasSeenWelcome") private var hasSeenWelcome = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let context = PersistenceController.shared.container.viewContext
        _viewModel = StateObject(wrappedValue: LinkViewModel(context: context))
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "link", value: AppTab.home) {
                NavigationStack {
                    LinksListView(scope: .all, title: "Links", showsSettings: true)
                        .toolbarVisibility(tabBar.isHidden ? .hidden : .visible, for: .tabBar)
                }
            }

            Tab("Categories", systemImage: "folder", value: AppTab.categories) {
                CategoriesTab()
                    .toolbarVisibility(tabBar.isHidden ? .hidden : .visible, for: .tabBar)
            }

            Tab("Favorites", systemImage: "heart", value: AppTab.favorites) {
                NavigationStack {
                    LinksListView(scope: .favorites, title: "Favorites", showsSettings: true)
                        .toolbarVisibility(tabBar.isHidden ? .hidden : .visible, for: .tabBar)
                }
            }

            Tab("New link", systemImage: "plus", value: AppTab.newLink, role: .search) {
                Color.clear
            }
        }
        .environmentObject(viewModel)
        .environmentObject(tabBar)
        .environment(\.presentNewLink) { isShowingNewLink = true }
        .environment(\.presentSettings) { isShowingSettings = true }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .newLink {
                selectedTab = lastContentTab
                isShowingNewLink = true
            } else {
                lastContentTab = newTab
            }
        }
        .task { await viewModel.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)) { _ in
            // Links that just arrived from another device need their pictures fetched here.
            pendingMetadata?.cancel()
            pendingMetadata = Task {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                await viewModel.processPendingLinks()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Pick up links saved by the Share Extension while the app was in the background.
            if phase == .active { Task { await viewModel.refresh() } }
        }
        .sheet(isPresented: $isShowingNewLink) {
            // The sheet sits outside the `.environmentObject` calls above, so pass them on.
            NewLinkSheet()
                .environmentObject(viewModel)
                .environmentObject(tabBar)
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
        }
        .fullScreenCover(isPresented: Binding(get: { !hasSeenWelcome }, set: { if !$0 { hasSeenWelcome = true } })) {
            OnboardingFlow { hasSeenWelcome = true }
        }
    }
}
