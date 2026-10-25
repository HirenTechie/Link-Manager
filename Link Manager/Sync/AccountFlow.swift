import Foundation

// MARK: - Signing out

/// What the app asks when someone taps Sign out. Links that haven't synced are never deleted.
nonisolated enum SignOutDecision {
    enum Step: Equatable, Sendable {
        /// "Sign out?" with Keep my links here / Remove from this iPhone.
        case chooseWhatStays
        /// "5 changes haven't synced". Sync is offered only when the phone is online.
        case warnUnsynced(pendingChanges: Int, canSync: Bool)
    }

    enum Choice: Equatable, Sendable {
        case syncThenSignOut, signOutAnyway, keepLinks, removeLinks
    }

    static func firstStep(pendingChanges: Int, isOnline: Bool) -> Step {
        pendingChanges > 0 ? .warnUnsynced(pendingChanges: pendingChanges, canSync: isOnline) : .chooseWhatStays
    }

    /// Offered choices in display order. Remove only appears once everything is synced.
    static func choices(for step: Step) -> [Choice] {
        switch step {
        case .chooseWhatStays: return [.keepLinks, .removeLinks]
        case .warnUnsynced(_, let canSync): return canSync ? [.syncThenSignOut, .signOutAnyway] : [.signOutAnyway]
        }
    }

    /// The step after a choice, or nil when signing out happens straight away.
    static func next(after choice: Choice) -> Step? {
        choice == .syncThenSignOut ? .chooseWhatStays : nil
    }

    static func keepsLinksOnThisPhone(_ choice: Choice) -> Bool {
        choice != .removeLinks
    }
}

// MARK: - Signing in

nonisolated enum SignInEntry: Sendable {
    case onboarding, account, shareFolder, joinFolder
}

nonisolated enum SignInDestination: Equatable, Sendable {
    case home, emptyHome, account, shareFolder, joinedFolder, joinRequestSent
}

nonisolated enum SignInStep: Equatable, Sendable {
    /// "This iPhone has links from another account".
    case linksFromAnotherAccount
    /// Full-screen first sync during onboarding.
    case gettingYourLinks
    /// The Syncing sheet after any later sign-in.
    case syncing
    case done(SignInDestination)
}

nonisolated enum SignInMethod: String, Sendable {
    case apple, google
}

nonisolated enum SignInFailure: Sendable {
    case cancelled, offline, other
}

nonisolated struct SignInContext: Sendable {
    var entry: SignInEntry
    var userID: String
    /// The account that last used this iPhone, if any.
    var lastUserID: String?
    var localLinkCount: Int
    var accountLinkCount: Int
    var ownerApprovesNewPeople: Bool = false
}

/// The one sign-in sheet decides nothing about where to go next; this does.
nonisolated enum SignInRouter {
    static func steps(for context: SignInContext) -> [SignInStep] {
        var steps: [SignInStep] = []
        if context.localLinkCount > 0, let last = context.lastUserID, last != context.userID {
            steps.append(.linksFromAnotherAccount)
        }
        steps.append(context.entry == .onboarding ? .gettingYourLinks : .syncing)
        steps.append(.done(destination(for: context)))
        return steps
    }

    /// Text under the sign-in buttons. Cancelling is not an error, so it shows nothing.
    static func message(for failure: SignInFailure) -> String? {
        switch failure {
        case .cancelled: return nil
        case .offline: return "You’re offline. Connect to the internet to sign in."
        case .other: return "Couldn’t sign in. Try again."
        }
    }

    static func lastMethodHint(_ method: SignInMethod?) -> String? {
        switch method {
        case .apple: return "Last time you used Apple"
        case .google: return "Last time you used Google"
        case nil: return nil
        }
    }

    private static func destination(for context: SignInContext) -> SignInDestination {
        switch context.entry {
        case .onboarding:
            return context.accountLinkCount + context.localLinkCount == 0 ? .emptyHome : .home
        case .account: return .account
        case .shareFolder: return .shareFolder
        case .joinFolder: return context.ownerApprovesNewPeople ? .joinRequestSent : .joinedFolder
        }
    }
}
