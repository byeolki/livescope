import Accelerate
import CoreVideo
import LiveScopeCore

/// Crops the centred square of a BGRA camera buffer and scales it to the model's input side (05 section 2).
///
/// Output buffers come from a pool of `poolSize` IOSurface-backed buffers; when all are in use the frame is
/// refused rather than allocating, which is the engine's back-pressure signal.
public final class Preprocessor {
    public static let poolSize = 3

    public enum Failure: Error, Equatable, Sendable {
        case unsupportedPixelFormat(OSType)
        case poolExhausted
        case coreVideo(CVReturn)
        case vImage(vImage_Error)
    }

    public let outputSide: Int
    private let pool: CVPixelBufferPool
    private let auxAttributes: CFDictionary

    /// - Throws: `Failure.coreVideo` when the pool cannot be created.
    public init(outputSide: Int) throws(Failure) {
        self.outputSide = outputSide
        let poolAttributes: [CFString: Any] = [kCVPixelBufferPoolMinimumBufferCountKey: Self.poolSize]
        let bufferAttributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: outputSide,
            kCVPixelBufferHeightKey: outputSide,
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any]() as CFDictionary,
            kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var created: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(nil, poolAttributes as CFDictionary, bufferAttributes as CFDictionary, &created)
        guard status == kCVReturnSuccess, let created else { throw .coreVideo(status) }
        pool = created
        auxAttributes = [kCVPixelBufferPoolAllocationThresholdKey: Self.poolSize] as CFDictionary
    }

    /// Crops and scales `source` (32BGRA, any size) into a pooled `outputSide` square buffer.
    /// - Throws: `Failure.poolExhausted` when `poolSize` outputs are still retained elsewhere.
    public func process(_ source: CVPixelBuffer) throws(Failure) -> CVPixelBuffer {
        let format = CVPixelBufferGetPixelFormatType(source)
        guard format == kCVPixelFormatType_32BGRA else { throw .unsupportedPixelFormat(format) }

        var output: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, auxAttributes, &output)
        if status == kCVReturnWouldExceedAllocationThreshold { throw .poolExhausted }
        guard status == kCVReturnSuccess, let output else { throw .coreVideo(status) }

        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(output, [])
        defer {
            CVPixelBufferUnlockBaseAddress(output, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }

        let square = PatchGrid.analysedSquare(width: CVPixelBufferGetWidth(source), height: CVPixelBufferGetHeight(source))
        let rowBytes = CVPixelBufferGetBytesPerRow(source)
        let origin = CVPixelBufferGetBaseAddress(source)!
            .advanced(by: Int(square.minY) * rowBytes + Int(square.minX) * 4)
        var sourceView = vImage_Buffer(data: origin, height: vImagePixelCount(square.height), width: vImagePixelCount(square.width), rowBytes: rowBytes)
        var destination = vImage_Buffer(
            data: CVPixelBufferGetBaseAddress(output), height: vImagePixelCount(outputSide), width: vImagePixelCount(outputSide),
            rowBytes: CVPixelBufferGetBytesPerRow(output))
        // High-quality (Lanczos5) resampling: with the default kernel one fixture patch reached only cosine 0.984
        // against the PIL-Lanczos reference rows, because attention spreads edge differences to other tokens;
        // the high-quality kernel costs +0.008 ms on the M4 Pro (w1-app report).
        let error = vImageScale_ARGB8888(&sourceView, &destination, nil, vImage_Flags(kvImageHighQualityResampling))
        guard error == kvImageNoError else { throw .vImage(error) }
        return output
    }
}
