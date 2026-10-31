import SwiftUI

/// Canvas: Links from another account. Shown after a sign-in when this iPhone still holds links
/// another account left here; nothing syncs until the person chooses.
struct OtherAccountLinksSheet: View {
    var count: Int

    @Environment(SyncEngine.self) private var sync
    @State private var isWorking = false

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 30))
                .foregroundStyle(Color(red: 0.64, green: 0.28, blue: 0))
                .frame(width: 64, height: 64)
                .background(Color(red: 1, green: 0.945, blue: 0.878), in: Circle())
                .padding(.top, 30)
                .accessibilityHidden(true)

            Text("This iPhone has links from another account")
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .padding(.top, 16)
            Text("\(count == 1 ? "1 link was" : "\(count) links were") saved here while someone else was signed in. Choose what to do with them.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)

            Button { choose(addToAccount: true) } label: {
                Text("Add them to my account")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.glassProminent)
            .padding(.top, 22)

            Button(role: .destructive) { choose(addToAccount: false) } label: {
                Text("Remove from this iPhone")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.glass)
            .tint(.red)
            .padding(.top, 10)

            Text("Removing them doesn’t touch the other account. Links it already synced are still there.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
                .padding(.horizontal, 8)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .disabled(isWorking)
        .overlay { if isWorking { ProgressView() } }
        .presentationDetents([.height(470)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(.systemGroupedBackground))
        .interactiveDismissDisabled()
    }

    private func choose(addToAccount: Bool) {
        isWorking = true
        Task {
            await sync.resolveOtherAccountLinks(addToAccount: addToAccount)
            isWorking = false
        }
    }
}

extension View {
    /// Asks about another account's links wherever the person is when sync needs to know.
    func otherAccountLinksPrompt() -> some View { modifier(OtherAccountLinksPrompt()) }
}

private struct OtherAccountLinksPrompt: ViewModifier {
    @Environment(SyncEngine.self) private var sync

    func body(content: Self.Content) -> some View {
        content.sheet(isPresented: Binding(get: { sync.otherAccountLinkCount != nil }, set: { _ in })) {
            OtherAccountLinksSheet(count: sync.otherAccountLinkCount ?? 0)
        }
    }
}
