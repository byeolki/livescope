import Foundation

/// Minimal reader for little-endian float32 C-order `.npy` files (format versions 1-3).
struct NumpyArray {
    let shape: [Int]
    let values: [Float]

    enum ReadError: Error { case notNpy, unsupported(String) }

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        guard data.count > 10, data.prefix(6) == Data([0x93]) + Data("NUMPY".utf8) else { throw ReadError.notNpy }
        let major = data[6]
        let headerLength = major == 1
            ? Int(data[8]) | Int(data[9]) << 8
            : Int(data[8]) | Int(data[9]) << 8 | Int(data[10]) << 16 | Int(data[11]) << 24
        let headerStart = major == 1 ? 10 : 12
        let header = String(decoding: data[headerStart..<(headerStart + headerLength)], as: UTF8.self)
        guard header.contains("'descr': '<f4'") else { throw ReadError.unsupported(header) }
        guard header.contains("'fortran_order': False") else { throw ReadError.unsupported(header) }
        guard let open = header.range(of: "'shape': ("), let close = header[open.upperBound...].firstIndex(of: ")") else {
            throw ReadError.unsupported(header)
        }
        let parsedShape = header[open.upperBound..<close].split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        let count = parsedShape.reduce(1, *)
        let payload = Data(data[(headerStart + headerLength)...])
        shape = parsedShape
        values = payload.withUnsafeBytes { Array($0.bindMemory(to: Float.self).prefix(count)) }
    }
}

func cosine(_ a: [Float], _ b: [Float]) -> Double {
    var dot = 0.0, normA = 0.0, normB = 0.0
    for (x, y) in zip(a, b) {
        dot += Double(x) * Double(y)
        normA += Double(x) * Double(x)
        normB += Double(y) * Double(y)
    }
    return dot / (normA.squareRoot() * normB.squareRoot())
}
