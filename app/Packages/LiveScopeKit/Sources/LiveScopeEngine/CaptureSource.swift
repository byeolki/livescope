import CoreVideo
import Foundation

/// One upright BGRA frame from a capture source.
public struct CapturedFrame: @unchecked Sendable {
    // CVPixelBuffer is an immutable-after-capture CF object; the source never writes to a delivered buffer.
    public let pixelBuffer: CVPixelBuffer
    /// Host time in seconds.
    public let timestamp: Double
    /// True when the display should mirror the frame (Mac webcam); the model always sees it unmirrored.
    public let isMirroredForDisplay: Bool

    public init(pixelBuffer: CVPixelBuffer, timestamp: Double, isMirroredForDisplay: Bool) {
        self.pixelBuffer = pixelBuffer
        self.timestamp = timestamp
        self.isMirroredForDisplay = isMirroredForDisplay
    }
}

/// Availability of a capture source, mapped by the UI onto S1 states.
public enum CaptureStatus: Equatable, Sendable {
    case idle
    case running
    case denied
    /// No camera, camera in use elsewhere, or session interrupted; `reason` is shown when known.
    case unavailable(reason: String?)
}

/// A source of frames: the camera or the sample photos. Tests use fakes; no test touches a real camera.
public protocol CaptureSource: AnyObject, Sendable {
    /// Newest-frame-only stream: while the consumer is busy, older frames are dropped (05 section 3).
    var frames: AsyncStream<CapturedFrame> { get }
    var statusUpdates: AsyncStream<CaptureStatus> { get }
    func start() async
    func stop() async
}

/// Produces a newest-only frame stream and an unbounded status stream with their continuations.
public struct CaptureStreams: Sendable {
    public let frames: AsyncStream<CapturedFrame>
    public let frameContinuation: AsyncStream<CapturedFrame>.Continuation
    public let statusUpdates: AsyncStream<CaptureStatus>
    public let statusContinuation: AsyncStream<CaptureStatus>.Continuation

    public init() {
        (frames, frameContinuation) = AsyncStream.makeStream(of: CapturedFrame.self, bufferingPolicy: .bufferingNewest(1))
        (statusUpdates, statusContinuation) = AsyncStream.makeStream(of: CaptureStatus.self)
    }
}
