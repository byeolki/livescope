import CoreVideo
import IOSurface
import LiveScopeEngine
import Testing

struct PreprocessorTests {
    /// Outside the centre square the frame is pure red; inside, blue ramps with x and green with y.
    let landscape = PixelBuffers.make(width: 1280, height: 720) { x, y in
        guard x >= 280, x < 1000 else { return (0, 0, 255) }
        return (UInt8((Double(x - 280) * 255 / 719).rounded()), UInt8((Double(y) * 255 / 719).rounded()), 0)
    }

    @Test func `centre square is cropped and scaled to 224`() throws {
        let preprocessor = try Preprocessor(outputSide: 224)
        let output = try preprocessor.process(landscape)
        #expect(CVPixelBufferGetWidth(output) == 224 && CVPixelBufferGetHeight(output) == 224)
        #expect(CVPixelBufferGetPixelFormatType(output) == kCVPixelFormatType_32BGRA)

        var worst = 0.0
        for y in stride(from: 3, to: 221, by: 7) {
            for x in stride(from: 3, to: 221, by: 7) {
                let (b, g, r, _) = PixelBuffers.pixel(output, x: x, y: y)
                let expectedB = ((Double(x) + 0.5) * 720 / 224 - 0.5) * 255 / 719
                let expectedG = ((Double(y) + 0.5) * 720 / 224 - 0.5) * 255 / 719
                worst = max(worst, abs(Double(b) - expectedB), abs(Double(g) - expectedG))
                #expect(r == 0, "red from outside the square leaked in at (\(x), \(y))")
            }
        }
        #expect(worst <= 2, "max channel error \(worst) / 255")
    }

    @Test func `portrait buffers crop vertically`() throws {
        let portrait = PixelBuffers.make(width: 720, height: 1280) { _, y in y >= 280 && y < 1000 ? (200, 0, 0) : (0, 0, 255) }
        let output = try Preprocessor(outputSide: 196).process(portrait)
        #expect(CVPixelBufferGetWidth(output) == 196)
        for (x, y) in [(0, 0), (195, 195), (98, 0), (98, 195)] {
            let (b, _, r, _) = PixelBuffers.pixel(output, x: x, y: y)
            #expect(b == 200 && r == 0)
        }
    }

    @Test func `pool reuses its buffers instead of allocating per frame`() throws {
        let preprocessor = try Preprocessor(outputSide: 224)
        var surfaces = Set<IOSurfaceID>()
        for _ in 0..<30 {
            let output = try preprocessor.process(landscape)
            surfaces.insert(IOSurfaceGetID(CVPixelBufferGetIOSurface(output)!.takeUnretainedValue()))
        }
        #expect(surfaces.count <= Preprocessor.poolSize)
    }

    @Test func `a fourth retained buffer is refused`() throws {
        let preprocessor = try Preprocessor(outputSide: 224)
        let held = try (0..<Preprocessor.poolSize).map { _ in try preprocessor.process(landscape) }
        #expect(throws: Preprocessor.Failure.poolExhausted) { try preprocessor.process(landscape) }
        _ = held
    }

    @Test func `non-BGRA input is rejected`() throws {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, nil, &buffer)
        #expect(throws: Preprocessor.Failure.unsupportedPixelFormat(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)) {
            try Preprocessor(outputSide: 224).process(buffer!)
        }
    }
}
