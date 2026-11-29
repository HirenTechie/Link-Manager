#if DEBUG
import CoreData
import SwiftUI

/// Debug builds only: launch with `-previewShare` to see the Share Extension sheet full screen,
/// as if the app had shared links. Options:
///   -previewShareLinks 3     how many links were shared (default 1)
///   -previewShareFail        start on "No link found"
///   -previewShareSaveFails   make saving fail once
///   -previewShareSuggest Recipes   suggest that category after a moment, as Apple Intelligence
///                                  would (the Simulator has no model unless the Mac has it on)
struct SharePreviewHost: View {
    @StateObject private var model: ShareModel

    static var isRequested: Bool { CommandLine.arguments.contains("-previewShare") }

    init(context: NSManagedObjectContext) {
        let args = CommandLine.arguments
        let count = args.firstIndex(of: "-previewShareLinks").flatMap { Int(args[safe: $0 + 1] ?? "") } ?? 1
        let fail = args.contains("-previewShareFail")
        let samples = [
            "https://www.instagram.com/reel/C9xK2pLmQ7a",
            "https://www.youtube.com/watch?v=paneer1",
            "https://x.com/explain/status/2",
            "https://www.myntra.com/running-shoes",
        ]
        let urls = fail ? [] : samples.prefix(max(1, count)).compactMap(URL.init(string:))
        let suggestName = args.firstIndex(of: "-previewShareSuggest").flatMap { args[safe: $0 + 1] }
        _model = StateObject(wrappedValue: ShareModel(
            context: context,
            closeDelay: .seconds(60),
            loader: { (Array(urls), fail ? nil : "Morning stretch routine for back pain") },
            finish: {},
            cancel: {},
            suggester: suggestName.map(PreviewSuggester.init(name:))
        ))
    }

    var body: some View {
        ShareRootView(model: model)
    }
}

/// Answers with one named category after a short wait, like the real suggestion would.
private struct PreviewSuggester: CategorySuggesting {
    let name: String
    var isEnabled: Bool { true }
    func suggest(for url: URL, title: String?, in context: NSManagedObjectContext) async -> Category? {
        try? await Task.sleep(for: .milliseconds(1200))
        return CategoryStore(context: context).orderedCategories().first { $0.displayName == name }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
#endif
