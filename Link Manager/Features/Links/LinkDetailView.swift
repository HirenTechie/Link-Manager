import CoreData
import SwiftUI

/// One link in full (canvas: Link detail). The picture runs under the top bar and fades into the
/// page; tapping it opens the link. The system bottom toolbar holds Share, Open (the main action)
/// and Delete.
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
                hero

                VStack(alignment: .leading, spacing: 0) {
                    Text(link.displayTitle)
                        .font(.title.weight(.bold))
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
                .padding(.top, -28)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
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
            bottomToolbar
        }
        .sheet(isPresented: $isEditing) {
            EditLinkSheet(link: link, onDelete: deleteLink)
        }
        .sheet(isPresented: $isMoving) {
            MoveToCategorySheet(links: [link])
        }
        .alert("Delete this link?", isPresented: $confirmingDelete) {
            Button("Delete Link", role: .destructive, action: deleteLink)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .sensoryFeedback(.success, trigger: didCopy) { _, copied in copied }
    }

    /// The picture, edge to edge, fading to the page from just past its middle. The arrow badge
    /// sits outside the fade so it stays clear.
    private var hero: some View {
        Button {
            if let url = link.url { openURL(url) }
        } label: {
            ThumbnailView(stored: link.thumbIconUrl, width: nil, height: 340, cornerRadius: 0)
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .padding(.trailing, 16)
                        .padding(.bottom, 86)
                }
        }
        .buttonStyle(.plain)
        .disabled(link.url == nil)
        .accessibilityLabel("Open link")
        .accessibilityAddTraits(.isLink)
    }

    private var detailsCard: some View {
        VStack(spacing: 0) {
            Button { isMoving = true } label: {
                HStack(spacing: 10) {
                    Text("Category").foregroundStyle(.primary)
                    Spacer()
                    Circle().fill(link.category?.tint.color ?? .gray).frame(width: 8, height: 8)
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

    @ToolbarContentBuilder
    private var bottomToolbar: some ToolbarContent {
        if let url = link.url {
            ToolbarItem(placement: .bottomBar) {
                ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
            }
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button {
                if let url = link.url { openURL(url) }
            } label: {
                // Toolbars show a Label as its icon only; Open is the main action, so say it.
                HStack(spacing: 6) {
                    Image(systemName: "safari")
                    Text("Open")
                }
                .font(.headline)
                .padding(.horizontal, 14)
            }
            .accessibilityLabel("Open")
            .buttonStyle(.glassProminent)
            .disabled(link.url == nil)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button(role: .destructive) {
                confirmingDelete = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .tint(.red)
        }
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
