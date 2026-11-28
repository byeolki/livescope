import simd

/// A 256-entry colour lookup built by interpolating anchor colours in OKLab, so lightness changes evenly.
public struct ColorMap: Equatable, Sendable {
    public static let entryCount = 256

    /// sRGB anchors (0...1), evenly spaced from value 0 to value 1.
    public let anchors: [SIMD3<Float>]

    public init(anchors: [SIMD3<Float>]) {
        precondition(anchors.count >= 2, "a colour map needs at least two anchors")
        self.anchors = anchors
    }

    /// RGBA8 entries, alpha 255.
    public func rgba8() -> [UInt8] {
        let labs = anchors.map(Self.oklab(fromSRGB:))
        var bytes: [UInt8] = []
        bytes.reserveCapacity(Self.entryCount * 4)
        for index in 0..<Self.entryCount {
            let t = Float(index) / Float(Self.entryCount - 1) * Float(labs.count - 1)
            let lower = min(Int(t), labs.count - 2)
            let lab = simd_mix(labs[lower], labs[lower + 1], SIMD3(repeating: t - Float(lower)))
            let rgb = simd_clamp(Self.srgb(fromOKLab: lab), SIMD3(repeating: 0), SIMD3(repeating: 1))
            bytes += [UInt8((rgb.x * 255).rounded()), UInt8((rgb.y * 255).rounded()), UInt8((rgb.z * 255).rounded()), 255]
        }
        return bytes
    }

    /// The colour at `value` in 0...1, as sRGB 0...1.
    public func color(at value: Float) -> SIMD3<Float> {
        let bytes = rgba8()
        let index = Int((min(max(value, 0), 1) * Float(Self.entryCount - 1)).rounded()) * 4
        return SIMD3(Float(bytes[index]), Float(bytes[index + 1]), Float(bytes[index + 2])) / 255
    }

    // OKLab conversion: https://bottosson.github.io/posts/oklab/ (public domain formulas).
    static func oklab(fromSRGB srgb: SIMD3<Float>) -> SIMD3<Float> {
        let linear = SIMD3(linearize(srgb.x), linearize(srgb.y), linearize(srgb.z))
        let l = 0.4122214708 * linear.x + 0.5363325363 * linear.y + 0.0514459929 * linear.z
        let m = 0.2119034982 * linear.x + 0.6806995451 * linear.y + 0.1073969566 * linear.z
        let s = 0.0883024619 * linear.x + 0.2817188376 * linear.y + 0.6299787005 * linear.z
        let (l3, m3, s3) = (cbrtf(l), cbrtf(m), cbrtf(s))
        return SIMD3(
            0.2104542553 * l3 + 0.7936177850 * m3 - 0.0040720468 * s3,
            1.9779984951 * l3 - 2.4285922050 * m3 + 0.4505937099 * s3,
            0.0259040371 * l3 + 0.7827717662 * m3 - 0.8086757660 * s3)
    }

    static func srgb(fromOKLab lab: SIMD3<Float>) -> SIMD3<Float> {
        let l3 = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z
        let m3 = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z
        let s3 = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z
        let (l, m, s) = (l3 * l3 * l3, m3 * m3 * m3, s3 * s3 * s3)
        let linear = SIMD3<Float>(
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
        return SIMD3(delinearize(linear.x), delinearize(linear.y), delinearize(linear.z))
    }

    private static func linearize(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
    private static func delinearize(_ c: Float) -> Float {
        let c = max(c, 0)
        return c <= 0.0031308 ? c * 12.92 : 1.055 * powf(c, 1 / 2.4) - 0.055
    }
}
