import Combine
import CoreData
import Foundation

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
    /// The category picked for this link (canvas: AI category suggestion). Last used stays selected
    /// until it arrives, and a tap before then always wins.
    @Published private(set) var suggestion: Category?
    @Published private(set) var suggestionStatus: SuggestionStatus = .lastUsed

    let context: NSManagedObjectContext
    private let loader: () async -> (urls: [URL], title: String?)
    private let finish: () -> Void
    private let cancel: () -> Void
    private let closeDelay: Duration
    private let suggester: CategorySuggesting
    private var suggestionTask: Task<Void, Never>?
    private var didPick = false

    init(
        context: NSManagedObjectContext,
        closeDelay: Duration = .milliseconds(1200),
        loader: @escaping () async -> (urls: [URL], title: String?),
        finish: @escaping () -> Void,
        cancel: @escaping () -> Void,
        suggester: CategorySuggesting? = nil
    ) {
        self.suggester = suggester ?? CategorySuggestionService()
        self.context = context
        self.closeDelay = closeDelay
        self.loader = loader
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
        skipped = []
        guard !urls.isEmpty else {
            phase = .failed(.noLink)
            return
        }
        choice = CategoryChoice(LastUsedCategory.load(in: context))
        phase = .picking
        startSuggestion()
    }

    /// A chip tap. It always wins over a suggestion that hasn't arrived yet.
    func pick(_ newChoice: CategoryChoice) {
        didPick = true
        choice = newChoice
        suggestionStatus = SuggestionStatus.afterPick(newChoice.category, suggestion: suggestion, current: suggestionStatus)
    }

    /// For tests: returns once the suggestion has arrived or been dropped.
    func waitForSuggestion() async { await suggestionTask?.value }

    private func startSuggestion() {
        suggestionTask?.cancel()
        suggestion = nil
        didPick = false
        guard CategorySuggester.shouldSuggest(enabled: suggester.isEnabled, linkCount: urls.count), let url = urls.first else {
            suggestionStatus = .lastUsed
            return
        }
        suggestionStatus = .suggesting
        let title = sharedTitle
        suggestionTask = Task { [weak self] in
            guard let self else { return }
            let found = await suggester.suggest(for: url, title: title, in: context)
            guard !Task.isCancelled, phase == .picking else { return }
            suggestion = found
            if let found {
                if didPick {
                    suggestionStatus = choice.category == found ? .suggested : .changed
                } else {
                    choice = .category(found)
                    suggestionStatus = .suggested
                }
            } else {
                suggestionStatus = didPick ? .changed : .lastUsed
            }
        }
    }

    func save() async {
        guard phase == .picking || phase == .failed(.saveError), !chosen.isEmpty else { return }
        phase = .saving
        // A short beat, so the spinner is seen and Saved reads as a result, not a flash.
        try? await Task.sleep(for: .milliseconds(450))
        do {
            let category = choice.category
            try LinkSaver(context: context).save(urls: chosen, category: category, favorite: isFavorite)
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
