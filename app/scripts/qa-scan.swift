// QA scan of a folder of screenshots: OCR every PNG with Vision and flag
//   - truncated text (a recognised line ending in an ellipsis),
//   - text touching the left or right screen edge (clipped or off screen),
//   - overlapping text lines,
//   - text contrast under 4.5:1, measured on the rendered pixels,
//   - nearly empty screens (fewer than `minimumLines` lines),
//   - layout jumps: the same line at a different place in the -light and -dark shot of one state.
// Usage: swift scripts/qa-scan.swift <folder> [minimumLines] > flags.md
import CoreGraphics
import Foundation
import ImageIO
import Vision

struct Line {
    let text: String
    /// In pixels, origin top-left.
    let box: CGRect
}

struct Flag {
    let file: String
    let kind: String
    let detail: String
}

func loadImage(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

func recognise(_ image: CGImage) throws -> [Line] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image).perform([request])
    let width = CGFloat(image.width), height = CGFloat(image.height)
    return (request.results ?? []).compactMap { observation in
        guard let text = observation.topCandidates(1).first?.string else { return nil }
        let b = observation.boundingBox
        return Line(text: text, box: CGRect(x: b.minX * width, y: (1 - b.maxY) * height, width: b.width * width, height: b.height * height))
    }
}

/// RGBA8 pixels of the image, for contrast sampling.
struct Pixels {
    let width: Int, height: Int
    let data: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        data = bytes
    }

    func luminance(_ x: Int, _ y: Int) -> Double {
        let i = (y * width + x) * 4
        func linear(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(data[i]) + 0.7152 * linear(data[i + 1]) + 0.0722 * linear(data[i + 2])
    }
}

func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

/// Background: the median luminance of a ring just outside the box. Foreground: the inside pixel farthest from it.
/// Over a photo the ring is noisy, so callers treat the result as a flag to look at, not a verdict.
func contrast(of line: Line, in pixels: Pixels) -> Double? {
    let box = line.box.integral
    guard box.width > 4, box.height > 4 else { return nil }
    var ring: [Double] = []
    let outer = box.insetBy(dx: -1, dy: -1)
    for x in stride(from: Int(outer.minX), to: Int(outer.maxX), by: 1) {
        for y in [Int(outer.minY), Int(outer.maxY) - 1] where x >= 0 && y >= 0 && x < pixels.width && y < pixels.height {
            ring.append(pixels.luminance(x, y))
        }
    }
    for y in stride(from: Int(outer.minY), to: Int(outer.maxY), by: 1) {
        for x in [Int(outer.minX), Int(outer.maxX) - 1] where x >= 0 && y >= 0 && x < pixels.width && y < pixels.height {
            ring.append(pixels.luminance(x, y))
        }
    }
    guard !ring.isEmpty else { return nil }
    let background = ring.sorted()[ring.count / 2]
    var farthest = background
    for y in Int(box.minY)..<Int(box.maxY) where y >= 0 && y < pixels.height {
        for x in Int(box.minX)..<Int(box.maxX) where x >= 0 && x < pixels.width {
            let l = pixels.luminance(x, y)
            if abs(l - background) > abs(farthest - background) { farthest = l }
        }
    }
    return ratio(farthest, background)
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write("usage: qa-scan.swift <folder> [minimumLines]\n".data(using: .utf8)!)
    exit(2)
}
let folder = URL(filePath: arguments[1])
let minimumLines = arguments.count > 2 ? Int(arguments[2]) ?? 3 : 3
let files = (try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))
    .filter { $0.pathExtension.lowercased() == "png" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }

var flags: [Flag] = []
var linesByFile: [String: [Line]] = [:]
for url in files {
    guard let image = loadImage(url) else { continue }
    let name = url.lastPathComponent
    let lines = try recognise(image)
    linesByFile[name] = lines
    let pixels = Pixels(image)
    let edge = CGFloat(image.width) * 0.004
    if lines.count < minimumLines {
        flags.append(Flag(file: name, kind: "nearly empty", detail: "\(lines.count) text lines"))
    }
    for line in lines {
        let text = line.text.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("…") || text.hasSuffix("...") {
            flags.append(Flag(file: name, kind: "truncated", detail: "\"\(text)\""))
        }
        if line.box.minX <= edge || line.box.maxX >= CGFloat(image.width) - edge {
            flags.append(Flag(file: name, kind: "at screen edge", detail: "\"\(text)\""))
        }
        if line.box.height > 8, let value = contrast(of: line, in: pixels), value < 4.5 {
            flags.append(Flag(file: name, kind: "contrast", detail: String(format: "%.2f:1 \"%@\"", value, text)))
        }
    }
    for (i, a) in lines.enumerated() {
        for b in lines[(i + 1)...] {
            let overlap = a.box.intersection(b.box)
            guard !overlap.isNull else { continue }
            let smaller = min(a.box.width * a.box.height, b.box.width * b.box.height)
            if overlap.width * overlap.height > 0.2 * smaller {
                flags.append(Flag(file: name, kind: "overlap", detail: "\"\(a.text)\" / \"\(b.text)\""))
            }
        }
    }
}

for (name, light) in linesByFile where name.hasSuffix("-light.png") {
    let darkName = name.replacingOccurrences(of: "-light.png", with: "-dark.png")
    guard let dark = linesByFile[darkName] else { continue }
    for line in light {
        // Repeated strings ("0.07", "ABLATE") pair with their nearest twin.
        let shifts = dark.filter { $0.text == line.text }.map { hypot($0.box.midX - line.box.midX, $0.box.midY - line.box.midY) }
        guard let shift = shifts.min() else { continue }
        // Status-bar time and live numbers aside, the same text should not move between appearances.
        if shift > 6, line.text != "9:41" {
            flags.append(Flag(file: "\(name) vs dark", kind: "layout jump", detail: String(format: "\"%@\" moves %.0f px", line.text, shift)))
        }
    }
}

print("| File | Flag | Detail |")
print("|-|-|-|")
for flag in flags {
    print("| \(flag.file) | \(flag.kind) | \(flag.detail.replacingOccurrences(of: "|", with: "\\|")) |")
}
FileHandle.standardError.write("\(files.count) screenshots, \(flags.count) flags\n".data(using: .utf8)!)
