import SpriteKit
import UIKit

/// Creature sprites draw through this so they can flash pure white (hits,
/// evolution) and take a colour tint. SpriteKit's own colorize multiplies,
/// so tinting with white never shows.
enum PlayHardSpriteShader {
    static let shared: SKShader = {
        let shader = SKShader(source: """
        void main() {
            vec4 c = texture2D(u_texture, v_tex_coord);
            vec3 rgb = mix(c.rgb, a_tint.rgb * c.a, a_tint.a);
            rgb = mix(rgb, vec3(c.a), a_white);
            gl_FragColor = vec4(rgb, c.a) * v_color_mix.a;
        }
        """)
        shader.attributes = [SKAttribute(name: "a_white", type: .float),
                             SKAttribute(name: "a_tint", type: .vectorFloat4)]
        return shader
    }()

    static func apply(to node: SKSpriteNode) {
        node.shader = shared
        setWhite(node, 0)
        setTint(node, .white, 0)
    }

    static func setWhite(_ node: SKSpriteNode, _ amount: CGFloat) {
        node.setValue(SKAttributeValue(float: Float(amount)), forAttribute: "a_white")
    }

    static func setTint(_ node: SKSpriteNode, _ color: UIColor, _ amount: CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        node.setValue(SKAttributeValue(vectorFloat4: vector_float4(Float(r), Float(g), Float(b), Float(amount))),
                      forAttribute: "a_tint")
    }

    /// Fades the white flash from `from` to `to` over `duration`.
    static func fadeWhite(from: CGFloat, to: CGFloat, duration: Double) -> SKAction {
        .customAction(withDuration: duration) { node, elapsed in
            guard let sprite = node as? SKSpriteNode else { return }
            let t = duration > 0 ? min(1, elapsed / CGFloat(duration)) : 1
            setWhite(sprite, from + (to - from) * t)
        }
    }
}

/// What a move's projectiles look like, by type.
enum PlayHardShotStyle: String {
    case comet, droplet, shard, leaf, spark, shade, rock

    init(_ type: PlayHardType) {
        switch type {
        case .fire, .fighting, .dragon, .normal: self = .comet
        case .water: self = .droplet
        case .ice, .steel, .flying: self = .shard
        case .grass, .bug: self = .leaf
        case .electric, .psychic, .fairy: self = .spark
        case .poison, .ghost, .dark: self = .shade
        case .rock, .ground: self = .rock
        }
    }

    /// Points along its flight path; the others spin.
    var aligned: Bool { self == .comet || self == .droplet || self == .shard }

    /// Seconds between trail particles.
    var trailEvery: Double {
        switch self {
        case .comet: 0.018
        case .spark: 0.03
        case .droplet, .shard: 0.04
        default: 0.05
        }
    }
}

/// Effect sprites drawn at native pixel size (one texel per point, nearest
/// filtering), so they match the creature sprites' pixel grid.
enum PixelFX {
    static func size(_ kind: String) -> CGSize {
        switch kind {
        case "comet": CGSize(width: 30, height: 14)
        case "droplet": CGSize(width: 20, height: 12)
        case "shard": CGSize(width: 22, height: 10)
        case "leaf": CGSize(width: 16, height: 10)
        case "spark": CGSize(width: 17, height: 17)
        case "shade": CGSize(width: 16, height: 16)
        case "rock": CGSize(width: 13, height: 12)
        case "star": CGSize(width: 19, height: 19)
        case "orb": CGSize(width: 14, height: 14)
        case "glow": CGSize(width: 16, height: 16)
        case "flame0", "flame1", "flame2": CGSize(width: 12, height: 18)
        case "smoke": CGSize(width: 12, height: 12)
        case "hit": CGSize(width: 21, height: 21)
        case "shockwave", "aura": CGSize(width: 128, height: 128)
        case "slash": CGSize(width: 72, height: 72)
        case "pillar": CGSize(width: 20, height: 80)
        case "scorch": CGSize(width: 36, height: 16)
        case "lightning0", "lightning1", "lightning2", "lightning3": CGSize(width: 28, height: 112)
        case "wisp": CGSize(width: 16, height: 17)
        case "wispWake": CGSize(width: 48, height: 24)
        case "puddle": CGSize(width: 26, height: 16)
        case "shadow": CGSize(width: 16, height: 6)
        case "square": CGSize(width: 2, height: 2)
        default: CGSize(width: 96, height: 96) // ring
        }
    }

    static func image(_ kind: String, color: UIColor) -> UIImage {
        let size = size(kind)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.setShouldAntialias(false)
            draw(kind, in: cg, size: size, color: color)
        }
    }

    // UIKit coordinates here: origin top-left, y down. Directional sprites point +x.
    private static func draw(_ kind: String, in cg: CGContext, size: CGSize, color: UIColor) {
        let base = color
        let light = mix(color, .white, 0.5)
        let hot = mix(color, .white, 0.8)
        let dark = mix(color, .black, 0.45)
        let outline = UIColor(red: 0.07, green: 0.06, blue: 0.09, alpha: 1)
        let rect = CGRect(origin: .zero, size: size)
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)

        func fill(_ c: UIColor, _ r: CGRect) { cg.setFillColor(c.cgColor); cg.fillEllipse(in: r) }
        func fillPath(_ c: UIColor, _ path: CGPath) { cg.setFillColor(c.cgColor); cg.addPath(path); cg.fillPath() }
        func scaled(_ path: CGPath, _ s: CGFloat, about c: CGPoint) -> CGPath {
            var t = CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: s, y: s).translatedBy(x: -c.x, y: -c.y)
            return path.copy(using: &t) ?? path
        }
        func polygon(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            path.closeSubpath()
            return path
        }

        switch kind {
        case "comet":
            // Tapering tail of embers, then a white-hot head (travels toward +x).
            for i in 0..<14 {
                let t = CGFloat(i) / 13
                let h = 2 + t * 8
                fill(mix(dark, base, t).withAlphaComponent(0.2 + 0.7 * t),
                     CGRect(x: CGFloat(i) * 1.3, y: 7 - h / 2, width: 4, height: h))
            }
            fill(base, CGRect(x: 17, y: 1, width: 12, height: 12))
            fill(light, CGRect(x: 19, y: 3, width: 9, height: 8))
            fill(hot, CGRect(x: 21, y: 4, width: 6, height: 6))
            cg.setFillColor(UIColor.white.cgColor); cg.fill(CGRect(x: 23, y: 5, width: 3, height: 3))
        case "droplet":
            fillPath(base.withAlphaComponent(0.55), polygon([CGPoint(x: 0, y: 6), CGPoint(x: 10, y: 1), CGPoint(x: 10, y: 11)]))
            fill(dark, CGRect(x: 6, y: 0, width: 14, height: 12))
            fill(base, CGRect(x: 7, y: 1, width: 12, height: 10))
            fill(light, CGRect(x: 9, y: 2, width: 8, height: 6))
            cg.setFillColor(UIColor.white.cgColor); cg.fill(CGRect(x: 14, y: 3, width: 3, height: 2))
        case "shard":
            let outer = polygon([CGPoint(x: 0, y: 5), CGPoint(x: 14, y: 0), CGPoint(x: 22, y: 5), CGPoint(x: 14, y: 10)])
            fillPath(dark, outer)
            fillPath(base, scaled(outer, 0.82, about: CGPoint(x: 12, y: 5)))
            fillPath(light, polygon([CGPoint(x: 3, y: 5), CGPoint(x: 14, y: 1.5), CGPoint(x: 20, y: 5)]))
            cg.setFillColor(UIColor.white.cgColor); cg.fill(CGRect(x: 8, y: 4, width: 11, height: 1))
        case "leaf":
            let leaf = CGMutablePath()
            leaf.move(to: CGPoint(x: 0, y: 5))
            leaf.addQuadCurve(to: CGPoint(x: 16, y: 5), control: CGPoint(x: 8, y: -4))
            leaf.addQuadCurve(to: CGPoint(x: 0, y: 5), control: CGPoint(x: 8, y: 14))
            fillPath(dark, leaf)
            fillPath(base, scaled(leaf, 0.8, about: CGPoint(x: 8, y: 5)))
            fill(light, CGRect(x: 5, y: 2, width: 6, height: 3))
            cg.setFillColor(hot.cgColor); cg.fill(CGRect(x: 2, y: 5, width: 12, height: 1))
        case "spark":
            var points: [CGPoint] = []
            for i in 0..<8 {
                let r: CGFloat = i % 2 == 0 ? 8.5 : 2.6
                let a = CGFloat(i) / 8 * 2 * .pi
                points.append(CGPoint(x: mid.x + cos(a) * r, y: mid.y + sin(a) * r))
            }
            let star = polygon(points)
            fillPath(base, star)
            fillPath(light, scaled(star, 0.62, about: mid))
            cg.setFillColor(UIColor.white.cgColor); cg.fill(CGRect(x: 7, y: 7, width: 3, height: 3))
        case "shade":
            fill(base.withAlphaComponent(0.45), rect)
            fill(base, rect.insetBy(dx: 1.5, dy: 1.5))
            fill(mix(color, .black, 0.65), rect.insetBy(dx: 3.5, dy: 3.5))
            fill(mix(color, .black, 0.85), rect.insetBy(dx: 5.5, dy: 5.5))
            cg.setFillColor(light.cgColor)
            cg.fill(CGRect(x: 4, y: 4, width: 3, height: 2)); cg.fill(CGRect(x: 4, y: 6, width: 1, height: 2))
        case "rock":
            let rock = polygon([CGPoint(x: 2, y: 3), CGPoint(x: 7, y: 0), CGPoint(x: 13, y: 3), CGPoint(x: 13, y: 8),
                                CGPoint(x: 8, y: 12), CGPoint(x: 2, y: 11), CGPoint(x: 0, y: 6)])
            fillPath(outline, rock)
            fillPath(base, scaled(rock, 0.8, about: CGPoint(x: 6.5, y: 6)))
            fillPath(light, polygon([CGPoint(x: 3, y: 4), CGPoint(x: 7, y: 2), CGPoint(x: 10, y: 4), CGPoint(x: 6, y: 6)]))
            cg.setFillColor(dark.cgColor); cg.fill(CGRect(x: 5, y: 8, width: 5, height: 2))
        case "star":
            var points: [CGPoint] = []
            for i in 0..<8 {
                let r: CGFloat = i % 2 == 0 ? 9.5 : 3.6
                let a = CGFloat(i) / 8 * 2 * .pi + 0.2
                points.append(CGPoint(x: mid.x + cos(a) * r, y: mid.y + sin(a) * r))
            }
            let star = polygon(points)
            fillPath(outline, star)
            fillPath(base, scaled(star, 0.74, about: mid))
            fillPath(light, scaled(star, 0.4, about: mid))
            cg.setFillColor(UIColor.white.cgColor); cg.fill(CGRect(x: 8, y: 8, width: 3, height: 3))
        case "orb":
            fill(outline, rect)
            fill(dark, rect.insetBy(dx: 1, dy: 1))
            fill(base, rect.insetBy(dx: 2, dy: 2).offsetBy(dx: -0.5, dy: -0.5))
            fill(light, CGRect(x: 4, y: 3, width: 4, height: 4))
        case "glow":
            // Stepped radial glow, drawn with additive blending in game.
            let steps: [(CGFloat, CGFloat, UIColor)] = [(0, 0.3, base), (2, 0.6, base), (3.5, 0.9, light),
                                                         (5, 1, hot), (6.5, 1, .white)]
            for (inset, alpha, c) in steps { fill(c.withAlphaComponent(alpha), rect.insetBy(dx: inset, dy: inset)) }
        case "flame0", "flame1", "flame2":
            let lean: CGFloat = kind == "flame0" ? -1.5 : (kind == "flame1" ? 0 : 1.5)
            let top: CGFloat = kind == "flame1" ? 0 : 2
            let flame = CGMutablePath()
            flame.move(to: CGPoint(x: 6 + lean, y: top))
            flame.addQuadCurve(to: CGPoint(x: 11.5, y: 12), control: CGPoint(x: 11 + lean * 0.5, y: 6))
            flame.addQuadCurve(to: CGPoint(x: 0.5, y: 12), control: CGPoint(x: 6, y: 20))
            flame.addQuadCurve(to: CGPoint(x: 6 + lean, y: top), control: CGPoint(x: 1 + lean * 0.5, y: 6))
            let foot = CGPoint(x: 6, y: 15)
            fillPath(mix(color, UIColor(red: 0.9, green: 0.15, blue: 0.05, alpha: 1), 0.35), flame)
            fillPath(base, scaled(flame, 0.78, about: foot))
            fillPath(UIColor(red: 1, green: 0.82, blue: 0.3, alpha: 1), scaled(flame, 0.52, about: foot))
            fillPath(UIColor(red: 1, green: 0.97, blue: 0.8, alpha: 1), scaled(flame, 0.28, about: foot))
        case "smoke":
            fill(UIColor(white: 0.72, alpha: 0.95), rect)
            fill(UIColor(white: 0.9, alpha: 1), rect.insetBy(dx: 1.5, dy: 1.5).offsetBy(dx: -1, dy: -1))
            fill(.white, CGRect(x: 3, y: 2, width: 4, height: 3))
        case "hit":
            cg.setFillColor(base.cgColor)
            cg.fill(CGRect(x: 9, y: 0, width: 3, height: 21)); cg.fill(CGRect(x: 0, y: 9, width: 21, height: 3))
            cg.setFillColor(light.cgColor)
            for d in [(4, 4), (15, 4), (4, 15), (15, 15), (6, 6), (13, 6), (6, 13), (13, 13)] {
                cg.fill(CGRect(x: d.0, y: d.1, width: 2, height: 2))
            }
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(x: 10, y: 2, width: 1, height: 17)); cg.fill(CGRect(x: 2, y: 10, width: 17, height: 1))
            fill(.white, CGRect(x: 7.5, y: 7.5, width: 6, height: 6))
        case "shockwave":
            // Bright leading edge with a fading wake inside it.
            let bands: [(CGFloat, CGFloat, CGFloat, UIColor)] = [(2.5, 3, 1, light), (5.5, 3, 0.85, base),
                                                                 (9, 4, 0.5, base), (14, 6, 0.25, base), (21, 8, 0.1, base)]
            for (inset, width, alpha, c) in bands {
                cg.setStrokeColor(c.withAlphaComponent(alpha).cgColor)
                cg.setLineWidth(width)
                cg.strokeEllipse(in: rect.insetBy(dx: inset, dy: inset))
            }
        case "aura":
            fill(base.withAlphaComponent(0.12), rect.insetBy(dx: 2, dy: 2))
            fill(base.withAlphaComponent(0.08), rect.insetBy(dx: 14, dy: 14))
            cg.setStrokeColor(base.withAlphaComponent(0.55).cgColor); cg.setLineWidth(3)
            cg.strokeEllipse(in: rect.insetBy(dx: 4, dy: 4))
            cg.setStrokeColor(hot.cgColor); cg.setLineWidth(2)
            cg.setLineDash(phase: 0, lengths: [7, 6])
            cg.strokeEllipse(in: rect.insetBy(dx: 2, dy: 2))
            cg.setLineDash(phase: 0, lengths: [])
        case "slash":
            // A crescent around (24, 36), thick in the middle and tapering at both ends.
            let c = CGPoint(x: 24, y: 36)
            for layer in 0..<3 {
                for i in 0...64 {
                    let t = CGFloat(i) / 64
                    let a = -1.25 + 2.5 * t
                    let w = sin(.pi * t)
                    let thickness: CGFloat = [1 + 9 * w, 1 + 5 * w, 0.8 + 2.2 * w][layer]
                    let r: CGFloat = 30 + [0, 1.5, 3][layer] * w
                    let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                    let tint: UIColor = [base.withAlphaComponent(0.8), light, .white][layer]
                    fill(tint, CGRect(x: p.x - thickness / 2, y: p.y - thickness / 2, width: thickness, height: thickness))
                }
            }
        case "pillar":
            // A column of light, fading out toward the sky.
            for y in 0..<80 {
                let fade = min(1, CGFloat(y) / 34)
                let bands: [(CGFloat, CGFloat, UIColor)] = [(20, 0.25, base), (14, 0.55, base), (8, 0.85, light), (3, 1, .white)]
                for (width, alpha, c) in bands {
                    cg.setFillColor(c.withAlphaComponent(alpha * fade).cgColor)
                    cg.fill(CGRect(x: (20 - width) / 2, y: CGFloat(y), width: width, height: 1))
                }
            }
        case "scorch":
            fill(UIColor(white: 0, alpha: 0.22), rect)
            fill(mix(color, .black, 0.8).withAlphaComponent(0.4), rect.insetBy(dx: 3, dy: 2))
            fill(mix(color, .black, 0.88).withAlphaComponent(0.5), rect.insetBy(dx: 8, dy: 4))
        case "lightning0", "lightning1", "lightning2", "lightning3":
            var seed = UInt32(kind.last!.wholeNumberValue ?? 0) &* 2_654_435_761 &+ 12345
            func jitter() -> CGFloat {
                seed = seed &* 1_103_515_245 &+ 12345
                return CGFloat(Int(seed >> 16) % 13) - 6
            }
            let main = CGMutablePath()
            var x: CGFloat = 14
            main.move(to: CGPoint(x: x, y: 0))
            var fork = CGPoint.zero
            for step in 1...10 {
                x = min(24, max(4, x + jitter()))
                let point = CGPoint(x: step == 10 ? 14 : x, y: CGFloat(step) * 11.2)
                main.addLine(to: point)
                if step == 4 { fork = point }
            }
            let branch = CGMutablePath()
            branch.move(to: fork)
            branch.addLine(to: CGPoint(x: fork.x + (fork.x < 14 ? 8 : -8), y: fork.y + 14))
            branch.addLine(to: CGPoint(x: fork.x + (fork.x < 14 ? 6 : -6), y: fork.y + 26))
            cg.setLineJoin(.miter)
            for (path, scale) in [(main as CGPath, CGFloat(1)), (branch as CGPath, CGFloat(0.6))] {
                for (width, c) in [(CGFloat(7), base.withAlphaComponent(0.45)), (3, base), (1, UIColor.white)] {
                    cg.setStrokeColor(c.cgColor); cg.setLineWidth(max(1, width * scale))
                    cg.addPath(path); cg.strokePath()
                }
            }
        case "wisp":
            // An open curl of spirit fire, with a pair of eyes in the dark core.
            let rows = [
                "         kk     ",
                "        kvk     ",
                "       kvk      ",
                "      kvck      ",
                "     kvccvk  k  ",
                "  k  kcccvkkvk  ",
                " kvkkcwwccvcvk  ",
                " kvvcwwwwcccvk  ",
                "kvccwkkkkkwccvk ",
                "kvcwkdddddkwcvk ",
                "kvcwkdwdwdkwcvk ",
                " kcwkdwdwdkwck  ",
                " kvcwkkkkkwcvk  ",
                "  kvccwwwccvk   ",
                "   kkvccvvkk    ",
                "     kkkvk      ",
                "        kk      "
            ]
            let palette: [Character: UIColor] = [
                "k": outline, "v": base, "d": dark,
                "c": UIColor(red: 0.38, green: 0.91, blue: 0.87, alpha: 1),
                "w": UIColor(red: 0.86, green: 1, blue: 0.96, alpha: 1)
            ]
            for (y, row) in rows.enumerated() {
                for (x, pixel) in row.enumerated() {
                    guard let shade = palette[pixel] else { continue }
                    cg.setFillColor(shade.cgColor)
                    cg.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        case "wispWake":
            // Two broken ripples show the damaging footprint without concealing the terrain.
            for i in 0..<64 {
                let angle = CGFloat(i) * .pi / 32
                let x = 23 + Int((22 * cos(angle)).rounded())
                let y = 11 + Int((10 * sin(angle)).rounded())
                if i % 16 < 11 {
                    cg.setFillColor(dark.withAlphaComponent(0.65).cgColor)
                    cg.fill(CGRect(x: x, y: y+1, width: 2, height: 1))
                    cg.setFillColor(light.cgColor)
                    cg.fill(CGRect(x: x, y: y, width: 2, height: 1))
                }
            }
        case "puddle":
            fill(dark.withAlphaComponent(0.7), rect)
            fill(base.withAlphaComponent(0.85), rect.insetBy(dx: 2, dy: 2))
            cg.setFillColor(light.cgColor)
            cg.fill(CGRect(x: 7, y: 5, width: 3, height: 2)); cg.fill(CGRect(x: 16, y: 9, width: 2, height: 2))
        case "shadow":
            fill(.black, rect)
        case "square":
            cg.setFillColor(UIColor.white.cgColor); cg.fill(rect)
        default: // ring
            cg.setStrokeColor(color.withAlphaComponent(0.75).cgColor); cg.setLineWidth(5)
            cg.strokeEllipse(in: rect.insetBy(dx: 3, dy: 3))
            cg.setStrokeColor(light.withAlphaComponent(0.9).cgColor); cg.setLineWidth(2)
            cg.strokeEllipse(in: rect.insetBy(dx: 1, dy: 1))
        }
    }

    static func mix(_ a: UIColor, _ b: UIColor, _ amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount,
                       blue: b1 + (b2 - b1) * amount, alpha: 1)
    }
}

import AVFAudio

// MARK: - Swarm sound design

/// One channel per event family. Their lockouts double as density limits, so a
/// magnet pulling in 150 gems cannot stack 150 voices or crowd out a warning.
private enum SwarmChannel: Int, CaseIterable {
    case cast, contact, pop, glass, wind, charge, special, warning, damage, loot, reveal, menu, cry
}

enum SwarmCue: Int, CaseIterable {
    case tap, choice, reroll, shard, cluster, hit, critical, knockout
    case shot, arc, slash, nova, spin, hurt, dash, danger, flank
    case rushCharge, rush, smash, frost, storm, bloom, hunt, blast
    case heal, magnet, prize, level, evolve, victory, defeat
    case smashCharge, frostCharge, stormCharge, bloomCharge, huntCharge

    fileprivate var channel: SwarmChannel {
        switch self {
        case .shot, .arc, .slash, .nova, .spin: .cast
        case .hit, .critical: .contact
        case .knockout: .pop
        case .shard, .cluster: .glass
        case .dash: .wind
        case .rushCharge, .smashCharge, .frostCharge, .stormCharge, .bloomCharge, .huntCharge: .charge
        case .rush, .smash, .frost, .storm, .bloom, .hunt, .blast: .special
        case .flank, .danger: .warning
        case .hurt: .damage
        case .prize, .heal, .magnet: .loot
        case .level, .evolve, .victory, .defeat: .reveal
        case .tap, .choice, .reroll: .menu
        }
    }

    var variants: Int {
        switch self {
        case .shard, .cluster, .hit, .critical, .knockout, .shot, .slash: 4
        default: 1
        }
    }

    /// Layered one-shots. The short, common cues leave room for longer
    /// material changes (ice cracking, static, rushing air) and voiced cries.
    func render(variant: Int, sampleRate: Double) -> [Float] {
        var sound = SwarmTransient(rate: sampleRate, seed: UInt32(501 + rawValue * 137 + variant * 73))
        let shift = 1 + [0, 0.058, -0.046, 0.027][variant]
        let peak: Double
        switch self {
        case .tap:
            sound.bend(660, 325, 0.046, 1)
            sound.dust(2500, 1100, 0.018, 0.45)
            peak = 0.13
        case .choice:
            sound.dust(3000, 1900, 0.035, 0.42)
            sound.bend(385, 210, 0.094, 1)
            sound.bend(1030, 1270, 0.093, 0.54, at: 0.017, grit: 0.35)
            peak = 0.205
        case .reroll:
            for offset in [0.0, 0.038, 0.105] {
                sound.dust(1200, 3750, 0.066, 1, at: offset, rise: 0.018)
                sound.bend(590, 330, 0.05, 0.5, at: offset + 0.014)
            }
            peak = 0.17
        case .shard, .cluster:
            // A small suction pop with a glass rim. Larger pulls shed flecks.
            sound.bend(695 * shift, 1160 * shift, 0.066, 1, grit: 0.34)
            sound.bend(2460 * shift, 2310 * shift, 0.037, 0.25)
            if self == .cluster {
                sound.flecks(6, span: 0.077, center: 2650)
                sound.bend(492, 802, 0.097, 0.52)
            }
            peak = self == .cluster ? 0.115 : 0.085
        case .hit, .critical:
            sound.dust(2880, 690, 0.034, 0.8)
            sound.bend(394 * shift, 185 * shift, 0.060, 1, grit: 0.5)
            if self == .critical {
                sound.bend(1320 * shift, 890, 0.089, 0.8, grit: 1.45)
                sound.flecks(3, span: 0.050, center: 1800)
            }
            peak = self == .critical ? 0.134 : 0.078
        case .knockout:
            sound.bend(815 * shift, 174 * shift, 0.094, 1, grit: 0.75)
            sound.dust(2250, 570, 0.057, 0.64)
            sound.bend(270 * shift, 122, 0.060, 0.57, at: 0.018)
            peak = 0.119
        case .shot:
            sound.bend(926 * shift, 217, 0.085, 0.86, grit: 0.24)
            sound.dust(1770, 840, 0.081, 0.89, rise: 0.009)
            peak = 0.092
        case .arc:
            sound.dust(3700, 860, 0.079, 0.91)
            sound.bend(856, 123, 0.098, 1, grit: 2.3)
            sound.flecks(5, span: 0.098, center: 1600)
            peak = 0.117
        case .slash:
            sound.dust(700 * shift, 3800, 0.106, 1, rise: 0.030)
            sound.bend(685 * shift, 260, 0.085, 0.31, at: 0.020)
            peak = 0.113
        case .spin:
            for offset in [0.0, 0.045, 0.086] {
                sound.dust(1630, 710, 0.069, 0.85, at: offset, rise: 0.014)
            }
            peak = 0.103
        case .nova:
            sound.bend(428, 125, 0.154, 1, grit: 0.45)
            sound.dust(1440, 475, 0.154, 1.2)
            peak = 0.123
        case .hurt:
            sound.dust(3670, 530, 0.094, 1)
            sound.bend(425, 110, 0.145, 1, grit: 2.45)
            sound.bend(239, 86, 0.182, 0.75, at: 0.059, grit: 1.76)
            peak = 0.287
        case .dash:
            sound.dust(460, 2980, 0.106, 1.2, rise: 0.027)
            sound.dust(1630, 245, 0.158, 1, at: 0.028, rise: 0.025)
            sound.bend(360, 92, 0.134, 0.67, at: 0.014)
            peak = 0.231
        case .danger:
            // Two rough, identical pulses, reserved for incoming boss tells.
            for offset in [0.0, 0.137] {
                sound.bend(318, 282, 0.133, 1, at: offset, grit: 1.81)
                sound.dust(1140, 620, 0.083, 0.39, at: offset)
            }
            peak = 0.211
        case .flank:
            // The warning comes from the threatened side. A gravelly bark
            // followed by a short stampede shares the boss alert's rough edge.
            sound.bend(267, 156, 0.28, 1, rise: 0.012, grit: 2.35)
            sound.dust(875, 492, 0.31, 1.35, rise: 0.021)
            for offset in [0.071, 0.12, 0.185, 0.222, 0.257, 0.306] {
                sound.bend(221, 91, 0.096, 0.74, at: offset, grit: 1.12)
                sound.dust(963, 280, 0.072, 1.4, at: offset)
            }
            peak = 0.203
        // A tactile onset on press, followed by half a second of anticipation.
        // Release is driven by the simulation, even if the game is paused.
        case .rushCharge:
            sound.dust(2690, 930, 0.088, 1, rise: 0.003)
            sound.bend(519, 172, 0.089, 0.67)
            sound.dust(435, 1680, 0.466, 1.05, rise: 0.398)
            sound.dust(2530, 700, 0.183, 0.86, at: 0.112, rise: 0.060)
            peak = 0.174
        case .smashCharge:
            sound.bend(244, 71, 0.204, 1.1, grit: 1.8)
            sound.dust(1040, 266, 0.188, 1.3)
            sound.dust(312, 165, 0.481, 1.63, rise: 0.351)
            for offset in [0.094, 0.21, 0.244, 0.306, 0.32, 0.373, 0.401] {
                sound.dust(1310, 441, 0.065, 0.89, at: offset)
                sound.bend(193, 114, 0.076, 0.53, at: offset, grit: 2.63)
            }
            peak = 0.195
        case .frostCharge:
            sound.bend(1931, 1730, 0.139, 0.49, grit: 0.24)
            sound.dust(3950, 2130, 0.052, 0.53)
            sound.dust(3020, 4470, 0.479, 0.32, rise: 0.32)
            for offset in [0.035, 0.14, 0.267, 0.304, 0.352, 0.369] {
                sound.bend(1570 + offset * 2360, 1680, 0.087, 0.35, at: offset, grit: 0.62)
                sound.dust(3480, 950, 0.036, 0.7, at: offset)
            }
            peak = 0.133
        case .stormCharge:
            sound.bend(101, 182, 0.481, 0.34, rise: 0.30, grit: 3.06)
            for offset in [0.0, 0.024, 0.089, 0.19, 0.223, 0.279, 0.329, 0.358, 0.394, 0.415] {
                sound.bend(710, 197, 0.063, 0.60, at: offset, grit: 4.9)
                sound.dust(2560, 1200, 0.058, 0.9, at: offset)
            }
            peak = 0.159
        case .bloomCharge:
            sound.bend(291, 674, 0.126, 0.86, rise: 0.006)
            sound.dust(2260, 810, 0.105, 0.80)
            sound.dust(720, 2710, 0.46, 0.65, rise: 0.312)
            for offset in [0.115, 0.248, 0.302, 0.358] {
                sound.bend(375, 981, 0.122, 0.48, at: offset, rise: 0.019, grit: 0.44)
            }
            peak = 0.148
        case .huntCharge:
            // A contracting reticle, two hard catches, then a moment of quiet.
            sound.dust(2720, 825, 0.038, 1.41)
            sound.bend(936, 876, 0.122, 0.67, grit: 1.26)
            sound.dust(1270, 2390, 0.263, 0.64, rise: 0.203)
            for offset in [0.214, 0.277] {
                sound.bend(797, 693, 0.079, 0.88, at: offset, grit: 1.59)
                sound.dust(3900, 1460, 0.047, 1, at: offset)
            }
            peak = 0.165
        case .rush:
            sound.dust(1900, 360, 0.395, 1.5, rise: 0.033)
            sound.bend(690, 112, 0.210, 1, grit: 0.39)
            sound.dust(2680, 490, 0.215, 1, at: 0.116, rise: 0.04)
            peak = 0.287
        case .smash, .blast:
            sound.bend(381, 67, 0.429, 1, grit: 0.97)
            sound.dust(1010, 150, 0.505, 1.75)
            sound.dust(3500, 1600, 0.102, 0.68)
            sound.flecks(21, span: 0.402, center: self == .smash ? 590 : 2110)
            if self == .smash {
                sound.bend(230, 93, 0.345, 0.82, at: 0.104, grit: 1.6)
            }
            peak = 0.34
        case .frost:
            sound.dust(3600, 1540, 0.442, 0.94)
            sound.bend(620, 305, 0.242, 0.99, grit: 0.97)
            sound.flecks(36, span: 0.488, center: 3040)
            peak = 0.27
        case .storm:
            for offset in [0.0, 0.049, 0.082, 0.176, 0.22] {
                sound.bend(574, 130, 0.093, 1, at: offset, grit: 4.42)
                sound.dust(3200, 630, 0.071, 0.96, at: offset)
            }
            sound.dust(398, 129, 0.352, 1, at: 0.064)
            peak = 0.314
        case .bloom:
            sound.dust(890, 270, 0.24, 1.52)
            sound.bend(170, 580, 0.265, 0.98, rise: 0.043, grit: 0.61)
            sound.flecks(17, span: 0.413, center: 1440)
            peak = 0.278
        case .hunt:
            // Serrated cut across the locked target, followed by a close thud.
            sound.dust(2470, 3880, 0.139, 1.4, rise: 0.017)
            for offset in [0.0, 0.017, 0.034, 0.046, 0.058, 0.068, 0.077, 0.084] {
                sound.dust(2980, 980, 0.021, 1.2, at: offset)
                sound.bend(776, 551, 0.019, 0.69, at: offset, grit: 1.9)
            }
            sound.bend(211, 83, 0.203, 1.16, at: 0.095, grit: 1.46)
            sound.dust(1960, 410, 0.171, 1.28, at: 0.102)
            peak = 0.312
        case .heal:
            sound.bend(341, 813, 0.187, 1, rise: 0.024, grit: 0.25)
            sound.flecks(6, span: 0.184, center: 1800)
            peak = 0.162
        case .magnet:
            sound.dust(190, 1860, 0.316, 1, rise: 0.251)
            sound.bend(178, 597, 0.306, 0.67, rise: 0.184, grit: 1.45)
            peak = 0.162
        case .victory:
            // Broad cheering swell and celebratory bursts over a heavy landing.
            sound.bend(212, 87, 0.418, 1, grit: 0.66)
            sound.dust(1100, 410, 0.186, 1.2)
            sound.dust(503, 795, 1.204, 1.57, rise: 0.355)
            sound.dust(1670, 1260, 1.036, 1, rise: 0.291)
            for offset in [0.126, 0.395, 0.544] {
                sound.dust(3210, 745, 0.272, 1.16, at: offset)
                sound.bend(275, 93, 0.265, 0.65, at: offset, grit: 0.79)
                for spark in [0.04, 0.053, 0.11, 0.119, 0.167, 0.21] {
                    sound.dust(3720, 1400, 0.048, 0.67, at: offset + spark)
                }
            }
            peak = 0.282
        case .prize, .level:
            // Latch releasing, followed by a spray of tiny glass fragments.
            sound.bend(510, 187, 0.146, 0.97)
            sound.dust(2800, 1210, 0.089, 0.67)
            sound.bend(518, 1290, 0.183, 0.54, at: 0.034, rise: 0.032, grit: 0.26)
            let length = self == .level ? 0.36 : 0.236
            sound.flecks(Int(59 * length), span: length, center: 2280)
            if self != .prize {
                sound.dust(1420, 3040, length, 0.49, rise: 0.09)
                sound.bend(295, 132, 0.235, 0.72, at: 0.046)
            }
            peak = self == .prize ? 0.197 : 0.26
        case .evolve:
            sound.bend(124, 790, 0.482, 0.43, rise: 0.365, grit: 1.8)
            sound.dust(382, 3490, 0.531, 1.25, rise: 0.434)
            sound.flecks(18, span: 0.45, center: 1940)
            peak = 0.222
        case .defeat:
            sound.dust(1510, 180, 0.51, 1, at: 0.092)
            sound.bend(348, 78, 0.6, 0.94, at: 0.10, rise: 0.024, grit: 1.37)
            sound.flecks(10, span: 0.43, center: 576)
            peak = 0.255
        }
        return sound.samples(peak: peak)
    }
}

/// Short gliding resonances and swept band-pass noise. Rendering is deterministic
/// and entirely off the main thread and the audio render callback.
private struct SwarmTransient {
    let rate: Double
    var seed: UInt32
    var mix = [Double]()

    @_optimize(speed)
    private mutating func random() -> Double {
        seed = seed &* 1664525 &+ 1013904223
        return Double(seed) / 4294967296
    }

    mutating func bend(_ from: Double, _ to: Double, _ length: Double, _ gain: Double,
                       at: Double = 0, rise: Double = 0.001, grit: Double = 0) {
        layer(from, to, length, gain, at, rise, grit: grit, noise: false)
    }

    mutating func dust(_ from: Double, _ to: Double, _ length: Double, _ gain: Double,
                       at: Double = 0, rise: Double = 0.001) {
        layer(from, to, length, gain, at, rise, grit: 0, noise: true)
    }

    mutating func flecks(_ count: Int, span: Double, center: Double) {
        for _ in 0..<count {
            let at = span * random()
            let pitch = center * (0.57 + 0.9 * random())
            let gain = (0.21 + 0.51 * random()) * (1 - 0.74 * at / span)
            bend(pitch, pitch * 0.88, 0.017 + 0.028 * random(), gain, at: at, grit: 0.36)
            dust(pitch, 701, 0.018, gain * 0.47, at: at)
        }
    }

    @_optimize(speed)
    private mutating func layer(_ from: Double, _ to: Double, _ length: Double, _ gain: Double,
                                _ at: Double, _ rise: Double, grit: Double, noise: Bool) {
        let start = Int(rate * at)
        let count = Int(rate * length)
        if mix.count < start + count {
            mix.append(contentsOf: repeatElement(0, count: start + count - mix.count))
        }
        var phase = 0.0, low = 0.0, band = 0.0
        let attack = rise / length
        let radians = 2 * Double.pi / rate
        for i in 0..<count {
            let p = Double(i) / Double(count - 1)
            let decay = max(0, 1 - (p - attack) / (1 - attack))
            let envelope = p < attack ? p / attack : decay * decay * decay
            let sweep = from < to ? p * p : 1 - pow(1 - p, 4)
            let step = radians * (from + (to - from) * sweep)
            let value: Double
            if noise {
                low += step * band
                band += step * (2 * random() - 1 - low - 0.66 * band)
                value = band
            } else {
                phase += step
                value = sin(phase + grit * (1 - p) * sin(phase * 2.37))
            }
            mix[start + i] += gain * envelope * value
        }
    }

    @_optimize(speed)
    func samples(peak: Double) -> [Float] {
        // Tame unusually hot transients before normalizing each clip to its
        // mix budget. Nothing in this path depends on the user's volume.
        var out = [Float](repeating: 0, count: mix.count)
        var maxSample = 0.0001
        for i in mix.indices {
            let x = mix[i] / (1 + abs(mix[i]) * 0.56)
            maxSample = max(maxSample, abs(x))
            out[i] = Float(x)
        }
        let scale = Float(peak / maxSample)
        for i in out.indices { out[i] *= scale }
        return out
    }
}

/// Shared by the roster, Dex preview and SpriteKit. The app's existing ambient
/// session keeps silent mode and other apps' audio intact.
final class PlayHardSounds {
    static let shared = PlayHardSounds()
    private let queue = DispatchQueue(label: "Nanobeasts.SwarmAudio", qos: .userInitiated)
    private let mixer = Mixer()
    private var next = [SwarmChannel: Double]()
    private var active = false
    private var suspended = false
    private var interrupted = false
    private var muted = false
    private var enabled: Bool { active && !muted && !suspended && !interrupted }

    private init() {
        // Process-lifetime singleton. Interruption callbacks can arrive while
        // the scene is paused, so recovery does not rely on SpriteKit ticks.
        let center = NotificationCenter.default
        _ = center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [self] _ in
            suspended = true
            silence()
        }
        _ = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [self] _ in
            suspended = false
            interrupted = false
        }
        _ = center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            interrupted = raw == AVAudioSession.InterruptionType.began.rawValue
            if interrupted { silence() }
        }
        _ = center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [self] _ in
            interrupted = false
            silence()
        }
    }

    func prepare(battle: Bool = true) {
        active = true
        muted = UserDefaults.standard.bool(forKey: "playHardMuted")
        guard enabled else { return }
        queue.async { [mixer] in
            _ = mixer.start()
            if battle { mixer.preload(on: self.queue) }
        }
    }

    func setMuted(_ value: Bool) {
        UserDefaults.standard.set(value, forKey: "playHardMuted")
        muted = value
        if value {
            silence()
        } else {
            play(.tap)
        }
    }

    func stop() {
        active = false
        silence()
    }

    private func silence() {
        next.removeAll(keepingCapacity: true)
        queue.async { [mixer] in mixer.stop() }
    }

    func play(_ cue: SwarmCue, spacing: Double = 0.09, pan: Float = 0) {
        guard enabled else { return }
        let now = CACurrentMediaTime()
        guard now >= next[cue.channel, default: 0] else { return }
        next[cue.channel] = now + spacing
        queue.async { [mixer] in
            // A late route change should not replay a backlog of stale hits.
            guard CACurrentMediaTime() - now < 0.18 else { return }
            let clip = mixer.effect(cue, variant: Int.random(in: 0..<cue.variants))
            mixer.play(clip, channel: cue.channel, gain: 1, pan: pan)
        }
    }

    /// Only an explicit Dex preview may sound while Swarm effects are muted.
    func cry(name: String, rival: Bool = false, preview: Bool = false) {
        guard active, !suspended, !interrupted, preview || !muted else { return }
        let now = CACurrentMediaTime()
        if rival && now < next[.cry, default: 0] { return }
        next[.cry] = now + 0.86
        queue.async { [mixer] in
            mixer.play(mixer.cry(name), channel: .cry, gain: rival ? 0.32 : 0.40, pan: 0)
        }
    }

    /// All graph operations, file-free synthesis, and clip access live on one
    /// serial queue. One prefetch at a time lets taps jump ahead of the rest.
    private final class Mixer {
        private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        private var engine: AVAudioEngine?
        private var voices = [SwarmChannel: AVAudioPlayerNode]()
        private var starts = [SwarmChannel: Double]()
        private var effects = [SwarmCue: [Int: AVAudioPCMBuffer]]()
        private let cries = NSCache<NSString, AVAudioPCMBuffer>()
        private var retryAfter = 0.0
        private var pending = SwarmCue.allCases.reversed().flatMap { cue in
            (0..<cue.variants).map { (cue, $0) }
        }
        private var warming = false

        init() { cries.countLimit = 10 }

        func preload(on queue: DispatchQueue) {
            guard !warming, !pending.isEmpty, engine != nil else { return }
            warming = true
            queue.async { [self] in
                warming = false
                guard engine != nil, let (cue, index) = pending.popLast() else { return }
                _ = effect(cue, variant: index)
                preload(on: queue)
            }
        }

        func start() -> Bool {
            if engine?.isRunning == true { return true }
            guard CACurrentMediaTime() >= retryAfter else { return false }
            // Rebuild after e.g. a Bluetooth route change stops the graph.
            stop()
            let graph = AVAudioEngine()
            for channel in SwarmChannel.allCases {
                let node = AVAudioPlayerNode()
                graph.attach(node)
                graph.connect(node, to: graph.mainMixerNode, format: format)
                voices[channel] = node
            }
            do {
                try graph.start()
                engine = graph
                return true
            } catch {
                voices.removeAll()
                retryAfter = CACurrentMediaTime() + 1
                return false
            }
        }

        func stop() {
            engine?.stop()
            starts.removeAll(keepingCapacity: true)
            voices.removeAll()
            engine = nil
        }

        func play(_ buffer: AVAudioPCMBuffer?, channel: SwarmChannel, gain: Float, pan: Float) {
            guard let buffer, start(), let voice = voices[channel] else { return }
            // Leave solo sounds intact. Reserve headroom when several attacks,
            // pickups and impacts start together, including on mono routes.
            let now = CACurrentMediaTime()
            starts[channel] = now
            let burst = starts.values.lazy.filter { now - $0 < 0.085 }.count
            voice.volume = gain * (burst >= 4 ? 0.5 : 1)
            voice.pan = max(-1, min(1, pan))
            voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
            if !voice.isPlaying { voice.play() }
        }

        func effect(_ cue: SwarmCue, variant: Int) -> AVAudioPCMBuffer? {
            if let cached = effects[cue]?[variant] { return cached }
            let result = buffer(cue.render(variant: variant, sampleRate: format.sampleRate))
            effects[cue, default: [:]][variant] = result
            return result
        }

        func cry(_ name: String) -> AVAudioPCMBuffer? {
            if let cached = cries.object(forKey: name as NSString) { return cached }
            let samples = PlayHardCries.render(name: name, sampleRate: format.sampleRate)
            guard let result = buffer(samples) else { return nil }
            cries.setObject(result, forKey: name as NSString)
            return result
        }

        private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
            let count = AVAudioFrameCount(samples.count)
            guard count > 0, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
                  let data = pcm.floatChannelData?[0] else { return nil }
            pcm.frameLength = count
            samples.withUnsafeBufferPointer { source in
                if let base = source.baseAddress { data.update(from: base, count: samples.count) }
            }
            return pcm
        }
    }
}

extension SwarmCue {
    static func charge(_ style: PlayHardFighter.Style) -> SwarmCue {
        switch style {
        case .rush: .rushCharge
        case .guardBreak: .smashCharge
        case .frost: .frostCharge
        case .storm: .stormCharge
        case .bloom: .bloomCharge
        case .hunt: .huntCharge
        }
    }
}
