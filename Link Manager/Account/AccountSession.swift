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
    /// The photo you chose yourself (150 × 150 JPEG); it wins over `photoURL`.
    var photoData: Data? = nil

    /// Shown under your name, like the Apple Account row in iOS Settings. Apple's
    /// "Hide My Email" addresses are relays, so say so instead of showing one.
    var emailText: String? {
        guard let email, !email.isEmpty else { return nil }
        return email.hasSuffix("@privaterelay.appleid.com") ? "Hidden by Apple" : email
    }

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
    private let profiles: ProfileStore?

    private static let lastMethodKey = "account.lastMethod"
    private static let lastUserKey = "account.lastUserID"

    static let maxNameLength = 30

    init(backend: AuthBackend, defaults: UserDefaults = PersistenceController.sharedDefaults, profiles: ProfileStore? = nil) {
        self.backend = backend
        self.defaults = defaults
        self.profiles = profiles
        self.user = backend.currentUser()
        applyCachedProfile()
        if user != nil { Task { await loadProfile() } }
    }

    private func cacheKey(_ id: String, _ field: String) -> String { "account.profile.\(id).\(field)" }

    /// Shows the last known name and photo straight away, so the avatar doesn't step through
    /// the initial and the Google photo before your own photo arrives from the server.
    private func applyCachedProfile() {
        guard let id = user?.id else { return }
        if let name = defaults.string(forKey: cacheKey(id, "name")), !name.isEmpty { user?.displayName = name }
        user?.photoData = defaults.data(forKey: cacheKey(id, "photo"))
    }

    private func cacheProfile(name: String?, photo: Data?, userID id: String) {
        defaults.set(name, forKey: cacheKey(id, "name"))
        defaults.set(photo, forKey: cacheKey(id, "photo"))
    }

    /// Your own name and photo, if you've set them.
    func loadProfile() async {
        guard let profiles, let id = user?.id,
              let profile = try? await profiles.load(userID: id), user?.id == id else { return }
        if let name = profile.name, !name.isEmpty { user?.displayName = name }
        user?.photoData = profile.photo
        cacheProfile(name: user?.displayName, photo: profile.photo, userID: id)
    }

    /// Saves your name and photo to your account. Nothing changes here if it fails.
    func saveProfile(name: String, photo: PhotoChange) async throws {
        guard let current = user else { return }
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNameLength))
        guard !trimmed.isEmpty else { throw ProfileError.emptyName }
        let newPhoto: Data? = switch photo {
        case .keep: current.photoData
        case .remove: nil
        case .set(let data): data
        }
        try await profiles?.save(UserProfile(name: trimmed, photo: newPhoto), userID: current.id)
        guard user?.id == current.id else { return }
        user?.displayName = trimmed
        user?.photoData = newPhoto
        cacheProfile(name: trimmed, photo: newPhoto, userID: current.id)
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
            applyCachedProfile()
            defaults.set(method.rawValue, forKey: Self.lastMethodKey)
            defaults.set(signedIn.id, forKey: Self.lastUserKey)
            await loadProfile()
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
