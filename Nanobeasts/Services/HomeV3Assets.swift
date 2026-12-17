import SwiftUI

/// The Home v3 look: every Nanobeast in its own animated habitat, laid out as
/// in the Gemini mockup (Design Assets/UI Review/Idle Animations/Backgrounds/preview.html).
///
/// `home-v3-manifest.json` is bundled and written by
/// scripts/prepare_home_v3_delivery.py. It lists each creature's idle loop,
/// habitat and placement, each habitat's looping video, poster and colours,
/// and the hatch and evolution clips. Files live on R2 under images/home-v3/.
struct HomeV3Manifest: Decodable {
    struct Habitat: Decodable {
        let name: String
        let video: String
        let poster: String
        let ink: String
        let panelFill: String
        /// Where the ground line sits, as a fraction of the background's height.
        let ground: Double
        /// Tall scenes get the mockup's top and bottom ink fade.
        let tall: Bool
        let colors: [String: String]
    }

    struct Creature: Decodable {
        let name: String
        let habitat: String
        let idle: String
        /// Side of the sprite in the 390-point-wide mockup.
        let size: Double
        /// Where the feet are, as a fraction of the sprite's height.
        let footFraction: Double
        let centerX: Double
        let offsetY: Double?
    }

    struct Clip: Decodable {
        let clip: String
        let seconds: Double
        let blastAt: Double?
        let size: Double?
        let ff: Double?
        /// Scales that match the clip's first frame to the old form's Home size
        /// and its last frame to the new form's.
        let startScale: Double?
        let endScale: Double?
    }

    let baseURL: URL
    let habitats: [String: Habitat]
    let creatures: [String: Creature]
    let eggs: [String: Creature]
    let transitions: [String: Clip]
}

enum HomeV3 {
    static let manifest: HomeV3Manifest? = {
        guard let url = Bundle.main.url(forResource: "home-v3-manifest", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HomeV3Manifest.self, from: data)
    }()

    struct Placement {
        let creature: HomeV3Manifest.Creature
        let habitat: HomeV3Manifest.Habitat
        let palette: HomeV3Palette
        let idleURL: URL
        let videoURL: URL
        let posterURL: URL
    }

    static func key(_ name: String) -> String {
        name.lowercased().filter(\.isLetter)
    }

    /// The creature's (or egg's) Home scene, or nil when the manifest has none.
    static func placement(for stage: CreatureStage) -> Placement? {
        guard let manifest else { return nil }
        let name = key(stage.name)
        let entry: HomeV3Manifest.Creature?
        if stage.isEgg {
            entry = manifest.eggs[name.hasSuffix("egg") ? String(name.dropLast(3)) : name]
        } else {
            entry = manifest.creatures[name]
        }
        guard let entry, let habitat = manifest.habitats[entry.habitat] else { return nil }
        return Placement(
            creature: entry,
            habitat: habitat,
            palette: HomeV3Palette(habitat),
            idleURL: url(entry.idle),
            videoURL: url(habitat.video),
            posterURL: url(habitat.poster)
        )
    }

    /// The creature's Home scene colours, for the rest of the app's tabs.
    static func paletteSource(for stage: CreatureStage) -> NanoPaletteSource? {
        guard let p = placement(for: stage) else { return nil }
        func hex(_ value: String?) -> UInt32? {
            value.flatMap { UInt32($0.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) }
        }
        guard let ink = hex(p.habitat.ink), let accent = hex(p.habitat.colors["lime"]) else { return nil }
        return NanoPaletteSource(id: p.creature.habitat, accentHex: accent,
                                 secondaryHex: hex(p.habitat.colors["expFill"]) ?? accent, inkHex: ink)
    }

    /// The idle loop for any screen that shows the creature animated.
    static func idleURL(for stage: CreatureStage) -> URL? {
        guard let manifest else { return nil }
        let name = key(stage.name)
        let entry = stage.isEgg
            ? manifest.eggs[name.hasSuffix("egg") ? String(name.dropLast(3)) : name]
            : manifest.creatures[name]
        return entry.map { url($0.idle) }
    }

    static func hatch(_ stage: CreatureStage) -> (url: URL, duration: Duration)? {
        transition(key(stage.name) + "-hatch")
    }

    static func evolution(from: CreatureStage, to: CreatureStage) -> (url: URL, duration: Duration)? {
        transition(key(from.name) + "-" + key(to.name) + "-evo")
    }

    private static func transition(_ name: String) -> (url: URL, duration: Duration)? {
        guard let clip = manifest?.transitions[name] else { return nil }
        return (url(clip.clip), .milliseconds(Int64((clip.seconds * 1000).rounded())))
    }

    private static func url(_ key: String) -> URL {
        (manifest?.baseURL ?? R2AssetManifest.baseURL).appending(path: key)
    }
}

/// The mockup's UI colours for one habitat (already re-hued to its accent).
struct HomeV3Palette: Equatable {
    let ink: Color
    let panelFill: Color
    private let colors: [String: Color]

    init(_ habitat: HomeV3Manifest.Habitat) {
        ink = Color(hex: habitat.ink)
        panelFill = Color(hex: habitat.panelFill)
        colors = habitat.colors.mapValues { Color(hex: $0) }
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.ink == rhs.ink && lhs.lime == rhs.lime }

    private func c(_ key: String, _ fallback: String) -> Color { colors[key] ?? Color(hex: fallback) }

    var cream: Color { c("cream", "#fffde9") }
    var lime: Color { c("lime", "#c5f152") }
    var limeSoft: Color { c("limeSoft", "#a9e05a") }
    var checkInk: Color { c("checkInk", "#06300f") }
    var today: Color { c("today", "#3dd87f") }
    var todayRing: Color { c("todayRing", "#8ff0b0") }
    var future: Color { c("future", "#30543a") }
    var futureEdge: Color { c("futureEdge", "#628563") }
    var todayLabel: Color { c("todayLabel", "#4fd88a") }
    var muted: Color { c("muted", "#b4c9ab") }
    var outline: Color { c("outline", "#8aac8c") }
    var outlineBright: Color { c("outlineBright", "#ccecbd") }
    var gap: Color { c("gap", "#12301f") }
    var empty: Color { c("empty", "#44694d") }
    var expFill: Color { c("expFill", "#01bf63") }
    var stepFill: Color { c("stepFill", "#4fe084") }
    var pill: Color { c("pill", "#c4f466") }
    var pillInk: Color { c("pillInk", "#0b2a06") }
    var panelLine: Color { c("panelLine", "#8caa87") }
    var soft: Color { c("soft", "#b7d3a8") }
    var divider: Color { c("divider", "#496754") }
    var label: Color { c("label", "#a6bb9b") }
    var homePill: Color { c("homePill", "#7be49c") }
    var homeInk: Color { c("homeInk", "#0b3d1f") }
    var iconSoft: Color { c("iconSoft", "#bbdcaf") }
    var walk: Color { c("walk", "#016135") }
    var walkEdge: Color { c("walkEdge", "#2f9a5c") }
}

extension Color {
    /// "#rrggbb"
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xff) / 255,
                  green: Double((value >> 8) & 0xff) / 255,
                  blue: Double(value & 0xff) / 255)
    }
}

/// The mockup's three faces.
enum HomeV3Font {
    static func jersey(_ size: CGFloat) -> Font { .custom("Jersey20-Regular", fixedSize: size) }
    static func tiny(_ size: CGFloat) -> Font { .custom("Tiny5-Regular", fixedSize: size) }
    static func nunito(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        switch weight {
        case .black: .custom("Nunito-Black", fixedSize: size)
        case .bold: .custom("Nunito-Bold", fixedSize: size)
        default: .custom("Nunito-ExtraBold", fixedSize: size)
        }
    }
}
