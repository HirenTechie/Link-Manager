import CoreData
import SwiftUI

/// The sheet people see after tapping Link Manager in a share menu. One sheet that morphs:
/// pick a category → Saving → Saved (or Couldn't save). Sizes never change between states.
struct ShareRootView: View {
    @ObservedObject var model: ShareModel
    @State private var shakes: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 16) {
                    content
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            footerActions
        }
        .background(Color(.systemGroupedBackground))
        .task { await model.start() }
        .sensoryFeedback(.success, trigger: model.phase) { _, new in new == .saved }
        .sensoryFeedback(.error, trigger: model.phase) { _, new in
            if case .failed = new { true } else { false }
        }
        .onChange(of: model.phase) { _, phase in
            if case .failed = phase { withAnimation(.linear(duration: 0.45)) { shakes += 1 } }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Group {
                if canCancel {
                    Button(action: model.close) {
                        Image(systemName: "xmark")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Cancel")
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            Spacer()
            Text(title)
                .font(.headline)
            Spacer()
            trailingButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var trailingButton: some View {
        switch model.phase {
        case .picking where !model.isMultiple:
            Button {
                Task { await model.save() }
            } label: {
                Image(systemName: "checkmark").frame(width: 24, height: 24)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Save")
        case .saving:
            ProgressView()
                .frame(width: 44, height: 44)
        case .saved:
            Image(systemName: "checkmark.circle.fill")
                .font(.title)
                .foregroundStyle(.green)
                .frame(width: 44, height: 44)
        default:
            Color.clear.frame(width: 44, height: 44)
        }
    }

    private var canCancel: Bool {
        switch model.phase {
        case .saving, .saved: false
        default: true
        }
    }

    private var title: String {
        switch model.phase {
        case .loading: ""
        case .picking: model.isMultiple ? "\(model.urls.count) links found" : "Save link"
        case .saving: "Saving"
        case .saved: "Saved"
        case .failed(let failure): failure.title
        }
    }

    // MARK: - Body

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
        case .picking:
            if model.isMultiple { multipleLinks } else { singleLink }
        case .saving, .saved:
            statusBlock
        case .failed(let failure):
            failureBlock(failure)
        }
    }

    private var singleLink: some View {
        VStack(spacing: 12) {
            if let url = model.urls.first {
                HStack(spacing: 12) {
                    Image(systemName: "link")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 56, height: 56)
                        .background(Color(.systemGray5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.sharedTitle ?? MetadataService.displayDomain(for: url) ?? url.absoluteString)
                            .font(.headline)
                            .lineLimit(2)
                        Text(MetadataService.displayDomain(for: url) ?? "")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }

            HStack {
                Text("Category").foregroundStyle(.secondary)
                Spacer()
                SuggestionStatusLabel(status: model.suggestionStatus)
            }
            .font(.footnote)
            .padding(.horizontal, 8)
            .animation(.smooth(duration: 0.35), value: model.suggestionStatus)
            ShareCategoryChips(selection: Binding(get: { model.choice }, set: { model.pick($0) }),
                               suggested: model.suggestion)
                .animation(.smooth(duration: 0.35), value: model.choice)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Toggle("Add to Favorites", isOn: $model.isFavorite)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Text(singleLinkFootnote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
        }
    }

    private var multipleLinks: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                ForEach(model.urls, id: \.self) { url in
                    let isOn = !model.skipped.contains(url)
                    Button {
                        if isOn { model.skipped.insert(url) } else { model.skipped.remove(url) }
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
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    if url != model.urls.last { Divider().padding(.leading, 56) }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            sectionTitle("Save to", trailing: nil)
            ShareCategoryChips(selection: $model.choice)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private var statusBlock: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(model.phase == .saved ? Color.green : Color(.systemGray5))
                    .frame(width: 68, height: 68)
                    .scaleEffect(model.phase == .saved ? 1 : 0.85)
                if model.phase == .saved {
                    Image(systemName: "checkmark")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    ProgressView()
                }
            }
            Text(model.phase == .saved ? "Saved to" : "Saving…")
                .font(.headline)
            HStack(spacing: 6) {
                Circle().fill(model.choice.category?.tint.color ?? .gray).frame(width: 8, height: 8)
                Text(model.choice.category?.displayName ?? "Unsorted")
            }
            .font(.subheadline)
            .opacity(model.phase == .saved ? 1 : 0)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(.spring(response: 0.45, dampingFraction: 0.6), value: model.phase)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.phase == .saved ? "Saved to \(model.choice.category?.displayName ?? "Unsorted")" : "Saving")
    }

    private func failureBlock(_ failure: ShareModel.Failure) -> some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(Color.red).frame(width: 68, height: 68)
                Image(systemName: "exclamationmark")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
            }
            .modifier(Shake(amount: shakes))
            Text(failure.title).font(.headline)
            Text(failure.message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Footer

    @ViewBuilder
    private var footerActions: some View {
        switch model.phase {
        case .picking where model.isMultiple:
            Button {
                Task { await model.save() }
            } label: {
                Text(model.chosen.count == 1 ? "Save 1 link" : "Save \(model.chosen.count) links")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .disabled(model.chosen.isEmpty)
            .padding(16)
        case .failed:
            HStack(spacing: 10) {
                Button(action: model.close) {
                    Text("Close").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                Button {
                    Task { await model.retry() }
                } label: {
                    Text("Try again").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }
            .controlSize(.extraLarge)
            .padding(16)
        default:
            EmptyView()
        }
    }

    private var singleLinkFootnote: String {
        switch model.suggestionStatus {
        case .suggesting: "Tap Save any time. The link goes to the selected category."
        case .suggested: "Suggested on this iPhone. Tap another category to change it."
        case .changed: "Saved where you choose. Link Manager learns from what you pick."
        case .lastUsed: "Tap Save without choosing and the link goes to Unsorted. New categories are made in the app."
        }
    }

    private func sectionTitle(_ text: String, trailing: String?) -> some View {
        HStack {
            Text(text)
            Spacer()
            if let trailing { Text(trailing) }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
    }
}

/// A short side-to-side shake for the failure circle; animate `amount` by 1 per shake.
private struct Shake: GeometryEffect {
    var amount: CGFloat

    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(amount * .pi * 4), y: 0))
    }
}
