import OSLog
import SwiftUI

/// Settings › your name (canvas: 3 · Account). Who you're signed in as, and Sign out.
///
/// Sign out asks first (canvas: 4a and 4): changes that haven't synced get a warning, then you
/// choose whether this iPhone keeps your links. Removing them only clears this iPhone; they
/// stay in your account.
struct AccountView: View {
    @Environment(AccountSession.self) private var account
    @Environment(SyncEngine.self) private var sync
    @State private var signOutStep: SignOutDecision.Step?
    @State private var isSyncingBeforeSignOut = false

    private let log = Logger(subsystem: "com.hiren.LinkManager", category: "SignIn")

    var body: some View {
        List {
            if let user = account.user {
                Section {
                    VStack(spacing: 4) {
                        AccountAvatar(user: user, size: 88)
                        Text(user.displayName ?? "Your account")
                            .font(.title2.weight(.bold))
                            .padding(.top, 8)
                        Text(user.signedInText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    LabeledContent("Name", value: user.displayName ?? "Not set")
                    LabeledContent("Signed in with", value: user.method == .apple ? "Apple" : "Google")
                } footer: {
                    Text("People in your shared folders see only this name, never your email.")
                }

                Section {
                    Button(role: .destructive, action: beginSignOut) {
                        HStack {
                            Spacer()
                            if isSyncingBeforeSignOut { ProgressView() } else { Text("Sign out") }
                            Spacer()
                        }
                    }
                    .disabled(isSyncingBeforeSignOut)
                } footer: {
                    Text("Your links are saved in your account. When you sign out, you choose whether this iPhone keeps a copy.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .alert(alertTitle, isPresented: isAsking, presenting: signOutStep) { step in
            ForEach(SignOutDecision.choices(for: step), id: \.self) { choice in
                Button(label(for: choice), role: isDestructive(choice) ? .destructive : nil) { choose(choice) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { step in
            Text(message(for: step))
        }
    }

    // MARK: - Signing out

    private var isAsking: Binding<Bool> {
        Binding(get: { signOutStep != nil }, set: { if !$0 { signOutStep = nil } })
    }

    private func beginSignOut() {
        signOutStep = SignOutDecision.firstStep(pendingChanges: sync.pendingChanges, isOnline: sync.connection != .offline)
    }

    private func choose(_ choice: SignOutDecision.Choice) {
        guard SignOutDecision.next(after: choice) == nil else {
            // Sync first, then ask again: either everything is in, or the warning comes back.
            Task {
                isSyncingBeforeSignOut = true
                await sync.syncNow()
                isSyncingBeforeSignOut = false
                beginSignOut()
            }
            return
        }
        do {
            try sync.signOut(keepingLinks: SignOutDecision.keepsLinksOnThisPhone(choice))
        } catch {
            log.error("Couldn't remove links on sign-out: \(error.localizedDescription, privacy: .public)")
        }
        account.signOut()
    }

    private var alertTitle: String {
        switch signOutStep {
        case .warnUnsynced(let count, _): count == 1 ? "1 change hasn’t synced" : "\(count) changes haven’t synced"
        default: "Sign out?"
        }
    }

    private func message(for step: SignOutDecision.Step) -> String {
        switch step {
        case .chooseWhatStays:
            "Your links are safe in your account. What should stay on this iPhone?"
        case .warnUnsynced(let count, let canSync):
            canSync
                ? "Sync first so \(count == 1 ? "it’s" : "they’re") saved in your account. If you sign out now, all your links stay on this iPhone so nothing is lost."
                : "You’re offline, so \(count == 1 ? "it" : "they") can’t sync now. If you sign out, all your links stay on this iPhone so nothing is lost."
        }
    }

    private func label(for choice: SignOutDecision.Choice) -> String {
        switch choice {
        case .syncThenSignOut: "Sync and sign out"
        case .signOutAnyway: "Sign out anyway"
        case .keepLinks: "Keep my links here"
        case .removeLinks: "Remove from this iPhone"
        }
    }

    private func isDestructive(_ choice: SignOutDecision.Choice) -> Bool {
        choice == .removeLinks || choice == .signOutAnyway
    }
}

/// Your initial in a circle; the same everywhere the account appears.
struct AccountAvatar: View {
    var user: AccountUser
    var size: CGFloat

    var body: some View {
        Text(user.initial)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.indigo, in: Circle())
            .accessibilityHidden(true)
    }
}
