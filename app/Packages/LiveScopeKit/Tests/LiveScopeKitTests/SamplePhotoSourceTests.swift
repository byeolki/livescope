import CoreVideo
import Foundation
import LiveScopeEngine
import Testing

struct SamplePhotoSourceTests {
    let photo = TestArtifacts.fixturesDirectory.appending(path: "frame.jpg")

    @Test func `start delivers the selected photo as an upright BGRA frame`() async throws {
        let source = SamplePhotoSource(photoURLs: [photo, photo])
        var frames = source.frames.makeAsyncIterator()
        var statuses = source.statusUpdates.makeAsyncIterator()
        await source.start()
        #expect(await statuses.next() == .running)
        let frame = try #require(await frames.next())
        #expect(CVPixelBufferGetWidth(frame.pixelBuffer) == 1280 && CVPixelBufferGetHeight(frame.pixelBuffer) == 720)
        #expect(CVPixelBufferGetPixelFormatType(frame.pixelBuffer) == kCVPixelFormatType_32BGRA)
        #expect(!frame.isMirroredForDisplay)
    }

    @Test func `selecting another photo delivers it and out-of-range selections are ignored`() async throws {
        let source = SamplePhotoSource(photoURLs: [photo, photo])
        var frames = source.frames.makeAsyncIterator()
        source.select(1)
        #expect(source.selection == 1)
        #expect(await frames.next() != nil)
        source.select(5)
        #expect(source.selection == 1)
    }

    @Test func `no photos reports unavailable with a reason`() async {
        let source = SamplePhotoSource(photoURLs: [])
        var statuses = source.statusUpdates.makeAsyncIterator()
        await source.start()
        #expect(await statuses.next() == .unavailable(reason: "No sample photos are bundled."))
    }
}
