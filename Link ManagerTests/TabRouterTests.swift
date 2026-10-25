import Testing
@testable import Link_Manager

@MainActor
struct TabRouterTests {
    @Test func switchingTabsSelectsThem() {
        let router = TabRouter()
        router.selected = .favorites
        #expect(router.selected == .favorites)
        #expect(!router.isShowingNewLink)
    }

    /// The + is drawn as a tab but never shows one: it opens New link and stays put.
    @Test func plusOpensNewLinkAndStaysOnTheSameTab() {
        let router = TabRouter()
        router.selected = .categories
        router.selected = .newLink
        #expect(router.selected == .categories)
        #expect(router.isShowingNewLink)
    }

    @Test func actionsOpenTheirSheets() {
        let router = TabRouter()
        router.presentSettings()
        router.presentNewLink()
        #expect(router.isShowingSettings)
        #expect(router.isShowingNewLink)
    }
}
