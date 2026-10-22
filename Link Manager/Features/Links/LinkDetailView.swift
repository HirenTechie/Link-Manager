import CoreData
import SwiftUI

/// One link in full (canvas: Link detail). Open is the main action; Share and Delete sit beside it.
struct LinkDetailView: View {
    @ObservedObject var link: Content

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var isEditing = false
    @State private var isMoving = false
    @State private var confirmingDelete = false
    @State private var didCopy = false

    var body: some View {
        Group {
            // A deleted link can still be on screen for a moment while the screen closes.
            if link.isDeleted || link.managedObjectContext == nil {
                Color.clear
            } else {
                content
            }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ThumbnailView(stored: link.thumbIconUrl, width: nil, height: 210, cornerRadius: 22)

                Text(link.displayTitle)
                    .font(.title.weight(.bold))
                    .padding(.top, 16)
                    .padding(.horizontal, 4)
                Text(metaLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                    .padding(.horizontal, 4)

                detailsCard
                    .padding(.top, 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBar()
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    try? LinkStore(context: context).toggleFavorite(link)
                } label: {
                    Image(systemName: link.isFavorite ? "heart.fill" : "heart")
                }
                .tint(link.isFavorite ? .pink : nil)
                .accessibilityLabel(link.isFavorite ? "Remove from Favorites" : "Add to Favorites")
                .sensoryFeedback(.impact(weight: .light), trigger: link.isFavorite)

                Button("Edit") { isEditing = true }
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $isEditing) {
            EditLinkSheet(link: link, onDelete: deleteLink)
        }
        .sheet(isPresented: $isMoving) {
            MoveToCategorySheet(links: [link])
        }
        .confirmationDialog("Delete this link?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Link", role: .destructive, action: deleteLink)
        } message: {
            Text("This can't be undone.")
        }
        .sensoryFeedback(.success, trigger: didCopy) { _, copied in copied }
    }

    private var detailsCard: some View {
        VStack(spacing: 0) {
            Button { isMoving = true } label: {
                HStack(spacing: 10) {
                    Text("Category").foregroundStyle(.primary)
                    Spacer()
                    Circle().fill(link.category?.categoryColor.color ?? .gray).frame(width: 8, height: 8)
                    Text(link.category?.displayName ?? "Unsorted").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !link.note.isEmpty {
                Divider().padding(.leading, 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Note").font(.footnote).foregroundStyle(.secondary)
                    Text(link.note)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }

            Divider().padding(.leading, 16)
            HStack(spacing: 10) {
                Text(link.savedLinkUrl ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Button(action: copyLink) {
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(didCopy ? "Copied" : "Copy link")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var bottomBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    if let url = link.url { openURL(url) }
                } label: {
                    Label("Open", systemImage: "arrow.up.right.square")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
                .disabled(link.url == nil)

                if let url = link.url {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.extraLarge)
                    .accessibilityLabel("Share")
                }

                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.extraLarge)
                .tint(.red)
                .accessibilityLabel("Delete link")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private var metaLine: String {
        let saved = LinkFormatting.savedAt(for: link.creationDate)
        return [link.displayDomain, saved].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func copyLink() {
        UIPasteboard.general.string = link.savedLinkUrl
        didCopy = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            didCopy = false
        }
    }

    private func deleteLink() {
        let doomed = link
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            try? LinkStore(context: context).delete([doomed])
        }
    }
}
