import Foundation

nonisolated enum SyncConnection: Sendable {
    case online, offline, serverError
}

/// The status line under "Sync automatically" on the Account screen.
nonisolated struct SyncStatus: Equatable, Sendable {
    enum Tone: Sendable { case good, waiting, attention, problem }
    enum Action: Sendable { case syncNow, tryAgain, tryNow }

    var text: String
    var tone: Tone
    var action: Action?

    /// - Parameter triedWhileOffline: the person tapped Sync now and the phone was offline.
    static func make(autoSync: Bool, connection: SyncConnection, pendingChanges: Int,
                     lastSynced: Date?, now: Date = Date(), triedWhileOffline: Bool = false) -> SyncStatus {
        let changes = pendingChanges == 1 ? "1 change" : "\(pendingChanges) changes"

        if autoSync {
            switch connection {
            case .offline:
                return SyncStatus(text: "Waiting for internet. Changes sync when you’re back online.", tone: .waiting, action: nil)
            case .serverError:
                return SyncStatus(text: "Couldn’t sync. Trying again in a few minutes.", tone: .problem, action: .tryNow)
            case .online where pendingChanges > 0:
                return SyncStatus(text: "Syncing \(changes)…", tone: .waiting, action: nil)
            case .online:
                return SyncStatus(text: "Up to date · synced \(ago(lastSynced, now: now))", tone: .good, action: nil)
            }
        }

        if pendingChanges == 0 {
            return SyncStatus(text: "Synced \(ago(lastSynced, now: now))", tone: .good, action: nil)
        }
        if triedWhileOffline && connection == .offline {
            return SyncStatus(text: "You’re offline. Try again when connected.", tone: .waiting, action: .tryAgain)
        }
        if triedWhileOffline && connection == .serverError {
            return SyncStatus(text: "Couldn’t sync. Try again in a few minutes.", tone: .problem, action: .tryAgain)
        }
        return SyncStatus(text: "\(changes) not synced", tone: .attention, action: .syncNow)
    }

    /// Turning automatic sync back on sends waiting changes straight away.
    static func shouldSyncWhenToggled(isOn: Bool, pendingChanges: Int) -> Bool {
        isOn && pendingChanges > 0
    }

    /// "just now", "2 min ago", "2 h ago", "2 days ago".
    static func ago(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "never" }
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h ago" }
        let days = Int(seconds / 86_400)
        return days == 1 ? "1 day ago" : "\(days) days ago"
    }
}
