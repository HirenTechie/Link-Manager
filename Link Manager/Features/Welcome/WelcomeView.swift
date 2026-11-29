import SwiftUI

/// Shown once, on first launch (canvas: Welcome). Three plain points and one button.
struct WelcomeView: View {
    var onContinue: () -> Void
    @State private var isShowingHelp = false

    private struct Point: Identifiable {
        let id = UUID()
        let symbol: String
        let title: String
        let detail: String
    }

    private let points = [
        Point(symbol: "square.and.arrow.up", title: "Save from any app",
              detail: "Tap Share, then Link Manager. Pick a category and you’re done."),
        Point(symbol: "folder", title: "Your own categories",
              detail: "Start with Social media, News, Recipes and more. Rename, reorder or remove any of them."),
        Point(symbol: "tray", title: "Nothing gets lost",
              detail: "Links without a category wait in Unsorted until you choose one."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 40) {
                    VStack(spacing: 24) {
                        Image(systemName: "link")
                            .font(.system(size: 46, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 88, height: 88)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .accessibilityHidden(true)
                        Text("Welcome to\nLink Manager")
                            .font(.largeTitle.weight(.bold))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 48)

                    VStack(alignment: .leading, spacing: 28) {
                        ForEach(points) { point in
                            HStack(alignment: .top, spacing: 18) {
                                Image(systemName: point.symbol)
                                    .font(.system(size: 28))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 40)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(point.title).font(.headline)
                                    Text(point.detail)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 14) {
                Button("How to save from other apps") { isShowingHelp = true }
                    .font(.subheadline)
                Button(action: onContinue) {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .padding(.top, 8)
        }
        .background(Color(.systemBackground))
        .sheet(isPresented: $isShowingHelp) { ShareHelpSheet() }
    }
}

/// How to find Link Manager in a share menu, and how to move it to the front.
struct ShareHelpSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ShareHelpList()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", role: .confirm) { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The steps themselves; also pushed from Settings › Save from other apps.
struct ShareHelpList: View {
    private let steps = [
        "Open a link in Safari, Instagram, YouTube, or any app with a Share button.",
        "Tap Share, then choose Link Manager in the row of apps.",
        "Pick a category and tap the check. That’s it.",
        "Don’t see Link Manager? Scroll the app row to the end, tap More, then turn it on.",
        "To keep it close: in the same list, press and hold Link Manager and drag it to the front.",
    ]

    var body: some View {
        List {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 14) {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color.accentColor, in: Circle())
                            .accessibilityHidden(true)
                        Text(step)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Step \(index + 1). \(step)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .navigationTitle("Save from Other Apps")
        .navigationBarTitleDisplayMode(.inline)
    }
}
