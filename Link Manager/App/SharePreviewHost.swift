#if DEBUG
import CoreData
import SwiftUI
import UIKit

/// Debug builds only: launch with `-previewShare` to see the Share Extension card over a stand-in
/// app, as if the app had shared links. Options:
///   -previewShareLinks 3     how many links were shared (default 1)
///   -previewShareFail        start on "No link found"
///   -previewShareSaveFails   make saving fail once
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
        _model = StateObject(wrappedValue: ShareModel(
            context: context,
            closeDelay: .seconds(60),
            loader: { SharedItems(urls: Array(urls), title: fail ? nil : "Morning stretch routine for back pain",
                                  picture: UIImage(systemName: "figure.yoga")?.pngData()) },
            finish: {},
            cancel: {}
        ))
    }

    var body: some View {
        ShareSheetCard(onDismiss: {}) {
            ShareRootView(model: model)
        }
        .background(Color(.systemGray4))
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
#endif
