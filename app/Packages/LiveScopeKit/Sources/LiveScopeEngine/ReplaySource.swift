import Foundation

/// A camera stand-in for simulators and benchmarks: replays photos as a paced frame stream (QA `-livescopeReplay`).
/// Each photo is shown for `secondsPerPhoto`, frames go out every `1 / framesPerSecond` with fresh timestamps, and the
/// newest-only stream drops what the consumer cannot take, exactly like the camera (05 section 3).
public final class ReplaySource: CaptureSource, @unchecked Sendable {
    // `task` and `delivered` are guarded by `lock`; the streams are thread-safe.
    private let photoURLs: [URL]
    private let framesPerSecond: Double
    private let secondsPerPhoto: Double
    private let streams = CaptureStreams()
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var delivered = 0

    public var frames: AsyncStream<CapturedFrame> { streams.frames }
    public var statusUpdates: AsyncStream<CaptureStatus> { streams.statusUpdates }

    /// Frames handed to the stream so far (the consumer may have dropped some).
    public var deliveredCount: Int { lock.withLock { delivered } }

    public init(photoURLs: [URL], framesPerSecond: Double = 30, secondsPerPhoto: Double = 4) {
        precondition(framesPerSecond > 0 && secondsPerPhoto > 0, "rates must be positive")
        self.photoURLs = photoURLs
        self.framesPerSecond = framesPerSecond
        self.secondsPerPhoto = secondsPerPhoto
    }

    public func start() async {
        let source = SamplePhotoSource(photoURLs: photoURLs)
        let photos = photoURLs.indices.compactMap { try? source.frame(at: $0).pixelBuffer }
        guard !photos.isEmpty else {
            streams.statusContinuation.yield(.unavailable(reason: "No sample photos are bundled."))
            return
        }
        streams.statusContinuation.yield(.running)
        let interval = Duration.seconds(1 / framesPerSecond)
        let framesPerPhoto = max(Int((secondsPerPhoto * framesPerSecond).rounded()), 1)
        let continuation = streams.frameContinuation
        let loop = Task.detached { [weak self] in
            let clock = ContinuousClock()
            var next = clock.now
            var index = 0
            while !Task.isCancelled {
                let buffer = photos[(index / framesPerPhoto) % photos.count]
                continuation.yield(CapturedFrame(pixelBuffer: buffer, timestamp: ProcessInfo.processInfo.systemUptime, isMirroredForDisplay: false))
                self?.countDelivered()
                index += 1
                next = next.advanced(by: interval)
                do {
                    try await clock.sleep(until: next)
                } catch {
                    break // cancelled by stop()
                }
            }
        }
        lock.withLock { task = loop }
    }

    public func stop() async {
        lock.withLock {
            task?.cancel()
            task = nil
        }
        streams.statusContinuation.yield(.idle)
    }

    private func countDelivered() {
        lock.withLock { delivered += 1 }
    }
}
