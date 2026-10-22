import SwiftUI

/// One saved link in a list (canvas: Home). Thumbnail, title, "Category · site" and the time.
struct LinkRow: View {
    @ObservedObject var link: Content
    /// False inside a category, where every row would repeat the same name.
    var showsCategory = true

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(stored: link.thumbIconUrl)

            VStack(alignment: .leading, spacing: 2) {
                Text(link.displayTitle)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                subtitle
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                Text(LinkFormatting.listTime(for: link.creationDate))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if link.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.caption2)
                        .foregroundStyle(.pink)
                }
            }
            .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private var subtitle: some View {
        if !showsCategory {
            Text(link.displayDomain)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else if let category = link.category {
            HStack(spacing: 5) {
                Circle().fill(category.categoryColor.color).frame(width: 8, height: 8)
                Text(subtitleText(category.displayName))
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
            .lineLimit(1)
        } else {
            HStack(spacing: 5) {
                Circle().fill(Color.gray).frame(width: 8, height: 8)
                Text("Unsorted · Choose a category")
                    .foregroundStyle(Color.unsortedText)
            }
            .font(.footnote)
            .lineLimit(1)
        }
    }

    private func subtitleText(_ category: String) -> String {
        link.displayDomain.isEmpty ? category : "\(category) · \(link.displayDomain)"
    }

    private var accessibilityText: String {
        var parts = [link.displayTitle, link.category?.displayName ?? "Unsorted", link.displayDomain]
        parts.append(LinkFormatting.savedAt(for: link.creationDate))
        if link.isFavorite { parts.append("Favorite") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The picture-and-title card shown while a row is long-pressed (canvas: Long-press menu).
struct LinkPreviewCard: View {
    @ObservedObject var link: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ThumbnailView(stored: link.thumbIconUrl, width: 260, height: 150, cornerRadius: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(link.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(link.category.map { "\(link.displayDomain) · \($0.displayName)" } ?? link.displayDomain)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 260, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
    }
}
