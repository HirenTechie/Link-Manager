import Combine
import SwiftUI

/// Screens ask for the tab bar to be hidden (select mode, link detail, edit mode). iOS 26 only
/// honors the hide request on each tab's root screen, so pushed screens report to this shared
/// object and RootTabView applies the result on the roots.
@MainActor
final class TabBarVisibility: ObservableObject {
    @Published private var requesters = Set<UUID>()

    var isHidden: Bool { !requesters.isEmpty }

    func set(_ id: UUID, hidden: Bool) {
        if hidden { requesters.insert(id) } else { requesters.remove(id) }
    }
}

private struct HidesTabBarModifier: ViewModifier {
    let hidden: Bool
    @EnvironmentObject private var visibility: TabBarVisibility
    @State private var id = UUID()

    func body(content: Self.Content) -> some View {
        content
            .onAppear { visibility.set(id, hidden: hidden) }
            .onChange(of: hidden) { _, newValue in visibility.set(id, hidden: newValue) }
            .onDisappear { visibility.set(id, hidden: false) }
    }
}

extension View {
    /// Hides the tab bar (and the + button) while `hidden` is true and this screen is showing.
    func hidesTabBar(_ hidden: Bool = true) -> some View {
        modifier(HidesTabBarModifier(hidden: hidden))
    }
}
