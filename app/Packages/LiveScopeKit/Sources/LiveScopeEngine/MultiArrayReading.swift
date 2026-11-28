import CoreML

extension MLMultiArray {
    /// Typed view of the array's storage; `withUnsafeBufferPointer(ofType:)` needs iOS 18 for Float16.
    func buffer<Element, Result>(of type: Element.Type, _ body: (UnsafeBufferPointer<Element>) throws -> Result) rethrows -> Result {
        try withUnsafeBytes { raw in try body(raw.bindMemory(to: Element.self)) }
    }

    /// Copies a 3-D `[1, rows, columns]` array into a dense row-major Swift array, honouring padded strides.
    /// - Precondition: the array's data type matches `Element` and its shape is `[1, rows, columns]`.
    func denseRows<Element: Numeric>(of type: Element.Type, as convert: (Element) -> Element = { $0 }) -> [Element] {
        let shape = self.shape.map(\.intValue)
        precondition(shape.count == 3 && shape[0] == 1, "expected [1, rows, columns], got \(shape)")
        let rows = shape[1], columns = shape[2]
        let rowStride = strides[1].intValue, columnStride = strides[2].intValue
        return buffer(of: Element.self) { pointer in
            if rowStride == columns, columnStride == 1 { return Array(pointer.prefix(rows * columns)) }
            var result = [Element](repeating: 0, count: rows * columns)
            for row in 0..<rows {
                for column in 0..<columns {
                    result[row * columns + column] = pointer[row * rowStride + column * columnStride]
                }
            }
            return result
        }
    }

    /// Converts an fp16 array of any rank to `[Float]` in logical (row-major) order.
    func floatValues() -> [Float] {
        let shape = self.shape.map(\.intValue)
        let strides = self.strides.map(\.intValue)
        let count = shape.reduce(1, *)
        return buffer(of: Float16.self) { pointer in
            var result = [Float](repeating: 0, count: count)
            var index = [Int](repeating: 0, count: shape.count)
            for logical in 0..<count {
                var offset = 0
                for axis in 0..<shape.count { offset += index[axis] * strides[axis] }
                result[logical] = Float(pointer[offset])
                var axis = shape.count - 1
                while axis >= 0 {
                    index[axis] += 1
                    if index[axis] < shape[axis] { break }
                    index[axis] = 0
                    axis -= 1
                }
            }
            return result
        }
    }
}
