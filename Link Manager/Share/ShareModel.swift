import Combine
import CoreData
import Foundation

/// What the sharing app handed over: its links, and the title and preview picture it had for them.
struct SharedItems {
    var urls: [URL]
    var title: String?
    var picture: Data? = nil
}

/// The state behind the Share Extension sheet (canvas: Share extension flow).
/// picking → saving → saved, or failed with a reason the person can act on.
@MainActor
final class ShareModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case picking
        case saving
        case saved
        case failed(Failure)
    }

    enum Failure: Equatable {
        case noLink
        case saveError

        var message: String {
            switch self {
            case .noLink: "There's no link in what you shared. Copy the link and use + in the app."
            case .saveError: "Your link wasn't saved. Try again in a moment."
            }
        }

        var title: String {
            switch self {
            case .noLink: "No link found"
            case .saveError: "Couldn't save"
            }
        }
    }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var urls: [URL] = []
    @Published var skipped = Set<URL>()
    @Published var choice: CategoryChoice = .unsorted
    @Published var isFavorite = false
    /// A title the sharing app provided, shown on the preview card until the app fetches the real one.
    @Published private(set) var sharedTitle: String?
    /// The link's picture: the one the sharing app sent, else fetched from the website as soon as
    /// the card opens. It's kept with the link, so the app has a picture straight away too.
    @Published private(set) var sharedPicture: Data?

    let context: NSManagedObjectContext
    private let loader: () async -> SharedItems
    private let pictureDirectory: URL?
    private let finish: () -> Void
    private let cancel: () -> Void
    private let closeDelay: Duration
    private let fetchPicture: (URL) async -> Data?
    private let pictureLimit: Duration
    private var pictureTask: Task<Void, Never>?
    /// The link just saved, so a picture that arrives during Saved still goes with it.
    private var savedLink: Content?

    init(
        context: NSManagedObjectContext,
        closeDelay: Duration = .milliseconds(1200),
        pictureDirectory: URL? = ThumbnailStore.directory,
        loader: @escaping () async -> SharedItems,
        fetchPicture: @escaping (URL) async -> Data? = ShareModel.pictureFromWebsite,
        pictureLimit: Duration = .seconds(4),
        finish: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) {
        self.context = context
        self.closeDelay = closeDelay
        self.pictureDirectory = pictureDirectory
        self.loader = loader
        self.fetchPicture = fetchPicture
        self.pictureLimit = pictureLimit
        self.finish = finish
        self.cancel = cancel
    }

    var chosen: [URL] { urls.filter { !skipped.contains($0) } }
    var isMultiple: Bool { urls.count > 1 }

    /// Reads what was shared and moves to the picker, or to "No link found".
    func start() async {
        phase = .loading
        let found = await loader()
        urls = found.urls
        sharedTitle = found.title
        sharedPicture = found.urls.count == 1 ? found.picture : nil
        skipped = []
        guard !urls.isEmpty else {
            phase = .failed(.noLink)
            return
        }
        choice = CategoryChoice(LastUsedCategory.load(in: context))
        phase = .picking
        startPictureFetch()
    }

    /// For tests: returns once the picture has arrived or been given up on.
    func waitForPicture() async { await pictureTask?.value }

    /// The same fetch the app uses (LinkPresentation, and YouTube's clean picture).
    static func pictureFromWebsite(_ url: URL) async -> Data? {
        try? await MetadataService.shared.fetchMetadata(for: url).imageData
    }

    /// Most apps share only the address, so the card fetches the picture itself while you pick.
    /// It gives up after `pictureLimit`, and saving never waits for it.
    private func startPictureFetch() {
        pictureTask?.cancel()
        guard urls.count == 1, let url = urls.first, sharedPicture == nil else { return }
        let fetch = fetchPicture
        let limit = pictureLimit
        pictureTask = Task { [weak self] in
            let picture: Data? = await withTaskGroup(of: Data?.self) { group in
                group.addTask { @MainActor in await fetch(url) }
                group.addTask {
                    try? await Task.sleep(for: limit)
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
            guard let self, !Task.isCancelled, let picture, sharedPicture == nil else { return }
            sharedPicture = picture
            if let savedLink { attachPicture(to: savedLink) }
        }
    }

    /// Puts the picture on the saved link, unless it already has its own.
    private func attachPicture(to link: Content) {
        guard let picture = sharedPicture, link.thumbIconUrl == nil else { return }
        let name = "thumb_\(link.id?.uuidString ?? UUID().uuidString)_\(Int(Date().timeIntervalSince1970))"
        link.thumbIconUrl = ThumbnailStore.save(picture, name: name, in: pictureDirectory)
        if context.hasChanges { try? context.save() }
    }

    func save() async {
        guard phase == .picking || phase == .failed(.saveError), !chosen.isEmpty else { return }
        phase = .saving
        // A short beat, so the spinner is seen and Saved reads as a result, not a flash.
        try? await Task.sleep(for: .milliseconds(450))
        do {
            let category = choice.category
            let saved = try LinkSaver(context: context).save(urls: chosen, category: category, favorite: isFavorite)
            if saved.count == 1, let link = saved.first {
                savedLink = link
                attachPicture(to: link)
            }
            LastUsedCategory.save(category)
            phase = .saved
            try? await Task.sleep(for: closeDelay)
            finish()
        } catch {
            context.rollback()
            phase = .failed(.saveError)
        }
    }

    func retry() async {
        if phase == .failed(.saveError) { await save() } else { await start() }
    }

    func close() { cancel() }
}
