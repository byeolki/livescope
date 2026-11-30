import CoreGraphics
import ImageIO
import LiveScopeCore

/// Decodes catalog thumbnails on demand and keeps the most recent ones, shared by the rail, inspector, browser and
/// detail. The cache is bounded: scrolling S3 through thousands of features must not keep every crop decoded.
public final class CatalogImages {
    /// About 10 MB of 80 px RGBA crops: every screen's visible crops, several times over.
    public static let cacheLimit = 400

    private let bundle: CatalogBundle
    private var cache: [Key: CGImage?] = [:]
    /// Keys from least to most recently used.
    private var recency: [Key] = []

    private struct Key: Hashable {
        let feature: Int
        let index: Int
    }

    private let cacheLimit: Int

    public init(bundle: CatalogBundle, cacheLimit: Int = CatalogImages.cacheLimit) {
        precondition(cacheLimit > 0, "the cache must hold at least one crop")
        self.bundle = bundle
        self.cacheLimit = cacheLimit
    }

    /// Decoded crops currently held.
    public var cachedCount: Int { cache.count }

    public func thumbnail(feature: Int, index: Int = 0) -> CGImage? {
        let key = Key(feature: feature, index: index)
        if let cached = cache[key] {
            touch(key)
            return cached
        }
        let image = bundle.thumbnailData(feature: feature, index: index).flatMap { data -> CGImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        cache[key] = image
        recency.append(key)
        if recency.count > cacheLimit {
            cache[recency.removeFirst()] = nil
        }
        return image
    }

    /// Up to `limit` crops of `feature`, in catalog order.
    public func thumbnails(feature: Int, limit: Int) -> [CGImage] {
        (0..<min(limit, bundle.catalog.features[feature].thumbs.count)).compactMap { thumbnail(feature: feature, index: $0) }
    }

    /// Drops every decoded crop (memory warning); they decode again when next shown.
    /// - Returns: how many were dropped.
    @discardableResult
    public func purge() -> Int {
        let count = cache.count
        cache.removeAll()
        recency.removeAll()
        return count
    }

    private func touch(_ key: Key) {
        guard let position = recency.lastIndex(of: key), position != recency.count - 1 else { return }
        recency.remove(at: position)
        recency.append(key)
    }
}
