import CoreGraphics
import Foundation

/// Paints the meadow one chunk at a time, one pixel per point: soft light and
/// dark grass, winding dirt paths and rows of grass tufts. Everything comes
/// from world-position noise, so a chunk always looks the same and its edges
/// meet its neighbours exactly.
enum PlayHardGround {
    static let chunkSize = 256

    static let span = 8
    static let terrainSeed: UInt32 = 731
    #if BAKE_MEADOW
    private struct RGB { var r: UInt8, g: UInt8, b: UInt8 }

    // Bright handheld-meadow greens and sandy paths.
    private static let light = RGB(r: 116, g: 181, b: 106)
    private static let lightAlt = RGB(r: 109, g: 174, b: 101)
    private static let dark = RGB(r: 89, g: 153, b: 94)
    private static let darkAlt = RGB(r: 83, g: 146, b: 92)
    private static let dirt = RGB(r: 225, g: 193, b: 144)
    private static let dirtAlt = RGB(r: 216, g: 184, b: 135)
    private static let dirtEdge = RGB(r: 184, g: 151, b: 104)
    private static let tuft = RGB(r: 63, g: 126, b: 83)
    private static let tuftLight = RGB(r: 159, g: 205, b: 121)

    #endif

    // Blend opposite boundaries so the baked meadow wraps in both axes.
    private static func field(_ x: Double, _ y: Double, _ scale: Double, _ salt: UInt32) -> Double {
        let side = Double(span * chunkSize)
        func wrap(_ v: Double) -> Double { v - floor(v / side) * side }
        let u = wrap(x), v = wrap(y)
        func weight(_ t: Double) -> Double {
            let a = max(0, (t - side + 420) / 420)
            return a * a * (3 - 2 * a)
        }
        let a = weight(u), b = weight(v)
        func row(_ y: Double) -> Double {
            let f = fbm(u / scale, y / scale, seed: terrainSeed &+ salt)
            return a == 0 ? f : f + (fbm((u - side) / scale, y / scale, seed: terrainSeed &+ salt) - f) * a
        }
        let first = row(v)
        return b == 0 ? first : first + (row(v - side) - first) * b
    }

    /// Where the dirt paths run, for placing props off them.
    @_optimize(speed)
    static func isPath(x: Double, y: Double) -> Bool {
        abs(field(x, y, 300, 11)) < 0.055
    }

    #if BAKE_MEADOW
    @_optimize(speed)
    static func image(chunkX: Int, chunkY: Int, seed: UInt32) -> CGImage? {
        let n = chunkSize
        // Noise fields on a 4px lattice (with one extra row/column), then
        // interpolated per pixel: smooth shapes for little work.
        let step = 4
        let lattice = n / step + 1
        var darkField = [Double](repeating: 0, count: lattice * lattice)
        var pathField = [Double](repeating: 0, count: lattice * lattice)
        var tuftField = [Double](repeating: 0, count: lattice * lattice)
        let originX = Double(chunkX * n), originY = Double(chunkY * n)
        for j in 0..<lattice {
            for i in 0..<lattice {
                let wx = originX + Double(i * step), wy = originY + Double(j * step)
                darkField[j * lattice + i] = field(wx, wy, 210, 3)
                pathField[j * lattice + i] = abs(field(wx, wy, 300, 11))
                tuftField[j * lattice + i] = field(wx, wy, 120, 29)
            }
        }
        func sample(_ field: [Double], _ px: Int, _ py: Int) -> Double {
            let fx = Double(px) / Double(step), fy = Double(py) / Double(step)
            let i0 = min(Int(fx), lattice - 2), j0 = min(Int(fy), lattice - 2)
            let tx = fx - Double(i0), ty = fy - Double(j0)
            let a = field[j0 * lattice + i0], b = field[j0 * lattice + i0 + 1]
            let c = field[(j0 + 1) * lattice + i0], d = field[(j0 + 1) * lattice + i0 + 1]
            return (a + (b - a) * tx) + ((c + (d - c) * tx) - (a + (b - a) * tx)) * ty
        }

        var pixels = [UInt32](repeating: 0, count: n * n)
        func put(_ x: Int, _ y: Int, _ c: RGB) {
            guard x >= 0, y >= 0, x < n, y < n else { return }
            // Row 0 of the bitmap is the top; world y grows upward.
            pixels[(n - 1 - y) * n + x] = UInt32(c.r) | UInt32(c.g) << 8 | UInt32(c.b) << 16 | 0xFF00_0000
        }

        var blossoms: [(Int, Int, RGB)] = []
        var tuftCells: [(Int, Int)] = []
        for py in 0..<n {
            for px in 0..<n {
                let wx = chunkX * n + px, wy = chunkY * n + py
                let grain = hash(wx, wy, seed) & 0xFF
                let checker = (wx + wy) & 1 == 0
                let p = sample(pathField, px, py)
                if p < 0.042 {
                    put(px, py, grain < 70 ? dirtAlt : dirt)
                    continue
                }
                if p < 0.055 {
                    // Ragged, dithered path edge.
                    put(px, py, (p < 0.048 || (checker && grain < 150)) ? dirtEdge : (grain < 60 ? lightAlt : light))
                    continue
                }
                let d = sample(darkField, px, py)
                let isDark = d > 0.24 || (d > 0.21 && checker)
                if isDark {
                    put(px, py, grain < 55 ? darkAlt : dark)
                } else {
                    put(px, py, grain < 55 ? lightAlt : light)
                }
                // Tuft rows inside tall-grass patches, on a staggered grid.
                if sample(tuftField, px, py) > 0.3, (wy % 11) == 0 {
                    let offset = ((wy / 11) & 1) * 5
                    if (wx + offset) % 10 == 0 { tuftCells.append((px, py)) }
                }
                // Scattered flower specks.
                if grain > 252 && (hash(wx &* 7, wy &* 13, seed) & 0x3F) == 0 {
                    let flower: RGB = [RGB(r: 236, g: 238, b: 246), RGB(r: 126, g: 160, b: 236),
                                       RGB(r: 236, g: 150, b: 190)][Int(hash(wx, wy, seed &+ 5) % 3)]
                    blossoms.append((px, py, flower))
                }
            }
        }
        // A tuft: two little blades, like a "w".
        for (x, y) in tuftCells {
            for (dx, dy) in [(0, 0), (0, 1), (1, 0), (2, 0), (2, 1), (3, 0), (4, 0), (4, 1)] {
                put(x + dx, y + dy, tuft)
            }
            put(x + 2, y + 2, tuftLight)
        }

        for (x, y, petal) in blossoms {
            put(x, y - 2, tuft)
            put(x + 1, y - 1, tuftLight)
            put(x - 1, y, petal)
            put(x + 1, y, petal)
            put(x, y + 1, petal)
            put(x, y - 1, petal)
            put(x, y, RGB(r: 255, g: 216, b: 95))
        }
        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    #endif
    // MARK: Noise

    @_optimize(speed) @inline(__always)
    static func hash(_ x: Int, _ y: Int, _ seed: UInt32) -> UInt32 {
        var h = UInt32(truncatingIfNeeded: x) &* 374_761_393 &+ UInt32(truncatingIfNeeded: y) &* 668_265_263 &+ seed &* 2_246_822_519
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return h ^ (h >> 16)
    }

    @_optimize(speed)
    private static func valueNoise(_ x: Double, _ y: Double, seed: UInt32) -> Double {
        let xi = Int(floor(x)), yi = Int(floor(y))
        let tx = x - Double(xi), ty = y - Double(yi)
        let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
        func v(_ i: Int, _ j: Int) -> Double { Double(hash(i, j, seed) & 0xFFFF) / 32767.5 - 1 }
        let a = v(xi, yi), b = v(xi + 1, yi), c = v(xi, yi + 1), d = v(xi + 1, yi + 1)
        let top = a + (b - a) * sx, bottom = c + (d - c) * sx
        return top + (bottom - top) * sy
    }

    @_optimize(speed)
    static func fbm(_ x: Double, _ y: Double, seed: UInt32) -> Double {
        valueNoise(x, y, seed: seed) * 0.6 + valueNoise(x * 2.03, y * 2.03, seed: seed &+ 1) * 0.28
            + valueNoise(x * 4.1, y * 4.1, seed: seed &+ 2) * 0.12
    }
}
