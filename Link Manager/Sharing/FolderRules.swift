import Foundation

nonisolated enum FolderRole: String, Sendable, CaseIterable {
    case owner, admin, contributor, viewer
}

/// Who can do what in a shared folder. Mirrors "Who can do what" on the SharedSpec board;
/// the server's security rules enforce the same table.
nonisolated struct FolderPermissions: Sendable {
    let role: FolderRole

    private var isModerator: Bool { role == .owner || role == .admin }

    var canSeeApprovedLinks: Bool { true }
    var canAddLinks: Bool { role != .viewer }
    var canEditOwnTitle: Bool { role != .viewer }
    var canEditAnyTitle: Bool { isModerator }
    /// Nobody: an approved link must never be swapped for a different address.
    var canChangeURL: Bool { false }
    var canApprove: Bool { isModerator }
    var canDeleteAnyLink: Bool { isModerator }
    var canInvite: Bool { isModerator }
    var canChangeSettings: Bool { role == .owner }
    /// The owner hands the folder over before leaving.
    var canLeave: Bool { role != .owner }

    /// Changing someone's role or removing them. Admins can't touch the owner.
    func canManage(_ other: FolderRole) -> Bool {
        switch role {
        case .owner: return other != .owner
        case .admin: return other != .owner
        case .contributor, .viewer: return false
        }
    }
}

nonisolated enum LinkStatus: String, Sendable {
    case pending, approved, rejected
}

/// Approval states for links in a shared folder.
nonisolated enum LinkApproval {
    static func initialStatus(role: FolderRole, folderRequiresApproval: Bool) -> LinkStatus {
        guard folderRequiresApproval else { return .approved }
        return FolderPermissions(role: role).canApprove ? .approved : .pending
    }

    /// Approved links are for everyone. Pending ones only for their author and moderators;
    /// rejected ones only for their author.
    static func isVisible(_ status: LinkStatus, toViewer viewer: String, role: FolderRole, author: String) -> Bool {
        switch status {
        case .approved: return true
        case .pending: return viewer == author || FolderPermissions(role: role).canApprove
        case .rejected: return viewer == author
        }
    }

    static func canChange(_ from: LinkStatus, to: LinkStatus, role: FolderRole) -> Bool {
        FolderPermissions(role: role).canApprove && from == .pending && to != .pending
    }

    /// Fetching a preview visits the site, which would show every member's IP address to
    /// whoever added it. So it waits until someone trusted has approved the link.
    static func shouldFetchPreview(_ status: LinkStatus) -> Bool {
        status == .approved
    }
}

nonisolated struct Invite: Sendable {
    var role: FolderRole
    var expiresAt: Date
    var maxUses: Int
    var usedCount: Int
    var isActive: Bool
}

nonisolated enum InviteOutcome: Equatable, Sendable {
    case join(as: FolderRole)
    case requestToJoin(as: FolderRole)
    case alreadyMember
    case cannotBeUsed
}

/// What opening an invite link does. The role always comes from the invite itself, never
/// from what the app asks for.
nonisolated enum InviteValidator {
    static func outcome(for invite: Invite, now: Date = Date(), isAlreadyMember: Bool,
                        ownerApprovesNewPeople: Bool) -> InviteOutcome {
        if isAlreadyMember { return .alreadyMember }
        guard invite.isActive, invite.expiresAt > now, invite.usedCount < invite.maxUses else { return .cannotBeUsed }
        let role: FolderRole = invite.role == .owner ? .admin : invite.role
        return ownerApprovesNewPeople ? .requestToJoin(as: role) : .join(as: role)
    }
}

/// What one shared link stores online. Everything else (domain, preview, favorite) stays on
/// each phone.
nonisolated struct SharedLinkPayload: Sendable {
    var url: String
    var title: String?
    var addedByID: String
    var status: LinkStatus
    var createdAt: Date

    var fields: [String: Any] {
        ["savedLinkUrl": url, "title": title ?? "", "addedById": addedByID,
         "status": status.rawValue, "createdAt": createdAt]
    }
}
