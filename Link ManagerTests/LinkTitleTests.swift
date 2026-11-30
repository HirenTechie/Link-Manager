import Foundation
import Testing
@testable import Link_Manager

/// Long page titles carry the site's name and extra labels; the site already shows under the
/// title, so they're trimmed (canvas: Link detail).
struct LinkTitleTests {
    @Test func theSiteNameAtTheEndIsDropped() {
        #expect(LinkTitle.clean("Paneer tikka in 10 minutes - YouTube", site: "youtube.com") == "Paneer tikka in 10 minutes")
        #expect(LinkTitle.clean("Budget running shoes | Myntra", site: "myntra.com") == "Budget running shoes")
        #expect(LinkTitle.clean("How UPI works — The Hindu", site: "thehindu.com") == "How UPI works")
    }

    @Test func theSiteNameAtTheStartIsDropped() {
        #expect(LinkTitle.clean("YouTube - Paneer tikka in 10 minutes", site: "youtube.com") == "Paneer tikka in 10 minutes")
    }

    @Test func linkedInPostsKeepOnlyTheirHeadline() {
        let title = "Designing for iPhone Duo: Tips for Enterprise Apps | Shraddha Wankhade posted on the topic | LinkedIn"
        #expect(LinkTitle.clean(title, site: "linkedin.com") == "Designing for iPhone Duo: Tips for Enterprise Apps")
    }

    @Test func pipeSectionsAfterTheHeadlineAreDropped() {
        #expect(LinkTitle.clean("Monsoon trek guide | Travel | Lonely Planet", site: "lonelyplanet.com") == "Monsoon trek guide")
    }

    @Test func dashesInsideATitleStay() {
        #expect(LinkTitle.clean("Paneer tikka - easy weeknight recipe", site: "example.com") == "Paneer tikka - easy weeknight recipe")
        #expect(LinkTitle.clean("Spider-Man trailer", site: "youtube.com") == "Spider-Man trailer")
    }

    @Test func aTitleThatIsOnlyTheSiteIsKept() {
        #expect(LinkTitle.clean("YouTube", site: "youtube.com") == "YouTube")
        #expect(LinkTitle.clean("  Jigrra  ", site: "youtube.com") == "Jigrra")
    }
}

/// YouTube's own picture has a play button printed on it, which grows when the picture fills
/// a big space. The clean one has none, so the app draws its own (canvas: Link detail).
struct YouTubeVideoTests {
    @Test func findsTheVideoInEveryKindOfAddress() {
        #expect(YouTubeVideo.id(from: URL(string: "https://www.youtube.com/watch?v=_hjWm7MSV8k")!) == "_hjWm7MSV8k")
        #expect(YouTubeVideo.id(from: URL(string: "https://m.youtube.com/watch?feature=share&v=_hjWm7MSV8k")!) == "_hjWm7MSV8k")
        #expect(YouTubeVideo.id(from: URL(string: "https://youtu.be/_hjWm7MSV8k?si=abc")!) == "_hjWm7MSV8k")
        #expect(YouTubeVideo.id(from: URL(string: "https://youtube.com/shorts/_hjWm7MSV8k")!) == "_hjWm7MSV8k")
    }

    @Test func otherAddressesAreNotVideos() {
        #expect(YouTubeVideo.id(from: URL(string: "https://www.youtube.com/@channel")!) == nil)
        #expect(YouTubeVideo.id(from: URL(string: "https://notyoutube.com/watch?v=_hjWm7MSV8k")!) == nil)
        #expect(YouTubeVideo.id(from: URL(string: "https://youtu.be/")!) == nil)
    }

    @Test func cleanPicturesBestFirst() {
        #expect(YouTubeVideo.pictureURLs(for: "abc").map(\.absoluteString) == [
            "https://i.ytimg.com/vi/abc/maxresdefault.jpg", "https://i.ytimg.com/vi/abc/mqdefault.jpg",
        ])
    }
}
