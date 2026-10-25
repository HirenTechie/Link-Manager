import CoreData
import Foundation
import Testing
@testable import Link_Manager

@MainActor
struct MetadataBackfillTests {
    let env = TestStore()

    @Test func linkWithoutTitleNeedsEverything() {
        env.makeLink("https://a.com")
        let work = MetadataBackfill.pending(in: env.context, tried: [])
        #expect(work.untitled.count == 1)
        #expect(work.withoutPicture.isEmpty)
    }

    /// A link from another device has its title but no picture: fetch only the picture.
    @Test func syncedLinkWithTitleNeedsOnlyItsPicture() {
        env.makeLink("https://a.com").title = "From iPad"
        let work = MetadataBackfill.pending(in: env.context, tried: [])
        #expect(work.untitled.isEmpty)
        #expect(work.withoutPicture.count == 1)
    }

    @Test func linkWithPictureNeedsNothing() {
        let link = env.makeLink("https://a.com")
        link.title = "Done"
        link.thumbIconUrl = "thumb_a.jpg"
        let work = MetadataBackfill.pending(in: env.context, tried: [])
        #expect(work.untitled.isEmpty && work.withoutPicture.isEmpty)
    }

    /// A site with no picture is asked once, not on every sync.
    @Test func pictureIsTriedOnlyOnce() {
        let link = env.makeLink("https://no-picture.com")
        link.title = "No picture"
        let tried: Set<String> = [link.id!.uuidString]
        #expect(MetadataBackfill.pending(in: env.context, tried: tried).withoutPicture.isEmpty)
    }
}
