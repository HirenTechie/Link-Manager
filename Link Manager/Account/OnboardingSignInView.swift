import SwiftUI

/// First launch: Welcome, then this sign-in page (canvas: Onboarding row).
struct OnboardingFlow: View {
    var onDone: () -> Void
    @State private var isShowingSignIn = false

    var body: some View {
        if isShowingSignIn {
            OnboardingSignInView(onDone: onDone)
                .transition(.move(edge: .trailing))
        } else {
            WelcomeView { withAnimation { isShowingSignIn = true } }
        }
    }
}

/// Step 2 of first launch: sign in with Apple or Google, or skip with Not now.
struct OnboardingSignInView: View {
    var onDone: () -> Void

    private let points: [(symbol: String, title: String, detail: String)] = [
        ("checkmark.shield", "Backed up",
         "Your links and categories are saved to your account, so a new phone starts with all of them."),
        ("ipad.and.iphone", "On your iPhone and iPad", "Save on one device and find it on the other."),
        ("person.2", "Share folders", "Invite friends and family to add links to a folder with you."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 20) {
                        Image(systemName: "icloud.and.arrow.up")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 76, height: 76)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .accessibilityHidden(true)
                        Text("Keep your links\non every device")
                            .font(.largeTitle.weight(.bold))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 16)

                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(points, id: \.title) { point in
                            HStack(alignment: .top, spacing: 18) {
                                Image(systemName: point.symbol)
                                    .font(.system(size: 26))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 40)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(point.title).font(.headline)
                                    Text(point.detail).font(.subheadline).foregroundStyle(.secondary)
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

            VStack(spacing: 10) {
                SignInButtons(onSignedIn: onDone)
                Button("Not now", action: onDone)
                    .font(.headline)
                    .frame(minHeight: 44)
                Text("One account for backup, your devices and shared folders. You can also sign in later from your account.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .padding(.top, 8)
        }
        .background(Color(.systemBackground))
    }
}
