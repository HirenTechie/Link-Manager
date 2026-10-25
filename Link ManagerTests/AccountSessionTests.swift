import Foundation
import Testing
@testable import Link_Manager

/// Stands in for Firebase so sign-in can be tested without a network.
@MainActor
final class FakeAuthBackend: AuthBackend {
    var current: AccountUser?
    var nextResult: Result<AccountUser, SignInFailure> = .failure(.other)
    private(set) var signOutCount = 0

    func currentUser() -> AccountUser? { current }

    func signIn(with method: SignInMethod) async throws(SignInFailure) -> AccountUser {
        switch nextResult {
        case .success(let user):
            current = user
            return user
        case .failure(let failure):
            throw failure
        }
    }

    func signOut() throws {
        signOutCount += 1
        current = nil
    }
}

@MainActor
struct AccountSessionTests {
    let backend = FakeAuthBackend()
    let defaults = UserDefaults(suiteName: "AccountSessionTests-\(UUID().uuidString)")!
    let hiren = AccountUser(id: "uid-hiren", displayName: "Hiren", method: .apple)

    func makeSession() -> AccountSession { AccountSession(backend: backend, defaults: defaults) }

    @Test func startsSignedOutWithNoHint() {
        let session = makeSession()
        #expect(session.user == nil)
        #expect(session.lastMethodHint == nil)
    }

    @Test func picksUpAnExistingSignIn() {
        backend.current = hiren
        #expect(makeSession().user == hiren)
    }

    @Test func signInStoresTheUserAndRemembersTheMethod() async {
        backend.nextResult = .success(hiren)
        let session = makeSession()

        let didSignIn = await session.signIn(with: .apple)

        #expect(didSignIn)
        #expect(session.user == hiren)
        #expect(session.errorMessage == nil)
        #expect(makeSession().lastMethodHint == "Last time you used Apple")
        #expect(makeSession().lastMethod == .apple)
    }

    @Test func cancellingShowsNoMessage() async {
        backend.nextResult = .failure(.cancelled)
        let session = makeSession()

        let didSignIn = await session.signIn(with: .google)

        #expect(!didSignIn)
        #expect(session.user == nil)
        #expect(session.errorMessage == nil)
    }

    @Test func offlineExplainsWhy() async {
        backend.nextResult = .failure(.offline)
        let session = makeSession()

        _ = await session.signIn(with: .google)

        #expect(session.errorMessage == "You’re offline. Connect to the internet to sign in.")
    }

    @Test func aNewAttemptClearsTheOldMessage() async {
        backend.nextResult = .failure(.offline)
        let session = makeSession()
        _ = await session.signIn(with: .google)

        backend.nextResult = .failure(.cancelled)
        _ = await session.signIn(with: .google)

        #expect(session.errorMessage == nil)
    }

    @Test func signOutKeepsTheHintForNextTime() async {
        backend.nextResult = .success(AccountUser(id: "uid-hiren", displayName: "Hiren", method: .google))
        let session = makeSession()
        _ = await session.signIn(with: .google)

        session.signOut()

        #expect(session.user == nil)
        #expect(backend.signOutCount == 1)
        #expect(session.lastMethodHint == "Last time you used Google")
    }

    @Test func remembersWhoUsedThisPhoneLast() async {
        backend.nextResult = .success(hiren)
        let session = makeSession()
        _ = await session.signIn(with: .apple)
        session.signOut()

        #expect(makeSession().lastUserID == "uid-hiren")
    }

    @Test(arguments: [(SignInMethod.apple, "Signed in with Apple"), (.google, "Signed in with Google")])
    func describesHowSomeoneSignedIn(method: SignInMethod, text: String) {
        #expect(AccountUser(id: "x", displayName: "A", method: method).signedInText == text)
    }

    @Test func closingApplesPromptsIsACancel() {
        let apple = "com.apple.AuthenticationServices.AuthorizationError"
        #expect(SignInFailure(domain: apple, code: 1001) == .cancelled)
        // iOS sends 1000 when someone closes "Sign in to your Apple Account in Settings".
        #expect(SignInFailure(domain: apple, code: 1000) == .cancelled)
    }

    @Test func closingGooglesPageIsACancel() {
        #expect(SignInFailure(domain: "com.google.GIDSignIn", code: -5) == .cancelled)
    }

    @Test func noInternetIsOffline() {
        #expect(SignInFailure(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet) == .offline)
        #expect(SignInFailure(domain: "FIRAuthErrorDomain", code: 17020) == .offline)
    }

    @Test func anythingElseIsAGeneralFailure() {
        #expect(SignInFailure(domain: "FIRAuthErrorDomain", code: 17004) == .other)
    }

    @Test func initialComesFromTheName() {
        #expect(AccountUser(id: "x", displayName: "hiren", method: .apple).initial == "H")
        #expect(AccountUser(id: "x", displayName: nil, method: .apple).initial == "?")
    }

    @Test func emailShowsUnderTheName() {
        #expect(AccountUser(id: "x", method: .google, email: "hiren@gmail.com").emailText == "hiren@gmail.com")
        #expect(AccountUser(id: "x", method: .apple, email: "abc123@privaterelay.appleid.com").emailText == "Hidden by Apple")
        #expect(AccountUser(id: "x", method: .apple).emailText == nil)
    }
}
