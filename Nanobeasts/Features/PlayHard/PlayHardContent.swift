import SwiftUI
import UIKit

// MARK: - Types

/// Battle colours and moves for each of the roster's eighteen types.
enum PlayHardType: String, CaseIterable, Sendable {
    case normal = "Normal", fire = "Fire", water = "Water", grass = "Grass"
    case electric = "Electric", ice = "Ice", fighting = "Fighting", poison = "Poison"
    case ground = "Ground", flying = "Flying", psychic = "Psychic", bug = "Bug"
    case rock = "Rock", ghost = "Ghost", dragon = "Dragon", dark = "Dark"
    case steel = "Steel", fairy = "Fairy"

    init(name: String) {
        self = PlayHardType(rawValue: name.capitalized) ?? .normal
    }

    var color: UIColor {
        switch self {
        case .normal: UIColor(red: 0.86, green: 0.84, blue: 0.74, alpha: 1)
        case .fire: UIColor(red: 1.00, green: 0.50, blue: 0.16, alpha: 1)
        case .water: UIColor(red: 0.27, green: 0.62, blue: 1.00, alpha: 1)
        case .grass: UIColor(red: 0.42, green: 0.86, blue: 0.30, alpha: 1)
        case .electric: UIColor(red: 1.00, green: 0.88, blue: 0.20, alpha: 1)
        case .ice: UIColor(red: 0.55, green: 0.92, blue: 1.00, alpha: 1)
        case .fighting: UIColor(red: 0.92, green: 0.33, blue: 0.24, alpha: 1)
        case .poison: UIColor(red: 0.74, green: 0.38, blue: 0.95, alpha: 1)
        case .ground: UIColor(red: 0.86, green: 0.66, blue: 0.36, alpha: 1)
        case .flying: UIColor(red: 0.66, green: 0.74, blue: 1.00, alpha: 1)
        case .psychic: UIColor(red: 1.00, green: 0.40, blue: 0.70, alpha: 1)
        case .bug: UIColor(red: 0.66, green: 0.80, blue: 0.16, alpha: 1)
        case .rock: UIColor(red: 0.74, green: 0.66, blue: 0.46, alpha: 1)
        case .ghost: UIColor(red: 0.55, green: 0.46, blue: 0.92, alpha: 1)
        case .dragon: UIColor(red: 0.45, green: 0.36, blue: 1.00, alpha: 1)
        case .dark: UIColor(red: 0.50, green: 0.36, blue: 0.62, alpha: 1)
        case .steel: UIColor(red: 0.70, green: 0.76, blue: 0.84, alpha: 1)
        case .fairy: UIColor(red: 1.00, green: 0.62, blue: 0.86, alpha: 1)
        }
    }

    var swiftUIColor: Color { Color(uiColor: color) }

    /// Base stat lean for a creature whose first type this is.
    var statLean: (hp: CGFloat, damage: CGFloat, speed: CGFloat, area: CGFloat) {
        switch self {
        case .fighting, .rock, .steel, .ground: (1.25, 1.0, 0.92, 1.0)
        case .fire, .dragon, .dark: (1.0, 1.15, 1.0, 1.0)
        case .electric, .bug, .flying: (0.92, 1.0, 1.14, 1.0)
        case .psychic, .ghost, .fairy: (0.95, 1.0, 1.0, 1.18)
        case .water, .grass, .poison, .ice, .normal: (1.1, 1.0, 1.0, 1.06)
        }
    }


}

// MARK: - Moves

enum PlayHardArchetype: Sendable {
    /// Fires at the nearest foe.
    case bolt
    /// Circles the creature.
    case orbit
    /// A ring that bursts outward.
    case nova
    /// A sweep in the direction the creature faces.
    case slash
    /// Hits random foes on screen from above.
    case strike
    /// Leaves burning ground behind.
    case trail
    /// Flies out and comes back.
    case boomerang
    /// A constant aura around the creature.
    case aura

    /// Used by the opening draft to offer different ways to approach a pack.
    var isRanged: Bool {
        switch self {
        case .bolt, .boomerang, .strike: true
        case .aura, .nova, .orbit, .slash, .trail: false
        }
    }

    var evolveItem: PlayHardItemKind {
        switch self {
        case .bolt: .stopwatch
        case .orbit: .wideStride
        case .nova: .waterBottle
        case .slash: .proteinBar
        case .strike: .luckyCharm
        case .trail: .trailSneakers
        case .boomerang: .extraPocket
        case .aura: .trailMix
        }
    }
}

/// One branch of a move, chosen at `PlayHardMove.pathLevel`.
struct PlayHardMovePath: Sendable {
    let name: String
    let detail: String
    let symbol: String
}

extension PlayHardArchetype {
    /// Path 1 and path 2. Each has a real trade-off so the choice matters.
    var paths: [PlayHardMovePath] {
        switch self {
        case .bolt: [
            .init(name: "Homing", detail: "Shots curve onto foes and pierce 1 more. 10% faster.", symbol: "scope"),
            .init(name: "Scatter", detail: "+2 shots in a wide spread, 20% less damage each.", symbol: "sparkles")]
        case .orbit: [
            .init(name: "Wide Ring", detail: "Orbs circle 40% wider and spin 30% faster.", symbol: "circle.dashed"),
            .init(name: "Shield", detail: "Orbs destroy enemy shots they touch. +20% damage.", symbol: "shield.fill")]
        case .nova: [
            .init(name: "Pulse", detail: "Bursts 50% more often, 15% smaller.", symbol: "waveform.path"),
            .init(name: "Shockwave", detail: "35% bigger bursts with more push. +20% cooldown.", symbol: "burst.fill")]
        case .slash: [
            .init(name: "Whirlwind", detail: "Slashes all around you. 15% less damage.", symbol: "tornado"),
            .init(name: "Cleave", detail: "+60% damage, 25% bigger. 15% slower.", symbol: "scissors")]
        case .strike: [
            .init(name: "Chain", detail: "Jump to 2 more nearby foes for 60% damage each.", symbol: "link"),
            .init(name: "Meteor", detail: "1 fewer strike, but 60% bigger blasts and +50% damage.", symbol: "flame.fill")]
        case .trail: [
            .init(name: "Wildfire", detail: "Patches 40% wider and last 50% longer.", symbol: "flame"),
            .init(name: "Slick", detail: "Patches slow foes and drop 30% faster.", symbol: "drop.triangle.fill")]
        case .boomerang: [
            .init(name: "Seeker", detail: "Throws home in on foes on the way out.", symbol: "scope"),
            .init(name: "Twin", detail: "+2 throws, 20% shorter range.", symbol: "arrow.triangle.2.circlepath")]
        case .aura: [
            .init(name: "Siphon", detail: "Heal 0.5 HP per foe hit, up to 4 HP per second.", symbol: "heart.fill"),
            .init(name: "Blaze", detail: "Hit twice as often in a 20% smaller area.", symbol: "flame.circle.fill")]
        }
    }
}

struct PlayHardMove: Identifiable, Sendable {
    let id: String
    let name: String
    let type: PlayHardType
    let archetype: PlayHardArchetype
    let blurb: String
    enum Edge: Sendable {
        case stride, steady, dash, guarded, wounded, isolated, crowd
        var hint: String {
            switch self {
            case .stride: "+20% damage at speed."
            case .steady: "+28% damage standing still."
            case .dash: "+35% damage for 1s after a dash."
            case .guarded: "+16% damage above 75% HP."
            case .wounded: "+32% damage below half your HP."
            case .isolated: "+25% damage near 1–3 foes."
            case .crowd: "+20% size near 6+ foes."
            }
        }
    }
    var edge: Edge? = nil

    static let maxLevel = 6

    /// A maxed move plus this item evolves it.
    var evolveItem: PlayHardItemKind { archetype.evolveItem }

    /// The evolved move's name: the move's first word and the archetype's big form.
    var evolvedName: String {
        let suffix: String = switch archetype {
        case .bolt: "Barrage"
        case .orbit: "Halo"
        case .nova: "Cataclysm"
        case .slash: "Tempest"
        case .strike: "Storm"
        case .trail: "Wake"
        case .boomerang: "Cyclone"
        case .aura: "Domain"
        }
        return (name.split(separator: " ").first.map(String.init) ?? name) + " " + suffix
    }

    var evolvedBlurb: String {
        switch archetype {
        case .bolt: "Harder hits and faster volleys."
        case .orbit: "A wider ring with harder hits."
        case .nova: "Bigger bursts, much more often."
        case .slash: "Huge sweeps that hit far harder."
        case .strike: "A storm of strikes with bigger blasts."
        case .trail: "Wider patches that burn much harder."
        case .boomerang: "Faster throws with harder hits."
        case .aura: "A big field that hits much harder."
        }
    }

    /// The level where the move splits into one of two paths.
    static let pathLevel = 4

    /// The move's two paths, picked once it reaches `pathLevel`.
    var paths: [PlayHardMovePath] { archetype.paths }

    /// What the next level adds, shown on its card.
    func upgradeText(toLevel level: Int) -> String {
        switch archetype {
        case .bolt:
            return [2: "+1 shot", 3: "+30% damage", 4: "Pierces +1 foe", 5: "+1 shot", 6: "+40% damage, faster"][level] ?? ""
        case .orbit:
            return [2: "+1 orb", 3: "+30% damage", 4: "+1 orb, wider", 5: "Spins faster", 6: "+1 orb, +40% damage"][level] ?? ""
        case .nova:
            return [2: "+20% size", 3: "+30% damage", 4: "Faster cooldown", 5: "+20% size", 6: "Double burst"][level] ?? ""
        case .slash:
            return [2: "+30% damage", 3: "Also slashes behind", 4: "+20% size", 5: "Faster cooldown", 6: "+50% damage"][level] ?? ""
        case .strike:
            return [2: "+1 strike", 3: "+30% damage", 4: "+1 strike", 5: "Bigger blast", 6: "+2 strikes"][level] ?? ""
        case .trail:
            return [2: "Lasts longer", 3: "+30% damage", 4: "Wider patches", 5: "Drops faster", 6: "+50% damage"][level] ?? ""
        case .boomerang:
            return [2: "+1 throw", 3: "+30% damage", 4: "Flies farther", 5: "+1 throw", 6: "+40% damage"][level] ?? ""
        case .aura:
            return [2: "+15% size", 3: "+30% damage", 4: "Slows foes", 5: "+15% size", 6: "+50% damage"][level] ?? ""
        }
    }

    var symbol: String {
        // Native moves have an edge. Give them their own silhouettes so a
        // matching support move stays distinguishable at the same level.
        if edge != nil {
            return switch archetype {
            case .bolt: "native.bolt"
            case .orbit: "native.orbit"
            case .nova: "native.nova"
            case .slash: "native.slash"
            case .strike: "native.strike"
            case .trail: "native.trail"
            case .boomerang: "native.boomerang"
            case .aura: "native.aura"
            }
        }
        return switch archetype {
        case .bolt: "flame.fill"
        case .orbit: "circle.dotted"
        case .nova: "burst.fill"
        case .slash: "wind"
        case .strike: "bolt.fill"
        case .trail: "drop.fill"
        case .boomerang: "arrow.uturn.backward"
        case .aura: "sun.max.fill"
        }
    }

    static let all: [PlayHardMove] = [
        .init(id: "rivet-spray", name: "Rivet Spray", type: .steel, archetype: .bolt, blurb: "Shoot the nearest foe from a distance."),
        .init(id: "plate-crush", name: "Plate Crush", type: .steel, archetype: .nova, blurb: "Blast nearby foes back on all sides."),
        .init(id: "ion-dart", name: "Ion Dart", type: .electric, archetype: .bolt, blurb: "Zap the nearest foe from a distance."),
        .init(id: "charge-field", name: "Charge Field", type: .electric, archetype: .aura, blurb: "Shock nearby foes every half second."),
        .init(id: "slate-disc", name: "Slate Disc", type: .rock, archetype: .boomerang, blurb: "Cut through a line of foes on the way out and back."),
        .init(id: "stonefall", name: "Stonefall", type: .rock, archetype: .strike, blurb: "Drop rocks on two targets across the screen."),
        .init(id: "foam-wake", name: "Foam Wake", type: .water, archetype: .trail, blurb: "Leave a trail that hurts and slows pursuers."),
        .init(id: "reef-cutter", name: "Reef Cutter", type: .water, archetype: .slash, blurb: "Turn toward a crowd to slash the front row."),
        .init(id: "seed-volley", name: "Seed Volley", type: .grass, archetype: .bolt, blurb: "Fire a seed at the nearest foe."),
        .init(id: "bramble-trail", name: "Bramble Trail", type: .grass, archetype: .trail, blurb: "Leave thorns that hurt and slow pursuers."),
        .init(id: "haunted-ground", name: "Haunted Ground", type: .ghost, archetype: .aura, blurb: "Drain nearby foes’ HP every half second."),
        .init(id: "spirit-slice", name: "Spirit Slice", type: .ghost, archetype: .slash, blurb: "Face a pack to slash the foes ahead."),
        .init(id: "psi-lance", name: "Psi Lance", type: .psychic, archetype: .bolt, blurb: "Shoot the nearest foe from a distance."),
        .init(id: "mind-sickle", name: "Mind Sickle", type: .psychic, archetype: .boomerang, blurb: "Cut through foes on the way out and back."),
        .init(id: "fault-spike", name: "Fault Spike", type: .ground, archetype: .strike, blurb: "Erupt under two targets across the screen."),
        .init(id: "dust-devil", name: "Dust Devil", type: .ground, archetype: .orbit, blurb: "Circle foes to clip them with two spinning stones."),
        .init(id: "heat-wave", name: "Heat Wave", type: .fire, archetype: .nova, blurb: "Push a crowd back with a ring of fire."),
        .init(id: "ember-wheel", name: "Ember Wheel", type: .fire, archetype: .orbit, blurb: "Circle foes to scorch them with two orbiting flames."),
        .init(id: "acid-rain", name: "Acid Rain", type: .poison, archetype: .strike, blurb: "Splash acid on two targets across the screen."),
        .init(id: "spore-cloud", name: "Spore Cloud", type: .poison, archetype: .aura, blurb: "Hurt nearby foes every half second."),
        .init(id: "tutoria-first", name: "Page Turner", type: .normal, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.steady.hint, edge: .steady),
        .init(id: "tutoria-crest", name: "Final Exam", type: .normal, archetype: .strike, blurb: "Strikes foes across the screen. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "ampaw-first", name: "Charge Jab", type: .electric, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.dash.hint, edge: .dash),
        .init(id: "ampaw-crest", name: "Paw Circuit", type: .fighting, archetype: .strike, blurb: "Strikes the closest foes. " + Edge.stride.hint, edge: .stride),
        .init(id: "aquablossom-first", name: "Lily Snare", type: .grass, archetype: .aura, blurb: "Damages nearby foes. " + Edge.steady.hint, edge: .steady),
        .init(id: "aquablossom-crest", name: "Dew Spiral", type: .water, archetype: .orbit, blurb: "Circles you and hits on contact. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "aquamity-first", name: "Riptide Jet", type: .water, archetype: .bolt, blurb: "Pushes back the nearest foe. " + Edge.stride.hint, edge: .stride),
        .init(id: "aquamity-crest", name: "Abyssal Coil", type: .dragon, archetype: .nova, blurb: "Bursts around you. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "circute-first", name: "Pinwheel", type: .steel, archetype: .orbit, blurb: "Circles you and hits on contact. " + Edge.stride.hint, edge: .stride),
        .init(id: "circute-crest", name: "Short Circuit", type: .steel, archetype: .strike, blurb: "Strikes foes across the screen. " + Edge.steady.hint, edge: .steady),
        .init(id: "drakling-first", name: "Dusk Talon", type: .dark, archetype: .slash, blurb: "Slashes toward the nearest foe. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "drakling-crest", name: "Eclipse Fang", type: .dragon, archetype: .bolt, blurb: "Pierces the front line. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "draklysm-first", name: "Rift Breath", type: .dragon, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "draklysm-crest", name: "Soul Collapse", type: .ghost, archetype: .nova, blurb: "Bursts around you. " + Edge.steady.hint, edge: .steady),
        .init(id: "emberspout-first", name: "Steam Spout", type: .water, archetype: .bolt, blurb: "Shoots the nearest foe. " + Edge.dash.hint, edge: .dash),
        .init(id: "emberspout-crest", name: "Geyser Field", type: .fire, archetype: .trail, blurb: "Leaves a damaging trail. " + Edge.stride.hint, edge: .stride),
        .init(id: "flarva-first", name: "Coal Spit", type: .fire, archetype: .bolt, blurb: "Shoots the nearest foe. " + Edge.steady.hint, edge: .steady),
        .init(id: "flarva-crest", name: "Caldera Stomp", type: .fire, archetype: .nova, blurb: "Bursts around you. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "glitchlet-first", name: "Dead Pixel", type: .dark, archetype: .orbit, blurb: "Orbits in and out of reach. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "glitchlet-crest", name: "Memory Leak", type: .psychic, archetype: .aura, blurb: "Damages nearby foes. " + Edge.stride.hint, edge: .stride),
        .init(id: "kittanium-first", name: "Razor Whisker", type: .steel, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.dash.hint, edge: .dash),
        .init(id: "kittanium-crest", name: "Lynx Pounce", type: .steel, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.stride.hint, edge: .stride),
        .init(id: "komantis-first", name: "Volt Scythe", type: .electric, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.stride.hint, edge: .stride),
        .init(id: "komantis-crest", name: "Forked Current", type: .electric, archetype: .boomerang, blurb: "Throws a returning arc. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "larvagon-first", name: "Silk Dart", type: .bug, archetype: .bolt, blurb: "Pierces and slows up to two foes. " + Edge.stride.hint, edge: .stride),
        .init(id: "larvagon-crest", name: "Cocoon Break", type: .dragon, archetype: .nova, blurb: "Bursts around you. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "lavacoon-first", name: "Husk Guard", type: .bug, archetype: .orbit, blurb: "Circles you and hits on contact. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "lavacoon-crest", name: "Carapace Crush", type: .fighting, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "leafalon-first", name: "Featherfoil", type: .grass, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.stride.hint, edge: .stride),
        .init(id: "leafalon-crest", name: "Canopy Dive", type: .steel, archetype: .strike, blurb: "Targets the toughest foes. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "lithicub-first", name: "Pebble Skip", type: .rock, archetype: .bolt, blurb: "Pushes back the nearest foe. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "lithicub-crest", name: "Crag Den", type: .rock, archetype: .aura, blurb: "Damages nearby foes. " + Edge.steady.hint, edge: .steady),
        .init(id: "netspark-first", name: "Net Cast", type: .water, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "netspark-crest", name: "Surge Line", type: .water, archetype: .trail, blurb: "Leaves a slowing wake. " + Edge.dash.hint, edge: .dash),
        .init(id: "pebblatops-first", name: "Boulder Crest", type: .rock, archetype: .orbit, blurb: "Circles you and hits on contact. " + Edge.steady.hint, edge: .steady),
        .init(id: "pebblatops-crest", name: "Horn Fault", type: .rock, archetype: .strike, blurb: "Targets the toughest foes. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "petralithe-first", name: "Briar Mantle", type: .grass, archetype: .aura, blurb: "Damages nearby foes. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "petralithe-crest", name: "Root Splitter", type: .grass, archetype: .strike, blurb: "Strikes foes across the screen. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "rumbleep-first", name: "Drill Dust", type: .fighting, archetype: .trail, blurb: "Leaves a damaging trail. " + Edge.stride.hint, edge: .stride),
        .init(id: "rumbleep-crest", name: "Burrow Punch", type: .ground, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.dash.hint, edge: .dash),
        .init(id: "slimerick-first", name: "Bog Lantern", type: .ghost, archetype: .orbit, blurb: "Orbits in and out of reach. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "slimerick-crest", name: "Ectoplasm", type: .ghost, archetype: .trail, blurb: "Leaves wisps that hurt pursuers. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "sludgling-first", name: "Acid Glob", type: .poison, archetype: .bolt, blurb: "Shoots the nearest foe. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "sludgling-crest", name: "Tar Veil", type: .dark, archetype: .aura, blurb: "Damages nearby foes. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "sparklutter-first", name: "Wing Current", type: .electric, archetype: .orbit, blurb: "Widens its orbit as you run. " + Edge.stride.hint, edge: .stride),
        .init(id: "sparklutter-crest", name: "Polar Charge", type: .ice, archetype: .nova, blurb: "Slows foes with an icy burst. " + Edge.dash.hint, edge: .dash),
        .init(id: "sproutomb-first", name: "Grave Spores", type: .poison, archetype: .aura, blurb: "Damages nearby foes. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "sproutomb-crest", name: "Nightshade Vine", type: .dark, archetype: .boomerang, blurb: "Cuts out and back. Hurts weak foes more. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "stinglet-first", name: "Barb Clip", type: .poison, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.dash.hint, edge: .dash),
        .init(id: "stinglet-crest", name: "Widow Needle", type: .dark, archetype: .bolt, blurb: "Hits wounded foes harder. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "therabolt-first", name: "Thunder Heel", type: .electric, archetype: .strike, blurb: "Strikes the two nearest targets on screen. " + Edge.stride.hint, edge: .stride),
        .init(id: "therabolt-crest", name: "Arc Knuckle", type: .fighting, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "umbralare-first", name: "Cinder Shade", type: .dark, archetype: .orbit, blurb: "Orbits in and out of reach. " + Edge.dash.hint, edge: .dash),
        .init(id: "umbralare-crest", name: "Ash Run", type: .fire, archetype: .trail, blurb: "Leaves a damaging trail. " + Edge.stride.hint, edge: .stride),
        .init(id: "vexile-first", name: "Spectral Static", type: .ghost, archetype: .strike, blurb: "Strikes foes across the screen. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "vexile-crest", name: "Phantom Wire", type: .electric, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.dash.hint, edge: .dash),
        .init(id: "whimpergeist-first", name: "Lost Wisp", type: .ghost, archetype: .orbit, blurb: "Orbits in and out of reach. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "whimpergeist-crest", name: "Banshee Cry", type: .ghost, archetype: .nova, blurb: "Bursts around you. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "wybit-first", name: "Blink Fist", type: .fighting, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.stride.hint, edge: .stride),
        .init(id: "wybit-crest", name: "Mind Fracture", type: .psychic, archetype: .strike, blurb: "Strikes the closest foes. " + Edge.dash.hint, edge: .dash),
        .init(id: "dozolin-first", name: "Sleep Ripple", type: .psychic, archetype: .nova, blurb: "Slows foes in a ring. " + Edge.steady.hint, edge: .steady),
        .init(id: "dozolin-crest", name: "Dream Dust", type: .psychic, archetype: .trail, blurb: "Leaves a damaging trail. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "collipup-first", name: "Petal Fetch", type: .grass, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.stride.hint, edge: .stride),
        .init(id: "collipup-crest", name: "Meadow Howl", type: .grass, archetype: .nova, blurb: "Bursts around you. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "rubbull-first", name: "Hoof Quake", type: .ground, archetype: .nova, blurb: "Bursts around you. " + Edge.dash.hint, edge: .dash),
        .init(id: "rubbull-crest", name: "Stampede Rut", type: .ground, archetype: .trail, blurb: "Leaves a damaging trail. " + Edge.stride.hint, edge: .stride),
        .init(id: "spirillo-first", name: "Spiral Stone", type: .rock, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "spirillo-crest", name: "Orbit Shift", type: .psychic, archetype: .orbit, blurb: "Circles you and hits on contact. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "anvilet-first", name: "Forge Disc", type: .steel, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.steady.hint, edge: .steady),
        .init(id: "anvilet-crest", name: "Hammerfall", type: .steel, archetype: .strike, blurb: "Targets the toughest foes. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "brewbit-first", name: "Kettle Guard", type: .steel, archetype: .orbit, blurb: "Circles you and hits on contact. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "brewbit-crest", name: "Boiler Vent", type: .steel, archetype: .nova, blurb: "Bursts around you. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "wartox-first", name: "Blight Seed", type: .poison, archetype: .bolt, blurb: "Shoots the nearest foe. " + Edge.wounded.hint, edge: .wounded),
        .init(id: "wartox-crest", name: "Marsh Miasma", type: .poison, archetype: .aura, blurb: "Damages nearby foes. " + Edge.crowd.hint, edge: .crowd),
        .init(id: "reveri-first", name: "Dream Shard", type: .psychic, archetype: .bolt, blurb: "Shoots the nearest foe. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "reveri-crest", name: "Lullaby Mist", type: .fairy, archetype: .aura, blurb: "Damages nearby foes. " + Edge.steady.hint, edge: .steady),
        .init(id: "camolet-first", name: "Veiled Leaf", type: .grass, archetype: .boomerang, blurb: "Cuts out and back. " + Edge.steady.hint, edge: .steady),
        .init(id: "camolet-crest", name: "Ambush Thorn", type: .grass, archetype: .slash, blurb: "Sweeps a short arc ahead. " + Edge.dash.hint, edge: .dash),
        .init(id: "nimsect-first", name: "Chitin Lance", type: .bug, archetype: .bolt, blurb: "Pierces and slows up to two foes. " + Edge.dash.hint, edge: .dash),
        .init(id: "nimsect-crest", name: "Sickle Wing", type: .dark, archetype: .slash, blurb: "Slashes toward the nearest foe. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "neuril-first", name: "Synapse Fang", type: .dragon, archetype: .bolt, blurb: "Pierces up to two foes. " + Edge.guarded.hint, edge: .guarded),
        .init(id: "neuril-crest", name: "Neuron Web", type: .psychic, archetype: .aura, blurb: "Damages nearby foes. " + Edge.stride.hint, edge: .stride),
        .init(id: "jinxter-first", name: "Hex Mark", type: .dark, archetype: .strike, blurb: "Targets the toughest foes. " + Edge.isolated.hint, edge: .isolated),
        .init(id: "jinxter-crest", name: "Trick Mirror", type: .ghost, archetype: .orbit, blurb: "Orbits in and out of reach. " + Edge.dash.hint, edge: .dash),
        .init(id: "cinder-shot", name: "Cinder Shot", type: .fire, archetype: .bolt, blurb: "Spit a fireball at the nearest foe."),
        .init(id: "flame-trail", name: "Flame Trail", type: .fire, archetype: .trail, blurb: "Leave fire underfoot to burn pursuers."),
        .init(id: "bubble-jet", name: "Bubble Jet", type: .water, archetype: .bolt, blurb: "Push back the nearest foe with a bubble."),
        .init(id: "tide-ring", name: "Tide Ring", type: .water, archetype: .nova, blurb: "Push foes away with a wave on all sides."),
        .init(id: "leaf-cutter", name: "Leaf Cutter", type: .grass, archetype: .boomerang, blurb: "Slice through foes on the way out and back."),
        .init(id: "thorn-field", name: "Thorn Field", type: .grass, archetype: .aura, blurb: "Sting nearby foes every half second."),
        .init(id: "spark-strike", name: "Spark Strike", type: .electric, archetype: .strike, blurb: "Strike two random targets across the screen."),
        .init(id: "static-orbs", name: "Static Orbs", type: .electric, archetype: .orbit, blurb: "Run to widen the orbit of two charged orbs."),
        .init(id: "frost-shard", name: "Frost Shard", type: .ice, archetype: .bolt, blurb: "Pierce and slow up to two foes in a line."),
        .init(id: "chill-ring", name: "Chill Ring", type: .ice, archetype: .nova, blurb: "Slow nearby foes with an icy burst."),
        .init(id: "rapid-jab", name: "Rapid Jab", type: .fighting, archetype: .slash, blurb: "Quick punches in front of you."),
        .init(id: "quake-fist", name: "Quake Fist", type: .fighting, archetype: .nova, blurb: "Slam the ground to push back nearby foes."),
        .init(id: "venom-spit", name: "Venom Spit", type: .poison, archetype: .bolt, blurb: "Spits poison at the nearest foe."),
        .init(id: "toxic-puddle", name: "Toxic Puddle", type: .poison, archetype: .trail, blurb: "Leaves poison puddles behind you."),
        .init(id: "tremor", name: "Tremor", type: .ground, archetype: .nova, blurb: "Push foes back with a quake on all sides."),
        .init(id: "mud-shot", name: "Mud Shot", type: .ground, archetype: .bolt, blurb: "Hurls mud at the nearest foe."),
        .init(id: "gale-cutter", name: "Gale Cutter", type: .flying, archetype: .boomerang, blurb: "A gust that cuts out and back."),
        .init(id: "wing-sweep", name: "Wing Sweep", type: .flying, archetype: .slash, blurb: "A wide sweep of wind."),
        .init(id: "mind-orbs", name: "Mind Orbs", type: .psychic, archetype: .orbit, blurb: "Clip foes with two orbiting orbs."),
        .init(id: "psy-pulse", name: "Psy Pulse", type: .psychic, archetype: .nova, blurb: "Burst in all directions and slow nearby foes."),
        .init(id: "stinger", name: "Stinger", type: .bug, archetype: .bolt, blurb: "Pierce and slow up to two foes in a line."),
        .init(id: "bug-swarm", name: "Bug Swarm", type: .bug, archetype: .orbit, blurb: "Clip foes with two orbiting bugs."),
        .init(id: "rock-toss", name: "Rock Toss", type: .rock, archetype: .bolt, blurb: "Knock the nearest foe back with a rock."),
        .init(id: "boulder-ring", name: "Boulder Ring", type: .rock, archetype: .orbit, blurb: "Clip foes with two orbiting boulders."),
        .init(id: "wisp", name: "Wisp", type: .ghost, archetype: .orbit, blurb: "Two ghost flames sweep in and out as they orbit."),
        .init(id: "haunt", name: "Haunt", type: .ghost, archetype: .strike, blurb: "Strike two random targets across the screen."),
        .init(id: "drake-breath", name: "Drake Breath", type: .dragon, archetype: .slash, blurb: "A cone of dragon fire in front of you."),
        .init(id: "wyrm-fang", name: "Wyrm Fang", type: .dragon, archetype: .bolt, blurb: "Pierce up to two foes in a line."),
        .init(id: "shadow-claw", name: "Shadow Claw", type: .dark, archetype: .slash, blurb: "Slashes the foes in front of you."),
        .init(id: "night-orbs", name: "Night Orbs", type: .dark, archetype: .orbit, blurb: "Two dark orbs sweep in and out as they orbit."),
        .init(id: "iron-disc", name: "Iron Disc", type: .steel, archetype: .boomerang, blurb: "Slice through foes on the way out and back."),
        .init(id: "steel-orbit", name: "Steel Orbit", type: .steel, archetype: .orbit, blurb: "Clip foes with two orbiting plates."),
        .init(id: "tackle-wave", name: "Tackle Wave", type: .normal, archetype: .slash, blurb: "A shockwave in front of you."),
        .init(id: "star-shot", name: "Star Shot", type: .normal, archetype: .bolt, blurb: "Fire a star at the nearest foe."),
        .init(id: "echo-ring", name: "Echo Ring", type: .normal, archetype: .nova, blurb: "Shout to push nearby foes back on all sides."),
        .init(id: "comet-drop", name: "Comet Drop", type: .normal, archetype: .strike, blurb: "Comets fall on random foes on screen."),
        .init(id: "spin-disc", name: "Spin Disc", type: .normal, archetype: .boomerang, blurb: "A spinning disc that flies out and back."),
        .init(id: "guard-stones", name: "Guard Stones", type: .normal, archetype: .orbit, blurb: "Clip foes with two orbiting stones."),
        .init(id: "glimmer", name: "Glimmer", type: .fairy, archetype: .orbit, blurb: "Clip foes with two orbiting sparks."),
        .init(id: "moon-pulse", name: "Moon Pulse", type: .fairy, archetype: .nova, blurb: "Push nearby foes back with a burst of light.")
    ]

    static let byID: [String: PlayHardMove] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
}

// MARK: - Items

enum PlayHardItemKind: String, CaseIterable, Sendable {
    case proteinBar, trailSneakers, stopwatch, wideStride, trailMix, waterBottle, pedometer, magnetClip, extraPocket
    case luckyCharm, rainJacket, energyGel, secondWind

    var name: String {
        switch self {
        case .proteinBar: "Protein Bar"
        case .trailSneakers: "Trail Sneakers"
        case .stopwatch: "Stopwatch"
        case .wideStride: "Wide Stride"
        case .trailMix: "Trail Mix"
        case .waterBottle: "Water Bottle"
        case .pedometer: "Pedometer"
        case .magnetClip: "Magnet Clip"
        case .extraPocket: "Extra Pocket"
        case .luckyCharm: "Lucky Charm"
        case .rainJacket: "Rain Jacket"
        case .energyGel: "Energy Gel"
        case .secondWind: "Second Wind"
        }
    }

    var maxLevel: Int {
        switch self {
        case .extraPocket: 2
        case .secondWind: 1
        default: 5
        }
    }

    var perLevel: String {
        switch self {
        case .proteinBar: "+10% damage"
        case .trailSneakers: "+8% move speed"
        case .stopwatch: "−8% attack and special cooldown"
        case .wideStride: "+10% attack size"
        case .trailMix: "Heal 0.4 HP every second"
        case .waterBottle: "+20 max HP"
        case .pedometer: "+10% XP"
        case .magnetClip: "+30% pickup reach"
        case .extraPocket: "+1 shot, throw, orb and strike"
        case .luckyCharm: "+8% chance of a double-damage hit"
        case .rainJacket: "Take 8% less damage"
        case .energyGel: "−12% special and dash cooldown"
        case .secondWind: "Once per run, get back up with half HP"
        }
    }

    var symbol: String {
        switch self {
        case .proteinBar: "dumbbell.fill"
        case .trailSneakers: "shoeprints.fill"
        case .stopwatch: "stopwatch.fill"
        case .wideStride: "arrow.up.left.and.arrow.down.right"
        case .trailMix: "leaf.fill"
        case .waterBottle: "bottle"
        case .pedometer: "figure.walk"
        case .magnetClip: "paperclip"
        case .extraPocket: "plus.square.fill"
        case .luckyCharm: "clover.fill"
        case .rainJacket: "umbrella.fill"
        case .energyGel: "bolt.heart.fill"
        case .secondWind: "arrow.counterclockwise.heart.fill"
        }
    }

    var color: Color {
        switch self {
        case .proteinBar: Color(red: 0.95, green: 0.42, blue: 0.32)
        case .trailSneakers: Color(red: 0.36, green: 0.82, blue: 0.95)
        case .stopwatch: Color(red: 0.98, green: 0.82, blue: 0.30)
        case .wideStride: Color(red: 0.70, green: 0.56, blue: 1.00)
        case .trailMix: Color(red: 0.50, green: 0.86, blue: 0.40)
        case .waterBottle: Color(red: 0.36, green: 0.62, blue: 1.00)
        case .pedometer: Color(red: 0.98, green: 0.62, blue: 0.24)
        case .magnetClip: Color(red: 0.86, green: 0.40, blue: 0.86)
        case .extraPocket: Color(red: 0.95, green: 0.95, blue: 0.95)
        case .luckyCharm: Color(red: 0.40, green: 0.90, blue: 0.55)
        case .rainJacket: Color(red: 0.98, green: 0.86, blue: 0.26)
        case .energyGel: Color(red: 1.00, green: 0.48, blue: 0.62)
        case .secondWind: Color(red: 0.60, green: 0.92, blue: 1.00)
        }
    }
}

// MARK: - Roster

/// One playable family: the forms the player has reached by walking.
struct PlayHardFighter: Identifiable, Sendable {
    let family: CreatureFamily
    /// Hatched forms in order (eggs left out).
    let forms: [CreatureStage]
    /// How many of `forms` the player has reached by walking (at least 1).
    let unlockedCount: Int
    /// Steps still to walk to unlock each locked form, when the app knows.
    let stepsToUnlock: [String: Int]

    var id: String { family.id }
    var types: [PlayHardType] { forms.first?.types.map(PlayHardType.init(name:)) ?? [.normal] }
    var primaryType: PlayHardType { types.first ?? .normal }
    var topForm: CreatureStage { forms[unlockedCount - 1] }

    enum Style: String, Sendable {
        case rush = "Slipstream", guardBreak = "Fault Line", frost = "Cold Snap"
        case storm = "Chain Surge", bloom = "Wild Heart", hunt = "Marked Prey"

        var hint: String {
            switch self {
            case .rush: "Use Burst, then dash through foes to recharge it faster."
            case .guardBreak: "Let foes close in. Smash hits 85% harder up close."
            case .frost: "Freeze the swarm for 1.25s. Bosses only slow down."
            case .storm: "Run to boost lightning as it jumps through up to 7 foes."
            case .bloom: "Drain a crowd to heal 2 HP per foe, up to 16 HP."
            case .hunt: "Get close. Mark deals 3× damage to the toughest foe in reach."
            }
        }

        /// Health differences are already included in the displayed starting HP.
        var modifier: String? {
            switch self {
            case .rush: "+10% speed"
            case .guardBreak: "−7% speed"
            case .frost: "−8% damage"
            case .storm: nil
            case .bloom: "+9% cooldown time"
            case .hunt: "Smaller blast radius"
            }
        }
    }

    // Each line owns two attacks. Supporting attacks can be shared.
    private var kit: (style: Style, support: [String]) {
        switch forms[0].name.lowercased() {
        case "tutoria": (.hunt, ["tackle-wave", "star-shot", "echo-ring", "guard-stones"])
        case "ampaw": (.rush, ["static-orbs", "quake-fist", "ion-dart", "charge-field"])
        case "aquablossom": (.bloom, ["bubble-jet", "tide-ring", "leaf-cutter", "foam-wake"])
        case "aquamity": (.frost, ["drake-breath", "foam-wake", "reef-cutter", "bubble-jet"])
        case "circute": (.storm, ["iron-disc", "rivet-spray", "plate-crush", "steel-orbit"])
        case "drakling": (.hunt, ["night-orbs", "drake-breath", "wyrm-fang", "shadow-claw"])
        case "draklysm": (.storm, ["wisp", "haunt", "wyrm-fang", "haunted-ground"])
        case "emberspout": (.rush, ["tide-ring", "reef-cutter", "heat-wave", "ember-wheel", "bubble-jet"])
        case "flarva": (.guardBreak, ["flame-trail", "ember-wheel", "cinder-shot", "heat-wave"])
        case "glitchlet": (.hunt, ["psy-pulse", "shadow-claw", "psi-lance", "mind-sickle"])
        case "kittanium": (.rush, ["steel-orbit", "rivet-spray", "plate-crush", "iron-disc"])
        case "komantis": (.hunt, ["spark-strike", "static-orbs", "ion-dart", "charge-field"])
        case "larvagon": (.rush, ["bug-swarm", "drake-breath", "stinger", "wyrm-fang"])
        case "lavacoon": (.guardBreak, ["quake-fist", "stinger", "rapid-jab", "bug-swarm"])
        case "leafalon": (.hunt, ["thorn-field", "steel-orbit", "rivet-spray", "plate-crush"])
        case "lithicub": (.guardBreak, ["boulder-ring", "slate-disc", "stonefall", "rock-toss"])
        case "netspark": (.storm, ["bubble-jet", "tide-ring", "reef-cutter", "foam-wake"])
        case "pebblatops": (.guardBreak, ["rock-toss", "slate-disc", "boulder-ring", "stonefall"])
        case "petralithe": (.guardBreak, ["leaf-cutter", "seed-volley", "bramble-trail", "thorn-field"])
        case "rumbleep": (.guardBreak, ["quake-fist", "tremor", "mud-shot", "fault-spike"])
        case "slimerick": (.bloom, ["haunt", "haunted-ground", "spirit-slice", "wisp"])
        case "sludgling": (.guardBreak, ["toxic-puddle", "shadow-claw", "night-orbs", "acid-rain"])
        case "sparklutter": (.frost, ["spark-strike", "frost-shard", "ion-dart", "charge-field"])
        case "sproutomb": (.bloom, ["venom-spit", "toxic-puddle", "shadow-claw", "night-orbs"])
        case "stinglet": (.rush, ["toxic-puddle", "night-orbs", "acid-rain", "spore-cloud"])
        case "therabolt": (.storm, ["static-orbs", "quake-fist", "ion-dart", "charge-field"])
        case "umbralare": (.rush, ["cinder-shot", "shadow-claw", "heat-wave", "flame-trail"])
        case "vexile": (.storm, ["static-orbs", "wisp", "ion-dart", "charge-field"])
        case "whimpergeist": (.frost, ["haunt", "haunted-ground", "spirit-slice", "wisp"])
        case "wybit": (.hunt, ["quake-fist", "mind-orbs", "psy-pulse", "psi-lance"])
        case "dozolin": (.frost, ["mind-orbs", "psi-lance", "mind-sickle", "psy-pulse"])
        case "collipup": (.bloom, ["thorn-field", "seed-volley", "bramble-trail", "leaf-cutter"])
        case "rubbull": (.rush, ["mud-shot", "fault-spike", "dust-devil", "tremor"])
        case "spirillo": (.storm, ["psy-pulse", "rock-toss", "stonefall", "psi-lance"])
        case "anvilet": (.guardBreak, ["steel-orbit", "rivet-spray", "plate-crush", "iron-disc"])
        case "brewbit": (.bloom, ["iron-disc", "rivet-spray", "steel-orbit", "plate-crush"])
        case "wartox": (.bloom, ["toxic-puddle", "acid-rain", "venom-spit", "spore-cloud"])
        case "reveri": (.frost, ["mind-orbs", "psy-pulse", "glimmer", "moon-pulse", "mind-sickle"])
        case "camolet": (.rush, ["thorn-field", "seed-volley", "bramble-trail", "leaf-cutter"])
        case "nimsect": (.hunt, ["bug-swarm", "night-orbs", "stinger", "shadow-claw"])
        case "neuril": (.storm, ["mind-orbs", "psy-pulse", "drake-breath", "mind-sickle"])
        case "jinxter": (.hunt, ["shadow-claw", "haunted-ground", "spirit-slice", "wisp", "haunt"])
        default: (.hunt, [])
        }
    }

    var style: Style { kit.style }
    var signature: String { forms[0].name.lowercased() + "-crest" }
    var signatureLevel: Int {
        switch style {
        case .rush, .bloom: 5
        case .frost, .guardBreak: 6
        case .storm, .hunt: 7
        }
    }
    var startingMoveID: String { forms[0].name.lowercased() + "-first" }

    /// Offer a close attack, a ranged attack and a third pattern. Shuffle first
    /// so a second run can show different supports from the same family.
    func openingMoves() -> [PlayHardMove] {
        let options = kit.support.compactMap { PlayHardMove.byID[$0] }.shuffled()
        var picks: [PlayHardMove] = []
        if let close = options.first(where: { !$0.archetype.isRanged }) { picks.append(close) }
        if let ranged = options.first(where: { $0.archetype.isRanged }) { picks.append(ranged) }
        for move in options where picks.count < 3 {
            if !picks.contains(where: { $0.archetype == move.archetype }) { picks.append(move) }
        }
        return picks.shuffled()
    }

    func learnset(at level: Int) -> [String] {
        [startingMoveID] + kit.support + (level >= signatureLevel ? [signature] : [])
    }

    func evolutionLevel(forFormIndex index: Int) -> Int {
        if forms.count == 2 { return 24 }
        if index == 1 { return 16 }
        return style == .guardBreak || style == .storm ? 36 : 32
    }

}

@MainActor
enum PlayHardRoster {
    static func fighters(store: AppStore) -> (playable: [PlayHardFighter], lockedCount: Int) {
        var playable: [PlayHardFighter] = []
        var locked = 0
        let catalog = store.catalog
        for (familyIndex, family) in catalog.families.enumerated() {
            let forms = family.stages.filter { !$0.isEgg }.sorted { $0.stage < $1.stage }
            guard !forms.isEmpty, !PlayHardArt.isBossOnly(family) else { continue }
            // A stage only counts as discovered once you evolve past it, so add the current one.
            let reached = forms.filter { store.isDiscovered($0) || store.isCurrent($0) }
            guard let highest = reached.map(\.stage).max() else {
                locked += 1
                continue
            }
            let unlockedCount = forms.filter { $0.stage <= highest }.count
            var stepsToUnlock: [String: Int] = [:]
            if family.id == store.currentFamily.id, !store.currentStage.isEgg {
                // Steps left on the current form, then each later form in turn.
                var total = max(store.currentTarget - store.hatchProgressSteps, 0)
                for form in forms where form.stage > highest {
                    stepsToUnlock[form.id] = total
                    total += CreatureProgressionRules.steps(familyIndex: familyIndex, stage: form.stage)
                }
            }
            playable.append(PlayHardFighter(family: family, forms: forms,
                                            unlockedCount: unlockedCount, stepsToUnlock: stepsToUnlock))
        }
        return (playable, locked)
    }
}

// MARK: - Records

/// Swarm Mode keeps its own small save so it never touches walking progress.
struct PlayHardRecords: Codable {
    struct Best: Codable {
        var seconds: Double = 0
        var kills = 0
        var level = 1
        var runs = 0
        var cleared = false
    }

    var best: [String: Best] = [:]
    var lastFamilyID: String?

    private static let key = "nanobeasts.playhard.records.v1"

    init() {}

    // Each field is optional on disk, so saves from older builds keep loading.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        best = try container.decodeIfPresent([String: Best].self, forKey: .best) ?? [:]
        lastFamilyID = try container.decodeIfPresent(String.self, forKey: .lastFamilyID)
    }

    static func load() -> PlayHardRecords {
        guard let data = UserDefaults.standard.data(forKey: key),
              let records = try? JSONDecoder().decode(PlayHardRecords.self, from: data) else { return PlayHardRecords() }
        return records
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    mutating func record(_ result: PlayHardResult) {
        var entry = best[result.familyID] ?? Best()
        entry.runs += 1
        entry.seconds = max(entry.seconds, result.seconds)
        entry.kills = max(entry.kills, result.kills)
        entry.level = max(entry.level, result.level)
        entry.cleared = entry.cleared || result.cleared
        best[result.familyID] = entry
        lastFamilyID = result.familyID
    }
}

struct PlayHardResult: Equatable {
    let familyID: String
    let seconds: Double
    let kills: Int
    let level: Int
    let cleared: Bool
    let finalFormName: String
}

// MARK: - Art

enum PlayHardArt {
    // Face centre and crop width in the neutral front cell of each 64px sheet.
    private static let faces: [String: (Int, Int, Int)] = [
        "ampact": (29, 26, 26),
        "ampaw": (28, 36, 22),
        "ampterra": (32, 43, 26),
        "ampunch": (29, 29, 27),
        "anvilet": (32, 36, 30),
        "anvilon": (32, 32, 32),
        "aquablossom": (32, 36, 18),
        "aquamity": (32, 45, 26),
        "armalisk": (32, 34, 26),
        "bloomwraith": (32, 35, 26),
        "bogsterrant": (32, 39, 26),
        "brewbit": (32, 41, 22),
        "bullder": (32, 33, 28),
        "camoflair": (32, 37, 27),
        "camolet": (32, 36, 20),
        "ceraforge": (32, 33, 27),
        "chrysalis": (32, 39, 20),
        "chugernaut": (32, 22, 24),
        "circute": (32, 37, 21),
        "clawgust": (32, 27, 26),
        "cognetix": (32, 31, 26),
        "collibloom": (32, 39, 19),
        "collipup": (32, 43, 19),
        "collosom": (32, 36, 21),
        "cosmeraus": (32, 29, 28),
        "cryoshock": (32, 32, 26),
        "devicore": (32, 36, 19),
        "dozolin": (31, 39, 23),
        "dracmanteon": (32, 37, 24),
        "dragquanimity": (32, 30, 24),
        "drakling": (32, 38, 25),
        "draklysm": (32, 32, 25),
        "dremir": (32, 32, 25),
        "emberspout": (32, 34, 26),
        "ferrohawk": (32, 34, 23),
        "flarva": (32, 40, 20),
        "geyserpent": (32, 36, 18),
        "gladiatorb": (32, 30, 28),
        "glitchlet": (32, 45, 23),
        "hydralilly": (32, 32, 25),
        "igneatoad": (32, 35, 25),
        "jinxter": (32, 32, 24),
        "kittanium": (32, 40, 21),
        "komantis": (32, 34, 24),
        "landrill": (32, 34, 23),
        "larvagon": (30, 38, 25),
        "lavacoon": (32, 39, 23),
        "lavacrook": (32, 27, 24),
        "leafalon": (32, 39, 18),
        "leonite": (32, 32, 22),
        "litheglade": (32, 36, 23),
        "lithicub": (32, 33, 27),
        "miasmorg": (32, 41, 22),
        "murkhemoth": (32, 30, 29),
        "narcolin": (32, 29, 30),
        "necroflora": (32, 29, 23),
        "netspark": (32, 43, 20),
        "neuragon": (32, 29, 23),
        "neuril": (32, 35, 22),
        "nimsect": (32, 42, 21),
        "noctalisk": (32, 35, 22),
        "nocturnyx": (32, 29, 22),
        "overnode": (32, 25, 30),
        "pebblatops": (32, 39, 25),
        "petralithe": (32, 38, 18),
        "prankenstein": (32, 32, 26),
        "purrltergeist": (32, 37, 23),
        "reapion": (32, 37, 22),
        "reveri": (32, 31, 26),
        "rubbull": (32, 40, 22),
        "rumbleep": (32, 33, 28),
        "runursa": (32, 27, 27),
        "sablade": (32, 35, 23),
        "scaldron": (32, 27, 23),
        "seraphydra": (32, 31, 21),
        "slimerick": (32, 46, 22),
        "sludgling": (32, 38, 18),
        "smogroak": (32, 45, 21),
        "solvolt": (32, 37, 26),
        "sparklutter": (32, 46, 24),
        "spectsurge": (32, 36, 25),
        "spirillo": (32, 39, 24),
        "sproutomb": (32, 44, 24),
        "steelking": (32, 30, 26),
        "stinglet": (32, 34, 22),
        "stratalclaw": (32, 31, 26),
        "sylvernalis": (32, 32, 19),
        "synaptor": (32, 33, 23),
        "terraton": (32, 35, 28),
        "therabolt": (32, 32, 29),
        "toxispike": (32, 33, 20),
        "triklopsar": (32, 28, 26),
        "tutoria": (32, 42, 19),
        "umbralare": (32, 32, 23),
        "vexile": (32, 31, 24),
        "wartox": (32, 46, 19),
        "whimpergeist": (32, 36, 25),
        "wybit": (32, 30, 26),
        "wyborg": (32, 32, 22),
        "zenithruption": (32, 28, 30),
    ]

    static func face(_ stage: CreatureStage) -> UIImage? {
        let slug = slug(for: stage)
        let key = "face-\(slug)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let (x, y, w) = faces[slug],
              let sheet = UpdateArt.image("ow-\(slug)")?.cgImage,
              let crop = sheet.cropping(to: CGRect(x: 64 + x - w / 2, y: y - w / 2, width: w, height: w))
        else { return nil }
        let image = UIImage(cgImage: crop)
        cache.setObject(image, forKey: key)
        return image
    }

    /// Drawn size in sprite pixels (longest side) of each form's overworld
    /// sprite, picked by hand from the art so big beasts read as big.
    /// Generated from research/playhard-art/form-heights.txt.
    static let bodySizes: [String: CGFloat] = ["tutoria": 36, "ampaw": 36, "ampunch": 44, "ampact": 52, "aquablossom": 36, "hydralilly": 52, "aquamity": 36, "dragquanimity": 44, "seraphydra": 60, "circute": 36, "synaptor": 44, "cognetix": 52, "drakling": 36, "noctalisk": 52, "cosmeraus": 60, "draklysm": 44, "triklopsar": 60, "emberspout": 44, "geyserpent": 52, "flarva": 36, "igneatoad": 44, "lavacrook": 60, "glitchlet": 36, "devicore": 44, "overnode": 52, "kittanium": 36, "leonite": 44, "steelking": 52, "komantis": 44, "dracmanteon": 52, "larvagon": 36, "chrysalis": 36, "sylvernalis": 52, "lavacoon": 36, "armalisk": 44, "gladiatorb": 52, "leafalon": 36, "ferrohawk": 44, "stratalclaw": 52, "lithicub": 44, "netspark": 36, "solvolt": 44, "spectsurge": 52, "pebblatops": 44, "ceraforge": 52, "terraton": 60, "petralithe": 36, "litheglade": 44, "rumbleep": 44, "landrill": 52, "slimerick": 36, "bogsterrant": 44, "murkhemoth": 60, "sludgling": 36, "toxispike": 44, "sparklutter": 36, "ampterra": 44, "cryoshock": 52, "sproutomb": 36, "bloomwraith": 44, "necroflora": 52, "stinglet": 36, "reapion": 52, "therabolt": 60, "umbralare": 44, "nocturnyx": 52, "vexile": 44, "clawgust": 52, "whimpergeist": 36, "purrltergeist": 44, "wybit": 36, "wyborg": 52, "zenithruption": 60, "dozolin": 44, "narcolin": 52, "collipup": 36, "collibloom": 44, "collosom": 52, "rubbull": 44, "bullder": 52, "spirillo": 44, "runursa": 52, "anvilet": 52, "anvilon": 60, "brewbit": 36, "scaldron": 44, "chugernaut": 60, "wartox": 36, "smogroak": 44, "miasmorg": 52, "reveri": 44, "dremir": 52, "camolet": 44, "camoflair": 52, "nimsect": 44, "sablade": 52, "neuril": 44, "neuragon": 52, "jinxter": 44, "prankenstein": 52]

    static func bodySize(for stage: CreatureStage) -> CGFloat { bodySizes[slug(for: stage)] ?? 40 }

    /// Never playable and never in the hordes: it only shows up as the final boss.
    static let finalBossSlug = "zenithruption"

    static func isBossOnly(_ family: CreatureFamily) -> Bool {
        family.stages.contains { slug(for: $0) == finalBossSlug }
    }

    /// The art file name stem for a form, matching the bundled pixel sprites.
    static func slug(for stage: CreatureStage) -> String {
        stage.name.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// Creature sprites shrunk once to a size the game draws quickly.
    static func creatureImage(for stage: CreatureStage, side: CGFloat = 128) -> UIImage? {
        let key = "\(stage.id)-\(side)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let source = PixelArt.image(for: stage) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            context.cgContext.interpolationQuality = .high
            source.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        cache.setObject(image, forKey: key)
        return image
    }

    private static let cache = NSCache<NSString, UIImage>()
}
