import FirestoreKit
import Foundation
import UIKit

/// The name and photo you chose for yourself. They replace the ones from Google or Apple, and
/// people in shared folders see them. The photo is a 150 × 150 JPEG, small enough to live in
/// your own Firestore document (`users/{uid}`), so it needs no separate file storage.
nonisolated struct UserProfile: Equatable, Sendable {
    var name: String?
    var photo: Data?
}

nonisolated enum ProfileError: Error, Equatable {
    case emptyName
}

/// What Save does with the photo.
nonisolated enum PhotoChange: Equatable, Sendable {
    case keep, remove
    case set(Data)
}

/// Where the profile lives. `FirestoreProfileStore` in the app, a fake in tests.
@MainActor
protocol ProfileStore: AnyObject {
    func load(userID: String) async throws -> UserProfile?
    func save(_ profile: UserProfile, userID: String) async throws
}

@MainActor
final class FirestoreProfileStore: ProfileStore {
    private func document(_ userID: String) -> DocumentReference {
        Firestore.firestore().collection("users").document(userID)
    }

    func load(userID: String) async throws -> UserProfile? {
        let snapshot = try await document(userID).getDocument()
        guard let data = snapshot.data() else { return nil }
        return UserProfile(name: data["displayName"] as? String, photo: data["photo"] as? Data)
    }

    func save(_ profile: UserProfile, userID: String) async throws {
        try await document(userID).setData([
            "displayName": profile.name ?? NSNull(),
            "photo": profile.photo ?? NSNull(),
            "updatedAt": FieldValue.serverTimestamp(),
        ], merge: true)
    }
}

/// The circle cropper's maths: what part of the photo is inside the circle, and the 150 × 150
/// picture that comes out.
enum PhotoCrop {
    static let outputSide: CGFloat = 150
    static let maxZoom: CGFloat = 5

    /// The scale at which the photo just covers the circle (zoom 1).
    static func baseScale(imageSize: CGSize, viewport: CGFloat) -> CGFloat {
        max(viewport / imageSize.width, viewport / imageSize.height)
    }

    /// Keeps the photo covering the whole circle, however far it's dragged.
    static func clamp(offset: CGSize, imageSize: CGSize, viewport: CGFloat, zoom: CGFloat) -> CGSize {
        let scale = baseScale(imageSize: imageSize, viewport: viewport) * zoom
        let maxX = max(0, (imageSize.width * scale - viewport) / 2)
        let maxY = max(0, (imageSize.height * scale - viewport) / 2)
        return CGSize(width: min(max(offset.width, -maxX), maxX), height: min(max(offset.height, -maxY), maxY))
    }

    /// The square of the photo (in its own pixels) that shows inside the circle.
    static func cropRect(imageSize: CGSize, viewport: CGFloat, zoom: CGFloat, offset: CGSize) -> CGRect {
        let scale = baseScale(imageSize: imageSize, viewport: viewport) * zoom
        let side = viewport / scale
        let offset = clamp(offset: offset, imageSize: imageSize, viewport: viewport, zoom: zoom)
        let x = imageSize.width / 2 - side / 2 - offset.width / scale
        let y = imageSize.height / 2 - side / 2 - offset.height / scale
        return CGRect(x: x, y: y, width: side, height: side)
    }

    /// The cropped picture as a 150 × 150 JPEG.
    static func render(_ image: UIImage, viewport: CGFloat, zoom: CGFloat, offset: CGSize) -> Data? {
        let crop = cropRect(imageSize: image.size, viewport: viewport, zoom: zoom, offset: offset)
        let factor = outputSide / crop.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let output = UIGraphicsImageRenderer(size: CGSize(width: outputSide, height: outputSide), format: format).image { _ in
            // `draw(in:)` respects the photo's orientation, so a portrait photo isn't turned.
            image.draw(in: CGRect(x: -crop.minX * factor, y: -crop.minY * factor,
                                  width: image.size.width * factor, height: image.size.height * factor))
        }
        return output.jpegData(compressionQuality: 0.8)
    }
}
