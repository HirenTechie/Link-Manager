import SwiftUI

/// Settings, opened from the button at the top right of Home, Categories and Favorites
/// (canvas: Settings and account, boards 1 and 2).
///
/// Like the iOS Settings app, your account comes first: "Sign in" when signed out, you when
/// signed in (opening Edit Profile). Sync follows while signed in, then General, then Sign Out.
struct SettingsView: View {
    private enum Route: Hashable { case account, shareHelp }

    @Environment(AccountSession.self) private var account
    @Environment(AppLock.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Route] = []
    @State private var isShowingSignIn = false
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    /// In the App Group so the Share Extension reads it too (canvas: Settings · Suggest Categories).
    @AppStorage(CategorySuggestionSettings.key, store: PersistenceController.sharedDefaults)
    private var suggestCategories = true

    var body: some View {
        NavigationStack(path: $path) {
            List {
                accountSection

                if account.user != nil { SyncSection() }

                Section {
                    Toggle(isOn: $suggestCategories) {
                        SettingsLabel("Suggest Categories", symbol: "sparkles", color: .purple)
                    }
                    NavigationLink(value: Route.shareHelp) {
                        SettingsLabel("Save from Other Apps", symbol: "square.and.arrow.up", color: .indigo)
                    }
                } header: {
                    Text("Saving")
                } footer: {
                    Text(suggestCategories
                         ? "New links get a category picked from their title and the sites you save. It all happens on this iPhone; nothing is sent anywhere."
                         : "New links go to the category you used last.")
                }

                Section("General") {
                    Picker(selection: $appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.name).tag($0) }
                    } label: {
                        SettingsLabel("Appearance", symbol: "circle.lefthalf.filled", color: .blue)
                    }

                    Toggle(isOn: Binding(get: { lock.isEnabled }, set: { isOn in Task { await lock.setEnabled(isOn) } })) {
                        SettingsLabel("Lock with \(lock.method.name)", symbol: lock.method.symbol, color: .green)
                    }
                    .disabled(!lock.isAvailable)
                }

                if account.user != nil { SignOutSection() }
            }
            .scrollIndicators(.hidden)
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .close) { dismiss() }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .account: EditProfileView()
                case .shareHelp: ShareHelpList()
                }
            }
        }
        .onChange(of: account.user) { _, user in
            if user == nil { path = [] }
        }
        .sheet(isPresented: $isShowingSignIn) {
            SignInSheet(entry: .account)
        }
        // You usually sign in from here, so ask here while Settings is open.
        .otherAccountLinksPrompt()
    }

    @ViewBuilder
    private var accountSection: some View {
        if let user = account.user {
            Section {
                NavigationLink(value: Route.account) {
                    HStack(spacing: 14) {
                        AccountAvatar(user: user, size: 60)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.displayName ?? "Your Account")
                                .font(.title3.weight(.semibold))
                            if let email = user.emailText {
                                Text(email)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        } else {
            Section {
                Button { isShowingSignIn = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "person")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 60, height: 60)
                            .background(Color.accentColor.opacity(0.12), in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sign In")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Text("Back up your links and see them on all your devices.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } footer: {
                Text("Without an account, your links are saved only on this iPhone.")
            }
        }
    }
}

/// A row label with a small colored icon tile, like the iOS Settings app.
struct SettingsLabel: View {
    var title: String
    var symbol: String
    var color: Color

    init(_ title: String, symbol: String, color: Color) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}

/// Sync automatically, and the status line under it.
private struct SyncSection: View {
    @Environment(SyncEngine.self) private var sync

    var body: some View {
        let status = sync.status
        Section {
            Toggle(isOn: Binding(get: { sync.autoSync }, set: { isOn in Task { await sync.setAutoSync(isOn) } })) {
                SettingsLabel("Sync Automatically", symbol: "arrow.triangle.2.circlepath", color: .blue)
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
        case .syncNow: "Sync Now"
        case .tryAgain: "Try Again"
        case .tryNow: "Try Now"
        }
    }
}

/// The Settings button: your initial when signed in, a person when not.
struct SettingsToolbarItem: ToolbarContent {
    /// Adds a gap so the button sits in its own glass, apart from the screen's other buttons.
    var spacedFromOthers = true

    var body: some ToolbarContent {
        if spacedFromOthers { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
        ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
            // The toolbar's own glass is a capsule; the button draws a round one instead.
            .sharedBackgroundVisibility(.hidden)
    }
}

private struct SettingsButton: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.presentSettings) private var presentSettings

    var body: some View {
        Button(action: presentSettings) {
            Group {
                if let user = account.user {
                    AccountAvatar(user: user, size: 34)
                } else {
                    Image(systemName: "person")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color(.systemGray5), in: Circle())
                }
            }
            .frame(width: 44, height: 44)
            .glassEffect(.regular.interactive(), in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(account.user.map { "Settings, signed in as \($0.displayName ?? "you")" } ?? "Settings")
    }
}
