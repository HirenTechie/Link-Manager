import CoreData
import SwiftUI

/// One link in full (canvas: Link detail). The picture stays put at the top, behind the bar, and
/// the details scroll up over it as a card; tapping the picture opens the link. The system bottom
/// toolbar holds Share, Open (the main action) and Delete.
struct LinkDetailView: View {
    @ObservedObject var link: Content

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var isEditing = false
    @State private var isMoving = false
    @State private var confirmingDelete = false
    @State private var didCopy = false
    @State private var showsFullTitle = false
    /// How far the details have scrolled; below zero is a pull down, which stretches the picture.
    @State private var scrollOffset: CGFloat = 0

    private let pictureHeight: CGFloat = 400
    /// How much of the picture the card covers before you scroll.
    private let cardOverlap: CGFloat = 36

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
        ZStack(alignment: .top) {
            LinkHeroPicture(stored: link.thumbIconUrl, isVideo: link.url.flatMap(YouTubeVideo.id(from:)) != nil,
                            tint: link.category?.tint.color ?? .gray,
                            height: pictureHeight + max(0, -scrollOffset),
                            visibleHeight: max(0, pictureHeight - cardOverlap - scrollOffset),
                            pictureShift: scrollOffset > 0 ? scrollOffset * 0.3 : 0)
                // Pulling down stretches it; scrolling up moves it a little slower than the card.
                .offset(y: scrollOffset > 0 ? -scrollOffset * 0.3 : 0)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(spacing: 0) {
                    // The picture shows through here, and a tap on it opens the link.
                    Color.clear
                        .frame(height: pictureHeight - cardOverlap)
                        .contentShape(Rectangle())
                        .onTapGesture { if let url = link.url { openURL(url) } }
                        .accessibilityElement()
                        .accessibilityLabel(link.url.flatMap(YouTubeVideo.id(from:)) != nil ? "Play video" : "Open link")
                        .accessibilityAddTraits(.isLink)

                    card
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                scrollOffset = offset
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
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

    /// Title, site and details on a sheet of the page colour that slides over the picture.
    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Three lines at most, so a long title never pushes the details away; tap for all of it.
            Text(link.displayTitle)
                .font(.title2.weight(.bold))
                .lineLimit(showsFullTitle ? nil : 3)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.smooth(duration: 0.35)) { showsFullTitle.toggle() } }
                .accessibilityAddTraits(.isHeader)
            Text(metaLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
                .padding(.horizontal, 4)

            detailsCard
                .padding(.top, 24)
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, minHeight: 640, alignment: .topLeading)
        .background(
            Color(.systemGroupedBackground),
            in: UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
        )
        .shadow(color: .black.opacity(0.18), radius: 16, y: -4)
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

/// The picture behind Link detail: it fills the top edge to edge, under the bar, and stays put
/// while the card scrolls over it. A video gets a small play button of our own (YouTube's printed
/// one is gone), centred in the part the card doesn't cover.
private struct LinkHeroPicture: View {
    let stored: String?
    let isVideo: Bool
    let tint: Color
    let height: CGFloat
    /// How much of the picture shows above the card right now; it shrinks as the card scrolls up.
    let visibleHeight: CGFloat
    /// How far the picture itself has moved up (it moves slower than the card).
    let pictureShift: CGFloat

    /// The play button stays centred in the part you can still see, and fades and shrinks a
    /// little as the card covers it.
    private var playProgress: CGFloat { min(1, max(0, (visibleHeight - 140) / 120)) }

    var body: some View {
        ZStack {
            if stored == nil {
                LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                Image(systemName: "link")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                ThumbnailView(stored: stored, width: nil, height: height, cornerRadius: 0)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
        .overlay(alignment: .top) {
            if isVideo && stored != nil {
                Image(systemName: "play.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .glassEffect(.regular.tint(.black.opacity(0.25)), in: .circle)
                    .scaleEffect(0.8 + 0.2 * playProgress)
                    .opacity(playProgress)
                    .offset(y: visibleHeight / 2 - 26 + pictureShift)
            }
        }
        .accessibilityHidden(true)
    }
}
