import CoreGraphics
import ImageIO
import LiveScopeCore

/// Decodes catalog thumbnails on demand and keeps them, shared by the rail and the inspector.
public final class CatalogImages {
    private let bundle: CatalogBundle
    private var cache: [Key: CGImage?] = [:]

    private struct Key: Hashable {
        let feature: Int
        let index: Int
    }

    public init(bundle: CatalogBundle) {
        self.bundle = bundle
    }

    public func thumbnail(feature: Int, index: Int = 0) -> CGImage? {
        let key = Key(feature: feature, index: index)
        if let cached = cache[key] { return cached }
        let image = bundle.thumbnailData(feature: feature, index: index).flatMap { data -> CGImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        cache[key] = image
        return image
    }

    /// Up to `limit` crops of `feature`, in catalog order.
    public func thumbnails(feature: Int, limit: Int) -> [CGImage] {
        (0..<min(limit, bundle.catalog.features[feature].thumbs.count)).compactMap { thumbnail(feature: feature, index: $0) }
    }
}
