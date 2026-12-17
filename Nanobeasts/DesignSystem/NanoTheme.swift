import SwiftUI
import CoreText
import UIKit

enum NanoAccentPreference {
    private static let key = "nanobeasts.interface-accent.v1"

    static var current: NanoAccent {
        get {
            UserDefaults.standard.string(forKey: key)
                .flatMap(NanoAccent.init(rawValue:))
                ?? .mint
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }
}

/// The accent pair is read by hundreds of views on every render. Building it
/// reads a preference and converts and derives colours, so the result is
/// kept until the accent picked in Settings changes.
private enum NanoAccentColors {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: (accent: NanoAccent, habitat: NanoPaletteSource?, teal: Color, cyan: Color)?

    static var current: (teal: Color, cyan: Color) {
        let accent = NanoAccentPreference.current
        let habitat = NanoHabitatPreference.paletteSource
        lock.lock()
        defer { lock.unlock() }
        if let cached, cached.accent == accent, cached.habitat == habitat { return (cached.teal, cached.cyan) }
        let teal = Color.nanoVivid(habitat.map { Color(uiColor: UIColor(hex: $0.accentHex)) } ?? accent.color)
        let cyan = Color.nanoVivid(habitat.map { Color(uiColor: UIColor(hex: $0.secondaryHex)) } ?? accent.secondaryColor)
        cached = (accent, habitat, teal, cyan)
        return (teal, cyan)
    }
}

/// The user's Appearance choice. Dark is the original look and the default.
enum NanoAppearance: String, CaseIterable, Identifiable {
    case dark, light, system

    static let storageKey = "nanobeasts.appearance.v1"

    var id: Self { self }

    var title: String {
        switch self {
        case .dark: String(localized: "Dark")
        case .light: String(localized: "Light")
        case .system: String(localized: "System")
        }
    }

    /// `nil` follows the iPhone's own setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }
}

#if canImport(UIKit)
typealias NanoPlatformColor = UIColor
#else
typealias NanoPlatformColor = NSColor
#endif

extension NanoPlatformColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    /// A deeper, slightly richer tone of the same hue, so bright accents stay
    /// readable on the light palette.
    func deepened(_ factor: CGFloat = 0.58) -> NanoPlatformColor {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        #if canImport(UIKit)
        guard getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return self }
        #else
        guard let rgb = usingColorSpace(.deviceRGB) else { return self }
        rgb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        #endif
        return NanoPlatformColor(hue: hue, saturation: min(saturation * 1.12, 1),
                                 brightness: brightness * factor, alpha: alpha)
    }
}

extension Color {
    /// Resolves per view: forced-dark screens keep dark values inside a light app.
    static func nano(dark: NanoPlatformColor, light: NanoPlatformColor) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? light : dark })
        #else
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? light : dark })
        #endif
    }

    /// Bright in Dark; a deeper tone of the same hue in Light.
    static func nanoVivid(_ color: Color, lightFactor: CGFloat = 0.58) -> Color {
        let base = NanoPlatformColor(color)
        return nano(dark: base, light: base.deepened(lightFactor))
    }
}

enum NanoTheme {
    // Light palette: Japanese colours for UI (nuevo.tokyo) — no pure white or black.
    // Shironeri page, Gofuniro cards, Shiraumenezu insets, Shironezu borders, sumi ink.
    // Dark surfaces follow the active Home habitat.
    static var background: Color { NanoSurfaces.current.background }
    static var surface: Color { NanoSurfaces.current.surface }
    /// Cards and panels that sit on the page.
    static var panel: Color { NanoSurfaces.current.panel }
    static var elevated: Color { NanoSurfaces.current.elevated }
    static var border: Color { NanoSurfaces.current.border }
    /// Primary text.
    static var text: Color { NanoSurfaces.current.text }
    /// The contrasting base for hairlines, tints and inset fills (use with opacity).
    static var ink: Color { NanoSurfaces.current.text }
    static var secondaryText: Color { NanoSurfaces.current.secondaryText }
    static var mutedText: Color { NanoSurfaces.current.mutedText }
    /// Shadows read heavy on a light page, so they soften there.
    static let shadow = Color.nano(dark: .black, light: NanoPlatformColor(white: 0.25, alpha: 0.45))

    static var teal: Color { NanoAccentColors.current.teal }
    static var cyan: Color { NanoAccentColors.current.cyan }
    /// Text and icons placed on an accent fill.
    static let onAccent = Color.nano(dark: .black, light: NanoPlatformColor(hex: 0xFFFFFC))

    static let pink = Color.nanoVivid(Color(red: 0.957, green: 0.447, blue: 0.714), lightFactor: 0.72)
    static let green = Color.nanoVivid(Color(red: 0.525, green: 0.937, blue: 0.675), lightFactor: 0.6)
    static let orange = Color.nanoVivid(Color(red: 0.984, green: 0.467, blue: 0.086), lightFactor: 0.85)
    static let purple = Color.nanoVivid(Color(red: 0.655, green: 0.545, blue: 0.980), lightFactor: 0.72)
    static let danger = Color.nanoVivid(Color(red: 0.937, green: 0.267, blue: 0.267), lightFactor: 0.85)
    static var glow: Color { teal.opacity(0.22) }

    static var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [
                background,
                NanoAccentPreference.current.backgroundGlow,
                background,
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// Silkscreen, the app's second pixel face: proportional, so numbers and
/// commas sit tight. Used where data is read (today's panel, tab bar, Stats,
/// Dex); Press Start stays the display face everywhere else.
enum NanoSilkscreen {
    static let postScriptName = "Silkscreen-Regular"
    /// Silkscreen draws smaller per point than Press Start; this makes the
    /// same nominal size read a touch larger than a cap-height match.
    static let scale: CGFloat = 1.55

    private static let registered: Bool = {
        guard let data = UpdateArt.data("font-Silkscreen-Regular") as CFData?,
              let provider = CGDataProvider(data: data),
              let font = CGFont(provider) else { return false }
        return CTFontManagerRegisterGraphicsFont(font, nil)
    }()

    static func font(_ size: CGFloat) -> Font {
        _ = registered
        return .custom(postScriptName, size: (size * scale).rounded())
    }
}

enum NanoFont {
    /// The display face. The retro look draws every label in pixel type; the
    /// pixel face is much wider per point, so sizes scale down to keep layouts.
    static func aldrich(_ size: CGFloat) -> Font {
        pixel(max(6, (size * 0.66).rounded()))
    }

    static func pixel(_ size: CGFloat) -> Font {
        .custom("PressStart2P-Regular", size: size)
    }

    static func spaceMono(_ size: CGFloat, bold: Bool = false) -> Font {
        pixel(max(6, (size * 0.72).rounded()))
    }

    /// The same calls, drawn in Silkscreen.
    enum Silk {
        static func pixel(_ size: CGFloat) -> Font { NanoSilkscreen.font(size) }
        static func aldrich(_ size: CGFloat) -> Font { pixel(max(6, (size * 0.66).rounded())) }
        static func spaceMono(_ size: CGFloat, bold: Bool = false) -> Font { pixel(max(6, (size * 0.72).rounded())) }
    }
}

struct NanoCardModifier: ViewModifier {
    var padding: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                PixelRect(cornerRadius: 24)
                    .fill(NanoTheme.surface.opacity(0.92))
                    .overlay(
                        PixelRect(cornerRadius: 24)
                            .stroke(NanoTheme.border, lineWidth: 1)
                    )
            )
    }
}

struct NanoHUDCardModifier: ViewModifier {
    var tint: Color = NanoTheme.teal
    var radius: CGFloat = 22
    var padding: CGFloat = 16
    var illuminated = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                PixelRect(cornerRadius: radius)
                    .fill(
                        LinearGradient(
                            colors: illuminated
                                ? [tint.opacity(0.24), NanoTheme.surface.opacity(0.98), NanoTheme.surface]
                                : [NanoTheme.surface.opacity(0.98), NanoTheme.surface.opacity(0.94)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        PixelRect(cornerRadius: radius)
                            .stroke(tint.opacity(illuminated ? 0.50 : 0.24), lineWidth: 1)
                    )
            )
    }
}

extension View {
    func nanoCard(padding: CGFloat = 18) -> some View {
        modifier(NanoCardModifier(padding: padding))
    }

    func nanoHUDCard(
        tint: Color = NanoTheme.teal,
        radius: CGFloat = 22,
        padding: CGFloat = 16,
        illuminated: Bool = false
    ) -> some View {
        modifier(
            NanoHUDCardModifier(
                tint: tint,
                radius: radius,
                padding: padding,
                illuminated: illuminated
            )
        )
    }
}

struct LabGridBackground: View {
    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                var path = Path()
                let spacing: CGFloat = 24

                for x in stride(from: 0, through: size.width, by: spacing) {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: 0, through: size.height, by: spacing) {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(path, with: .color(NanoTheme.teal.opacity(0.035)), lineWidth: 0.7)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .allowsHitTesting(false)
    }
}

/// A quiet Game of Life colony living on the lab grid: cells are born and fade
/// away in the accent colour, and fresh patterns are seeded whenever the colony
/// dies out or settles into a loop, so the page always feels like a running
/// experiment. Reduce Motion holds a single still generation.
struct LabSimulationBackground: View {
    var animates = true

    @Environment(\.scenePhase) private var scenePhase
    @State private var colony = LabColony()

    private static let spacing: CGFloat = 24
    private static let generationSeconds = 1.6

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !animates || scenePhase != .active)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let columns = Int(ceil(size.width / Self.spacing))
                let rows = Int(ceil(size.height / Self.spacing))
                guard columns > 2, rows > 2 else { return }
                let generation = animates ? Int(time / Self.generationSeconds) : 0
                let fade = animates
                    ? min(1, (time / Self.generationSeconds - Double(generation)) / 0.45)
                    : 1
                let eased = fade * fade * (3 - 2 * fade)
                let (previous, current) = colony.cells(columns: columns, rows: rows, generation: generation)
                let tint = NanoTheme.teal

                for index in 0..<current.count where current[index] || previous[index] {
                    let alpha: Double = switch (previous[index], current[index]) {
                    case (true, true): 1
                    case (false, true): eased
                    default: 1 - eased
                    }
                    guard alpha > 0.01 else { continue }
                    let rect = CGRect(x: CGFloat(index % columns) * Self.spacing,
                                      y: CGFloat(index / columns) * Self.spacing,
                                      width: Self.spacing, height: Self.spacing).insetBy(dx: 3.5, dy: 3.5)
                    context.fill(Path(rect),
                                 with: .color(tint.opacity(0.085 * alpha)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Game of Life state behind `LabSimulationBackground`. Not observed: the
/// timeline drives redraws and the colony simply steps to the generation asked for.
private final class LabColony {
    private var columns = 0
    private var rows = 0
    private var generation = 0
    private var previous: [Bool] = []
    private var current: [Bool] = []
    private var recentStates: [Int] = []

    func cells(columns: Int, rows: Int, generation: Int) -> ([Bool], [Bool]) {
        if columns != self.columns || rows != self.rows || current.isEmpty {
            self.columns = columns
            self.rows = rows
            self.generation = generation
            current = (0..<(columns * rows)).map { _ in Double.random(in: 0..<1) < 0.2 }
            previous = current
            recentStates = []
        }
        // Catch up a few generations at most; after a long pause, just carry on.
        let steps = generation - self.generation
        if steps > 0 {
            for _ in 0..<min(steps, 3) { step() }
            self.generation = generation
        }
        return (previous, current)
    }

    private func step() {
        var next = current
        for row in 0..<rows {
            for column in 0..<columns {
                var neighbours = 0
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let r = (row + dy + rows) % rows
                        let c = (column + dx + columns) % columns
                        if current[r * columns + c] { neighbours += 1 }
                    }
                }
                let index = row * columns + column
                next[index] = neighbours == 3 || (current[index] && neighbours == 2)
            }
        }
        previous = current
        current = next

        let population = current.lazy.filter { $0 }.count
        let state = current.hashValue
        if population < columns * rows / 25 || recentStates.contains(state) {
            seed()
            recentStates = []
        } else {
            recentStates.append(state)
            if recentStates.count > 8 { recentStates.removeFirst() }
        }
    }

    /// Drops a few lively patterns (gliders, R-pentominoes, acorns) somewhere new.
    private func seed() {
        let patterns: [[(Int, Int)]] = [
            [(1, 0), (2, 1), (0, 2), (1, 2), (2, 2)],
            [(1, 0), (2, 0), (0, 1), (1, 1), (1, 2)],
            [(1, 0), (3, 1), (0, 2), (1, 2), (4, 2), (5, 2), (6, 2)],
        ]
        for _ in 0..<3 {
            guard let pattern = patterns.randomElement() else { continue }
            let originRow = Int.random(in: 0..<rows)
            let originColumn = Int.random(in: 0..<columns)
            for (dx, dy) in pattern {
                current[((originRow + dy) % rows) * columns + (originColumn + dx) % columns] = true
            }
        }
    }
}

// MARK: - Retro habitats

/// One of the shared pixel-art worlds a creature family lives in. Its art is
/// the Home backdrop, and its colours tint the whole interface.
enum NanoHabitat: String, CaseIterable, Sendable {
    case moonlitWoodland = "moonlit-woodland"
    case lotusWetlands = "lotus-wetlands"
    case volcanicCaldera = "volcanic-caldera"
    case ancientFoundry = "ancient-foundry"
    case hauntedMarsh = "haunted-marsh"
    case dreamCrystalGrotto = "dream-crystal-grotto"
    case wildflowerMeadow = "wildflower-meadow"
    case geothermalSprings = "geothermal-springs"
    case mineralQuarry = "mineral-quarry"
    case overgrownRuins = "overgrown-ruins"
    case spectralCourtyard = "spectral-courtyard"
    case neonRelayBasin = "neon-relay-basin"
    case thunderPlateau = "thunder-plateau"
    case auroraGlacier = "aurora-glacier"
    case starfallSummit = "starfall-summit"

    var imageName: String { "habitat-\(rawValue)" }

    /// (accent, secondary accent, page ink) for the dark palette.
    private var colors: (UInt32, UInt32, UInt32) {
        switch self {
        case .moonlitWoodland: (0x9BE15D, 0xD6F28A, 0x0B1710)
        case .lotusWetlands: (0x5FE3D0, 0xF59AC8, 0x0A171B)
        case .volcanicCaldera: (0xFFA53D, 0xFFD27A, 0x170D09)
        case .ancientFoundry: (0xE8B84A, 0xF5D58A, 0x15110B)
        case .hauntedMarsh: (0x6CEBB8, 0xB98CFF, 0x0B1514)
        case .dreamCrystalGrotto: (0xB79CFF, 0xF0A8F0, 0x110E1C)
        case .wildflowerMeadow: (0xC9E86A, 0xFFD36E, 0x10170C)
        case .geothermalSprings: (0x4FE0D8, 0xFF9E5E, 0x0A1617)
        case .mineralQuarry: (0xE2A85C, 0xF2C98A, 0x15100C)
        case .overgrownRuins: (0x8FD46A, 0x7FE0C8, 0x0C1510)
        case .spectralCourtyard: (0x7FE8F0, 0xB8A0FF, 0x0C1118)
        case .neonRelayBasin: (0x4FD8FF, 0xC77DFF, 0x0A0F1D)
        case .thunderPlateau: (0xFFE14D, 0x7FB8FF, 0x0F111A)
        case .auroraGlacier: (0x8FE3FF, 0x9DF5C8, 0x0A131D)
        case .starfallSummit: (0x9FA8FF, 0xFFD98A, 0x0D0E1C)
        }
    }

    var accentHex: UInt32 { colors.0 }
    var secondaryHex: UInt32 { colors.1 }
    var inkHex: UInt32 { colors.2 }

    private static let familyHabitats: [String: NanoHabitat] = [
        "tutorial-family-000": .wildflowerMeadow,
        "73276dab-8572-48f1-8283-b6a7acaf2b29": .thunderPlateau, // Ampaw
        "8ed0df5f-662c-46b2-a4de-5636efef13de": .lotusWetlands, // Aquablossom
        "347f09b1-fda5-471b-ad4f-c9b5fdfe8796": .lotusWetlands, // Aquamity
        "ecf63660-6774-491e-84ab-89eee3cbd415": .ancientFoundry, // Circute
        "88ad22e6-8ce0-462f-941d-dd00a1f91ad7": .starfallSummit, // Drakling
        "8229e7e1-8b8f-4161-bd91-7ada381ad10c": .spectralCourtyard, // Draklysm
        "3d1f7c5e-adf3-4e68-876c-54b5ed67de8a": .geothermalSprings, // Emberspout
        "93ad06df-4427-4d7a-9df8-38de119deaf0": .volcanicCaldera, // Flarva
        "660437c0-81a6-4833-90fd-49a541af8644": .neonRelayBasin, // Glitchlet
        "b6842081-3726-47ce-a7ce-8acdebea0873": .ancientFoundry, // Kittanium
        "aeafdb2b-e745-425a-b0e0-44baa854e641": .thunderPlateau, // Komantis
        "8032a0c8-3867-48a3-97de-6daf241b39fd": .moonlitWoodland, // Larvagon
        "124fa2ec-d051-4ccc-bd05-7589b572f08d": .geothermalSprings, // Lavacoon
        "4812f4fe-ccc6-4a53-b5ac-eb523a2c1951": .moonlitWoodland, // Leafalon
        "cabbf102-6ecb-4b06-c1dc-a51e25fefe0a": .mineralQuarry, // Lithicub
        "05765062-d5d0-4579-072b-b3a4dbd2ac67": .neonRelayBasin, // Netspark
        "d5944e54-fd57-4cc5-8f02-37462284ba73": .mineralQuarry, // Pebblatops
        "64beadfd-d5e3-4910-8fce-0fcfa4dfbf2a": .overgrownRuins, // Petralithe
        "8bd5edf5-4364-422c-a6b7-c9779b2dcf76": .mineralQuarry, // Rumbleep
        "99f81224-d74c-4e24-ab18-7b7045e94561": .hauntedMarsh, // Slimerick
        "0a3b1655-6203-4c96-9f39-423e4a966ed9": .hauntedMarsh, // Sludgling
        "e3e0f71b-7a54-481f-9bb7-cdc07e2c447c": .thunderPlateau, // Sparklutter
        "ca06c554-e580-4cb3-bacf-4e4fb7d06f15": .overgrownRuins, // Sproutomb
        "6bdd9f0a-d0fe-4d76-bc93-d8190ee12465": .hauntedMarsh, // Stinglet
        "07e58a6c-153f-4c06-debe-e5a58e4f4cce": .thunderPlateau, // Therabolt
        "f8809840-6984-4c3c-9b6e-c526db06d71b": .volcanicCaldera, // Umbralare
        "e132904c-f019-470d-94c9-7fbfc834d82a": .thunderPlateau, // Vexile
        "13e1f63b-dda3-4507-911c-1bfd772b6056": .spectralCourtyard, // Whimpergeist
        "6140b0be-88cb-49b1-8cad-7b4028f02b2b": .neonRelayBasin, // Wybit
        "f5a6bf69-48d4-4e61-d2de-0f0ec4b46c53": .geothermalSprings, // Zenithruption
        "c4a685fd-c87b-5dc7-85b8-730f01f411ab": .dreamCrystalGrotto, // Dozolin
        "8852fdfe-bfbe-5504-9cfd-31ed36b0df5b": .wildflowerMeadow, // Collipup
        "df3a8549-b487-521d-ba7a-6fbcbac41d98": .mineralQuarry, // Rubbull
        "878c6b88-fbb2-58ae-8565-2f4456eebefc": .dreamCrystalGrotto, // Spirillo
        "dca030a5-4032-5466-9caf-96ac0ae8651d": .mineralQuarry, // Anvilet
        "fa207ce0-2584-5665-a339-4bea7ef93122": .ancientFoundry, // Brewbit
        "0dd48996-3a8b-5b3e-93e1-d8dcb7e674dc": .hauntedMarsh, // Wartox
        "922f741c-f882-5127-b7b0-160f509cf32e": .dreamCrystalGrotto, // Reveri
        "9b31f47f-0ab0-5949-8511-6c36c8e78ae7": .moonlitWoodland, // Camolet
        "041f469e-030d-5726-b2c7-1d7ef41ecd26": .moonlitWoodland, // Nimsect
        "a717bb1f-c25f-52d2-9785-5bc1e55dab97": .dreamCrystalGrotto, // Neuril
        "f39b305d-6e33-5b0e-aae8-70e2f3d6cb8c": .spectralCourtyard, // Jinxter
    ]

    /// Some lines move to a new world as they evolve.
    static func of(_ stage: CreatureStage) -> NanoHabitat {
        switch (stage.familyID, stage.stage) {
        case ("d5944e54-fd57-4cc5-8f02-37462284ba73", 2...): return .volcanicCaldera // Ceraforge, Terraton
        case ("e3e0f71b-7a54-481f-9bb7-cdc07e2c447c", 3...): return .auroraGlacier // Cryoshock
        default: return familyHabitats[stage.familyID] ?? .moonlitWoodland
        }
    }
}

enum NanoHabitatPreference {
    /// The active creature's habitat, kept current by the app root.
    nonisolated(unsafe) static var active: NanoHabitat = .moonlitWoodland

    /// The active creature's Home scene colours, when the app has them.
    nonisolated(unsafe) static var homeSource: NanoPaletteSource?

    static var paletteSource: NanoPaletteSource? {
#if DEBUG
        if PerfProbe.streetTake {
            return NanoPaletteSource(id: "glitchlet-reel", accentHex: 0xCBB6F3,
                                     secondaryHex: 0xFFBCE3, inkHex: 0x160D30)
        }
#endif
        return homeSource ?? active.paletteSource
    }

    /// Records the habitat for `stage` and returns a key that changes whenever
    /// the palette does, for redrawing the tabs. `home` is the creature's Home
    /// scene palette, so every tab wears the same colours as Home.
    @discardableResult
    static func sync(for stage: CreatureStage, home: NanoPaletteSource? = nil) -> String {
        active = NanoHabitat.of(stage)
        homeSource = home
        return home?.id ?? active.rawValue
    }
}

/// The three colours a palette is built from: page ink, accent and second accent.
struct NanoPaletteSource: Equatable, Sendable {
    let id: String
    let accentHex: UInt32
    let secondaryHex: UInt32
    let inkHex: UInt32
}

extension NanoHabitat {
    var paletteSource: NanoPaletteSource {
        NanoPaletteSource(id: rawValue, accentHex: accentHex, secondaryHex: secondaryHex, inkHex: inkHex)
    }
}

/// The page, panel and text colours, cached per habitat like the accent pair.
private struct NanoSurfaces {
    let background, surface, panel, elevated, border, text, secondaryText, mutedText: Color

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: (habitat: NanoPaletteSource?, surfaces: NanoSurfaces)?

    static var current: NanoSurfaces {
        let habitat = NanoHabitatPreference.paletteSource
        lock.lock()
        defer { lock.unlock() }
        if let cached, cached.habitat == habitat { return cached.surfaces }
        let surfaces = habitat.map(NanoSurfaces.init(habitat:)) ?? .classic
        cached = (habitat, surfaces)
        return surfaces
    }

    private static let classic = NanoSurfaces(
        background: .nano(dark: NanoPlatformColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1), light: NanoPlatformColor(hex: 0xF3F3F2)),
        surface: .nano(dark: NanoPlatformColor(red: 0.094, green: 0.094, blue: 0.106, alpha: 1), light: NanoPlatformColor(hex: 0xFFFFFC)),
        panel: .nano(dark: NanoPlatformColor(red: 0.063, green: 0.063, blue: 0.075, alpha: 1), light: NanoPlatformColor(hex: 0xFFFFFC)),
        elevated: .nano(dark: NanoPlatformColor(red: 0.153, green: 0.153, blue: 0.165, alpha: 1), light: NanoPlatformColor(hex: 0xE5E4E6)),
        border: .nano(dark: NanoPlatformColor(red: 0.153, green: 0.153, blue: 0.165, alpha: 1), light: NanoPlatformColor(hex: 0xDCDDDD)),
        text: .nano(dark: .white, light: NanoPlatformColor(hex: 0x1D1E22)),
        secondaryText: .nano(dark: NanoPlatformColor(red: 0.631, green: 0.631, blue: 0.667, alpha: 1), light: NanoPlatformColor(hex: 0x5D5F67)),
        mutedText: .nano(dark: NanoPlatformColor(red: 0.322, green: 0.322, blue: 0.357, alpha: 1), light: NanoPlatformColor(hex: 0x8B8D95))
    )

    private init(background: Color, surface: Color, panel: Color, elevated: Color, border: Color,
                 text: Color, secondaryText: Color, mutedText: Color) {
        (self.background, self.surface, self.panel, self.elevated, self.border) = (background, surface, panel, elevated, border)
        (self.text, self.secondaryText, self.mutedText) = (text, secondaryText, mutedText)
    }

    private init(habitat: NanoPaletteSource) {
        let ink = NanoPlatformColor(hex: habitat.inkHex)
        let accent = NanoPlatformColor(hex: habitat.accentHex)
        let cream = NanoPlatformColor(hex: 0xF4EFDF)
        func dark(_ amount: CGFloat) -> NanoPlatformColor { ink.mixed(with: accent, amount) }
        self.init(
            background: .nano(dark: ink, light: NanoPlatformColor(hex: 0xF3F3F2)),
            surface: .nano(dark: dark(0.10), light: NanoPlatformColor(hex: 0xFFFFFC)),
            panel: .nano(dark: dark(0.06), light: NanoPlatformColor(hex: 0xFFFFFC)),
            elevated: .nano(dark: dark(0.18), light: NanoPlatformColor(hex: 0xE5E4E6)),
            border: .nano(dark: dark(0.26), light: NanoPlatformColor(hex: 0xDCDDDD)),
            text: .nano(dark: cream, light: NanoPlatformColor(hex: 0x1D1E22)),
            secondaryText: .nano(dark: cream.mixed(with: accent, 0.22).withAlphaComponent(0.78), light: NanoPlatformColor(hex: 0x5D5F67)),
            mutedText: .nano(dark: cream.mixed(with: ink, 0.55), light: NanoPlatformColor(hex: 0x8B8D95))
        )
    }
}

extension NanoPlatformColor {
    func mixed(with other: NanoPlatformColor, _ amount: CGFloat) -> NanoPlatformColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return NanoPlatformColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount,
                                 blue: b1 + (b2 - b1) * amount, alpha: a1 + (a2 - a1) * amount)
    }
}

// MARK: - Retro shapes and art

/// A rectangle whose corners step in like pixel art: the retro stand-in for a
/// rounded rectangle. The corner radius only sets how deep the steps go.
struct PixelRect: InsettableShape {
    var cornerRadius: CGFloat
    var insetAmount: CGFloat = 0

    init(cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous) {
        self.cornerRadius = cornerRadius
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 0, r.height > 0 else { return Path() }
        let s = min(max((cornerRadius * 0.2).rounded(), cornerRadius > 0 ? 2 : 0), 4, r.width / 4, r.height / 4)
        var p = Path()
        guard s > 0 else { p.addRect(r); return p }
        let (x0, y0, x1, y1) = (r.minX, r.minY, r.maxX, r.maxY)
        p.move(to: CGPoint(x: x0 + 2 * s, y: y0))
        p.addLine(to: CGPoint(x: x1 - 2 * s, y: y0))
        p.addLine(to: CGPoint(x: x1 - 2 * s, y: y0 + s))
        p.addLine(to: CGPoint(x: x1 - s, y: y0 + s))
        p.addLine(to: CGPoint(x: x1 - s, y: y0 + 2 * s))
        p.addLine(to: CGPoint(x: x1, y: y0 + 2 * s))
        p.addLine(to: CGPoint(x: x1, y: y1 - 2 * s))
        p.addLine(to: CGPoint(x: x1 - s, y: y1 - 2 * s))
        p.addLine(to: CGPoint(x: x1 - s, y: y1 - s))
        p.addLine(to: CGPoint(x: x1 - 2 * s, y: y1 - s))
        p.addLine(to: CGPoint(x: x1 - 2 * s, y: y1))
        p.addLine(to: CGPoint(x: x0 + 2 * s, y: y1))
        p.addLine(to: CGPoint(x: x0 + 2 * s, y: y1 - s))
        p.addLine(to: CGPoint(x: x0 + s, y: y1 - s))
        p.addLine(to: CGPoint(x: x0 + s, y: y1 - 2 * s))
        p.addLine(to: CGPoint(x: x0, y: y1 - 2 * s))
        p.addLine(to: CGPoint(x: x0, y: y0 + 2 * s))
        p.addLine(to: CGPoint(x: x0 + s, y: y0 + 2 * s))
        p.addLine(to: CGPoint(x: x0 + s, y: y0 + s))
        p.addLine(to: CGPoint(x: x0 + 2 * s, y: y0 + s))
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> PixelRect {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

enum PixelArt {
    /// The cached pixel-art sprite for a creature or egg, if there is one.
    static func imageName(for stage: CreatureStage) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let known = names[stage.name] { return known }
        let slug = stage.name.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let name = "pixel-\(slug)"
        let found: String? = UpdateArt.image(name) == nil ? nil : name
        if found != nil { names[stage.name] = .some(found) }
        return found
    }

    /// The cached sprite itself, kept decoded once per creature.
    static func image(for stage: CreatureStage) -> UIImage? {
        imageName(for: stage).flatMap { UpdateArt.image($0) }
    }

    /// How far down the sprite (0...1) its lowest solid pixels sit: where
    /// the creature's feet touch the ground.
    static func feetFraction(for stage: CreatureStage) -> CGFloat {
        feetLock.lock()
        if let known = feet[stage.name] { feetLock.unlock(); return known }
        feetLock.unlock()
        let value = image(for: stage)?.cgImage.flatMap(lowestSolidRow) ?? 0.95
        feetLock.lock()
        feet[stage.name] = value
        feetLock.unlock()
        return value
    }

    private static func lowestSolidRow(_ image: CGImage) -> CGFloat? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        // Rows in the buffer run top to bottom; scan up from the bottom.
        for row in stride(from: height - 1, through: 0, by: -1) {
            var solid = 0
            for column in 0..<width where pixels[(row * width + column) * 4 + 3] > 128 {
                solid += 1
                if solid >= 3 { return CGFloat(row + 1) / CGFloat(height) }
            }
        }
        return nil
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var names: [String: String?] = [:]
    private static let feetLock = NSLock()
    nonisolated(unsafe) private static var feet: [String: CGFloat] = [:]
}

/// A creature's own painted Home scene: the art fills the whole screen and
/// the creature stands on its ground.
struct HomeScene {
    let imageName: String
    /// Image height over width.
    let aspect: CGFloat
    /// How far down the image (0...1) the creature's feet stand.
    let groundY: CGFloat
    /// The image's own page colour, so its fade has no seam.
    let fill: Color
    /// Plants drawn over the creature's feet, in the sprite's own frame, so it
    /// stands in the scene instead of on top of it.
    var foreground: String? = nil
    /// A pixel-art idle loop (APNG data asset) shown in place of the still sprite.
    var idleAnimation: String? = nil

    static func of(_ stage: CreatureStage) -> HomeScene? {
        guard !stage.isEgg else { return nil }
        switch stage.name.lowercased() {
        case "bogsterrant":
            // Feet land in the middle of the forest floor, with ground behind and in front.
            return HomeScene(imageName: "home-scene-bogsterrant", aspect: 1846.0 / 852.0, groundY: 0.535,
                             fill: Color(red: 11 / 255, green: 44 / 255, blue: 43 / 255),
                             foreground: "home-foreground-bogsterrant",
                             idleAnimation: "idle-pixel-bogsterrant")
        default:
            return nil
        }
    }
}

/// A blocky on/off switch for the retro look.
struct PixelToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Spacer(minLength: 10)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    PixelRect(cornerRadius: 8)
                        .fill(configuration.isOn ? NanoTheme.teal : NanoTheme.panel)
                        .overlay(PixelRect(cornerRadius: 8)
                            .stroke(configuration.isOn ? NanoTheme.teal : NanoTheme.border, lineWidth: 2))
                    Rectangle()
                        .fill(configuration.isOn ? NanoTheme.background : NanoTheme.text)
                        .frame(width: 16, height: 16)
                        .padding(5)
                }
                .frame(width: 48, height: 26)
                .animation(.easeOut(duration: 0.14), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(configuration.isOn ? Text("On") : Text("Off"))
        .accessibilityAddTraits(.isToggle)
    }
}
