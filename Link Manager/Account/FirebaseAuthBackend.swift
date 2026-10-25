import AuthenticationServices
import CryptoKit
import FirebaseAuth
import FirebaseCore
import GoogleSignIn
import OSLog
import UIKit

/// Signs in with Apple or Google and hands the result to Firebase Auth.
@MainActor
final class FirebaseAuthBackend: AuthBackend {
    private var appleFlow: AppleSignInFlow?

    /// Firebase reads GoogleService-Info.plist. Called once at launch.
    static func configure() {
        guard FirebaseApp.app() == nil,
              Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return }
        FirebaseApp.configure()
    }

    func currentUser() -> AccountUser? {
        guard FirebaseApp.app() != nil, let user = Auth.auth().currentUser else { return nil }
        return Self.accountUser(from: user)
    }

    func signIn(with method: SignInMethod) async throws(SignInFailure) -> AccountUser {
        guard FirebaseApp.app() != nil else { throw .other }
        do {
            switch method {
            case .apple: return try await signInWithApple()
            case .google: return try await signInWithGoogle()
            }
        } catch let failure as SignInFailure {
            throw failure
        } catch {
            throw Self.failure(from: error)
        }
    }

    func signOut() throws {
        GIDSignIn.sharedInstance.signOut()
        try Auth.auth().signOut()
    }

    // MARK: - Apple

    private func signInWithApple() async throws -> AccountUser {
        let nonce = Self.randomNonce()
        let flow = AppleSignInFlow()
        appleFlow = flow
        defer { appleFlow = nil }

        let credential = try await flow.run(hashedNonce: Self.sha256(nonce))
        guard let tokenData = credential.identityToken, let idToken = String(data: tokenData, encoding: .utf8) else {
            throw SignInFailure.other
        }
        let firebaseCredential = OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: nonce,
                                                               fullName: credential.fullName)
        let result = try await Auth.auth().signIn(with: firebaseCredential)

        // Apple shares the name only the very first time; keep it on the Firebase profile.
        if result.user.displayName == nil, let name = credential.fullName {
            let formatted = PersonNameComponentsFormatter().string(from: name)
            if !formatted.isEmpty {
                let change = result.user.createProfileChangeRequest()
                change.displayName = formatted
                try? await change.commitChanges()
            }
        }
        return Self.accountUser(from: Auth.auth().currentUser ?? result.user)
    }

    // MARK: - Google

    private func signInWithGoogle() async throws -> AccountUser {
        // The iOS client was made by hand in Google Cloud, so its ID lives in Info.plist.
        let clientID = FirebaseApp.app()?.options.clientID
            ?? Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String
        guard let clientID else { throw SignInFailure.other }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        guard let presenter = Self.topViewController() else { throw SignInFailure.other }

        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
        guard let idToken = result.user.idToken?.tokenString else { throw SignInFailure.other }
        let credential = GoogleAuthProvider.credential(withIDToken: idToken,
                                                       accessToken: result.user.accessToken.tokenString)
        let signedIn = try await Auth.auth().signIn(with: credential)
        return Self.accountUser(from: signedIn.user)
    }

    // MARK: - Helpers

    private static func accountUser(from user: User) -> AccountUser {
        let isGoogle = user.providerData.contains { $0.providerID == GoogleAuthProviderID }
        return AccountUser(id: user.uid, displayName: user.displayName, method: isGoogle ? .google : .apple,
                           email: user.email, photoURL: user.photoURL)
    }

    private static let log = Logger(subsystem: "com.hiren.LinkManager", category: "SignIn")

    private static func failure(from error: Error) -> SignInFailure {
        let nsError = error as NSError
        let details = (nsError.userInfo[NSUnderlyingErrorKey] as? NSError)?.userInfo.description ?? ""
        log.error("Sign-in failed: \(nsError.domain, privacy: .public) \(nsError.code) \(nsError.localizedDescription, privacy: .public) \(details, privacy: .public)")
        return SignInFailure(domain: nsError.domain, code: nsError.code)
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    private static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return String(bytes.map { charset[Int($0) % charset.count] })
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Runs one Sign in with Apple request and returns its credential.
@MainActor
private final class AppleSignInFlow: NSObject, ASAuthorizationControllerDelegate,
                                     ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?

    func run(hashedNonce: String) async throws -> ASAuthorizationAppleIDCredential {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName]
        request.nonce = hashedNonce
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithAuthorization authorization: ASAuthorization) {
        let credential = authorization.credential as? ASAuthorizationAppleIDCredential
        MainActor.assumeIsolated {
            if let credential { continuation?.resume(returning: credential) }
            else { continuation?.resume(throwing: SignInFailure.other) }
            continuation = nil
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        MainActor.assumeIsolated {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first?.keyWindow ?? ASPresentationAnchor()
        }
    }
}
