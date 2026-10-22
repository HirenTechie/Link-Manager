import ImageIO
import SwiftUI
import UIKit

/// Loads preview images from the App Group folder, downsampled to the size they are shown at,
/// and keeps the decoded images in memory so scrolling a long list stays smooth.
enum ThumbnailLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    static func image(forStored stored: String?, maxPixel: CGFloat) async -> UIImage? {
        guard let url = ThumbnailStore.fileURL(forStored: stored) else { return nil }
        let key = "\(url.lastPathComponent)@\(Int(maxPixel))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image = await Task.detached(priority: .utility) { downsample(url, maxPixel: maxPixel) }.value
        if let image { cache.setObject(image, forKey: key) }
        return image
    }

    nonisolated private static func downsample(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// A link's preview picture, or a quiet gray placeholder while there is none.
/// Pass `width: nil` to fill the available width (link detail).
struct ThumbnailView: View {
    let stored: String?
    var width: CGFloat? = 44
    var height: CGFloat = 44
    var cornerRadius: CGFloat = 10

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        placeholderBase
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    Image(systemName: "link")
                        .font(.system(size: min(min(width ?? height, height) * 0.4, 36), weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
            .task(id: stored) {
                let pixels = (width.map { max($0, height) } ?? 600) * displayScale
                let loaded = await ThumbnailLoader.image(forStored: stored, maxPixel: pixels)
                withAnimation(.easeOut(duration: 0.15)) { image = loaded }
            }
    }

    @ViewBuilder
    private var placeholderBase: some View {
        if let width {
            Color(.systemGray5).frame(width: width, height: height)
        } else {
            Color(.systemGray5).frame(maxWidth: .infinity).frame(height: height)
        }
    }
}
