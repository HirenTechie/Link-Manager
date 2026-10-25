import Foundation

/// A value and when it last changed, so two devices can be merged field by field.
nonisolated struct Stamped<Value: Equatable & Sendable>: Equatable, Sendable {
    var value: Value
    var changedAt: Date

    init(_ value: Value, at changedAt: Date) {
        self.value = value
        self.changedAt = changedAt
    }
}

nonisolated struct LinkVersion: Equatable, Sendable {
    var title: Stamped<String?>
    var isFavorite: Stamped<Bool>
    var categoryKey: Stamped<String?>
    var deletedAt: Date?
}

/// Settles a link changed on two devices.
nonisolated enum ConflictResolver {
    /// Deleting wins over editing. Otherwise each field keeps its latest change; on a tie the
    /// server's copy wins, because its times come from the server clock, not a phone's.
    /// Returns nil when the link is deleted.
    static func resolve(_ local: LinkVersion, _ server: LinkVersion,
                        existingCategoryKeys: Set<String>? = nil) -> LinkVersion? {
        if local.deletedAt != nil || server.deletedAt != nil { return nil }
        var result = LinkVersion(title: latest(local.title, server.title),
                                 isFavorite: latest(local.isFavorite, server.isFavorite),
                                 categoryKey: latest(local.categoryKey, server.categoryKey),
                                 deletedAt: nil)
        if let keys = existingCategoryKeys, let key = result.categoryKey.value, !keys.contains(key) {
            result.categoryKey.value = nil
        }
        return result
    }

    private static func latest<V: Equatable & Sendable>(_ local: Stamped<V>, _ server: Stamped<V>) -> Stamped<V> {
        local.changedAt > server.changedAt ? local : server
    }
}
