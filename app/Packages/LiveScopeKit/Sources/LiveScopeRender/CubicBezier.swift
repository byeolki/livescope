/// A CSS-style timing curve from (0, 0) to (1, 1) through two control points.
public struct CubicBezier: Equatable, Sendable {
    public let x1: Double, y1: Double, x2: Double, y2: Double

    public init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }

    /// Strong ease-out for UI entrances and cross-fades (Emil Kowalski's `--ease-out`).
    public static let strongEaseOut = CubicBezier(0.23, 1, 0.32, 1)

    /// Eased progress for linear time `t` in 0...1.
    public func value(at t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return sample(y1, y2, solveParameter(forX: t))
    }

    private func sample(_ a: Double, _ b: Double, _ s: Double) -> Double {
        let inverse = 1 - s
        return 3 * inverse * inverse * s * a + 3 * inverse * s * s * b + s * s * s
    }

    private func derivative(_ a: Double, _ b: Double, _ s: Double) -> Double {
        let inverse = 1 - s
        return 3 * inverse * inverse * a + 6 * inverse * s * (b - a) + 3 * s * s * (1 - b)
    }

    /// Newton's method with a bisection fallback where the slope is flat.
    private func solveParameter(forX x: Double) -> Double {
        var s = x
        for _ in 0..<8 {
            let error = sample(x1, x2, s) - x
            if abs(error) < 1e-7 { return s }
            let slope = derivative(x1, x2, s)
            if abs(slope) < 1e-6 { break }
            s -= error / slope
        }
        var lower = 0.0, upper = 1.0
        s = x
        for _ in 0..<40 {
            let value = sample(x1, x2, s)
            if abs(value - x) < 1e-7 { break }
            if value < x { lower = s } else { upper = s }
            s = (lower + upper) / 2
        }
        return s
    }
}
