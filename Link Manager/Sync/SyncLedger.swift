import Foundation

/// Links and categories, plus what was deleted. Used for this iPhone, the account and changes
/// arriving from other devices.
nonisolated struct SyncSnapshot: Equatable, Sendable {
    var links: [SyncLink]
    var categories: [SyncCategory]
    var deletedLinkIDs: Set<UUID> = []
    var deletedCategoryKeys: Set<String> = []
}

/// Remembers what everything looked like at the last sync, so the changes since then can be found
/// without touching the Core Data model. Links saved by the Share Extension count too.
nonisolated struct SyncLedger: Codable, Equatable, Sendable {
    struct Changes: Equatable, Sendable {
        var upsertLinks: [SyncLink] = []
        var deletedLinkIDs: [UUID] = []
        var upsertCategories: [SyncCategory] = []
        var deletedCategoryKeys: [String] = []

        /// What "5 changes not synced" counts.
        var count: Int { upsertLinks.count + deletedLinkIDs.count + upsertCategories.count + deletedCategoryKeys.count }
    }

    private var linkPrints: [String: String] = [:]
    private var categoryPrints: [String: String] = [:]
    private(set) var lastSynced: Date?

    func changes(links: [SyncLink], categories: [SyncCategory]) -> Changes {
        let linkIDs = Set(links.map(\.id.uuidString))
        let categoryKeys = Set(categories.map(\.key))
        return Changes(
            upsertLinks: links.filter { linkPrints[$0.id.uuidString] != Self.print($0) },
            deletedLinkIDs: linkPrints.keys.filter { !linkIDs.contains($0) }.sorted().compactMap(UUID.init),
            upsertCategories: categories.filter { categoryPrints[$0.key] != Self.print($0) },
            deletedCategoryKeys: categoryPrints.keys.filter { !categoryKeys.contains($0) }.sorted()
        )
    }

    /// After a full sync: this is now what both sides hold.
    mutating func record(links: [SyncLink], categories: [SyncCategory], at date: Date) {
        linkPrints = Dictionary(links.map { ($0.id.uuidString, Self.print($0)) }, uniquingKeysWith: { _, last in last })
        categoryPrints = Dictionary(categories.map { ($0.key, Self.print($0)) }, uniquingKeysWith: { _, last in last })
        lastSynced = date
    }

    /// After applying changes from another device.
    mutating func mark(_ snapshot: SyncSnapshot, at date: Date) {
        for link in snapshot.links { linkPrints[link.id.uuidString] = Self.print(link) }
        for category in snapshot.categories { categoryPrints[category.key] = Self.print(category) }
        for id in snapshot.deletedLinkIDs { linkPrints[id.uuidString] = nil }
        for key in snapshot.deletedCategoryKeys { categoryPrints[key] = nil }
        lastSynced = date
    }

    // MARK: Storage, one ledger per account

    static func load(for userID: String, from defaults: UserDefaults) -> SyncLedger {
        guard let data = defaults.data(forKey: key(userID)),
              let ledger = try? JSONDecoder().decode(SyncLedger.self, from: data) else { return SyncLedger() }
        return ledger
    }

    func save(for userID: String, in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key(userID)) }
    }

    static func forget(for userID: String, in defaults: UserDefaults) {
        defaults.removeObject(forKey: key(userID))
    }

    private static func key(_ userID: String) -> String { "sync.ledger.\(userID)" }

    // MARK: Fingerprints

    /// Times are rounded to the millisecond so a trip through Firestore doesn't look like a change.
    static func print(_ link: SyncLink) -> String {
        [URLKey.make(link.url), link.title ?? "", link.note ?? "", link.categoryKey ?? "",
         link.isFavorite ? "1" : "0", String(Int((link.savedAt.timeIntervalSince1970 * 1000).rounded()))]
            .joined(separator: "\u{1F}")
    }

    static func print(_ category: SyncCategory) -> String {
        [category.name, category.symbolName ?? "", category.colorName ?? "", String(category.sortOrder),
         category.builtInKey ?? ""]
            .joined(separator: "\u{1F}")
    }
}
