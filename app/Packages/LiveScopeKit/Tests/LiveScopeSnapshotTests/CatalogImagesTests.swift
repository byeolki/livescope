import LiveScopeCore
@testable import LiveScopeUI
import Testing

struct CatalogImagesTests {
    @Test func `the crop cache keeps the most recently used crops and purges on demand`() throws {
        let bundle = try BrowserDetailSnapshotTests.bundle()
        let withCrops = bundle.catalog.features.filter { !$0.thumbs.isEmpty }.map(\.id)
        try #require(withCrops.count >= 3)
        let images = CatalogImages(bundle: bundle, cacheLimit: 2)
        _ = images.thumbnail(feature: withCrops[0])
        _ = images.thumbnail(feature: withCrops[1])
        _ = images.thumbnail(feature: withCrops[0])
        _ = images.thumbnail(feature: withCrops[2])
        #expect(images.cachedCount == 2, "the least recently used crop was evicted")
        #expect(images.purge() == 2)
        #expect(images.cachedCount == 0)
        #expect(images.thumbnail(feature: withCrops[0]) != nil, "a purged crop decodes again")
    }
}
