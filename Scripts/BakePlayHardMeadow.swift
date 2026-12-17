// Run from the repository root on macOS:
// swiftc -O -D BAKE_MEADOW Nanobeasts/Features/PlayHard/PlayHardGround.swift Scripts/BakePlayHardMeadow.swift -o /tmp/meadow && /tmp/meadow
import Foundation
import ImageIO
import CoreGraphics

@main struct Meadow {
    static func main() {
        let n = PlayHardGround.chunkSize, span = PlayHardGround.span
        let canvas = CGContext(data: nil, width: n * span, height: n * span, bitsPerComponent: 8,
                               bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for x in 0..<span {
            for y in 0..<span {
                let tile = PlayHardGround.image(chunkX: x, chunkY: y, seed: PlayHardGround.terrainSeed)!
                canvas.draw(tile, in: CGRect(x: x * n, y: y * n, width: n, height: n))
            }
        }
        let url = URL(fileURLWithPath: "Nanobeasts/Resources/Assets.xcassets/PlayHard/ph-meadow.imageset/ph-meadow.png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, canvas.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dest))
    }
}
