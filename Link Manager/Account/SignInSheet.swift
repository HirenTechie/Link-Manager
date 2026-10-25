import SwiftUI

/// Continue with Apple above Continue with Google, same size, as Apple's guidelines ask.
/// Shared by the onboarding page and the sign-in sheet so both look and behave the same.
struct SignInButtons: View {
    var onSignedIn: () -> Void

    @Environment(AccountSession.self) private var account

    var body: some View {
        VStack(spacing: 10) {
            if let hint = account.lastMethodHint {
                Text(hint)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // Debug builds on a real iPhone are signed by a free Personal team, which Apple
            // doesn't allow to use Sign in with Apple (see Link Manager-DeviceDebug.entitlements).
            #if !NO_APPLE_SIGN_IN
            Button { signIn(.apple) } label: {
                Label("Continue with Apple", systemImage: "apple.logo")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(.black, in: Capsule())
            .overlay { if account.lastMethod == .apple { LastUsedRing() } }
            #endif

            Button { signIn(.google) } label: {
                HStack(spacing: 10) {
                    Image("GoogleLogo").resizable().frame(width: 18, height: 18).accessibilityHidden(true)
                    Text("Continue with Google").font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.12))
            .background(.white, in: Capsule())
            .overlay(Capsule().strokeBorder(Color(.systemGray3)))
            .overlay { if account.lastMethod == .google { LastUsedRing() } }

            if let message = account.errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .disabled(account.isWorking)
        .overlay { if account.isWorking { ProgressView() } }
    }

    private func signIn(_ method: SignInMethod) {
        Task {
            if await account.signIn(with: method) { onSignedIn() }
        }
    }
}

/// A blue ring just outside the button used last time (canvas: Sign in, "Used Google before").
private struct LastUsedRing: View {
    var body: some View {
        Capsule()
            .stroke(Color.accentColor, lineWidth: 3)
            .padding(-1.5)
            .accessibilityHidden(true)
    }
}

/// The one sign-in sheet (canvas: Sign in · one sheet, every entry point). Only the headline
/// changes with where it was opened from.
struct SignInSheet: View {
    var entry: SignInEntry
    var onSignedIn: () -> Void = {}

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Close")
                Spacer()
            }

            Image(systemName: icon)
                .font(.system(size: 30))
                .foregroundStyle(Color.accentColor)
                .frame(width: 64, height: 64)
                .background(Color.accentColor.opacity(0.12), in: Circle())
                .accessibilityHidden(true)

            Text(title)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.horizontal, 16)

            SignInButtons {
                onSignedIn()
                dismiss()
            }
            .padding(.top, 18)

            Text("One account for backup, your devices and shared folders. Others only ever see your name.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .presentationDetents([.height(450)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private var icon: String {
        switch entry {
        case .onboarding, .account: return "icloud.and.arrow.up"
        case .shareFolder, .joinFolder: return "person.2"
        }
    }

    private var title: String {
        switch entry {
        case .onboarding: return "Keep your links everywhere"
        case .account: return "Sign in to sync your links"
        case .shareFolder: return "Sign in to share this folder"
        case .joinFolder: return "Sign in to join"
        }
    }

    private var message: String {
        switch entry {
        case .onboarding, .account: return "Back up your links and see them on all your devices."
        case .shareFolder: return "Sharing needs an account so people know who added each link."
        case .joinFolder: return "Sign in once, then you’re in."
        }
    }
}
