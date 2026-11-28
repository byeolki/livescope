import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers

struct SnapshotWriterTests {
    @Test func `review stills are written as JPEG at the rendered pixel size`() throws {
        let image = try Snapshot.render(Color.orange, size: CGSize(width: 40, height: 30), scheme: .light)
        let url = FileManager.default.temporaryDirectory.appending(path: "livescope-writer-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        try Snapshot.writeJPEG(image, to: url)

        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
        let written = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(written.width == image.width && written.height == image.height)
    }
}
