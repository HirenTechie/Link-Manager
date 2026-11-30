import CoreData
import SwiftUI
import UIKit

/// The sheet people see after tapping Link Manager in a share menu. One sheet that morphs:
/// pick a category → Saving → Saved (or Couldn't save). Sizes never change between states.
struct ShareRootView: View {
    @ObservedObject var model: ShareModel
    @State private var shakes: CGFloat = 0

    /// Saving, Saved and the failures take the whole card, with no header (canvas: Saved,
    /// Couldn't save); picking keeps the header with Cancel and Save.
    private var isStatus: Bool {
        switch model.phase {
        case .saving, .saved, .failed: true
        case .loading, .picking: false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if isStatus {
                statusCard
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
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
                .transition(.opacity)
                footerActions
            }
        }
        .animation(.smooth(duration: 0.35), value: isStatus)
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
        case .saving, .saved, .failed:
            EmptyView()
        }
    }

    private var singleLink: some View {
        VStack(spacing: 12) {
            if let url = model.urls.first {
                HStack(spacing: 12) {
                    picture(size: 56)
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

            sectionTitle("Category", trailing: "Last used is selected")
            ShareCategoryChips(selection: $model.choice)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Toggle("Add to Favorites", isOn: $model.isFavorite)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Text("Tap Save without choosing and the link goes to Unsorted. New categories are made in the app.")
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

    /// The link as one small row: the shared picture, title and site.
    @ViewBuilder
    private func picture(size: CGFloat) -> some View {
        if let data = model.sharedPicture, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                .transition(.opacity)
        } else {
            Image(systemName: "link")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .background(Color(.systemGray5), in: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        }
    }

    private var linkRow: some View {
        HStack(spacing: 12) {
            picture(size: 44)
            VStack(alignment: .leading, spacing: 2) {
                if let url = model.urls.first {
                    Text(model.isMultiple ? "\(model.chosen.count) links" : (model.sharedTitle ?? MetadataService.displayDomain(for: url) ?? url.absoluteString))
                        .font(.headline)
                        .lineLimit(1)
                    Text(MetadataService.displayDomain(for: url) ?? "")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// Saving, Saved and the failures fill the card: the status in the middle, the link and the
    /// way out at the bottom. The circle grows and turns green, the check draws in and a soft ring
    /// spreads once; a failure turns it red and shakes.
    private var statusCard: some View {
        let saved = model.phase == .saved
        let failure: ShareModel.Failure? = if case .failed(let reason) = model.phase { reason } else { nil }
        return VStack(spacing: 0) {
            Spacer(minLength: 24)
            ZStack {
                Circle()
                    .stroke(Color.green.opacity(model.phase == .saving ? 0.35 : 0), lineWidth: 2)
                    .frame(width: 76, height: 76)
                    .scaleEffect(saved ? 1.7 : 1)
                    .animation(saved ? .easeOut(duration: 0.7) : nil, value: saved)
                Circle()
                    .fill(failure != nil ? Color.red.opacity(0.15) : (saved ? Color.green : Color(.systemGray5)))
                    .frame(width: 76, height: 76)
                    .scaleEffect(saved || failure != nil ? 1 : 0.88)
                if let failure {
                    Image(systemName: "exclamationmark")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.red)
                        .transition(.scale.combined(with: .opacity))
                } else if saved {
                    Image(systemName: "checkmark")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.symbolEffect(.drawOn))
                } else {
                    ProgressView()
                        .controlSize(.large)
                        .transition(.opacity)
                }
            }
            .modifier(Shake(amount: shakes))
            .animation(.spring(response: 0.42, dampingFraction: 0.62), value: model.phase)

            Text(failure?.title ?? (saved ? "Saved to" : "Saving…"))
                .font(.title3.weight(.bold))
                .padding(.top, 16)
                .contentTransition(.opacity)
            Group {
                if let failure {
                    Text(failure.message)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 6) {
                        Circle().fill(model.choice.category?.tint.color ?? .gray).frame(width: 8, height: 8)
                        Text(model.choice.category?.displayName ?? "Unsorted")
                    }
                    .opacity(saved ? 1 : 0)
                }
            }
            .font(.subheadline)
            .padding(.top, 6)
            .padding(.horizontal, 24)
            Spacer(minLength: 24)

            if failure != .noLink, !model.urls.isEmpty {
                linkRow
            }
            statusFooter(failure)
                .padding(.top, 12)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth(duration: 0.3), value: model.phase)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func statusFooter(_ failure: ShareModel.Failure?) -> some View {
        switch failure {
        case .noLink:
            Button(action: model.close) {
                Text("OK").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
        case .saveError:
            HStack(spacing: 10) {
                Button(action: model.close) {
                    Text("Close").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                Button {
                    Task { await model.retry() }
                } label: {
                    Text("Try Again").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }
            .controlSize(.extraLarge)
        case nil:
            Text("Closes by itself in a moment.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(minHeight: 50)
                .opacity(model.phase == .saved ? 1 : 0)
        }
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
        default:
            EmptyView()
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

/// The share sheet as a floating card over the app you shared from (canvas: Share extension flow,
/// "Save to Link Manager"): 8 points in from the screen edges, with iOS dimming the app behind it.
/// A tap above the card closes it. The height stays the same through Save, Saved and Couldn't save.
struct ShareSheetCard<Content: View>: View {
    var onDismiss: () -> Void
    @ViewBuilder var content: Content

    static var height: CGFloat { 480 }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Almost clear but still hit-testable, so a tap here closes the card instead of
            // reaching the app behind it.
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)
                .accessibilityLabel("Close")
                .accessibilityAddTraits(.isButton)

            content
                .frame(height: Self.height)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 24, y: 8)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        }
        .ignoresSafeArea(edges: .bottom)
    }
}
