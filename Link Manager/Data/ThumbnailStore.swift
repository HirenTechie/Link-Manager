import Foundation

/// Preview images live in the App Group folder. Records store only the file name, so a moved
/// container path never breaks them; older records that stored a full file URL still resolve.
enum ThumbnailStore {
    static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PersistenceController.appGroupIdentifier)
    }

    /// Writes the image and returns the file name to store on the record.
    static func save(_ data: Data, name: String, in directory: URL? = directory) -> String? {
        guard let directory else { return nil }
        let fileName = name + ".png"
        do {
            try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
            return fileName
        } catch {
            print("ThumbnailStore: failed to save \(fileName) — \(error)")
            return nil
        }
    }

    /// Accepts a stored file name ("thumb_….png") or a legacy absolute "file:///…/thumb_….png".
    static func fileURL(forStored value: String?, in directory: URL? = directory) -> URL? {
        guard let value, !value.isEmpty, let directory else { return nil }
        let fileName = value.hasPrefix("file://") ? (URL(string: value)?.lastPathComponent ?? "") : value
        guard !fileName.isEmpty, !fileName.contains("/") else { return nil }
        return directory.appendingPathComponent(fileName)
    }
}
