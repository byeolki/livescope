import CoreGraphics
import LiveScopeCore
import Testing

struct PatchGridTests {
    @Test(arguments: [(224, 16, 256), (196, 14, 196)])
    func `grid side follows the input size`(inputSize: Int, side: Int, count: Int) {
        let grid = PatchGrid(inputSize: inputSize)
        #expect(grid.side == side)
        #expect(grid.patchCount == count)
    }

    @Test func `centre square of a landscape and a portrait buffer`() {
        #expect(PatchGrid.analysedSquare(width: 1280, height: 720) == CGRect(x: 280, y: 0, width: 720, height: 720))
        #expect(PatchGrid.analysedSquare(width: 720, height: 1280) == CGRect(x: 0, y: 280, width: 720, height: 720))
    }

    @Test func `aspect-fit square is centred in the camera area`() {
        let square = PatchGrid.aspectFitSquare(in: CGRect(x: 0, y: 100, width: 402, height: 600))
        #expect(square == CGRect(x: 0, y: 199, width: 402, height: 402))
    }

    @Test(arguments: [224, 196])
    func `taps at corners and centre map to row-major patches`(inputSize: Int) {
        let grid = PatchGrid(inputSize: inputSize)
        let n = grid.side
        let square = CGRect(x: 10, y: 20, width: 320, height: 320)
        #expect(grid.patchIndex(at: CGPoint(x: 10, y: 20), in: square) == 0)
        #expect(grid.patchIndex(at: CGPoint(x: 329.9, y: 20), in: square) == n - 1)
        #expect(grid.patchIndex(at: CGPoint(x: 10, y: 339.9), in: square) == (n - 1) * n)
        #expect(grid.patchIndex(at: CGPoint(x: 329.9, y: 339.9), in: square) == n * n - 1)
        #expect(grid.patchIndex(at: CGPoint(x: 170, y: 180), in: square) == (n / 2) * n + n / 2)
    }

    @Test func `mirrored display flips columns only`() {
        let grid = PatchGrid(inputSize: 224)
        let square = CGRect(x: 0, y: 0, width: 160, height: 160)
        #expect(grid.patchIndex(at: CGPoint(x: 1, y: 1), in: square, isMirrored: true) == 15)
        #expect(grid.patchIndex(at: CGPoint(x: 159, y: 159), in: square, isMirrored: true) == 240)
        #expect(grid.cellRect(ofPatch: 15, in: square, isMirrored: true) == CGRect(x: 0, y: 0, width: 10, height: 10))
    }

    @Test(arguments: [CGPoint(x: -1, y: 50), CGPoint(x: 50, y: 160), CGPoint(x: 160, y: 0), CGPoint(x: 50, y: -0.1)])
    func `points outside the square return nil`(point: CGPoint) {
        let grid = PatchGrid(inputSize: 224)
        #expect(grid.patchIndex(at: point, in: CGRect(x: 0, y: 0, width: 160, height: 160)) == nil)
    }

    @Test func `cell rect round-trips through hit testing`() {
        let grid = PatchGrid(inputSize: 224)
        let square = CGRect(x: 0, y: 0, width: 320, height: 320)
        for patch in [0, 17, 128, 255] {
            let cell = grid.cellRect(ofPatch: patch, in: square)
            #expect(grid.patchIndex(at: CGPoint(x: cell.midX, y: cell.midY), in: square) == patch)
        }
    }
}
