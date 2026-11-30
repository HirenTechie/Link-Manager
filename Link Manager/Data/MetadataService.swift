import Foundation
import LinkPresentation
import UniformTypeIdentifiers
import UIKit

struct LinkMetadata {
    let title: String?
    let imageData: Data?
    let url: URL
    let description: String?
}

class MetadataService {
    static let shared = MetadataService()
    
    private let provider = LPMetadataProvider()
    
    func fetchMetadata(for url: URL) async throws -> LinkMetadata {
        // Use a new provider instance per request if needed to avoid state issues, 
        // but shared instance is often fine. Apple recommends new instance for new request usually.
        let provider = LPMetadataProvider() 
        let metadata = try await provider.startFetchingMetadata(for: url)
        
        var imageData: Data?
        
        // YouTube's picture has a play button printed on it; the clean one lets the app draw its own.
        if let video = YouTubeVideo.id(from: url) {
            imageData = await Self.firstPicture(YouTubeVideo.pictureURLs(for: video))
        }
        if imageData == nil, let imageProvider = metadata.imageProvider {
            imageData = try? await loadData(from: imageProvider)
        }
        
        return LinkMetadata(
            title: metadata.title,
            imageData: imageData,
            url: metadata.url ?? url,
            description: nil // Native LPLinkMetadata doesn't expose description directly accessible
        )
    }
    
    /// The first address that answers with a picture.
    private static func firstPicture(_ urls: [URL]) async -> Data? {
        for url in urls {
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200, UIImage(data: data) != nil else { continue }
            return data
        }
        return nil
    }

    private func loadData(from provider: NSItemProvider) async throws -> Data? {
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            let item = try await provider.loadItem(forTypeIdentifier: UTType.image.identifier)
            if let data = item as? Data { return data }
            if let url = item as? URL { return try? Data(contentsOf: url) }
            if let image = item as? UIImage { return image.pngData() }
        }
        return nil
    }
    
    // Helper Methods
    func extractDomainName(from url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let components = host.components(separatedBy: ".")
        let ignoredSubdomains = ["www", "m", "mobile", "web", "app", "secure", "api", "shop", "store", "open", "music", "play"]
        
        for component in components {
            if !ignoredSubdomains.contains(component) {
                return component.capitalized
            }
        }
        return components.first?.capitalized
    }
    
    /// The host as people read it: "instagram.com" for https://www.instagram.com/reel/…
    nonisolated static func displayDomain(for url: URL) -> String? {
        guard var host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) {
            host.removeFirst(prefix.count)
        }
        return host
    }
}

/// A YouTube video's id, from any of the addresses YouTube shares.
nonisolated enum YouTubeVideo {
    static func id(from url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        let found: String?
        if host == "youtu.be" {
            found = parts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            if parts.first == "watch" {
                found = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
            } else if parts.count >= 2, ["shorts", "embed", "live"].contains(parts[0]) {
                found = parts[1]
            } else {
                found = nil
            }
        } else {
            found = nil
        }
        guard let found, found.count >= 6, found.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return found
    }

    /// The sharp 16:9 picture first, then a smaller one every video has.
    static func pictureURLs(for id: String) -> [URL] {
        ["maxresdefault", "mqdefault"].compactMap { URL(string: "https://i.ytimg.com/vi/\(id)/\($0).jpg") }
    }
}
