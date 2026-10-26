import OSLog
import SwiftUI

/// Settings › your name (canvas: 3 · Account). Who you're signed in as, and Edit for your own
/// name and photo. Sign Out is in Settings.
struct AccountView: View {
    @Environment(AccountSession.self) private var account
    @State private var isEditing = false

    var body: some View {
        List {
            if let user = account.user {
                Section {
                    VStack(spacing: 0) {
                        AccountAvatar(user: user, size: 96)
                        Text(user.displayName ?? "Your Account")
                            .font(.system(size: 26, weight: .bold))
                            .multilineTextAlignment(.center)
                            .padding(.top, 14)
                        if let email = user.emailText {
                            Text(email)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.top, 3)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    LabeledContent {
                        Text(user.methodName)
                    } label: {
                        Label {
                            Text("Sign-In")
                        } icon: {
                            SignInMethodIcon(method: user.method)
                        }
                    }
                } footer: {
                    Text("People in your shared folders see only your name, never your email.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if account.user != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { isEditing = true }
                }
            }
        }
        .sheet(isPresented: $isEditing) { EditProfileSheet() }
    }
}

/// Sign Out, at the bottom of Settings. It asks first (canvas: 4a and 4): changes that haven't
/// synced get a warning, then you choose whether this iPhone keeps your links. Removing them
/// only clears this iPhone; they stay in your account.
struct SignOutSection: View {
    @Environment(AccountSession.self) private var account
    @Environment(SyncEngine.self) private var sync
    @State private var signOutStep: SignOutDecision.Step?
    @State private var isSyncingBeforeSignOut = false

    private let log = Logger(subsystem: "com.hiren.LinkManager", category: "SignIn")

    var body: some View {
        Section {
            Button(role: .destructive, action: beginSignOut) {
                HStack {
                    Spacer()
                    if isSyncingBeforeSignOut { ProgressView() } else { Text("Sign Out") }
                    Spacer()
                }
            }
            .disabled(isSyncingBeforeSignOut)
        } footer: {
            Text("Your links stay in your account. You choose whether this iPhone keeps a copy.")
        }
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

/// Your Google photo, or your initial in a circle; the same everywhere the account appears.
struct AccountAvatar: View {
    var user: AccountUser
    var size: CGFloat

    @State private var photo: UIImage?

    var body: some View {
        initial
            .overlay {
                if let own = user.photoData.flatMap(UIImage.init(data:)) {
                    Image(uiImage: own).resizable().scaledToFill()
                } else if let photo = photo ?? user.photoURL.flatMap(AvatarPhoto.cached) {
                    Image(uiImage: photo).resizable().scaledToFill()
                }
            }
            .clipShape(Circle())
            .accessibilityHidden(true)
            .task(id: user.photoURL) {
                guard let url = user.photoURL, AvatarPhoto.cached(url) == nil else { return }
                photo = await AvatarPhoto.load(url)
            }
    }

    private var initial: some View {
        Text(user.initial)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.indigo)
    }
}

/// Your profile photo, downloaded once and kept in memory, so every tab's avatar shows it
/// straight away instead of flashing the initial while it loads again.
@MainActor
enum AvatarPhoto {
    private static var images: [URL: UIImage] = [:]
    private static var loading: [URL: Task<UIImage?, Never>] = [:]

    static func cached(_ url: URL) -> UIImage? { images[url] }

    static func load(_ url: URL) async -> UIImage? {
        if let image = images[url] { return image }
        let task = loading[url] ?? Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
            return UIImage(data: data)
        }
        loading[url] = task
        let image = await task.value
        loading[url] = nil
        if let image { images[url] = image }
        return image
    }
}

/// The small logo tile on the Sign-In row: Google's colors on white, or Apple's on black.
private struct SignInMethodIcon: View {
    var method: SignInMethod

    var body: some View {
        Group {
            if method == .google {
                Image("GoogleLogo")
                    .resizable()
                    .frame(width: 17, height: 17)
                    .frame(width: 29, height: 29)
                    .background(.white, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color(.systemGray4), lineWidth: 0.5))
            } else {
                Image(systemName: "apple.logo")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 29, height: 29)
                    .background(.black, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }
}
