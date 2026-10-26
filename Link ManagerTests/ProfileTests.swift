import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Link_Manager

@MainActor
final class FakeProfileStore: ProfileStore {
    var saved: [String: UserProfile] = [:]
    var failSave = false

    func load(userID: String) async throws -> UserProfile? { saved[userID] }

    func save(_ profile: UserProfile, userID: String) async throws {
        if failSave { throw URLError(.notConnectedToInternet) }
        saved[userID] = profile
    }
}

@MainActor
struct ProfileTests {
    let backend = FakeAuthBackend()
    let profiles = FakeProfileStore()
    let defaults = UserDefaults(suiteName: "ProfileTests-\(UUID().uuidString)")!

    private func signedInSession() async -> AccountSession {
        backend.nextResult = .success(AccountUser(id: "uid", displayName: "Hiren Google", method: .google))
        let session = AccountSession(backend: backend, defaults: defaults, profiles: profiles)
        await session.signIn(with: .google)
        return session
    }

    @Test func yourSavedNameAndPhotoReplaceTheSignInOnes() async {
        profiles.saved["uid"] = UserProfile(name: "Hiren L", photo: Data([1, 2, 3]))
        let session = await signedInSession()
        #expect(session.user?.displayName == "Hiren L")
        #expect(session.user?.photoData == Data([1, 2, 3]))
    }

    @Test func savingUpdatesTheAccountRightAway() async throws {
        let session = await signedInSession()
        try await session.saveProfile(name: "  New Name ", photo: .set(Data([9])))
        #expect(session.user?.displayName == "New Name")
        #expect(session.user?.photoData == Data([9]))
        #expect(profiles.saved["uid"] == UserProfile(name: "New Name", photo: Data([9])))
    }

    @Test func keepingThePhotoOnlyChangesTheName() async throws {
        profiles.saved["uid"] = UserProfile(name: "Old", photo: Data([7]))
        let session = await signedInSession()
        try await session.saveProfile(name: "New", photo: .keep)
        #expect(profiles.saved["uid"]?.photo == Data([7]))
    }

    @Test func removingThePhotoGoesBackToTheInitial() async throws {
        profiles.saved["uid"] = UserProfile(name: "Hiren", photo: Data([7]))
        let session = await signedInSession()
        try await session.saveProfile(name: "Hiren", photo: .remove)
        #expect(session.user?.photoData == nil)
        #expect(profiles.saved["uid"]?.photo == nil)
    }

    @Test func aBlankNameIsRefused() async {
        let session = await signedInSession()
        await #expect(throws: ProfileError.emptyName) { try await session.saveProfile(name: "   ", photo: .keep) }
        #expect(session.user?.displayName == "Hiren Google")
    }

    @Test func aFailedSaveChangesNothing() async {
        let session = await signedInSession()
        profiles.failSave = true
        await #expect(throws: (any Error).self) { try await session.saveProfile(name: "New", photo: .keep) }
        #expect(session.user?.displayName == "Hiren Google")
    }

    @Test func namesAreCappedAt30Characters() async throws {
        let session = await signedInSession()
        try await session.saveProfile(name: String(repeating: "a", count: 40), photo: .keep)
        #expect(session.user?.displayName?.count == 30)
    }
}

@MainActor
struct PhotoCropTests {
    @Test func aWidePhotoFillsTheCircleByItsHeight() {
        let rect = PhotoCrop.cropRect(imageSize: CGSize(width: 2000, height: 1000), viewport: 300, zoom: 1, offset: .zero)
        #expect(rect == CGRect(x: 500, y: 0, width: 1000, height: 1000))
    }

    @Test func zoomingInCropsASmallerPartOfTheMiddle() {
        let rect = PhotoCrop.cropRect(imageSize: CGSize(width: 1000, height: 1000), viewport: 300, zoom: 2, offset: .zero)
        #expect(rect == CGRect(x: 250, y: 250, width: 500, height: 500))
    }

    @Test func draggingRightShowsMoreOfTheLeft() {
        let rect = PhotoCrop.cropRect(imageSize: CGSize(width: 1000, height: 1000), viewport: 300, zoom: 2, offset: CGSize(width: 150, height: 0))
        #expect(rect.minX == 0)
    }

    @Test func thePhotoCanNeverBeDraggedOffTheCircle() {
        let clamped = PhotoCrop.clamp(offset: CGSize(width: 9999, height: -9999), imageSize: CGSize(width: 1000, height: 1000), viewport: 300, zoom: 2)
        #expect(clamped == CGSize(width: 150, height: -150))
        let none = PhotoCrop.clamp(offset: CGSize(width: 50, height: 50), imageSize: CGSize(width: 1000, height: 1000), viewport: 300, zoom: 1)
        #expect(none == .zero)
    }

    @Test func theResultIs150By150AndSmall() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
        }
        let data = try #require(PhotoCrop.render(image, viewport: 300, zoom: 1.5, offset: .zero))
        let result = try #require(UIImage(data: data))
        #expect(result.size.width * result.scale == 150)
        #expect(result.size.height * result.scale == 150)
        #expect(data.count < 60_000)
    }
}
