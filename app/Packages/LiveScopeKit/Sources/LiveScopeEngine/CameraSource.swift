@preconcurrency import AVFoundation
import Foundation
import os

/// The live camera (05 sections 1 and 10): back wide-angle 720p30 BGRA on iOS, the first available webcam on macOS.
///
/// Session configuration and start/stop run on a private serial queue, never the main thread. Authorisation is
/// requested by the app when the person presses Start, not here.
public final class CameraSource: NSObject, CaptureSource, @unchecked Sendable {
    // Mutable state is touched only on `sessionQueue`; the sample-buffer delegate runs on `outputQueue`.
    private static let logger = Logger(subsystem: "me.byeolki.livescope", category: "camera")
    private static let targetWidth: Int32 = 1280
    private static let targetHeight: Int32 = 720
    private static let framesPerSecond: Int32 = 30

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "livescope.camera.session")
    private let outputQueue = DispatchQueue(label: "livescope.camera")
    private let streams = CaptureStreams()
    private var isConfigured = false
    private var observers: [any NSObjectProtocol] = []
    private let isMirrored: Bool

    public var frames: AsyncStream<CapturedFrame> { streams.frames }
    public var statusUpdates: AsyncStream<CaptureStatus> { streams.statusUpdates }

    public override init() {
        #if os(macOS)
        isMirrored = true
        #else
        isMirrored = false
        #endif
        super.init()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    public static var authorizationStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    /// Shows the system camera prompt the first time; returns whether access is granted.
    public static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    public func start() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async { [self] in
                defer { continuation.resume() }
                switch Self.authorizationStatus {
                case .denied, .restricted:
                    streams.statusContinuation.yield(.denied)
                    return
                default: break
                }
                do {
                    if !isConfigured { try configure() }
                    session.startRunning()
                    streams.statusContinuation.yield(session.isRunning ? .running : .unavailable(reason: nil))
                } catch {
                    Self.logger.error("camera configuration failed: \(error.localizedDescription, privacy: .public)")
                    streams.statusContinuation.yield(.unavailable(reason: error.localizedDescription))
                }
            }
        }
    }

    public func stop() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async { [self] in
                session.stopRunning()
                streams.statusContinuation.yield(.idle)
                continuation.resume()
            }
        }
    }

    public enum ConfigurationError: LocalizedError {
        case noCamera
        case cannotAddInput
        case cannotAddOutput

        public var errorDescription: String? {
            switch self {
            case .noCamera: "No camera was found."
            case .cannotAddInput, .cannotAddOutput: "The camera could not be configured."
            }
        }
    }

    private func configure() throws {
        guard let device = Self.findDevice() else { throw ConfigurationError.noCamera }
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw ConfigurationError.cannotAddInput }
        session.addInput(input)
        try Self.selectFormat(on: device)

        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: outputQueue)
        guard session.canAddOutput(output) else { throw ConfigurationError.cannotAddOutput }
        session.addOutput(output)

        if let connection = output.connection(with: .video) {
            #if os(iOS)
            // Portrait-only app: rotate so buffers arrive upright.
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            // Stabilisation adds latency and shifts the crop.
            if connection.isVideoStabilizationSupported { connection.preferredVideoStabilizationMode = .off }
            #endif
        }
        observeInterruptions()
        isConfigured = true
    }

    private static func findDevice() -> AVCaptureDevice? {
        #if os(iOS)
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        #else
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified)
        return discovery.devices.first
        #endif
    }

    private static func selectFormat(on device: AVCaptureDevice) throws {
        let duration = CMTime(value: 1, timescale: framesPerSecond)
        let match = device.formats.first { format in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return dimensions.width == targetWidth && dimensions.height == targetHeight
                && format.videoSupportedFrameRateRanges.contains { $0.minFrameDuration <= duration && $0.maxFrameDuration >= duration }
        }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if let match {
            device.activeFormat = match
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
        } else {
            logger.notice("no 1280x720@30 format; keeping the device default")
        }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
    }

    private func observeInterruptions() {
        let center = NotificationCenter.default
        let continuation = streams.statusContinuation
        #if os(iOS)
        observers.append(center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { note in
            let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int)
                .flatMap(AVCaptureSession.InterruptionReason.init(rawValue:))
            continuation.yield(.unavailable(reason: Self.describe(reason)))
        })
        observers.append(center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { _ in
            continuation.yield(.running)
        })
        #endif
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { note in
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
            continuation.yield(.unavailable(reason: error?.localizedDescription))
        })
    }

    #if os(iOS)
    private static func describe(_ reason: AVCaptureSession.InterruptionReason?) -> String? {
        switch reason {
        case .videoDeviceInUseByAnotherClient: "Another app is using the camera."
        case .videoDeviceNotAvailableWithMultipleForegroundApps: "The camera is not available in Split View or Slide Over."
        case .videoDeviceNotAvailableDueToSystemPressure: "The camera stopped because the phone is under heavy load."
        case .videoDeviceNotAvailableInBackground, .audioDeviceInUseByAnotherClient, .sensitiveContentMitigationActivated, .none: nil
        @unknown default: nil
        }
    }
    #endif
}

extension CameraSource: AVCaptureVideoDataOutputSampleBufferDelegate {
    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        streams.frameContinuation.yield(CapturedFrame(pixelBuffer: pixelBuffer, timestamp: timestamp, isMirroredForDisplay: isMirrored))
    }
}
