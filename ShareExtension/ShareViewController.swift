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
                self?.slideAway { self?.extensionContext?.completeRequest(returningItems: nil) }
            },
            cancel: { [weak self] in
                self?.slideAway {
                    self?.extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
                }
            }
        )

        // The card floats over the app you shared from, so this sheet itself has no background.
        view.backgroundColor = .clear
        let host = UIHostingController(
            rootView: ShareSheetCard(onDismiss: model.close) {
                ShareRootView(model: model)
            }
            .scrollIndicators(.hidden)
            .environment(\.managedObjectContext, context)
        )
        host.view.backgroundColor = .clear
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

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        clearSystemSheet()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        clearSystemSheet()
    }

    /// iOS always puts a share extension in a full-height sheet with its own white background and
    /// shadow. Clearing them leaves only our card (canvas: Share extension flow), with the app you
    /// shared from showing behind it under the system's own dimming.
    private func clearSystemSheet() {
        var current: UIView? = view
        while let layer = current {
            layer.backgroundColor = .clear
            layer.isOpaque = false
            layer.layer.shadowOpacity = 0
            current = layer.superview
        }
    }

    /// The small picture the sharing app attached for its own share sheet, as PNG. Nil when it
    /// sent none; it never waits more than half a second, so the card is never held up.
    private static func previewPicture(of provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { (done: CheckedContinuation<Data?, Never>) in
            let once = OnceFlag()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if once.claim() { done.resume(returning: nil) } }
            provider.loadPreviewImage(options: [NSItemProviderPreferredImageSizeKey: NSValue(cgSize: CGSize(width: 400, height: 400))]) { item, _ in
                let image = (item as? UIImage) ?? (item as? Data).flatMap(UIImage.init(data:)) ?? (item as? URL).flatMap { UIImage(contentsOfFile: $0.path) }
                if once.claim() { done.resume(returning: image?.pngData()) }
            }
        }
    }

    /// iOS brings its white sheet back while it closes, so the card slides down on its own first
    /// and the sheet is hidden before iOS takes over.
    private func slideAway(then done: @escaping () -> Void) {
        UIView.animate(withDuration: 0.28, delay: 0, options: .curveEaseIn) {
            self.view.transform = CGAffineTransform(translationX: 0, y: self.view.bounds.height)
        } completion: { _ in
            var current = self.view.superview
            while let layer = current, !(layer is UIWindow) {
                layer.alpha = 0
                current = layer.superview
            }
            done()
        }
    }

    /// Web links from the shared items: a shared page, a shared link, or text that contains links,
    /// plus the preview picture the sharing app already has (Safari and most apps send one).
    private static func readSharedLinks(from items: [NSExtensionItem]) async -> SharedItems {
        var found: [URL] = []
        var title: String?
        var picture: Data?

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
                if picture == nil { picture = await previewPicture(of: provider) }
            }
        }

        var seen = Set<String>()
        let urls = found.filter { url in
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
            return seen.insert(url.absoluteString).inserted
        }
        return SharedItems(urls: urls, title: title, picture: picture)
    }
}

/// Lets the first of two callbacks win.
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return false }
        done = true
        return true
    }
}
