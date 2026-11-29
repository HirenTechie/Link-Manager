import CoreData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Host for the share sheet. Reads what was shared, then hands everything to ShareRootView.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()

        let context = PersistenceController.shared.container.viewContext
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []

        let model = ShareModel(
            context: context,
            loader: { await Self.readSharedLinks(from: items) },
            finish: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            },
            cancel: { [weak self] in
                self?.extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
            }
        )

        let host = UIHostingController(
            rootView: ShareRootView(model: model)
                .scrollIndicators(.hidden)
                .environment(\.managedObjectContext, context)
        )
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
    }

    /// Web links from the shared items: a shared page, a shared link, or text that contains links.
    private static func readSharedLinks(from items: [NSExtensionItem]) async -> (urls: [URL], title: String?) {
        var found: [URL] = []
        var title: String?

        for item in items {
            title = title ?? item.attributedTitle?.string ?? item.attributedContentText?.string.prefix(120).description
            if let text = item.attributedContentText?.string { found += URLExtractor.urls(in: text) }

            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) {
                    if let url = loaded as? URL { found.append(url) }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier),
                          let text = loaded as? String {
                    found += URLExtractor.urls(in: text)
                }
            }
        }

        var seen = Set<String>()
        let urls = found.filter { url in
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
            return seen.insert(url.absoluteString).inserted
        }
        return (urls, title)
    }
}
