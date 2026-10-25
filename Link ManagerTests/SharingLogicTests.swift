import Foundation
import Testing
@testable import Link_Manager

// U-P: one test per cell of "Who can do what" on the SharedSpec board.
@MainActor
struct FolderPermissionsTests {
    let all: [FolderRole] = [.owner, .admin, .contributor, .viewer]
    func can(_ role: FolderRole) -> FolderPermissions { FolderPermissions(role: role) }

    @Test func everyoneSeesApprovedLinks() {
        #expect(all.allSatisfy { can($0).canSeeApprovedLinks })
    }

    @Test func viewersCannotAddLinks() {
        #expect(all.filter { can($0).canAddLinks } == [.owner, .admin, .contributor])
    }

    @Test func viewersCannotEditTitles() {
        #expect(all.filter { can($0).canEditOwnTitle } == [.owner, .admin, .contributor])
        #expect(all.filter { can($0).canEditAnyTitle } == [.owner, .admin])
    }

    @Test func nobodyCanChangeAWebAddress() {
        #expect(all.allSatisfy { !can($0).canChangeURL })
    }

    @Test func onlyOwnerAndAdminModerate() {
        #expect(all.filter { can($0).canApprove } == [.owner, .admin])
        #expect(all.filter { can($0).canDeleteAnyLink } == [.owner, .admin])
        #expect(all.filter { can($0).canInvite } == [.owner, .admin])
    }

    @Test func adminCannotManageTheOwner() {
        #expect(can(.admin).canManage(.contributor))
        #expect(!can(.admin).canManage(.owner))
        #expect(can(.owner).canManage(.admin))
        #expect(!can(.contributor).canManage(.viewer))
    }

    @Test func onlyOwnerChangesSettings() {
        #expect(all.filter { can($0).canChangeSettings } == [.owner])
    }

    @Test func ownerMustHandOverBeforeLeaving() {
        #expect(all.filter { can($0).canLeave } == [.admin, .contributor, .viewer])
    }
}

// U-A: link approval states.
@MainActor
struct LinkApprovalTests {
    @Test func contributorLinkWaitsWhenApprovalIsOn() {
        #expect(LinkApproval.initialStatus(role: .contributor, folderRequiresApproval: true) == .pending)
    }

    @Test func ownerAndAdminLinksAreApproved() {
        #expect(LinkApproval.initialStatus(role: .owner, folderRequiresApproval: true) == .approved)
        #expect(LinkApproval.initialStatus(role: .admin, folderRequiresApproval: true) == .approved)
    }

    @Test func approvalOffMeansApproved() {
        #expect(LinkApproval.initialStatus(role: .contributor, folderRequiresApproval: false) == .approved)
    }

    @Test func pendingIsSeenByAuthorAndModeratorsOnly() {
        #expect(LinkApproval.isVisible(.pending, toViewer: "rahul", role: .contributor, author: "rahul"))
        #expect(LinkApproval.isVisible(.pending, toViewer: "hiren", role: .owner, author: "rahul"))
        #expect(!LinkApproval.isVisible(.pending, toViewer: "meera", role: .viewer, author: "rahul"))
    }

    @Test func rejectedIsSeenByAuthorOnly() {
        #expect(LinkApproval.isVisible(.rejected, toViewer: "rahul", role: .contributor, author: "rahul"))
        #expect(!LinkApproval.isVisible(.rejected, toViewer: "hiren", role: .owner, author: "rahul"))
    }

    @Test func onlyModeratorsMovePendingLinks() {
        #expect(LinkApproval.canChange(.pending, to: .approved, role: .admin))
        #expect(LinkApproval.canChange(.pending, to: .rejected, role: .owner))
        #expect(!LinkApproval.canChange(.pending, to: .approved, role: .contributor))
    }

    @Test func approvedNeverGoesBackToPending() {
        #expect(!LinkApproval.canChange(.approved, to: .pending, role: .owner))
    }

    @Test func noPreviewIsFetchedUntilApproved() {
        #expect(!LinkApproval.shouldFetchPreview(.pending))
        #expect(!LinkApproval.shouldFetchPreview(.rejected))
        #expect(LinkApproval.shouldFetchPreview(.approved))
    }
}

// U-I: opening an invite link.
@MainActor
struct InviteValidatorTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func invite(role: FolderRole = .contributor, expiresIn: TimeInterval = 86_400, maxUses: Int = 1,
                used: Int = 0, active: Bool = true) -> Invite {
        Invite(role: role, expiresAt: now.addingTimeInterval(expiresIn), maxUses: maxUses, usedCount: used, isActive: active)
    }

    @Test func validInviteJoinsWithItsRole() {
        #expect(InviteValidator.outcome(for: invite(role: .viewer), now: now, isAlreadyMember: false,
                                        ownerApprovesNewPeople: false) == .join(as: .viewer))
    }

    @Test func expiredUsedUpOrOffCannotBeUsed() {
        for bad in [invite(expiresIn: -1), invite(maxUses: 1, used: 1), invite(active: false)] {
            #expect(InviteValidator.outcome(for: bad, now: now, isAlreadyMember: false,
                                            ownerApprovesNewPeople: false) == .cannotBeUsed)
        }
    }

    @Test func ownerApprovalTurnsJoinIntoRequest() {
        #expect(InviteValidator.outcome(for: invite(), now: now, isAlreadyMember: false,
                                        ownerApprovesNewPeople: true) == .requestToJoin(as: .contributor))
    }

    @Test func memberOpeningAgainJustOpensTheFolder() {
        #expect(InviteValidator.outcome(for: invite(used: 1), now: now, isAlreadyMember: true,
                                        ownerApprovesNewPeople: false) == .alreadyMember)
    }

    @Test func anInviteNeverMakesSomeoneOwner() {
        #expect(InviteValidator.outcome(for: invite(role: .owner), now: now, isAlreadyMember: false,
                                        ownerApprovesNewPeople: false) == .join(as: .admin))
    }
}

// U-U: links added to a shared folder.
@MainActor
struct URLSafetyTests {
    @Test func webLinksAreAllowed() {
        #expect(URLSafety.check("https://booking.com/hotel") == .allowed)
        #expect(URLSafety.check("http://a.com") == .allowed)
    }

    @Test(arguments: ["javascript:alert(1)", "tel:12345", "file:///etc/passwd", "ftp://a.com", "notaurl"])
    func otherSchemesAreRejected(text: String) {
        #expect(URLSafety.check(text) == .rejected(.notAWebLink))
    }

    @Test func overlongLinksAreRejected() {
        #expect(URLSafety.check("https://a.com/" + String(repeating: "x", count: 2040)) == .rejected(.tooLong))
    }

    @Test func plainHostIsShownAsIs() {
        #expect(URLSafety.displayHost(for: "https://www.Booking.com/x") == "www.booking.com")
    }

    @Test func nonASCIIHostIsShownAsPunycode() {
        #expect(URLSafety.displayHost(for: "https://münchen.de") == "xn--mnchen-3ya.de")
    }

    @Test func lookalikeLettersDoNotPassAsTheRealSite() {
        let shown = URLSafety.displayHost(for: "https://b\u{043E}\u{043E}king.com")
        #expect(shown.hasPrefix("xn--"))
        #expect(shown != "booking.com")
    }

    @Test func firstLinkFromASiteGetsAWarning() {
        #expect(URLSafety.isNewSite("free-goa-tickets.xyz", knownHosts: ["youtube.com", "booking.com"]))
        #expect(!URLSafety.isNewSite("www.youtube.com", knownHosts: ["youtube.com"]))
    }
}

// U-D: what one shared link stores online.
@MainActor
struct SharedLinkPayloadTests {
    let payload = SharedLinkPayload(url: "https://a.com", title: "A", addedByID: "hiren", status: .pending,
                                    createdAt: Date(timeIntervalSince1970: 0))

    @Test func storesExactlyFiveFields() {
        #expect(Set(payload.fields.keys) == ["savedLinkUrl", "title", "addedById", "status", "createdAt"])
    }

    @Test func statusIsStoredAsText() {
        #expect(payload.fields["status"] as? String == "pending")
    }
}
