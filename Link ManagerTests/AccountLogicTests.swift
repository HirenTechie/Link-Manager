import Foundation
import Testing
@testable import Link_Manager

// U-O: what happens when someone taps Sign out.
@MainActor
struct SignOutDecisionTests {
    @Test func allSyncedAsksKeepOrRemove() {
        let step = SignOutDecision.firstStep(pendingChanges: 0, isOnline: true)
        #expect(step == .chooseWhatStays)
        #expect(SignOutDecision.choices(for: step) == [.keepLinks, .removeLinks])
    }

    @Test func unsyncedShowsWarningFirst() {
        let step = SignOutDecision.firstStep(pendingChanges: 5, isOnline: true)
        #expect(step == .warnUnsynced(pendingChanges: 5, canSync: true))
        #expect(SignOutDecision.choices(for: step) == [.syncThenSignOut, .signOutAnyway])
    }

    @Test func unsyncedOfflineHidesSync() {
        let step = SignOutDecision.firstStep(pendingChanges: 5, isOnline: false)
        #expect(SignOutDecision.choices(for: step) == [.signOutAnyway])
    }

    @Test func removeIsNeverOfferedWithUnsyncedChanges() {
        for online in [true, false] {
            let step = SignOutDecision.firstStep(pendingChanges: 2, isOnline: online)
            #expect(!SignOutDecision.choices(for: step).contains(.removeLinks))
        }
    }

    @Test func onlyRemoveDeletesLinksFromThisPhone() {
        #expect(SignOutDecision.keepsLinksOnThisPhone(.signOutAnyway))
        #expect(SignOutDecision.keepsLinksOnThisPhone(.keepLinks))
        #expect(!SignOutDecision.keepsLinksOnThisPhone(.removeLinks))
    }

    @Test func syncThenSignOutAsksWhatStaysAfterwards() {
        #expect(SignOutDecision.next(after: .syncThenSignOut) == .chooseWhatStays)
        #expect(SignOutDecision.next(after: .signOutAnyway) == nil)
    }
}

// U-R: where people go after signing in.
@MainActor
struct SignInRouterTests {
    func steps(_ entry: SignInEntry, user: String = "hiren", lastUser: String? = nil,
               local: Int = 0, account: Int = 10, ownerApproves: Bool = false) -> [SignInStep] {
        SignInRouter.steps(for: SignInContext(entry: entry, userID: user, lastUserID: lastUser,
                                              localLinkCount: local, accountLinkCount: account,
                                              ownerApprovesNewPeople: ownerApproves))
    }

    @Test func onboardingGetsLinksThenHome() {
        #expect(steps(.onboarding) == [.gettingYourLinks, .done(.home)])
    }

    @Test func onboardingWithNoLinksAnywhereOpensEmptyHome() {
        #expect(steps(.onboarding, account: 0) == [.gettingYourLinks, .done(.emptyHome)])
    }

    @Test(arguments: [(SignInEntry.account, SignInDestination.account),
                      (.shareFolder, .shareFolder),
                      (.joinFolder, .joinedFolder)])
    func laterSignInSyncsThenReturns(entry: SignInEntry, destination: SignInDestination) {
        #expect(steps(entry) == [.syncing, .done(destination)])
    }

    @Test func joinWithOwnerApprovalSendsRequest() {
        #expect(steps(.joinFolder, ownerApproves: true) == [.syncing, .done(.joinRequestSent)])
    }

    @Test func someoneElsesLinksAreAskedAboutFirst() {
        #expect(steps(.account, user: "priya", lastUser: "hiren", local: 62).first == .linksFromAnotherAccount)
    }

    @Test func sameAccountAsBeforeIsNotAsked() {
        #expect(!steps(.account, user: "hiren", lastUser: "hiren", local: 62).contains(.linksFromAnotherAccount))
    }

    @Test func firstEverSignInIsNotAsked() {
        #expect(!steps(.account, lastUser: nil, local: 62).contains(.linksFromAnotherAccount))
    }

    @Test func cancelledSignInShowsNoMessage() {
        #expect(SignInRouter.message(for: .cancelled) == nil)
    }

    @Test func offlineSignInExplains() {
        #expect(SignInRouter.message(for: .offline) == "You’re offline. Connect to the internet to sign in.")
    }

    @Test func returningUserSeesLastMethod() {
        #expect(SignInRouter.lastMethodHint(.google) == "Last time you used Google")
        #expect(SignInRouter.lastMethodHint(nil) == nil)
    }
}
