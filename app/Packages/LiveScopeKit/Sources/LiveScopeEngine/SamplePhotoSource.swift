import Foundation

/// Bundled sample photos as a capture source (01 F7): selecting a photo delivers it as one frame, which runs
/// through the same models; this is also the simulator path.
public final class SamplePhotoSource: CaptureSource, @unchecked Sendable {
    // `selectedIndex` is guarded by `lock`; the streams are thread-safe.
    public let photoURLs: [URL]
    private let streams = CaptureStreams()
    private let lock = NSLock()
    private var selectedIndex = 0

    public var frames: AsyncStream<CapturedFrame> { streams.frames }
    public var statusUpdates: AsyncStream<CaptureStatus> { streams.statusUpdates }

    public init(photoURLs: [URL]) {
        self.photoURLs = photoURLs
    }

    public var selection: Int { lock.withLock { selectedIndex } }

    public func start() async {
        streams.statusContinuation.yield(photoURLs.isEmpty ? .unavailable(reason: "No sample photos are bundled.") : .running)
        deliver(selection)
    }

    public func stop() async {
        streams.statusContinuation.yield(.idle)
    }

    /// Selects photo `index` and delivers it as a frame.
    public func select(_ index: Int) {
        guard photoURLs.indices.contains(index) else { return }
        lock.withLock { selectedIndex = index }
        deliver(index)
    }

    /// Decodes photo `index`; exposed so the UI can analyse the still directly.
    public func frame(at index: Int) throws -> CapturedFrame {
        let buffer = try ImageBuffers.pixelBuffer(contentsOf: photoURLs[index])
        return CapturedFrame(pixelBuffer: buffer, timestamp: ProcessInfo.processInfo.systemUptime, isMirroredForDisplay: false)
    }

    private func deliver(_ index: Int) {
        guard photoURLs.indices.contains(index), let frame = try? frame(at: index) else {
            streams.statusContinuation.yield(.unavailable(reason: "The sample photo could not be read."))
            return
        }
        streams.frameContinuation.yield(frame)
    }
}
