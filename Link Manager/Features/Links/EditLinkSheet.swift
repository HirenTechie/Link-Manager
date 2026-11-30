import CoreData
import SwiftUI

/// Edit link (canvas: Edit link). Changes apply only when the check is tapped.
struct EditLinkSheet: View {
    @ObservedObject var link: Content
    var onDelete: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: LinkViewModel

    @State private var title = ""
    @State private var urlString = ""
    @State private var note = ""
    @State private var choice: CategoryChoice?
    @State private var isFavorite = false
    @State private var didLoad = false
    @State private var urlError = false
    @State private var isRefreshing = false
    @State private var refreshCount = 0
    @State private var confirmingDelete = false
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    preview
                        .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section("Details") {
                    field("Title") {
                        TextField("Title", text: $title)
                    }
                    field("Link") {
                        TextField("https://", text: $urlString)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: urlString) { urlError = false }
                    }
                    if urlError {
                        Text("Enter a valid link, like https://example.com.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    field("Note") {
                        TextField("Add a note", text: $note, axis: .vertical)
                    }
                }

                Section {
                    NavigationLink {
                        CategoryChoiceList(selection: $choice)
                            .navigationTitle("Category")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Category") {
                            HStack(spacing: 6) {
                                Circle().fill(choiceColor).frame(width: 8, height: 8)
                                Text(choiceName)
                            }
                        }
                    }
                    Toggle("Favorite", isOn: $isFavorite)
                }

                Section {
                    Button("Delete link", role: .destructive) { confirmingDelete = true }
                        .frame(maxWidth: .infinity)
                }
            }
            .scrollIndicators(.hidden)
            .navigationTitle("Edit link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm, action: save)
                }
            }
            .alert("Delete this link?", isPresented: $confirmingDelete) {
                Button("Delete Link", role: .destructive) {
                    dismiss()
                    onDelete()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone.")
            }
            .alert("Couldn't save the changes", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again in a moment.")
            }
        }
        .presentationDetents([.large])
        .onAppear(perform: load)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(.secondary)
            content()
        }
        .padding(.vertical, 2)
    }

    private var choiceName: String { choice?.category?.displayName ?? "Unsorted" }
    private var choiceColor: Color { choice?.category?.tint.color ?? .gray }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        title = link.title ?? ""
        urlString = link.savedLinkUrl ?? ""
        note = link.note
        choice = CategoryChoice(link.category)
        isFavorite = link.isFavorite
    }

    private func save() {
        let store = LinkStore(context: context)
        do {
            guard try store.update(link, title: title, urlString: urlString, note: note) else {
                urlError = true
                return
            }
            try store.move([link], to: choice?.category)
            try store.setFavorite([link], to: isFavorite)
        } catch {
            context.rollback()
            saveFailed = true
            return
        }
        dismiss()
    }

    /// The picture wide, as sites make them, with Refresh as a glass button on it. While it
    /// refreshes the picture softens and settles back; the new one then fades in.
    private var preview: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                GeometryReader { box in
                    ThumbnailView(stored: link.thumbIconUrl, width: nil, height: box.size.height, cornerRadius: 24)
                        .id(link.thumbIconUrl)
                        .transition(.opacity.combined(with: .scale(scale: 1.04)))
                }
                .blur(radius: isRefreshing ? 14 : 0)
                .scaleEffect(isRefreshing ? 0.97 : 1)
                .opacity(isRefreshing ? 0.75 : 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
            .overlay(alignment: .bottomTrailing) {
                Button(action: refreshPreview) {
                    Image(systemName: "arrow.clockwise")
                        .font(.body.weight(.semibold))
                        .symbolEffect(.rotate, isActive: isRefreshing)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .disabled(isRefreshing)
                .accessibilityLabel(isRefreshing ? "Refreshing preview" : "Refresh preview")
                .padding(12)
                .sensoryFeedback(.success, trigger: refreshCount)
            }
            .animation(.smooth(duration: 0.45), value: isRefreshing)
            .animation(.smooth(duration: 0.45), value: link.thumbIconUrl)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Preview")
    }

    private func refreshPreview() {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme != nil else {
            urlError = true
            return
        }
        isRefreshing = true
        Task {
            // At least a moment, so the spinner reads as work done rather than a flicker.
            async let pause: Void = { try? await Task.sleep(for: .milliseconds(600)) }()
            await viewModel.updateMetadata(for: link, url: url)
            await pause
            title = link.title ?? title
            isRefreshing = false
            refreshCount += 1
        }
    }
}
