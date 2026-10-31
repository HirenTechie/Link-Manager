import FirestoreKit
import Foundation
import OSLog

/// The signed-in person's links and categories in Firestore:
/// `users/{uid}/links/{linkID}` and `users/{uid}/categories/{key}`. Only they can read or write
/// them (firebase/firestore.rules). A deleted item stays as `deleted: true` so other devices
/// learn about it.
@MainActor
final class FirestoreSyncStore: RemoteSyncStore {
    private var listeners: [ListenerRegistration] = []
    private let log = Logger(subsystem: "com.hiren.LinkManager", category: "Sync")

    private var db: Firestore { Firestore.firestore() }
    private func links(_ userID: String) -> CollectionReference {
        db.collection("users").document(userID).collection("links")
    }
    private func categories(_ userID: String) -> CollectionReference {
        db.collection("users").document(userID).collection("categories")
    }

    func fetchAll(userID: String) async throws -> SyncSnapshot {
        async let linkDocs = links(userID).getDocuments()
        async let categoryDocs = categories(userID).getDocuments()
        var snapshot = SyncSnapshot(links: [], categories: [])
        for doc in try await linkDocs.documents { Self.read(link: doc, into: &snapshot) }
        for doc in try await categoryDocs.documents { Self.read(category: doc, into: &snapshot) }
        return snapshot
    }

    func push(userID: String, changes: SyncLedger.Changes) async throws {
        var writes: [(DocumentReference, [String: Any])] = []
        for link in changes.upsertLinks {
            writes.append((links(userID).document(link.id.uuidString), Self.fields(link)))
        }
        for id in changes.deletedLinkIDs {
            writes.append((links(userID).document(id.uuidString), Self.tombstone))
        }
        for category in changes.upsertCategories {
            writes.append((categories(userID).document(Self.documentID(for: category.key)), Self.fields(category)))
        }
        for key in changes.deletedCategoryKeys {
            var tombstone = Self.tombstone
            tombstone["key"] = key
            writes.append((categories(userID).document(Self.documentID(for: key)), tombstone))
        }

        // A batch holds at most 500 writes.
        for start in stride(from: 0, to: writes.count, by: 400) {
            let batch = db.batch()
            for (ref, data) in writes[start..<min(start + 400, writes.count)] {
                batch.setData(data, forDocument: ref, merge: true)
            }
            try await batch.commit()
        }
    }

    func startListening(userID: String, onChange: @escaping @MainActor (SyncSnapshot) -> Void) {
        stopListening()
        listeners = [
            listen(to: links(userID), onChange: onChange) { doc, snapshot in Self.read(link: doc, into: &snapshot) },
            listen(to: categories(userID), onChange: onChange) { doc, snapshot in Self.read(category: doc, into: &snapshot) },
        ]
    }

    func stopListening() {
        listeners.forEach { $0.remove() }
        listeners = []
    }

    // MARK: - Listening

    /// Skips the first snapshot (sign-in already fetched everything) and this iPhone's own writes.
    private func listen(to collection: CollectionReference,
                        onChange: @escaping @MainActor (SyncSnapshot) -> Void,
                        read: @escaping (DocumentSnapshot, inout SyncSnapshot) -> Void) -> ListenerRegistration {
        var isFirst = true
        let log = self.log
        return collection.addSnapshotListener { snapshot, error in
            if let error { log.error("Listen failed: \(error.localizedDescription, privacy: .public)") }
            guard let snapshot, !snapshot.metadata.hasPendingWrites else { return }
            if isFirst { isFirst = false; return }
            var changes = SyncSnapshot(links: [], categories: [])
            for change in snapshot.documentChanges {
                if change.type == .removed {
                    if let id = UUID(uuidString: change.document.documentID) { changes.deletedLinkIDs.insert(id) }
                } else {
                    read(change.document, &changes)
                }
            }
            MainActor.assumeIsolated { onChange(changes) }
        }
    }

    // MARK: - Converting

    private static let tombstone: [String: Any] = ["deleted": true, "updatedAt": FieldValue.serverTimestamp()]

    static func fields(_ link: SyncLink) -> [String: Any] {
        ["url": link.url, "title": link.title ?? NSNull(), "note": link.note ?? NSNull(),
         "categoryKey": link.categoryKey ?? NSNull(), "isFavorite": link.isFavorite,
         // No `deleted` here: a late edit must never undo a delete from another device.
         "savedAt": Timestamp(date: link.savedAt),
         "updatedAt": FieldValue.serverTimestamp()]
    }

    static func fields(_ category: SyncCategory) -> [String: Any] {
        ["key": category.key, "name": category.name, "symbolName": category.symbolName ?? NSNull(),
         "colorName": category.colorName ?? NSNull(), "sortOrder": category.sortOrder,
         "builtInKey": category.builtInKey ?? NSNull(), "deleted": false,
         "updatedAt": FieldValue.serverTimestamp()]
    }

    private static func read(link doc: DocumentSnapshot, into snapshot: inout SyncSnapshot) {
        guard let id = UUID(uuidString: doc.documentID), let data = doc.data() else { return }
        if data["deleted"] as? Bool == true {
            snapshot.deletedLinkIDs.insert(id)
            return
        }
        guard let url = data["url"] as? String else { return }
        snapshot.links.append(SyncLink(
            id: id, url: url, title: data["title"] as? String,
            categoryKey: data["categoryKey"] as? String,
            isFavorite: data["isFavorite"] as? Bool ?? false,
            savedAt: (data["savedAt"] as? Timestamp)?.dateValue() ?? Date(timeIntervalSince1970: 0),
            note: data["note"] as? String))
    }

    private static func read(category doc: DocumentSnapshot, into snapshot: inout SyncSnapshot) {
        guard let data = doc.data(), let key = data["key"] as? String else { return }
        if data["deleted"] as? Bool == true {
            snapshot.deletedCategoryKeys.insert(key)
            return
        }
        snapshot.categories.append(SyncCategory(
            key: key, name: data["name"] as? String ?? "",
            symbolName: data["symbolName"] as? String, colorName: data["colorName"] as? String,
            sortOrder: data["sortOrder"] as? Int ?? 0, builtInKey: data["builtInKey"] as? String))
    }

    /// Category keys can hold "/" (it's in names), which Firestore IDs can't.
    static func documentID(for key: String) -> String {
        key.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "/", with: "%2F")
    }
}
