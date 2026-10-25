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
    // Tab selection and sheets live in a model, not in this view's state, so switching tabs
    // doesn't redraw this view and, with it, every tab's list.
    @State private var router = TabRouter()
    @AppStorage("hasSeenWelcome") private var hasSeenWelcome = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let context = PersistenceController.shared.container.viewContext
        _viewModel = StateObject(wrappedValue: LinkViewModel(context: context))
    }

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selected) {
            Tab("Home", systemImage: "link", value: AppTab.home) {
                LinksTab(scope: .all, title: "Links")
            }

            Tab("Categories", systemImage: "folder", value: AppTab.categories) {
                CategoriesTabRoot()
            }

            Tab("Favorites", systemImage: "heart", value: AppTab.favorites) {
                LinksTab(scope: .favorites, title: "Favorites")
            }

            Tab("New link", systemImage: "plus", value: AppTab.newLink, role: .search) {
                Color.clear
            }
        }
        .environmentObject(viewModel)
        .environmentObject(tabBar)
        .environment(\.presentNewLink, router.presentNewLink)
        .environment(\.presentSettings, router.presentSettings)
        .task { await viewModel.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)) { _ in
            // Links that just arrived from another device need their pictures fetched here.
            viewModel.scheduleMetadataCheck()
        }
        .onChange(of: scenePhase) { _, phase in
            // Pick up links saved by the Share Extension while the app was in the background.
            if phase == .active { Task { await viewModel.refresh() } }
        }
        .sheet(isPresented: $router.isShowingNewLink) {
            // The sheet sits outside the `.environmentObject` calls above, so pass them on.
            NewLinkSheet()
                .environmentObject(viewModel)
                .environmentObject(tabBar)
        }
        .sheet(isPresented: $router.isShowingSettings) {
            SettingsView()
        }
        .otherAccountLinksPrompt()
        .fullScreenCover(isPresented: Binding(get: { !hasSeenWelcome }, set: { if !$0 { hasSeenWelcome = true } })) {
            OnboardingFlow { hasSeenWelcome = true }
        }
    }
}

/// Which tab is showing, and the sheets any tab can open.
@MainActor
@Observable
final class TabRouter {
    /// Choosing the + "tab" opens New link and stays on the tab you were on.
    var selected: RootTabView.AppTab = .home {
        didSet {
            if selected == .newLink {
                selected = lastContentTab
                isShowingNewLink = true
            } else {
                lastContentTab = selected
            }
        }
    }
    var isShowingNewLink = false
    var isShowingSettings = false

    @ObservationIgnored private var lastContentTab: RootTabView.AppTab = .home
    // Made once, so the environment sees the same actions on every update.
    @ObservationIgnored private(set) lazy var presentNewLink: () -> Void = { [unowned self] in isShowingNewLink = true }
    @ObservationIgnored private(set) lazy var presentSettings: () -> Void = { [unowned self] in isShowingSettings = true }
}

/// Home or Favorites. Its inputs never change, so other tabs' updates skip it.
private struct LinksTab: View {
    let scope: LinkScope
    let title: String
    @EnvironmentObject private var tabBar: TabBarVisibility

    var body: some View {
        NavigationStack {
            LinksListView(scope: scope, title: title, showsSettings: true)
                .toolbarVisibility(tabBar.isHidden ? .hidden : .visible, for: .tabBar)
        }
    }
}

private struct CategoriesTabRoot: View {
    @EnvironmentObject private var tabBar: TabBarVisibility

    var body: some View {
        CategoriesTab()
            .toolbarVisibility(tabBar.isHidden ? .hidden : .visible, for: .tabBar)
    }
}
