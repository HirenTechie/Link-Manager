import SwiftUI

/// Account (canvas: Account row). Signed in: who you are and Sign out. Signed out: one Sign in
/// button that opens the shared sign-in sheet.
struct AccountView: View {
    @Environment(AccountSession.self) private var account
    @State private var isShowingSignIn = false
    @State private var isConfirmingSignOut = false

    var body: some View {
        List {
            if let user = account.user {
                Section {
                    VStack(spacing: 6) {
                        Text(user.initial)
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 88, height: 88)
                            .background(Color.indigo, in: Circle())
                            .accessibilityHidden(true)
                        Text(user.displayName ?? "Your account")
                            .font(.title2.weight(.bold))
                            .padding(.top, 6)
                        Text(user.signedInText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                SyncSection()

                Section {
                    Button("Sign out", role: .destructive) { isConfirmingSignOut = true }
                        .frame(maxWidth: .infinity)
                } footer: {
                    Text("Your links stay on this iPhone when you sign out.")
                        .frame(maxWidth: .infinity)
                }
            } else {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "icloud.and.arrow.up")
                            .font(.system(size: 28))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 64, height: 64)
                            .background(Color.accentColor.opacity(0.12), in: Circle())
                            .accessibilityHidden(true)
                        Text("Sign in to sync your links")
                            .font(.title3.weight(.bold))
                        Text("Back up your links, see them on all your devices and share folders.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button { isShowingSignIn = true } label: {
                            Text("Sign in").font(.headline).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .padding(.top, 6)
                    }
                    .padding(.vertical, 12)
                } footer: {
                    Text("Without an account, your links are saved only on this iPhone.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(account.user == nil ? .large : .inline)
        .sheet(isPresented: $isShowingSignIn) {
            SignInSheet(entry: .account)
        }
        .alert("Sign out?", isPresented: $isConfirmingSignOut) {
            Button("Sign out", role: .destructive) { account.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your links stay on this iPhone.")
        }
    }
}

/// Sync automatically, and the status line under it (canvas: Account, Sync group).
private struct SyncSection: View {
    @Environment(SyncEngine.self) private var sync

    var body: some View {
        let status = sync.status
        Section {
            Toggle(isOn: Binding(get: { sync.autoSync }, set: { isOn in Task { await sync.setAutoSync(isOn) } })) {
                Label("Sync automatically", systemImage: "arrow.triangle.2.circlepath")
            }
        } header: {
            Text("Sync")
        } footer: {
            HStack(spacing: 6) {
                Circle().fill(color(for: status.tone)).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(status.text)
                if let action = status.action {
                    Button(label(for: action)) { Task { await sync.syncNow() } }
                        .font(.footnote.weight(.semibold))
                        .disabled(sync.isSyncing)
                }
                if sync.isSyncing { ProgressView().controlSize(.mini) }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func color(for tone: SyncStatus.Tone) -> Color {
        switch tone {
        case .good: .green
        case .waiting: .gray
        case .attention: .orange
        case .problem: .red
        }
    }

    private func label(for action: SyncStatus.Action) -> String {
        switch action {
        case .syncNow: "Sync now"
        case .tryAgain: "Try again"
        case .tryNow: "Try now"
        }
    }
}

/// The account button in the Categories toolbar: your initial when signed in, a person when not.
struct AccountToolbarLabel: View {
    @Environment(AccountSession.self) private var account

    var body: some View {
        if let user = account.user {
            Text(user.initial)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.indigo, in: Circle())
                .accessibilityLabel("Account, signed in")
        } else {
            Image(systemName: "person.crop.circle")
                .accessibilityLabel("Account, not signed in")
        }
    }
}
