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
    @State private var confirmingDelete = false
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 8) {
                        ThumbnailView(stored: link.thumbIconUrl, width: 96, height: 96, cornerRadius: 20)
                        Button(isRefreshing ? "Refreshing…" : "Refresh preview", action: refreshPreview)
                            .disabled(isRefreshing)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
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

    private func refreshPreview() {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme != nil else {
            urlError = true
            return
        }
        isRefreshing = true
        Task {
            await viewModel.updateMetadata(for: link, url: url)
            title = link.title ?? title
            isRefreshing = false
        }
    }
}
