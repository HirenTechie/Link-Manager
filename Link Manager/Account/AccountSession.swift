import Foundation
import Observation

/// Who is signed in. Others in a shared folder only ever see `displayName`.
nonisolated struct AccountUser: Equatable, Sendable {
    var id: String
    var displayName: String?
    var method: SignInMethod
    var email: String? = nil
    /// The Google profile photo; Apple doesn't share one.
    var photoURL: URL? = nil

    /// Shown under your name, like the Apple Account row in iOS Settings. Apple's
    /// "Hide My Email" addresses are relays, so say so instead of showing one.
    var emailText: String? {
        guard let email, !email.isEmpty else { return nil }
        return email.hasSuffix("@privaterelay.appleid.com") ? "Hidden by Apple" : email
    }

    var methodName: String { method == .apple ? "Apple" : "Google" }

    var signedInText: String {
        method == .apple ? "Signed in with Apple" : "Signed in with Google"
    }

    var initial: String {
        displayName?.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?"
    }
}

extension SignInFailure: Error {
    /// Sorts errors from Apple, Google and Firebase into what the sheet should say.
    init(domain: String, code: Int) {
        switch (domain, code) {
        // 1001 is Cancel; 1000 is what iOS sends when someone closes "Sign in to your Apple Account".
        case ("com.apple.AuthenticationServices.AuthorizationError", 1000),
             ("com.apple.AuthenticationServices.AuthorizationError", 1001),
             ("com.google.GIDSignIn", -5):
            self = .cancelled
        case (NSURLErrorDomain, _), ("FIRAuthErrorDomain", 17020):
            self = .offline
        default:
            self = .other
        }
    }
}

/// The sign-in provider behind the app. `FirebaseAuthBackend` in the app, a fake in tests.
@MainActor
protocol AuthBackend: AnyObject {
    func currentUser() -> AccountUser?
    func signIn(with method: SignInMethod) async throws(SignInFailure) -> AccountUser
    func signOut() throws
}

/// The one account behind backup, devices and shared folders. Every sign-in entry point
/// (onboarding, Account, Share, Join) goes through here.
@MainActor
@Observable
final class AccountSession {
    private(set) var user: AccountUser?
    private(set) var isWorking = false
    private(set) var errorMessage: String?

    private let backend: AuthBackend
    private let defaults: UserDefaults

    private static let lastMethodKey = "account.lastMethod"
    private static let lastUserKey = "account.lastUserID"

    init(backend: AuthBackend, defaults: UserDefaults = PersistenceController.sharedDefaults) {
        self.backend = backend
        self.defaults = defaults
        self.user = backend.currentUser()
    }

    /// "Last time you used Apple", so a returning person picks the same account.
    var lastMethodHint: String? { SignInRouter.lastMethodHint(lastMethod) }

    /// The button the sign-in sheet rings, so a returning person picks the same account.
    var lastMethod: SignInMethod? {
        defaults.string(forKey: Self.lastMethodKey).flatMap(SignInMethod.init)
    }

    /// The account that last used this iPhone; used to spot someone else's links after sign-in.
    var lastUserID: String? { defaults.string(forKey: Self.lastUserKey) }

    /// Returns true when signed in. Cancelling is not an error and leaves no message.
    @discardableResult
    func signIn(with method: SignInMethod) async -> Bool {
        errorMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let signedIn = try await backend.signIn(with: method)
            user = signedIn
            defaults.set(method.rawValue, forKey: Self.lastMethodKey)
            defaults.set(signedIn.id, forKey: Self.lastUserKey)
            return true
        } catch {
            errorMessage = SignInRouter.message(for: error)
            return false
        }
    }

    func signOut() {
        try? backend.signOut()
        user = nil
    }
}
