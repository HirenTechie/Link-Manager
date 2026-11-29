import CoreData
import SwiftUI

/// New link (canvas: New link sheet). Paste or type a link, pick a category in one tap, save.
/// Text with several links lets you choose which ones to keep.
struct NewLinkSheet: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: LinkViewModel

    @State private var text = ""
    @State private var choice: CategoryChoice?
    @State private var note = ""
    @State private var isFavorite = false
    @State private var skipped = Set<URL>()
    @State private var preview: Preview = .none
    @State private var saveFailed = false
    @State private var didLoad = false
    @FocusState private var linkFocused: Bool
    /// Canvas: AI category suggestion. A tap on a chip always wins over a later suggestion.
    @State private var suggestion: Category?
    @State private var suggestionStatus: SuggestionStatus = .lastUsed
    @State private var didPick = false
    @State private var suggester = CategorySuggestionService()

    /// What the single-link preview card shows.
    private enum Preview {
        case none
        case loading
        case ready(title: String?, imageData: Data?, resolved: URL)
        case failed
    }

    private var urls: [URL] { URLExtractor.urls(in: text) }
    private var chosen: [URL] { urls.filter { !skipped.contains($0) } }
    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                linkSection
                if urls.count == 1 { previewSection }
                if urls.count > 1 { foundSection }

                Section {
                    CategoryChipPicker(selection: pickBinding, suggested: suggestion)
                        .padding(.vertical, 4)
                        .animation(.smooth(duration: 0.35), value: choice)
                } header: {
                    HStack {
                        Text("Category")
                        Spacer()
                        if urls.count == 1 { SuggestionStatusLabel(status: suggestionStatus) }
                    }
                    .animation(.smooth(duration: 0.35), value: suggestionStatus)
                }

                Section {
                    TextField("Add a note", text: $note, axis: .vertical)
                    Toggle("Add to Favorites", isOn: $isFavorite)
                } header: {
                    Text("Details")
                } footer: {
                    Text("Paste several links at once and you'll choose which ones to save.")
                }
            }
            .scrollIndicators(.hidden)
            .navigationTitle("New link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(chosen.count > 1 ? "Save \(chosen.count)" : "Save", role: .confirm, action: save)
                        .disabled(chosen.isEmpty)
                }
            }
            .alert("Couldn't save the link", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again in a moment.")
            }
            .task(id: urls.first) { await loadPreview() }
            .onChange(of: text) { skipped = [] }
        }
        .presentationDetents([.large])
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            choice = CategoryChoice(LastUsedCategory.load(in: context))
            linkFocused = true
        }
    }

    // MARK: - Sections

    private var linkSection: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "link")
                    .foregroundStyle(.secondary)
                    .padding(.top, 3)
                TextField("Paste a link", text: $text, axis: .vertical)
                    .lineLimit(1...4)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($linkFocused)
                PasteButton(payloadType: String.self) { strings in
                    if let pasted = strings.first { text = pasted }
                }
                .labelStyle(.titleOnly)
                .buttonBorderShape(.capsule)
            }
            if hasText && urls.isEmpty {
                Text("No link found. Paste a web link, like https://example.com.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var previewSection: some View {
        Section {
            HStack(spacing: 12) {
                previewImage
                VStack(alignment: .leading, spacing: 2) {
                    Text(previewTitle)
                        .font(.headline)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        if case .loading = preview { ProgressView().controlSize(.small) }
                        Text(previewSubtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var previewImage: some View {
        if case .ready(_, let data?, _) = preview, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            ThumbnailView(stored: nil, width: 64, height: 64, cornerRadius: 12)
        }
    }

    private var previewTitle: String {
        if case .ready(let title?, _, _) = preview, !title.isEmpty { return title }
        return urls.first.flatMap(MetadataService.displayDomain(for:)) ?? ""
    }

    private var previewSubtitle: String {
        let domain = urls.first.flatMap(MetadataService.displayDomain(for:)) ?? ""
        switch preview {
        case .none, .loading: return "\(domain) · Fetching preview"
        case .ready: return "\(domain) · Preview ready"
        case .failed: return "\(domain) · No preview, it will still save"
        }
    }

    private var foundSection: some View {
        Section {
            ForEach(urls, id: \.self) { url in
                let isOn = !skipped.contains(url)
                Button {
                    if isOn { skipped.insert(url) } else { skipped.remove(url) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(MetadataService.displayDomain(for: url) ?? url.absoluteString)
                                .foregroundStyle(.primary)
                            Text(url.absoluteString)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        } header: {
            Text("\(urls.count) links found")
        }
    }

    // MARK: - Actions

    private func loadPreview() async {
        guard urls.count == 1, let url = urls.first else {
            preview = .none
            suggestion = nil
            if !didPick { suggestionStatus = .lastUsed }
            return
        }
        preview = .loading
        // Wait for typing to pause; a new link cancels this task.
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        do {
            let metadata = try await MetadataService.shared.fetchMetadata(for: url)
            guard !Task.isCancelled else { return }
            preview = .ready(title: metadata.title, imageData: metadata.imageData, resolved: metadata.url)
            await suggestCategory(for: url, title: metadata.title)
        } catch {
            guard !Task.isCancelled else { return }
            preview = .failed
            await suggestCategory(for: url, title: nil)
        }
    }

    /// Chip taps go through here so a suggestion arriving later never moves your choice.
    private var pickBinding: Binding<CategoryChoice?> {
        Binding {
            choice
        } set: { newChoice in
            didPick = true
            choice = newChoice
            suggestionStatus = SuggestionStatus.afterPick(newChoice?.category, suggestion: suggestion, current: suggestionStatus)
        }
    }

    /// Runs once the preview has the title, for one link at a time.
    private func suggestCategory(for url: URL, title: String?) async {
        suggestion = nil
        guard CategorySuggester.shouldSuggest(enabled: suggester.isEnabled, linkCount: urls.count) else {
            suggestionStatus = didPick ? .changed : .lastUsed
            return
        }
        suggestionStatus = .suggesting
        let found = await suggester.suggest(for: url, title: title, in: context)
        guard !Task.isCancelled, urls.first == url else { return }
        suggestion = found
        if let found, !didPick {
            choice = .category(found)
            suggestionStatus = .suggested
        } else if let found {
            suggestionStatus = choice?.category == found ? .suggested : .changed
        } else {
            suggestionStatus = didPick ? .changed : .lastUsed
        }
    }

    private func save() {
        guard !chosen.isEmpty else { return }
        let category = choice?.category
        do {
            let saved = try LinkSaver(context: context).save(urls: chosen, category: category, note: note, favorite: isFavorite)
            LastUsedCategory.save(category)
            if saved.count == 1, let link = saved.first, case .ready(let title, let data, let resolved) = preview {
                // The preview already fetched everything; don't fetch it again. A link saved
                // before keeps the title it has (you may have renamed it).
                if link.title == nil { link.title = title }
                link.domainName = MetadataService.displayDomain(for: resolved) ?? link.domainName
                if let data {
                    let stamp = Int(Date().timeIntervalSince1970)
                    link.thumbIconUrl = ThumbnailStore.save(data, name: "thumb_\(link.id?.uuidString ?? UUID().uuidString)_\(stamp)")
                }
                try context.save()
            } else {
                // Titles and pictures arrive after the sheet closes.
                let model = viewModel
                Task { await model.processPendingLinks() }
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }
}
