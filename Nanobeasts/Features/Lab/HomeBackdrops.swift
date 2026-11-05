import ImageIO
import SwiftUI
import UIKit

/// Home backdrop under comparison. The picker for it lives in Settings, in Debug builds only.
enum HomeBackdropStyle: String, CaseIterable, Identifiable {
    case grid
    case spotlight
    case aurora

    static let storageKey = "nanobeasts.homeBackdrop.preview"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid: "Grid"
        case .spotlight: "Spotlight"
        case .aurora: "Aurora"
        }
    }
}

/// Where the creature sits on Home, as a fraction of the full-screen backdrop.
private let homeCreatureFocus = UnitPoint(x: 0.5, y: 0.41)

/// Variation A: a stage light. A soft accent spotlight falls on the creature,
/// a fine dot matrix fades out from it, a glow pools on the floor beneath, and
/// the corners settle into a vignette. The light breathes slowly.
struct HomeSpotlightBackground: View {
    var animates = true

    @Environment(\.colorScheme) private var colorScheme
    @State private var breathing = false

    var body: some View {
        let dark = colorScheme == .dark
        GeometryReader { proxy in
            let size = proxy.size
            let focus = CGPoint(x: size.width * homeCreatureFocus.x, y: size.height * homeCreatureFocus.y)

            ZStack {
                // Light falling from above.
                LinearGradient(
                    colors: [NanoTheme.teal.opacity(dark ? 0.12 : 0.08), .clear],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.6)
                )

                // Dot matrix, clearest around the creature.
                Canvas { context, canvasSize in
                    let step: CGFloat = 14
                    var dots = Path()
                    for y in stride(from: step / 2, to: canvasSize.height, by: step) {
                        for x in stride(from: step / 2, to: canvasSize.width, by: step) {
                            dots.addEllipse(in: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6))
                        }
                    }
                    context.fill(dots, with: .color(NanoTheme.ink.opacity(dark ? 0.17 : 0.16)))
                }
                .mask(
                    RadialGradient(
                        colors: [.white, .white.opacity(0.4), .clear],
                        center: homeCreatureFocus,
                        startRadius: 30,
                        endRadius: size.height * 0.62
                    )
                )

                // The spotlight itself.
                RadialGradient(
                    colors: [
                        NanoTheme.teal.opacity(dark ? 0.30 : 0.20),
                        NanoTheme.teal.opacity(dark ? 0.08 : 0.05),
                        .clear,
                    ],
                    center: homeCreatureFocus,
                    startRadius: 0,
                    endRadius: size.width * 0.78
                )
                .scaleEffect(breathing ? 1.06 : 0.95, anchor: homeCreatureFocus)
                .opacity(breathing ? 1 : 0.78)

                // Glow pooling on the floor under the creature.
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [NanoTheme.teal.opacity(dark ? 0.24 : 0.14), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 160
                        )
                    )
                    .frame(width: 320, height: 76)
                    .position(x: focus.x, y: focus.y + size.width * 0.34)

                // Vignette.
                RadialGradient(
                    colors: [.clear, .black.opacity(dark ? 0.55 : 0.07)],
                    center: homeCreatureFocus,
                    startRadius: size.width * 0.45,
                    endRadius: size.height * 0.78
                )
            }
            .frame(width: size.width, height: size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard animates else { return }
            withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) {
                breathing = true
            }
        }
    }
}

/// Variation B: a night sky. Large, soft accent glows drift slowly behind the
/// creature over a field of twinkling specks, and the bottom settles back into
/// the page colour so the cards sit on calm ground.
///
/// Home passes the creature's main artwork colour as both `primary` and
/// `secondary`, so the sky is one hue fading to black. Colours cross-fade when
/// the creature changes.
struct HomeAuroraBackground: View {
    var primary: Color = NanoTheme.teal
    var secondary: Color = NanoTheme.cyan
    var animates = true

    @Environment(\.colorScheme) private var colorScheme
    @State private var drifting = false
    @State private var twinkling = false

    var body: some View {
        let dark = colorScheme == .dark
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height

            ZStack {
                glow(primary, diameter: w * 1.35, opacity: dark ? 0.36 : 0.24)
                    .offset(x: drifting ? -w * 0.20 : w * 0.08, y: drifting ? -h * 0.30 : -h * 0.20)
                glow(secondary, diameter: w * 1.1, opacity: dark ? 0.28 : 0.18)
                    .offset(x: drifting ? w * 0.30 : w * 0.10, y: drifting ? -h * 0.02 : -h * 0.13)
                glow(primary, diameter: w * 0.95, opacity: dark ? 0.18 : 0.11)
                    .offset(x: drifting ? -w * 0.05 : -w * 0.32, y: drifting ? h * 0.16 : h * 0.06)

                HomeStarfield(seed: 1, count: 56, lightColor: primary)
                    .opacity(twinkling ? 0.3 : 1)
                HomeStarfield(seed: 2, count: 48, lightColor: secondary)
                    .opacity(twinkling ? 1 : 0.3)

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.48),
                        .init(color: NanoTheme.background.opacity(0.85), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: w, height: h)
        }
        .clipped()
        .animation(.easeInOut(duration: 1.2), value: primary)
        .animation(.easeInOut(duration: 1.2), value: secondary)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard animates else { return }
            withAnimation(.easeInOut(duration: 16).repeatForever(autoreverses: true)) {
                drifting = true
            }
            withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) {
                twinkling = true
            }
        }
    }

    private func glow(_ color: Color, diameter: CGFloat, opacity: Double) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [color.opacity(opacity), color.opacity(opacity * 0.35), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: diameter / 2
                )
            )
            .frame(width: diameter, height: diameter)
    }
}

/// A fixed scatter of specks, the same on every launch for a given seed.
/// Drawn once; twinkling is an opacity change on the whole layer.
private struct HomeStarfield: View {
    let seed: UInt64
    let count: Int
    var lightColor: Color = NanoTheme.teal

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            var state = seed &* 0x9E37_79B9_7F4A_7C15
            func next() -> CGFloat {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return CGFloat(state >> 33) / CGFloat(UInt64(1) << 31)
            }
            let dark = colorScheme == .dark
            let color = dark ? Color.white : lightColor
            for _ in 0..<count {
                let point = CGPoint(x: next() * size.width, y: next() * size.height * 0.78)
                let radius = 0.5 + next() * 1.1
                let alpha = (0.15 + next() * 0.5) * (dark ? 1 : 0.6)
                context.fill(
                    Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                    with: .color(color.opacity(alpha))
                )
                // The brightest few get a small four-point glint.
                if radius > 1.45 {
                    var glint = Path()
                    glint.move(to: CGPoint(x: point.x - 4, y: point.y))
                    glint.addLine(to: CGPoint(x: point.x + 4, y: point.y))
                    glint.move(to: CGPoint(x: point.x, y: point.y - 4))
                    glint.addLine(to: CGPoint(x: point.x, y: point.y + 4))
                    context.stroke(glint, with: .color(color.opacity(alpha * 0.6)), lineWidth: 0.6)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

#if DEBUG
/// Development-only switch for comparing Home backdrops on device.
struct HomeBackdropPreviewPicker: View {
    @AppStorage(HomeBackdropStyle.storageKey) private var selection: HomeBackdropStyle = .aurora

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Home background (preview)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NanoTheme.text)
            Picker("Home background", selection: $selection) {
                ForEach(HomeBackdropStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}
#endif

/// A creature's two colours, both read from its artwork, so they always belong
/// together (Ampaw is yellow and blue, whatever its types say).
struct CreaturePalette: Equatable {
    let primary: UIColor
    let secondary: UIColor

    /// The colours as an interface accent: same hues, lifted to stay bright on black.
    var accent: Color { Color(uiColor: primary.ringReady) }
    /// A lighter tone of the main colour, so the accent never brings in a second hue.
    var accentSecondary: Color {
        Color(uiColor: primary.ringReady.withAlphaComponent(1).mixedTowardWhite(by: 0.35))
    }
}

/// Reads a creature's palette from its artwork: a 48 px thumbnail and a hue
/// histogram of its saturated pixels. The heaviest hue is the main colour; the
/// next heaviest hue at least 60° away is the second, or a lighter tone of the
/// main colour when the artwork has only one. About 20 ms off the main thread,
/// then remembered per stage across launches.
enum CreatureColors {
    private static let defaultsKey = "nanobeasts.creaturePalettes.v1"
    @MainActor private static var memory: [String: CreaturePalette] = [:]

    @MainActor
    static func cached(for stage: CreatureStage) -> CreaturePalette? {
        if let palette = memory[stage.id] { return palette }
        guard let stored = UserDefaults.standard.dictionary(forKey: defaultsKey)?[stage.id] as? [Double],
              stored.count == 6 else { return nil }
        let palette = makePalette(stored)
        memory[stage.id] = palette
        return palette
    }

    @MainActor
    static func resolve(_ stage: CreatureStage) async -> CreaturePalette? {
        if let palette = cached(for: stage) { return palette }
        guard let data = try? await R2ArtworkCache.shared.data(for: R2AssetManifest.url(for: stage.imageKey)),
              let values = await Task.detached(priority: .utility, operation: { read(from: data) }).value
        else { return nil }
        let palette = makePalette(values)
        memory[stage.id] = palette
        var stored = UserDefaults.standard.dictionary(forKey: defaultsKey) ?? [:]
        stored[stage.id] = values
        UserDefaults.standard.set(stored, forKey: defaultsKey)
        return palette
    }

    private static func makePalette(_ v: [Double]) -> CreaturePalette {
        CreaturePalette(primary: UIColor(red: v[0], green: v[1], blue: v[2], alpha: 1),
                        secondary: UIColor(red: v[3], green: v[4], blue: v[5], alpha: 1))
    }

    private static func read(from data: Data) -> [Double]? {
        let side = 48
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: side,
              ] as CFDictionary)
        else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        var buckets = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 18)
        for index in stride(from: 0, to: pixels.count, by: 4) where pixels[index + 3] >= 200 {
            let r = Double(pixels[index]) / 255, g = Double(pixels[index + 1]) / 255, b = Double(pixels[index + 2]) / 255
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high > 0 ? (high - low) / high : 0
            guard saturation >= 0.35, high >= 0.25 else { continue }
            var hue = high == r ? (g - b) / (high - low) : high == g ? 2 + (b - r) / (high - low) : 4 + (r - g) / (high - low)
            hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)
            let bucket = Int(hue / 20) % 18, weight = saturation * high
            buckets[bucket].weight += weight
            buckets[bucket].r += r * weight
            buckets[bucket].g += g * weight
            buckets[bucket].b += b * weight
        }
        let ranked = buckets.indices.sorted { buckets[$0].weight > buckets[$1].weight }
        guard let top = ranked.first, buckets[top].weight > 0 else { return nil }
        let average = { (i: Int) -> [Double] in
            let k = buckets[i]
            return [k.r / k.weight, k.g / k.weight, k.b / k.weight]
        }
        let main = average(top)
        let second = ranked.dropFirst().first { index in
            let gap = abs(index - top), distance = min(gap, 18 - gap)
            return distance >= 3 && buckets[index].weight >= buckets[top].weight * 0.12
        }
        return main + (second.map(average) ?? main.map { $0 + (1 - $0) * 0.35 })
    }
}

extension UIColor {
    /// The same hue lifted to ring brightness, so a deep artwork colour still
    /// reads as a bright gauge on the dark page.
    var ringReady: UIColor {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return self }
        return UIColor(hue: hue, saturation: min(saturation, 0.85), brightness: max(brightness, 0.92), alpha: 1)
    }
}

private extension UIColor {
    func mixedTowardWhite(by amount: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r + (1 - r) * amount, green: g + (1 - g) * amount, blue: b + (1 - b) * amount, alpha: 1)
    }
}
