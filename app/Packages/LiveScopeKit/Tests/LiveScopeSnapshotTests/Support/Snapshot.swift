import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers

/// In-house snapshot helper (ADR-013, ADR-031): `ImageRenderer` to PNG, per-pixel tolerance compare against
/// the single reference folder.
nonisolated enum Snapshot {
    /// iPhone 16 Pro logical size used for every reference, independent of the simulator model (07 section 1).
    static let phoneSize = CGSize(width: 402, height: 874)
    /// The Mac window's minimum size (05 section 10).
    static let macSize = CGSize(width: 430, height: 900)
    static let scale: CGFloat = 2
    /// Per-channel difference treated as equal, and the share of pixels allowed beyond it. Re-renders of
    /// unchanged screens differ in at most 0.013% of pixels (anti-aliasing); one added 15 pt icon changes about
    /// 0.04%, so 0.03% passes the first and catches the second.
    static let channelTolerance = 8
    static let pixelShareTolerance = 0.0003

    static let appDirectory = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../..").standardizedFileURL
    static let referenceDirectory = appDirectory.appending(path: "Packages/LiveScopeKit/Tests/__Snapshots__")
    static let fixturesDirectory = appDirectory.appending(path: "Fixtures")
    static let shotsDirectory = appDirectory.appending(path: "../docs/plans/livescope-w1-app.shots").standardizedFileURL
    /// Review stills of the plan in progress; earlier plans' folders stay as their reports describe them.
    static let currentShotsDirectory = appDirectory.appending(path: "../docs/plans/livescope-visual-v2.shots").standardizedFileURL

    static var isRecording: Bool { ProcessInfo.processInfo.environment["LIVESCOPE_RECORD_SNAPSHOTS"] == "1" }
    static var isWritingShots: Bool { ProcessInfo.processInfo.environment["LIVESCOPE_WRITE_SHOTS"] == "1" }

    @MainActor
    static func render(_ view: some View, size: CGSize, scheme: ColorScheme, scale: CGFloat = Snapshot.scale) throws -> CGImage {
        let renderer = ImageRenderer(content: view
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, scheme))
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.cgImage else { throw SnapshotError.renderFailed }
        return image
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw SnapshotError.writeFailed(url)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw SnapshotError.writeFailed(url) }
    }

    /// Review stills under docs/ are JPEG so re-runs stay small; references in `__Snapshots__` stay PNG.
    static let reviewStillQuality = 0.85

    static func writeJPEG(_ image: CGImage, to url: URL, quality: Double = reviewStillQuality) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw SnapshotError.writeFailed(url)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw SnapshotError.writeFailed(url) }
    }

    static func readPNG(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Compares `image` with the reference `name`; records it when recording or when no reference exists.
    static func assertMatches(_ image: CGImage, named name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let url = referenceDirectory.appending(path: name)
        guard !isRecording, let reference = readPNG(url) else {
            try writePNG(image, to: url)
            if !isRecording { Issue.record("recorded new reference \(name); rerun to compare", sourceLocation: sourceLocation) }
            return
        }
        let difference = share(of: image, differingFrom: reference)
        #expect(difference <= pixelShareTolerance, "\(name): \(String(format: "%.3f", difference * 100))% of pixels differ", sourceLocation: sourceLocation)
    }

    /// Share of pixels whose largest channel difference exceeds `channelTolerance` (1.0 when sizes differ).
    static func share(of image: CGImage, differingFrom reference: CGImage) -> Double {
        guard image.width == reference.width, image.height == reference.height else { return 1 }
        let a = rgba(image), b = rgba(reference)
        var differing = 0
        for pixel in stride(from: 0, to: a.count, by: 4) {
            let delta = max(abs(Int(a[pixel]) - Int(b[pixel])), abs(Int(a[pixel + 1]) - Int(b[pixel + 1])), abs(Int(a[pixel + 2]) - Int(b[pixel + 2])))
            if delta > channelTolerance { differing += 1 }
        }
        return Double(differing) / Double(image.width * image.height)
    }

    static func rgba(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    enum SnapshotError: Error {
        case renderFailed
        case writeFailed(URL)
    }
}
