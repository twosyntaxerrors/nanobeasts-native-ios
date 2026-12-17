import SpriteKit
import SwiftUI
import UIKit

// MARK: - Tuning

private enum Tune {
    static let runLength: Double = 600
    static let midBossTime: Double = 300
    static let playerSpeed: CGFloat = 122
    /// The whole run plays this much faster than real time.
    static let gameSpeed: Double = 1.1
    static let baseHP: CGFloat = 100
    static let moveSlots = 6
    static let itemSlots = 6
    static let dashCooldown: Double = 2.2
    static let basePickup: CGFloat = 50
    static let enemyCap = 200
    static let gemCap = 220
    /// One sprite pixel per point, like the handheld games this plays like.
    static let cameraScale: CGFloat = 1
    static let chunk = CGFloat(PlayHardGround.chunkSize)
    /// Walk sheets are 3 frames x 4 directions of 64px cells.
    static let cell: CGFloat = 64

    static func xpNeeded(level: Int) -> Double {
        let l = Double(level)
        // Late tier packs drop much richer shards. Taper the upgrade rate
        // before the last evolution without delaying the opening draft.
        let late = max(0, l - 24)
        if level == 1 { return 9 }
        return 12 + 15 * (l - 1) + max(0, l - 15) * 9 + 4 * late * late
    }

    static func enemyHPMultiplier(minutes: Double) -> CGFloat { CGFloat(pow(1.28, min(minutes, 10))) }
    static func enemyDamageMultiplier(minutes: Double) -> CGFloat { CGFloat(pow(1.11, min(minutes, 10))) }
    static func population(minutes: Double) -> Int { min(40 + Int(minutes * 24), enemyCap) }

    /// Bosses lose at most this share of their health per second, so even a
    /// maxed-out build needs half a minute or more to bring one down.
    static func bossDamageCap(rank: Int) -> CGFloat {
        switch rank {
        case 2: 1.0 / 45
        case 3: 1.0 / 14
        default: 1.0 / 30
        }
    }
}

// MARK: - Entities

/// Generated together with the stride atlases by walk8/roster.cjs.
private struct SwarmMotion: Decodable {
    enum Kind: String, Decodable {
        case walk, boxer, march, stomp, trot, trudge, piston, inch, shuffle, creep
        case wing, swim, hover, coil, float, bound, roll
    }
    let motion: Kind
    /// Points per ground cycle or cycles per second in the air.
    let pace: CGFloat
    var smoke: Bool? = nil
    var idleWings: Bool? = nil
    var sidePace: CGFloat? = nil

    static let bySlug: [String: SwarmMotion] = {
        guard let data = UpdateArt.data("SwarmMotion"),
              let profiles = try? JSONDecoder().decode([String: SwarmMotion].self, from: data) else {
            assertionFailure("Missing Swarm motion profiles")
            return [:]
        }
        return profiles
    }()

    var airborne: Bool { motion == .wing || motion == .hover || motion == .swim || motion == .float }

    func advance(distance: CGFloat, direction: Int, scale: CGFloat = 1) -> CGFloat {
        let side = direction == 1 || direction == 2
        let stride = side ? (sidePace ?? pace) : pace
        return min(side && sidePace != nil ? 0.68 : 0.5, 4 * distance / (stride * scale))
    }

    func flightStep(dt: CGFloat, moving: Bool) -> CGFloat {
        4 * dt * pace * (moving ? 1 : 0.68)
    }

    func lift(_ phase: CGFloat) -> CGFloat {
        switch motion {
        case .wing: return 4 + 1.8 * sin((phase - 1) * .pi / 2)
        case .hover: return 4 + 1.6 * sin(phase * .pi / 2)
        // One gentle rise and fall over two full slithers.
        case .float: return 10 + 2.5 * sin(phase * .pi / 4)
        case .swim: return 3 + 1.3 * cos(phase * .pi / 2)
        case .bound:
            let t = min(1, max(0, (phase.truncatingRemainder(dividingBy: 4) - 0.5) / 3))
            return 4 * t * (1 - t) * pace * 0.16
        default: return 0
        }
    }
}

/// Phase runs from 0 to 4 per stride, independent of the number of drawings.
private struct WalkFrames {
    var idle: [SKTexture] = []
    var cycle: [[SKTexture]] = []
    var idleCycle: [[SKTexture]] = []
    var profile = SwarmMotion(motion: .walk, pace: 44)

    func resting(_ direction: Int, time: Double) -> SKTexture {
        guard !idleCycle.isEmpty else { return idle[direction] }
        return idleCycle[direction][Int(time * 9) % 8]
    }

    func texture(_ direction: Int, phase: CGFloat) -> SKTexture {
        let row = cycle[direction]
        return row[Int(phase * CGFloat(row.count) / 4) % row.count]
    }

}

private final class Enemy {
    let node: SKSpriteNode
    var hp: CGFloat
    var maxHP: CGFloat
    var speed: CGFloat
    let damage: CGFloat
    let xp: Int
    let radius: CGFloat
    /// 0 normal, 1 mid boss, 2 final boss, 3 alpha.
    let bossRank: Int
    var isBoss: Bool { bossRank > 0 }
    let isElite: Bool
    let name: String
    /// Swarms fly a straight line instead of chasing.
    var fixedVelocity: CGVector?
    var knock = CGVector.zero
    var flash: Double = 0
    var squash: Double = 0
    var tilt: CGFloat = 0
    var stride: CGFloat = 0
    var frozen: Double = 0
    var enraged = false
    var intercepts = false
    var slow: Double = 0
    var alive = true
    var life: Double = 0
    var frames = WalkFrames()
    var direction = 0
    /// Height of the body's middle above the feet, for aiming and hits.
    var lift: CGFloat = 12
    var center: CGPoint { CGPoint(x: node.position.x, y: node.position.y + lift) }
    // Boss behaviour
    var bossTimer: Double = 3.5
    var volleyTimer: Double = 5
    var chargeState = 0 // 0 chase, 1 aiming, 2 charging
    var chargeDir = CGVector.zero
    var windup = 0.84
    var stateTime: Double = 0
    var telegraph: SKSpriteNode?
    var summonTimer: Double = 8
    // Boss bullet patterns
    var pattern = 0
    var burstLeft = 0
    var burstTimer: Double = 0
    var burstAngle: CGFloat = 0
    var shotColors: [UIColor] = [UIColor(red: 0.85, green: 0.3, blue: 1, alpha: 1)]
    /// Damage a boss can still take at full value right now.
    var damageBudget: CGFloat = 0
    /// A boss's first seconds: damage it would have taken, uncapped, to size
    /// its health to the build fighting it.
    var fightTime: Double = 0
    var rawDamage: CGFloat = 0
    var sized = false

    init(node: SKSpriteNode, hp: CGFloat, speed: CGFloat, damage: CGFloat, xp: Int, radius: CGFloat,
         bossRank: Int, isElite: Bool, name: String) {
        self.node = node
        self.hp = hp
        maxHP = hp
        self.speed = speed
        self.damage = damage
        self.xp = xp
        self.radius = radius
        self.bossRank = bossRank
        self.isElite = isElite
        self.name = name
    }
}

private final class Projectile {
    let node: SKSpriteNode
    var velocity: CGVector
    let damage: CGFloat
    var pierce: Int
    var life: Double
    let radius: CGFloat
    var hit = Set<ObjectIdentifier>()
    // Boomerangs
    var isBoomerang = false
    var affinity: PlayHardType?
    var origin = CGPoint.zero
    var range: CGFloat = 0
    var returning = false
    var spin: CGFloat = 0
    var color: UIColor = .white
    var style: PlayHardShotStyle = .comet
    var trailTimer: Double = 0
    // Homing shots steer onto a foe.
    var homing = false
    weak var target: Enemy?

    init(node: SKSpriteNode, velocity: CGVector, damage: CGFloat, pierce: Int, life: Double, radius: CGFloat) {
        self.node = node
        self.velocity = velocity
        self.damage = damage
        self.pierce = pierce
        self.life = life
        self.radius = radius
    }
}

private final class Zone {
    let node: SKSpriteNode
    let radius: CGFloat
    let damage: CGFloat
    var life: Double
    var tick: Double = 0
    var color: UIColor = .white
    var slows = false
    init(node: SKSpriteNode, radius: CGFloat, damage: CGFloat, life: Double) {
        self.node = node
        self.radius = radius
        self.damage = damage
        self.life = life
    }
}

private final class Gem {
    let node: SKSpriteNode
    var value: Int
    var pulled = false
    var speed: CGFloat = 0
    init(node: SKSpriteNode, value: Int) {
        self.node = node
        self.value = value
    }
}

private enum PickupKind { case berry, magnet, chest, candy }

private final class Pickup {
    let node: SKSpriteNode
    let kind: PickupKind
    var pulled = false
    init(node: SKSpriteNode, kind: PickupKind) {
        self.node = node
        self.kind = kind
    }
}

private final class EnemyShot {
    let node: SKSpriteNode
    let velocity: CGVector
    let damage: CGFloat
    var life: Double
    init(node: SKSpriteNode, velocity: CGVector, damage: CGFloat, life: Double) {
        self.node = node
        self.velocity = velocity
        self.damage = damage
        self.life = life
    }
}

private final class Particle {
    let node: SKSpriteNode
    var velocity: CGVector
    var life: Double
    let total: Double
    var shrink = true
    var drag: CGFloat = 0.9
    var gravity: CGFloat = 0
    let startScale: CGFloat
    let startAlpha: CGFloat
    init(node: SKSpriteNode, velocity: CGVector, life: Double) {
        self.node = node
        self.velocity = velocity
        self.life = life
        total = life
        startScale = node.xScale
        startAlpha = node.alpha
    }
}

private final class MoveRuntime {
    let move: PlayHardMove
    var level = 1
    var cooldown: Double = 0.4
    var orbs: [SKSpriteNode] = []
    var orbAngle: CGFloat = 0
    var orbHits: [ObjectIdentifier: Double] = [:]
    var aura: SKSpriteNode?
    var auraTick: Double = 0
    var lastDrop = CGPoint.zero
    var pendingBurst: Double = -1
    var trailTimer: Double = 0
    var evolved = false
    /// 0 until Lv 4, then path 1 or 2.
    var path = 0
    var healTimer: Double = 0

    init(move: PlayHardMove) {
        self.move = move
    }
}

// MARK: - Scene

extension PlayHardFighter {
    /// Picker and combat use the same starting health, before forms, gear and boosts.
    var startingHP: CGFloat {
        let base = Tune.baseHP * primaryType.statLean.hp
        switch style {
        case .rush: return base - 12
        case .guardBreak: return base + 24
        case .storm: return base - 10
        default: return base
        }
    }
}

final class PlayHardScene: SKScene {
    private enum Phase { case running, choosing, evolving, paused, over }

    let session: PlayHardSession
    private let fighter: PlayHardFighter

    // Nodes
    private let cam = SKCameraNode()
    private var chunks: [Int64: [SKNode]] = [:]
    private lazy var meadow = Self.assetTexture("ph-meadow")
    private var groundTiles = [Int: SKTexture]()
    private let groundSeed = UInt32.random(in: 1...UInt32.max)
    private var playerFrames = WalkFrames()
    private var playerDirection = 0
    private let player = SKNode()
    private let playerSprite = SKSpriteNode()
    private let playerHPBack = SKSpriteNode(color: UIColor(white: 0, alpha: 0.6), size: CGSize(width: 34, height: 5))
    private let playerHPFill = SKSpriteNode(color: UIColor(red: 0.35, green: 0.95, blue: 0.45, alpha: 1), size: CGSize(width: 32, height: 3))
    private let stickBase = SKShapeNode(circleOfRadius: 46)
    private let stickKnob = SKShapeNode(circleOfRadius: 20)
    private let chargeRing = SKSpriteNode()

    // State
    var gentleEffects = false
    private let sounds = PlayHardSounds.shared
    private var phase: Phase = .running {
        didSet {
            speed = phase == .paused || phase == .choosing || phase == .over ? 0 : 1
            if phase == .over || phase == .paused {
                releaseStick()
                input = .zero
            }
        }
    }
    private var pausedDuringEvolution = false
    private var lastUpdate: TimeInterval = 0
    private var clock: Double = 0
    private var hudTimer: Double = 0
    private var rng = SystemRandomNumberGenerator()
    private var stickTouch: UITouch?
    private var stickOrigin = CGPoint.zero
    /// Where the stick points right now; `input` eases toward it each frame.
    private var stickTarget = CGVector.zero
    private var dustTimer: Double = 0
    private var input = CGVector.zero
    private var facing = CGVector(dx: 1, dy: 0)
    private var walkPhase: CGFloat = 0
    private var flapPhase: CGFloat = 0
    private var shake: Double = 0

    // Player stats
    private var hp: CGFloat = Tune.baseHP
    private var maxHP: CGFloat = Tune.baseHP
    private var invulnerable: Double = 0
    private var level = 1
    private var xp: Double = 0
    // Keep shard values in whole units for merging. Settle KO credit during
    // pickup processing so a kill inside another action never starts evolution.
    private let shardShare = 0.8
    private var koCredit = 0.0
    private var pendingLevels = 0
    private var nextOfferTime = 0.0
    private var formIndex = 0
    private var kills = 0
    private var trainingBonus: CGFloat = 0
    private var specialCooldown: Double = 0
    private var specialCharge: Double = -1
    private var drafted = false
    private var dashCooldown: Double = 0
    private var dashTime: Double = 0
    private var lastDash = -10.0
    private var dashDir = CGVector(dx: 1, dy: 0)
    private var dashGhostTimer: Double = 0
    private var dashHits = Set<ObjectIdentifier>()
    private var dashRefund = 0.0
    private var bonuses: [PlayHardBonus: Int] = [:]
    private var critChance: CGFloat = 0
    private var armor: CGFloat = 1
    private var rechargeMult: Double = 1
    private var secondWindUsed = false

    private var moves: [MoveRuntime] = []
    private var items: [PlayHardItemKind: Int] = [:]
    private var itemOrder: [PlayHardItemKind] = []

    // World
    private var enemies: [Enemy] = []
    private var projectiles: [Projectile] = []
    private var zones: [Zone] = []
    private var gems: [Gem] = []
    private var pickups: [Pickup] = []
    private var enemyShots: [EnemyShot] = []
    private var particles: [Particle] = []
    private var labels: [SKNode] = []
    private var grid: [Int64: [Enemy]] = [:]
    private var largeTargets: [Enemy] = []
    private var spawnTimer: Double = 0
    private var firedEvents = Set<Int>()
    private var tierPools: [[CreatureStage]] = [[], [], []]
    /// Every walk sheet this run can show, decoded up front off the main thread.
    private var sheetTextures: [SKTexture] = []
    private var bossForms: [CreatureStage] = []
    private var finalBossForm: CreatureStage?
    private var finalBossSpawned = false
    private var finalBossDown = false
    private let runSeed = UInt64.random(in: 1...UInt64.max / 2)

    // Textures
    private var walkSheets: [String: WalkFrames] = [:]
    private var fxTextures: [String: SKTexture] = [:]
    /// A smooth white radial glow (the one effect that isn't pixel art).
    private lazy var softGlowTexture: SKTexture = {
        let side: CGFloat = 128
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let colors = [UIColor.white.cgColor, UIColor(white: 1, alpha: 0.55).cgColor, UIColor(white: 1, alpha: 0).cgColor]
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                            locations: [0, 0.35, 1]) else { return }
            let mid = CGPoint(x: side / 2, y: side / 2)
            context.cgContext.drawRadialGradient(gradient, startCenter: mid, startRadius: 0, endCenter: mid,
                                                 endRadius: side / 2, options: [])
        }
        return SKTexture(image: image)
    }()
    private lazy var gemTextures: [SKTexture] = ["ph-gem-blue", "ph-gem-green", "ph-gem-red"].map(Self.assetTexture)

    init(fighter: PlayHardFighter, session: PlayHardSession, size: CGSize) {
        self.fighter = fighter
        self.session = session
        super.init(size: size)
        scaleMode = .resizeFill
        anchorPoint = CGPoint(x: 0.5, y: 0.5)
        backgroundColor = UIColor(red: 0.45, green: 0.71, blue: 0.42, alpha: 1)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Setup

    override func didMove(to view: SKView) {
        guard player.parent == nil else { return }
        view.isMultipleTouchEnabled = true
        sounds.prepare()
        _ = NanoSilkscreen.font(10)
        addChild(cam)
        camera = cam
        cam.setScale(Tune.cameraScale)
        buildPlayer()
        buildStick()
        buildEnemyPools()
        applyStats()
        hp = maxHP
        addMove("\(fighter.startingMoveID)")
#if DEBUG
        if PerfProbe.reelFighter != nil {
            // Show the two family attacks clearly before the screen gets busy.
            level = 10
            clock = 123
            addMove(fighter.signature)
            for runtime in moves { runtime.level = 3 }
            applyStats()
            hp = maxHP
        } else if Self.chaos {
            // Footage only: the full kit near max level, one level short of evolving, a dense swarm.
            for id in fighter.learnset(at: 99) { addMove(id) }
            for runtime in moves { runtime.level = PlayHardMove.maxLevel - 1 }
            level = fighter.evolutionLevel(forFormIndex: formIndex + 1) - 1
            xp = Tune.xpNeeded(level: level) * 0.55
            clock = 150
            // NANOBEASTS_PH_FORM=2: start already in that form, late-game and fully evolved.
            if let form = PerfProbe.reelForm ?? ProcessInfo.processInfo.environment["NANOBEASTS_PH_FORM"].flatMap(Int.init),
               form > 0, form < fighter.forms.count {
                formIndex = form
                playerFrames = walkFrames(fighter.forms[form])
                playerSprite.texture = playerFrames.idle[0]
                level = 42
                xp = 0
                clock = 420
                for runtime in moves { runtime.evolved = true; runtime.level = PlayHardMove.maxLevel }
            }
            applyStats()
            hp = maxHP
        }
#endif
        updateChunks()
        publish(force: true)
        // A visible first pack lets the player try their draft without waiting for offscreen spawns.
        if clock == 0 {
            let stage = species(tier: 0)
            let side: CGFloat = Bool.random() ? 1 : -1
            for i in -2...2 {
                let p = CGPoint(x: side * (116 + CGFloat(abs(i)) * 19), y: CGFloat(i * 36 + 45))
                spawnEnemy(tier: 0, at: p, stage: stage)
            }
        }
        sounds.cry(name: fighter.forms[formIndex].name)
        // A second move to start, picked with the clock stopped.
        presentDraft()
    }

    static func assetTexture(_ name: String) -> SKTexture {
        let texture = SKTexture(image: UpdateArt.image(name) ?? UIImage())
        texture.filteringMode = .nearest
        return texture
    }

    private func sheetRows(_ name: String, columns: Int) -> [[SKTexture]] {
        let sheet = Self.assetTexture(name)
        sheetTextures.append(sheet)
        let width = 1 / CGFloat(columns)
        return (0..<4).map { row in
            (0..<columns).map { col in
                let rect = CGRect(x: CGFloat(col) * width, y: CGFloat(3 - row) / 4, width: width, height: 0.25)
                let texture = SKTexture(rect: rect, in: sheet)
                texture.filteringMode = .nearest
                return texture
            }
        }
    }

    /// Directions are down, left, right, up. Keep the neutral pose for idle and evolution.
    private func walkFrames(_ stage: CreatureStage) -> WalkFrames {
        if let cached = walkSheets[stage.id] { return cached }
        let slug = PlayHardArt.slug(for: stage)
        let frames: WalkFrames
        // The catalog audit verifies every profile's atlas. SKTexture.preload handles decoding.
        if let profile = SwarmMotion.bySlug[slug] {
            // One texture per form, including the neutral pose in column zero.
            let hasIdleCycle = profile.smoke == true || profile.idleWings == true
            // The shell needs finer angular increments than a walking cycle.
            let poses = profile.motion == .roll ? 24 : 8
            let rows = sheetRows("stride-\(slug)", columns: hasIdleCycle ? 17 : poses + 1)
            frames = WalkFrames(
                idle: rows.map { $0[0] },
                cycle: rows.map { Array($0[1...poses]) },
                idleCycle: hasIdleCycle ? rows.map { Array($0[9...16]) } : [],
                profile: profile
            )
        } else if UpdateArt.image("ow-\(slug)") != nil {
            let rows = sheetRows("ow-\(slug)", columns: 3)
            frames = WalkFrames(idle: rows.map { $0[1] }, cycle: rows.map { [$0[0], $0[1], $0[2], $0[1]] })
        } else {
            let front = UpdateArt.image("phf-\(slug)") != nil
                ? Self.assetTexture("phf-\(slug)")
                : fx("orb", color: PlayHardType(name: stage.types.first ?? "Normal").color)
            frames = WalkFrames(idle: Array(repeating: front, count: 4), cycle: Array(repeating: [front], count: 4))
        }
        walkSheets[stage.id] = frames
        return frames
    }

    /// Row in a walk sheet for a direction of travel.
    private static func direction(for v: CGVector, current: Int) -> Int {
        guard abs(v.dx) + abs(v.dy) > 0.01 else { return current }
        // Stay on the current axis until the other one clearly wins, so a
        // diagonal doesn't flip between side and front views every frame.
        let side = current == 1 || current == 2
        let horizontal = side ? abs(v.dx) > abs(v.dy) * 0.55 : abs(v.dx) > abs(v.dy) * 1.45
        if horizontal {
            if side, abs(v.dx) < 0.15 * (abs(v.dx) + abs(v.dy)) { return current }
            return v.dx < 0 ? 1 : 2
        }
        return v.dy < 0 ? 0 : 3
    }

    private func buildPlayer() {
        player.position = .zero
        addChild(player)
        player.zPosition = 230
        // Two-tone locator stays visible against the pale path, grass and dark foliage.
        let ink = UIColor(red: 0.04, green: 0.08, blue: 0.16, alpha: 1)
        let crown = SKNode()
        crown.zPosition = 40
        crown.position.y = PlayHardArt.bodySize(for: fighter.forms[formIndex]) + 13
        crown.name = "locator"
        player.addChild(crown)
        for i in 0...2 {
            let edge = SKSpriteNode(color: ink, size: CGSize(width: CGFloat(18 - i*4), height: 5))
            edge.position.y = CGFloat(-i*3)
            crown.addChild(edge)
            let core = SKSpriteNode(color: UIColor(red: 0.81, green: 1, blue: 0.36, alpha: 1),
                                    size: CGSize(width: CGFloat(14 - i*4), height: 3))
            core.position.y = edge.position.y
            core.zPosition = 1
            crown.addChild(core)
        }
        let marker = SKSpriteNode(texture: fx("ring", color: fighter.primaryType.color),
                                  size: CGSize(width: 46, height: 17))
        marker.zPosition = -0.2
        marker.position.y = 3
        marker.alpha = 0.8
        player.addChild(marker)
        let shadow = SKSpriteNode(texture: fx("shadow", color: .black), size: CGSize(width: 28, height: 8))
        shadow.name = "footShadow"
        shadow.alpha = 0.38
        shadow.position = CGPoint(x: 0, y: 3)
        player.addChild(shadow)
        playerSprite.anchorPoint = CGPoint(x: 0.5, y: 2 / Tune.cell)
        PlayHardSpriteShader.apply(to: playerSprite)
        playerFrames = walkFrames(fighter.forms[0])
        playerSprite.texture = playerFrames.idle[0]
        playerSprite.size = CGSize(width: Tune.cell, height: Tune.cell)
        player.addChild(playerSprite)
        playerHPBack.position = CGPoint(x: 0, y: -5)
        playerHPBack.zPosition = 34
        playerHPFill.anchorPoint = CGPoint(x: 0, y: 0.5)
        playerHPFill.position = CGPoint(x: -16, y: -5)
        playerHPFill.zPosition = 35
        player.addChild(playerHPBack)
        player.addChild(playerHPFill)
        chargeRing.texture = fx("ring", color: fighter.primaryType.color)
        chargeRing.size = CGSize(width: 80, height: 80)
        chargeRing.alpha = 0
        chargeRing.position = CGPoint(x: 0, y: 20)
        player.addChild(chargeRing)
    }

    private func buildStick() {
        stickBase.fillColor = UIColor(white: 1, alpha: 0.14)
        stickBase.strokeColor = UIColor(white: 1, alpha: 0.45)
        stickBase.lineWidth = 2
        stickKnob.fillColor = UIColor(white: 1, alpha: 0.85)
        stickKnob.strokeColor = UIColor(white: 0.2, alpha: 0.4)
        stickBase.zPosition = 900
        stickKnob.zPosition = 901
        stickBase.alpha = 0.5
        stickKnob.alpha = 0.5
        let home = CGPoint(x: 0, y: -size.height * 0.28)
        stickBase.position = home
        stickKnob.position = home
        cam.addChild(stickBase)
        cam.addChild(stickKnob)
    }

    private func buildEnemyPools() {
        let others = session.fighter.family.id
        var families = PlayHardRosterCache.allFamilies.filter { $0.id != others }
        // The final boss is kept out of the hordes so it's a surprise.
        finalBossForm = families.first(where: PlayHardArt.isBossOnly)?.stages.last { !$0.isEgg }
        families.removeAll(where: PlayHardArt.isBossOnly)
        families.shuffle()
        for family in families {
            let forms = family.stages.filter { !$0.isEgg }.sorted { $0.stage < $1.stage }
            guard !forms.isEmpty else { continue }
            tierPools[0].append(forms[0])
            if forms.count > 1 { tierPools[1].append(forms[1]) }
            if forms.count > 2 { tierPools[2].append(forms[2]) } else if forms.count == 2 { tierPools[2].append(forms[1]) }
            if forms.count > 2 { bossForms.append(forms[forms.count - 1]) }
        }
        for index in tierPools.indices where tierPools[index].isEmpty {
            tierPools[index] = fighter.forms
        }
        if bossForms.isEmpty { bossForms = [fighter.forms.last!] }
        // Preload only the species this run can actually draw. Each minute uses a
        // three-form window, with a two-form step and a tier-specific offset.
        for (tier, pool) in tierPools.enumerated() {
            for i in 0..<min(pool.count, 23) { _ = walkFrames(pool[(i + tier * 5) % pool.count]) }
        }
        for stage in fighter.forms + [bossForms.first, finalBossForm].compactMap({ $0 }) {
            _ = walkFrames(stage)
        }
        SKTexture.preload(sheetTextures) {}
    }

    // MARK: Public controls

    func setMenuPaused(_ paused: Bool) {
        if paused {
            releaseStick()
            input = .zero
            if phase == .running || phase == .evolving {
                pausedDuringEvolution = phase == .evolving
                phase = .paused
            }
        } else if phase == .paused {
            phase = pausedDuringEvolution ? .evolving : .running
            pausedDuringEvolution = false
            lastUpdate = 0
        }
        session.showsPauseMenu = paused && phase == .paused
    }

    func triggerSpecial() {
        guard phase == .running, specialCooldown <= 0, specialCharge < 0 else { return }
        specialCharge = 0
        sounds.play(.charge(fighter.style))
        let size = (fighter.style == .guardBreak ? 92 : specialRadius) * 2
        chargeRing.size = CGSize(width: size, height: size)
        chargeRing.position.y = 0
        chargeRing.alpha = 0.68
        chargeRing.zPosition = -15
        chargeRing.setScale(1)
        if fighter.style == .hunt {
            let ring = SKSpriteNode(texture: fx("ring", color: .systemYellow), size: CGSize(width: 44, height: 44))
            ring.zPosition = 236
            ring.isHidden = true
            targetRing = ring
            addChild(ring)
        }
        PlayHardHaptics.tap(.medium)
    }

    /// A quick lunge in the stick's direction: you can't be hit while it lasts,
    /// and it bumps foes out of the way.
    func triggerDash() {
        guard phase == .running, dashCooldown <= 0, dashTime <= 0 else { return }
        // A dash on the same frame as a turn should use the new thumb direction.
        dashDir = stickTarget.length > 0.15 ? stickTarget.normalized : facing
        lastDash = clock
        dashTime = 0.17
        sounds.play(.dash, pan: Float(dashDir.dx) * 0.32)
        dashCooldown = Tune.dashCooldown * rechargeMult
        dashHits.removeAll()
        dashRefund = 0
        invulnerable = max(invulnerable, 0.32)
        let feet = CGPoint(x: player.position.x, y: player.position.y + 2)
        for i in 0..<5 {
            let spread = CGFloat(i - 2) * 0.35
            let back = dashDir.rotated(by: .pi + spread)
            _ = emit("smoke", at: feet, color: .white, velocity: back * 60, life: 0.3, size: 7, shrink: true, alpha: 0.6)
        }
        PlayHardHaptics.tap(.light)
    }

    func choose(_ choice: PlayHardSession.Choice) {
        guard phase == .choosing, session.offer?.choices.contains(where: { $0.id == choice.id }) == true else { return }
        sounds.play(.choice)
        let gained = choice.isRare ? 2 : 1
        let wasShiny = session.offer?.isShiny == true
        switch choice.kind {
        case .evolve(let id):
            if let runtime = moves.first(where: { $0.move.id == id }) { evolveMove(runtime) }
        case .bonus(let bonus):
            bonuses[bonus, default: 0] += 1
            let before = maxHP
            applyStats()
            if maxHP > before { hp = min(maxHP, hp + 15) }
        case .move(let id):
            if let runtime = moves.first(where: { $0.move.id == id }) {
                runtime.level = min(runtime.level + gained, PlayHardMove.maxLevel)
                if runtime.level >= PlayHardMove.pathLevel, runtime.path == 0 {
                    // The move splits: pick one of its two paths before going on.
                    PlayHardHaptics.tap(.medium)
                    session.offer = .init(title: "\(runtime.move.name) branches!\nChoose a path",
                                          choices: pathChoices(runtime), allowsReroll: false, isShiny: wasShiny)
                    publish(force: true)
                    return
                }
            } else {
                addMove(id)
                if gained > 1, let runtime = moves.last { runtime.level = 2 }
            }
        case .path(let id, let path):
            if let runtime = moves.first(where: { $0.move.id == id }) {
                setPath(runtime, path)
            }
        case .item(let kind):
            if items[kind] == nil { itemOrder.append(kind) }
            items[kind] = min((items[kind] ?? 0) + gained, kind.maxLevel)
            let before = maxHP
            applyStats()
            if maxHP > before { hp += maxHP - before }
        case .heal:
            hp = min(maxHP, hp + 30)
        }
        PlayHardHaptics.tap(.light)
        session.offer = nil
        if wasShiny {
            // Shiny: one more pick from a fresh set, same level.
            phase = .choosing
            session.offer = .init(title: "Shiny! Pick one more", choices: makeChoices(), allowsReroll: true)
            publish(force: true)
            return
        }
        if !drafted {
            drafted = true
        } else {
            pendingLevels -= 1
        }
        publish(force: true)
        if pendingLevels > 0 {
            presentLevelUp()
        } else {
            phase = .running
            lastUpdate = 0
            invulnerable = max(invulnerable, 0.35)
        }
    }

    func reroll() {
        guard phase == .choosing, session.rerolls > 0, let offer = session.offer, offer.allowsReroll else { return }
        session.rerolls -= 1
        sounds.play(.reroll)
        session.offer = PlayHardSession.Offer(title: offer.title, choices: makeChoices(), allowsReroll: true,
                                              isShiny: offer.isShiny, awardedLevel: offer.awardedLevel)
    }

    /// Return a snapshot for the caller to save before dismissal. Publishing
    /// session.result here would also present results and record the run twice.
    func quit() -> PlayHardResult? {
        guard phase == .paused else { return nil }
        phase = .over
        return runResult(cleared: false)
    }

    // MARK: Loop

    override func update(_ currentTime: TimeInterval) {
        var dt = lastUpdate == 0 ? 1.0 / 60.0 : min(currentTime - lastUpdate, 1.0 / 30.0)
        lastUpdate = currentTime
        updateCamera(dt)
#if DEBUG
        if Self.isDemo {
            dt = recordingPreview ? 1.0 / 30.0 : dt * Self.demoSpeed
            if phase == .choosing, let pick = session.offer?.choices.first { choose(pick) }
            if phase == .running {
                if PerfProbe.reelFighter != nil {
                    if specialCooldown <= 0, specialCharge < 0, clock > 126.5 {
                        let close = enemies.filter { $0.alive && $0.node.position.distance(to: player.position) < 164 }
                        if close.count >= 4 || clock > 129 { triggerSpecial() }
                    }
                    if fighter.style == .rush && clock > 125 && dashCooldown <= 0 { triggerDash() }
                } else if specialCooldown <= 0, enemies.count > 25 { triggerSpecial() }
                // Drive only the virtual stick. Collisions, damage and movement
                // use the same rules as a manual run.
                if clock >= nextSteer {
                    stickTarget = dodgeDirection()
                    nextSteer = clock + 0.10
                }
            }
        }
#endif
        // Keep the ground filled in even while a menu is up (the first move
        // pick shows before the run starts, and the view can still be resizing).
        if phase != .running { updateChunks() }
        guard phase == .running, !finalBossDown else { return }
        dt *= Tune.gameSpeed
        // Ease toward the stick: removes finger jitter, still reacts in a few frames.
        let reversing = stickTarget.dx * input.dx + stickTarget.dy * input.dy < 0
        let follow = CGFloat(1 - exp(-dt * (reversing ? 72 : stickTarget == .zero ? 46 : 33)))
        input = CGVector(dx: input.dx + (stickTarget.dx - input.dx) * follow,
                         dy: input.dy + (stickTarget.dy - input.dy) * follow)
        if stickTarget == .zero, input.length < 0.03 { input = .zero }

        clock += dt
        invulnerable = max(0, invulnerable - dt)
        specialCooldown = max(0, specialCooldown - dt)
        dashCooldown = max(0, dashCooldown - dt)
        updatePlayer(dt)
        updateSpecial(dt)
        updateSpawns(dt)
        rebuildGrid()
        updateEnemies(dt)
        guard phase == .running else { return }
        updateMoves(dt)
        if finalBossDown { return }
        updateProjectiles(dt)
        updateZones(dt)
        updateEnemyShots(dt)
        guard phase == .running, !finalBossDown else { return }
        updatePickups(dt)
        updateParticles(dt)
        updateChunks()
        regen(dt)

        hudTimer -= dt
        if hudTimer <= 0 {
            hudTimer = 0.1
            publish()
        }
        if pendingLevels > 0, phase == .running, !finalBossDown, clock >= nextOfferTime { presentLevelUp() }
    }

#if DEBUG
    private var nextSteer = 0.0
    private(set) var captureIndex = 0
    private(set) var recordingPreview = false
    func beginRecording() {
        recordingPreview = true
        captureIndex = 0
    }

    private func dodgeDirection() -> CGVector {
        let desired = CGFloat(clock * 0.52)
        let nearby = enemies.filter { $0.alive && $0.node.position.distance(to: player.position) < 225 }
        var best = -CGFloat.infinity
        var direction = input
        for i in 0..<24 {
            let angle = desired + CGFloat(i) * .pi / 12
            let move = CGVector(dx: cos(angle), dy: sin(angle))
            var score = cos(angle - desired) * 16 + (move.dx * input.dx + move.dy * input.dy) * 24
            for enemy in nearby {
                let offset = enemy.node.position - player.position
                let run = move * (Tune.playerSpeed * speedMult)
                let approach = offset.normalized * enemy.speed
                for t: CGFloat in [0.19, 0.43, 0.72] {
                    let diff = offset + (run + approach) * (-t)
                    let margin = diff.length - enemy.radius - 45
                    if margin < 0 { score += margin * 4 }
                    else if margin < 32 { score -= (32 - margin) * 0.28 }
                }
            }
            if score > best { best = score; direction = move }
        }
        return direction
    }

    override func didFinishUpdate() {
        guard recordingPreview, let view, phase == .running else { return }
        let index = captureIndex
        let folder = FileManager.default.temporaryDirectory.appending(path: "swarm-frames")
        autoreleasepool {
            guard let image = view.texture(from: self)?.cgImage() else { return }
            let width = image.width
            let height = min(image.height, width * 4 / 3)
            guard let crop = image.cropping(to: CGRect(x: 0, y: (image.height - height)/2, width: width, height: height)) else { return }
            let file = folder.appending(path: String(format: "%04d.jpg", index))
            try? UIImage(cgImage: crop).jpegData(compressionQuality: 0.92)?.write(to: file)
        }
        captureIndex += 1
        if index >= 419 { recordingPreview = false }
    }

    private static let isDemo = PerfProbe.mode == "playhard" || PerfProbe.updateReel
    /// NANOBEASTS_PH_CHAOS=1: a packed, fully kitted run that evolves early, for trailer footage.
    private static let chaos = isDemo && ProcessInfo.processInfo.environment["NANOBEASTS_PH_CHAOS"] == "1"
    private static let demoSpeed = Double(ProcessInfo.processInfo.environment["NANOBEASTS_PH_SPEED"] ?? "") ?? 1
#endif

    private func updateCamera(_ dt: Double) {
        var target = player.position
        if shake > 0 {
            shake = max(0, shake - dt)
            let amount: CGFloat = gentleEffects ? 0 : CGFloat(shake) * 6
            target.x += CGFloat.random(in: -amount...amount)
            target.y += CGFloat.random(in: -amount...amount)
        }
        // Follow exactly, snapped to device pixels (not whole points), so the
        // fighter never wobbles against the ground while it moves.
        let px = view?.contentScaleFactor ?? 3
        cam.position = CGPoint(x: (target.x * px).rounded() / px, y: (target.y * px).rounded() / px)
    }

    // MARK: Player

    private var damageMult: CGFloat = 1
    private var cooldownMult: CGFloat = 1
    private var areaMult: CGFloat = 1
    private var speedMult: CGFloat = 1
    private var xpMult: Double = 1
    private var pickupRadius: CGFloat = Tune.basePickup
    private var regenPerSecond: CGFloat = 0
    private var extraShots = 0

    private func applyStats() {
        let lean = fighter.primaryType.statLean
        let form = CGFloat(formIndex)
        func lv(_ kind: PlayHardItemKind) -> CGFloat { CGFloat(items[kind] ?? 0) }
        damageMult = lean.damage * (1 + 0.10 * form + trainingBonus) * (1 + 0.10 * lv(.proteinBar))
        cooldownMult = pow(0.92, lv(.stopwatch))
        areaMult = lean.area * (1 + 0.04 * form) * (1 + 0.10 * lv(.wideStride))
        speedMult = lean.speed * (1 + 0.08 * lv(.trailSneakers))
        xpMult = 1 + 0.10 * Double(lv(.pedometer))
        pickupRadius = Tune.basePickup * (1 + 0.30 * lv(.magnetClip))
        regenPerSecond = 0.4 * lv(.trailMix)
        extraShots = Int(lv(.extraPocket))
        func stacks(_ bonus: PlayHardBonus) -> CGFloat { CGFloat(bonuses[bonus] ?? 0) }
        damageMult *= 1 + 0.06 * stacks(.might)
        cooldownMult *= pow(0.95, stacks(.haste))
        areaMult *= 1 + 0.06 * stacks(.reach)
        critChance = 0.08 * lv(.luckyCharm)
        armor = pow(0.92, lv(.rainJacket))
        rechargeMult = pow(0.88, Double(lv(.energyGel)))
        maxHP = fighter.startingHP + 18 * form + 20 * lv(.waterBottle) + 15 * stacks(.vigor)
        switch fighter.style {
        case .rush: speedMult *= 1.10
        case .guardBreak: speedMult *= 0.93
        case .bloom: cooldownMult *= 1.09
        case .hunt, .storm: break
        case .frost: damageMult *= 0.92
        }
    }

    private func updatePlayer(_ dt: Double) {
        var speed = Tune.playerSpeed * speedMult
        if specialCharge >= 0 { speed *= 0.4 }
        var move = CGVector(dx: input.dx * speed * CGFloat(dt), dy: input.dy * speed * CGFloat(dt))
        let dashing = dashTime > 0
        if dashing {
            let step = min(dashTime, dt)
            dashTime -= step
            let dashSpeed: CGFloat = 470 * min(1.3, speedMult)
            move = dashDir * (dashSpeed * CGFloat(step))
            dashGhostTimer -= dt
            if !gentleEffects, dashGhostTimer <= 0 {
                dashGhostTimer = 0.028
                dropDashGhost()
            }
        }
        let old = player.position
        player.position = travel(from: old, by: move)
        updateFoliage(dt)
        move = player.position - old
        if dashing { dashContacts(from: old, to: player.position) }
        let moving = move.length > 0.06
        if moving {
            facing = move.normalized
            playerDirection = Self.direction(for: facing, current: playerDirection)
        }
        if playerFrames.profile.airborne {
            // The flight cycle continues while the joystick rests.
            flapPhase += playerFrames.profile.flightStep(dt: CGFloat(dt), moving: moving)
            playerSprite.texture = playerFrames.texture(playerDirection, phase: flapPhase)
            playerSprite.position.y = playerFrames.profile.lift(flapPhase)
            if playerSprite.action(forKey: "flinch") == nil {
                playerSprite.xScale = 1
                playerSprite.yScale = 1
            }
        } else if moving {
            walkPhase += playerFrames.profile.advance(distance: move.length, direction: playerDirection)
            dustTimer -= dt
            if dustTimer <= 0, input.length > 0.6 {
                dustTimer = 0.2
                let feet = CGPoint(x: player.position.x - facing.dx * 7 + .random(in: -3...3), y: player.position.y + 2)
                let puff = emit("smoke", at: feet, color: .white, velocity: CGVector(dx: -facing.dx * 14, dy: 12),
                                life: 0.32, size: 6, shrink: true, alpha: 0.55)
                puff?.node.zPosition = player.zPosition - 1
            }
            playerSprite.texture = playerFrames.texture(playerDirection, phase: walkPhase)
            playerSprite.position.y = playerFrames.profile.lift(walkPhase)
            if playerSprite.action(forKey: "flinch") == nil {
                playerSprite.yScale = 1
                playerSprite.xScale = 1
            }
        } else {
            playerSprite.texture = playerFrames.resting(playerDirection, time: clock)
            playerSprite.position.y = 0
            // Slow breathing: a slight stretch up and in, about twice a second.
            if playerSprite.action(forKey: "flinch") == nil {
                let breath = CGFloat(sin(clock * 4.2))
                playerSprite.yScale = 1 + 0.035 * breath
                playerSprite.xScale = 1 - 0.015 * breath
            }
        }
        playerHPFill.xScale = min(1, max(0, hp / maxHP))
        playerSprite.alpha = invulnerable > 0 && !gentleEffects ? 0.94 + 0.06 * cos(invulnerable * 12) : 1
    }

    private func dashContacts(from start: CGPoint, to end: CGPoint) {
        let path = end - start
        let lengthSquared = max(0.001, path.dx * path.dx + path.dy * path.dy)
        let before = specialCooldown
        for foe in enemies where foe.alive && !dashHits.contains(ObjectIdentifier(foe)) {
            let offset = foe.node.position - start
            let fraction = min(1, max(0, (offset.dx * path.dx + offset.dy * path.dy) / lengthSquared))
            let nearest = start + path * fraction
            guard foe.node.position.distance(to: nearest) < foe.radius + 12 else { continue }
            if fighter.style == .rush, dashHits.count < 3 { specialCooldown = max(0, specialCooldown - 1.2) }
            dashHits.insert(ObjectIdentifier(foe))
            // Push across the lane, never straight along it into the escape route.
            let normal = CGVector(dx: -dashDir.dy, dy: dashDir.dx)
            let side: CGFloat = offset.dx * normal.dx + offset.dy * normal.dy >= 0 ? 1 : -1
            hit(foe, damage: 9 * damageMult, knock: normal * (side * 350), color: .white)
        }
        if specialCooldown < before {
            sounds.play(.prize, spacing: 0.25)
            dashRefund += before - specialCooldown
            let percent = Int((100 * dashRefund / specialDuration).rounded())
            feedback(specialCooldown == 0 ? "BURST READY" : "+\(percent)% BURST", color: .systemYellow)
        }
    }

    private func regen(_ dt: Double) {
        if regenPerSecond > 0 { hp = min(maxHP, hp + regenPerSecond * CGFloat(dt)) }
    }

    /// Outline the creature that actually made damaging contact, even in a stack.
    private func markContact(_ enemy: Enemy) {
        let marker = SKNode()
        let radius = max(13, min(36, enemy.radius + 4))
        // Keep the warning above the pack but below the fighter's face.
        marker.zPosition = 229 - enemy.node.zPosition
        marker.position.y = enemy.lift
        let danger = UIColor(red: 1, green: 0.22, blue: 0.18, alpha: 1)
        for x: CGFloat in [-1, 1] {
            for y: CGFloat in [-1, 1] {
                let corner = SKNode()
                corner.position = CGPoint(x: x * radius, y: y * radius)
                corner.xScale = -x
                corner.yScale = -y
                for i in 0..<2 {
                    let bar = SKSpriteNode(color: danger, size: CGSize(width: 11, height: 4))
                    bar.anchorPoint = .zero
                    if i == 1 { bar.zRotation = .pi / 2; bar.position.x = 4 }
                    let highlight = SKSpriteNode(color: .white, size: CGSize(width: 10, height: 1))
                    highlight.anchorPoint = .zero
                    highlight.zPosition = 1
                    bar.addChild(highlight)
                    corner.addChild(bar)
                }
                marker.addChild(corner)
            }
        }
        enemy.node.addChild(marker)
        marker.run(.sequence([.wait(forDuration: 0.28), .fadeOut(withDuration: 0.1), .removeFromParent()]))
    }

    private func hurtPlayer(_ amount: CGFloat, source: String, attacker: Enemy? = nil) {
        guard invulnerable <= 0, phase == .running, !finalBossDown else { return }
#if DEBUG
        if recordingPreview { PerfProbe.mark("contact.\(captureIndex)") }
#endif
        let loss = amount * armor
        if let attacker { markContact(attacker) }
        hp -= loss
        if hp <= 0 { session.lastHit = "\(source) · −\(Int(loss.rounded())) HP" }
#if DEBUG
        if Self.chaos && !PerfProbe.updateReel { hp = max(hp, maxHP * 0.35) }
#endif
        sounds.play(.hurt)
        invulnerable = 0.4
        // Flinch: a quick tilt and squash, then back upright.
        let lean: CGFloat = gentleEffects ? 0 : (facing.dx >= 0 ? 0.2 : -0.2)
        playerSprite.run(.customAction(withDuration: 0.22) { node, elapsed in
            let k = lean == 0 ? 0 : 1 - min(1, elapsed / 0.22)
            node.zRotation = lean * k * k
            node.xScale = 1 + 0.12 * k
            node.yScale = 1 - 0.12 * k
        }, withKey: "flinch")
        PlayHardSpriteShader.setTint(playerSprite, .red, 0.7)
        playerSprite.run(.customAction(withDuration: 0.2) { node, elapsed in
            guard let sprite = node as? SKSpriteNode else { return }
            PlayHardSpriteShader.setTint(sprite, .red, 0.32 * (1 - min(1, elapsed / 0.2)))
        }, withKey: "hurt")
        if hp <= 0, items[.secondWind] != nil, !secondWindUsed {
            sounds.play(.heal)
            secondWindUsed = true
            hp = maxHP * 0.5
            invulnerable = 2
            let point = CGPoint(x: player.position.x, y: player.position.y + playerLift)
            burst(at: point, radius: 150 * areaMult, color: UIColor(red: 0.6, green: 0.92, blue: 1, alpha: 1),
                  duration: 0.45, thickness: 2)
            for enemy in enemies where enemy.alive && !enemy.isBoss && enemy.node.position.distance(to: player.position) < 150 {
                enemy.knock = enemy.knock + (enemy.node.position - player.position).normalized * 260
            }
            session.toast("Second Wind! Back on your feet.", color: Color(red: 0.6, green: 0.92, blue: 1))
            PlayHardHaptics.tap(.heavy)
            publish(force: true)
        } else if hp <= 0 {
            hp = 0
            PlayHardHaptics.tap(.heavy)
            endRun(cleared: false)
        }
    }

    private var callout: SKNode?
    private func feedback(_ message: String, color: UIColor, at target: CGPoint? = nil) {
        callout?.removeFromParent()
        let label = SKLabelNode(fontNamed: "Jersey20-Regular")
        label.text = message
        label.fontSize = 18
        label.fontColor = color
        label.verticalAlignmentMode = .center
        let panel = SKSpriteNode(color: UIColor(red: 0.04, green: 0.07, blue: 0.14, alpha: 0.96),
                                 size: CGSize(width: label.frame.width.rounded(.up) + 16, height: 24))
        panel.addChild(label)
        label.zPosition = 1
        if let target {
            panel.zPosition = 285
            panel.position = target + CGVector(dx: 0, dy: 32)
            addChild(panel)
        } else {
            // Keep the travel lane and damaging contact visible even while retreating.
            panel.zPosition = 55
            panel.position.y = facing.dy < -0.25 ? 84 : -50
            player.addChild(panel)
        }
        callout = panel
        panel.run(.sequence([.wait(forDuration: 0.75), .fadeOut(withDuration: 0.22), .removeFromParent()]))
    }

    private var markedFoe: Enemy?
    private var targetRing: SKSpriteNode?
    private var specialDuration: Double { max(5, 14 * Double(cooldownMult) * rechargeMult) }
    private var specialRadius: CGFloat {
        (fighter.style == .hunt ? 128 : fighter.style == .frost ? 235 : 185) * areaMult
    }

    // MARK: Special

    private func updateSpecial(_ dt: Double) {
        guard specialCharge >= 0 else { return }
        specialCharge += dt
        chargeRing.alpha = 0.42 + 0.32 * CGFloat(specialCharge / 0.55)
        if let ring = targetRing {
            markedFoe = enemies.lazy.filter { $0.alive && $0.node.position.distance(to: self.player.position) < self.specialRadius + $0.radius }
                .max { $0.hp < $1.hp }
            ring.isHidden = markedFoe == nil
            if let markedFoe { ring.position = markedFoe.center }
        }
        guard specialCharge >= 0.55 else { return }
        specialCharge = -1
        chargeRing.alpha = 0
        specialCooldown = specialDuration
        let style = fighter.style
        switch style {
        case .rush: sounds.play(.rush)
        case .guardBreak: sounds.play(.smash)
        case .frost: sounds.play(.frost)
        case .storm: sounds.play(.storm)
        case .bloom: sounds.play(.bloom)
        case .hunt: sounds.play(.hunt)
        }
        let radius = specialRadius
        let damage = 48 * damageMult * (1 + 0.12 * CGFloat(formIndex))
        let color = fighter.primaryType.color
        burst(at: CGPoint(x: player.position.x, y: player.position.y + playerLift), radius: radius, color: color, duration: 0.42, thickness: 2)
        shake = 0.35
        PlayHardHaptics.tap(.heavy)
        let origin = player.position + CGVector(dx: 0, dy: playerLift)
        let targets = enemies.filter { $0.alive && $0.node.position.distance(to: player.position) < radius + $0.radius }
        #if DEBUG
        if let name = PerfProbe.reelFighter {
            PerfProbe.mark("special.\(name).\(style.rawValue).\(targets.count)")
        }
        #endif
        let marked = markedFoe
        markedFoe = nil
        targetRing?.removeFromParent()
        targetRing = nil
        var close = 0
        var frozen = 0
        let oldHP = hp
        if style == .guardBreak { groundWave(at: player.position, radius: radius, color: color) }
        if style == .bloom {
            hp = min(maxHP, hp + CGFloat(min(8, targets.count)) * 2)
            for foe in targets.prefix(8) { arc(from: foe.center, to: origin, color: color) }
        }
        for enemy in targets {
            let offset = enemy.node.position - player.position
            var power: CGFloat = 1
            if style == .guardBreak, offset.length < 92 { power = 1.85; close += 1 }
            if style == .frost {
                power = 0.72
                enemy.slow = 3
                if !enemy.isBoss {
                    enemy.frozen = 1.25
                    PlayHardSpriteShader.setTint(enemy.node, .cyan, 0.60)
                }
            }
            if style == .hunt, enemy === marked {
                burst(at: enemy.center, radius: 30, color: .systemYellow, duration: 0.5, thickness: 2)
                arc(from: origin, to: enemy.center, color: color)
                hit(enemy, damage: damage * 2, color: color)
            }
            // Open the lane the player is steering toward. Bosses keep their charge line.
            let heading = offset.normalized
            let ahead = heading.dx * facing.dx + heading.dy * facing.dy > 0.72
            let shove: CGFloat = enemy.isBoss ? 170 : (ahead ? 560 : 280)
            hit(enemy, damage: damage * power, knock: heading * shove, color: color)
            if style == .frost, enemy.alive, enemy.frozen > 0 { frozen += 1 }
        }
        if style == .storm {
            var source = origin
            let links = nearestEnemies(7, within: 320)
            if !links.isEmpty { feedback("CHAIN ×\(links.count)", color: .systemYellow) }
            for foe in links {
                arc(from: source, to: foe.center, color: color)
                hit(foe, damage: damage * (0.45 + 0.5 * input.length), color: color)
                source = foe.center
            }
        }
        switch style {
        case .guardBreak where close > 0: feedback("SMASH ×\(close)", color: .systemOrange)
        case .hunt where marked != nil: feedback("MARK  3×", color: .systemYellow, at: marked?.center)
        case .frost where frozen > 0: feedback("FREEZE ×\(frozen)", color: .cyan)
        case .bloom where hp > oldHP: feedback("+\(Int((hp - oldHP).rounded())) HP", color: .systemMint)
        case .rush: feedback("DASH TO CHARGE", color: .systemYellow)
        default: break
        }
        enemyShots.forEach { $0.life = 0 }
    }

    // MARK: Spawning

    private var minutes: Double { clock / 60 }

    private func updateSpawns(_ dt: Double) {
        runEvents()
        spawnTimer -= dt
        guard spawnTimer <= 0 else { return }
        spawnTimer = 0.22
#if DEBUG
        if Self.chaos && !PerfProbe.updateReel { spawnTimer = 0.09 }
#endif
        let bossAlive = enemies.contains { ($0.bossRank == 1 || $0.bossRank == 2) && $0.alive }
        var target = Tune.population(minutes: minutes)
        if bossAlive { target = Int(Double(target) * 0.45) }
        let missing = target - enemies.count
        guard missing > 0 else { return }
        // Packs of one species arriving together, like wild hordes do.
        var budget = min(missing, 6)
        while budget > 0 {
            let tier = rollTier()
            let stage = species(tier: tier)
            let center = offscreenPoint()
            let pack = min(budget, Int.random(in: 2...5))
            for _ in 0..<pack {
                spawnEnemy(tier: tier, at: CGPoint(x: center.x + CGFloat.random(in: -26...26),
                                                   y: center.y + CGFloat.random(in: -22...22)), stage: stage)
            }
            budget -= pack
        }
    }

    private func rollTier() -> Int {
        let m = minutes
        let roll = Double.random(in: 0..<1)
        if m < 2.5 { return 0 }
        if m < 5 { return roll < 0.65 ? 0 : 1 }
        if m < 7.5 { return roll < 0.25 ? 0 : (roll < 0.8 ? 1 : 2) }
        return roll < 0.45 ? 1 : 2
    }

    /// Three species at a time, changing every minute.
    private func species(tier: Int) -> CreatureStage {
        let pool = tierPools[tier]
        let base = Int(minutes) * 2 + tier * 5
        return pool[(base + Int.random(in: 0..<3)) % pool.count]
    }

    private func offscreenPoint() -> CGPoint {
        let half = CGSize(width: size.width * Tune.cameraScale / 2 + 40, height: size.height * Tune.cameraScale / 2 + 40)
        let angle = CGFloat.random(in: 0..<(2 * .pi))
        let dir = CGVector(dx: cos(angle), dy: sin(angle))
        // Point on the rectangle around the screen in that direction.
        let t = min(half.width / max(abs(dir.dx), 0.001), half.height / max(abs(dir.dy), 0.001))
        return CGPoint(x: player.position.x + dir.dx * t, y: player.position.y + dir.dy * t)
    }

    @discardableResult
    private func spawnEnemy(tier: Int, at point: CGPoint, stage: CreatureStage? = nil, boss: Int = 0,
                            fixedVelocity: CGVector? = nil, elite forcedElite: Bool = false) -> Enemy? {
        guard boss > 0 || enemies.count < Tune.enemyCap else { return nil }
        let form = stage ?? species(tier: tier)
        let crowded = enemies.count > Int(Double(Tune.population(minutes: minutes)) * 0.85)
        let elite = forcedElite || (boss == 0 && crowded && minutes > 1 && Int.random(in: 0..<100) < 12)
        let hpScale = Tune.enemyHPMultiplier(minutes: minutes)
        let dmgScale = Tune.enemyDamageMultiplier(minutes: minutes)
        var hp: CGFloat = [8, 22, 52][tier] * hpScale
        var speed: CGFloat = [56, 62, 68][tier] + CGFloat.random(in: -6...6)
        var damage: CGFloat = [9, 12, 17][tier] * dmgScale
        var xpValue = [1, 3, 8][tier]
        // Big beasts are tougher and heavier; small ones are quick.
        let body = PlayHardArt.bodySize(for: form)
        let bulk = body / 44
        hp *= bulk * bulk
        speed *= 1 / bulk.squareRoot()
        damage *= 0.8 + 0.2 * bulk
        if bulk > 1.15 { xpValue += 1 }
        var scale: CGFloat = 1
        // Starting health is a floor; a few seconds in, a boss grows to fit
        // the damage the build actually lands on it (see sizeBoss).
        if boss == 1 {
            // Bosses are drawn about twice / two and a half times a big beast.
            hp = 5000; speed = 50; damage = 22 * dmgScale; xpValue = 40; scale = 104 / body
        } else if boss == 2 {
            hp = 16000; speed = 54; damage = 30 * dmgScale; xpValue = 120; scale = 136 / body
        } else if boss == 3 {
            hp = 900 * hpScale; speed = 62; damage = 16 * dmgScale; xpValue = 25
            scale = max(1.5, 84 / body)
        } else if elite {
            hp *= 3; damage *= 1.3; xpValue *= 4; scale = 1.4
        }
        let frames = walkFrames(form)
        let side = Tune.cell * scale
        let node = SKSpriteNode(texture: frames.idle[0], size: CGSize(width: side, height: side))
        node.anchorPoint = CGPoint(x: 0.5, y: 2 / Tune.cell)
        node.position = point
        PlayHardSpriteShader.apply(to: node)
        if elite { PlayHardSpriteShader.setTint(node, Self.eliteTint, 0.32) }
        addChild(node)
        let enemy = Enemy(node: node, hp: hp, speed: speed, damage: damage, xp: xpValue,
                          radius: body * 0.3 * scale, bossRank: boss, isElite: elite,
                          name: boss == 3 ? "Alpha \(form.name)" : form.name)
        if boss > 0 { enemy.damageBudget = hp * Tune.bossDamageCap(rank: boss) * 1.5 }
        if boss > 0 || elite {
            let size = body * scale
            let danger = SKSpriteNode(texture: fx("ring", color: Self.eliteTint),
                                      size: CGSize(width: size, height: size * 0.4))
            danger.zPosition = -0.1
            danger.position.y = 3
            node.addChild(danger)
        }
        enemy.frames = frames
        enemy.stride = .random(in: 0..<4)
        if frames.profile.motion == .float {
            node.anchorPoint.y = (2 - frames.profile.lift(enemy.stride)) / Tune.cell
            let shadow = SKSpriteNode(texture: fx("shadow", color: .black),
                                      size: CGSize(width: 30 * scale, height: 7 * scale))
            shadow.alpha = 0.22
            shadow.position.y = 2 * scale
            shadow.zPosition = -0.2
            node.addChild(shadow)
        }
        enemy.lift = body * scale * 0.45
        enemy.life = Double.random(in: 0..<1)
        if boss == 0 {
            enemy.speed *= 1 + CGFloat(min(9, minutes)) * 0.042
            enemy.intercepts = minutes >= 2 && (elite || Int.random(in: 0..<5) == 0)
        }
        enemy.fixedVelocity = fixedVelocity
        enemies.append(enemy)
        return enemy
    }

    private static let eliteTint = UIColor(red: 1, green: 0.25, blue: 0.2, alpha: 1)

    private func runEvents() {
        let events: [(Int, Double)] = [(10, 24), (0, 60), (1, 120), (8, 170), (2, 225), (3, 300), (4, 360), (9, 420), (5, 450),
                                       (6, 510), (7, 600)]
        for (id, time) in events where clock >= time && !firedEvents.contains(id) {
            firedEvents.insert(id)
#if DEBUG
            if Self.isDemo { PerfProbe.mark("arena.\(Int(time))s.level\(level).ko\(kills)") }
#endif
            switch id {
            case 10:
                // One early flanking test. Do not replay it when entering a staged late wave.
                if clock < 25 { swarm(count: 8, tier: 0) }
            case 0: swarm(count: 14, tier: 0)
            case 1: ring(count: 22, tier: 0)
            case 2: swarm(count: 22, tier: 1)
            case 3: spawnBoss(final: false)
            case 4: ring(count: 28, tier: 1)
            case 5: swarm(count: 30, tier: 1)
            case 6: ring(count: 32, tier: 2)
            case 7: spawnBoss(final: true)
            case 8, 9: spawnAlpha(tier: id == 8 ? 1 : 2)
            default: break
            }
        }
    }

    private func swarm(count: Int, tier: Int) {
        let fromLeft = Bool.random()
        let half = size.width * Tune.cameraScale / 2 + 60
        let stage = species(tier: tier)
        let dir = CGVector(dx: fromLeft ? 1 : -1, dy: CGFloat.random(in: -0.25...0.25)).normalized
        for index in 0..<count {
            let point = CGPoint(x: player.position.x + (fromLeft ? -half : half) - dir.dx * CGFloat(index % 4) * 30,
                                y: player.position.y + CGFloat(index / 4 - count / 8) * 34 + CGFloat.random(in: -8...8))
            let enemy = spawnEnemy(tier: tier, at: point, stage: stage, fixedVelocity: dir * 135)
            enemy?.hp *= 0.6
        }
        sounds.play(.flank, pan: fromLeft ? -0.64 : 0.64)
        session.toast(fromLeft ? "Rush from the left!" : "Rush from the right!", color: .orange)
    }

    private func ring(count: Int, tier: Int) {
        let stage = species(tier: tier)
        let radius = max(size.width, size.height) * Tune.cameraScale * 0.55
        // Reserve an opening between the ends of the wave. Rotate it each encounter.
        let opening = CGFloat.random(in: 0..<(2 * .pi))
        let arc = 2 * CGFloat.pi - 0.56
        for index in 0..<count {
            let angle = opening + 0.28 + CGFloat(index) * arc / CGFloat(max(1, count - 1))
            let point = CGPoint(x: player.position.x + cos(angle) * radius, y: player.position.y + sin(angle) * radius)
            spawnEnemy(tier: tier, at: point, stage: stage)
        }
        let gaps = ["right", "upper right", "top", "upper left", "left", "lower left", "bottom", "lower right"]
        let gap = gaps[Int((opening * 4 / .pi).rounded()) % gaps.count]
        sounds.play(.flank)
        session.toast("Ring closing · Gap at the \(gap)", color: .orange)
    }

    /// A big, charging version of a horde species: a short fight between bosses.
    private func spawnAlpha(tier: Int) {
        let stage = species(tier: tier)
        guard let alpha = spawnEnemy(tier: tier, at: offscreenPoint(), stage: stage, boss: 3) else { return }
        sounds.cry(name: stage.name, rival: true)
        alpha.bossTimer = 2.5
        session.toast("An Alpha \(stage.name) appeared! Step off the red line when it aims.",
                      color: Color(red: 1, green: 0.55, blue: 0.4))
        PlayHardHaptics.tap(.medium)
    }

    private func spawnBoss(final: Bool) {
        let stage = final ? (finalBossForm ?? bossForms[bossForms.count / 2]) : bossForms[0]
        if final { finalBossSpawned = true }
        let point = CGPoint(x: player.position.x, y: player.position.y + size.height * Tune.cameraScale * 0.21)
        guard let boss = spawnEnemy(tier: 2, at: point, stage: stage, boss: final ? 2 : 1) else { return }
        // Spawn fully visible below the HUD. The original offscreen approach took about two seconds.
        sounds.cry(name: stage.name, rival: true)
        boss.volleyTimer = final ? 2.5 : 3
        let colors = stage.types.map { PlayHardType(name: $0).color }
        if !colors.isEmpty { boss.shotColors = colors }
        // The boss bar already identifies the arrival. Keep the space under it clear.
        session.bossName = boss.name
        session.bossFraction = 1
        PlayHardHaptics.tap(.heavy)
        shake = 0.3
    }

    // MARK: Enemies

    private func cellKey(_ p: CGPoint) -> Int64 {
        let x = Int64(floor(p.x / 64)), y = Int64(floor(p.y / 64))
        return (x << 32) ^ (y & 0xffffffff)
    }

    private func rebuildGrid() {
        grid.removeAll(keepingCapacity: true)
        largeTargets.removeAll(keepingCapacity: true)
        for enemy in enemies where enemy.alive {
            // A boss's upper body may sit a whole cell above its feet. Include it
            // exactly once in every broad-phase query, even during a charge.
            if enemy.isBoss {
                largeTargets.append(enemy)
            } else {
                grid[cellKey(enemy.node.position), default: []].append(enemy)
            }
        }
    }

    private func nearby(_ point: CGPoint, radius: CGFloat, _ body: (Enemy) -> Void) {
        for enemy in largeTargets where enemy.alive { body(enemy) }
        let r = Int64(ceil(radius / 64))
        let cx = Int64(floor(point.x / 64)), cy = Int64(floor(point.y / 64))
        for x in (cx - r)...(cx + r) {
            for y in (cy - r)...(cy + r) {
                guard let list = grid[(x << 32) ^ (y & 0xffffffff)] else { continue }
                for enemy in list where enemy.alive { body(enemy) }
            }
        }
    }

    private func updateEnemies(_ dt: Double) {
        let fdt = CGFloat(dt)
        let despawn = max(size.width, size.height) * Tune.cameraScale * 1.1
        var bossShown = false
        for enemy in enemies where enemy.alive {
            enemy.life += dt
            let node = enemy.node
            let toPlayer = player.position - node.position
            let distance = toPlayer.length
            var velocity: CGVector
            if enemy.isBoss {
                sizeBoss(enemy, dt: dt)
                let cap = enemy.maxHP * Tune.bossDamageCap(rank: enemy.bossRank)
                enemy.damageBudget = min(cap * 1.5, enemy.damageBudget + cap * CGFloat(dt))
                velocity = bossVelocity(enemy, toPlayer: toPlayer, dt: dt)
                bossShown = true
                session.bossName = enemy.enraged ? "\(enemy.name) • FURY" : enemy.name
                session.bossFraction = Double(max(0, enemy.hp / enemy.maxHP))
            } else if let fixed = enemy.fixedVelocity {
                velocity = fixed
                if enemy.life > 9 { enemy.fixedVelocity = nil }
            } else {
                let lead: CGFloat = enemy.intercepts ? min(105, distance * 0.65) : 0
                velocity = (toPlayer + input * lead).normalized * enemy.speed
            }
            if enemy.frozen > 0 {
                enemy.frozen = max(0, enemy.frozen - dt)
                if enemy.frozen == 0 {
                    PlayHardSpriteShader.setTint(node, Self.eliteTint, enemy.isElite ? 0.32 : 0)
                }
                velocity = .zero
            } else if enemy.slow > 0, enemy.chargeState == 0 {
                velocity = velocity * (enemy.isBoss ? 0.85 : 0.6)
            }
            enemy.slow = max(0, enemy.slow - dt)
            let desired = velocity
            // Push apart from close neighbours so the horde spreads out.
            var push = CGVector.zero
            nearby(node.position, radius: 40) { other in
                guard other !== enemy else { return }
                let offset = node.position - other.node.position
                let d = offset.length
                let minD = enemy.radius + other.radius
                if d > 0.01, d < minD { push = push + offset.normalized * ((minD - d) * 6) }
            }
            if enemy.isBoss {
                push = push * 0.1
                if enemy.chargeState != 0 {
                    push = .zero
                    enemy.knock = .zero
                }
            }
            velocity = velocity + push + enemy.knock
            enemy.knock = enemy.knock * CGFloat(pow(0.0008, dt))
            let previous = node.position
            // Boss charges follow the telegraphed lane exactly.
            node.position = enemy.isBoss ? previous + velocity * fdt
                : travel(from: previous, by: velocity * fdt, radius: min(12, enemy.radius))
            node.zPosition = depth(node.position.y)
            let heading = enemy.chargeState == 1 ? toPlayer : desired
            enemy.direction = Self.direction(for: heading, current: enemy.direction)
            let walking = desired.length > 5
            let profile = enemy.frames.profile
            if profile.airborne {
                enemy.stride += profile.flightStep(dt: fdt, moving: walking)
            } else if walking {
                enemy.stride += profile.advance(distance: min(desired.length * fdt, node.position.distance(to: previous)), direction: enemy.direction, scale: node.size.width / Tune.cell)
            }
            let lift = profile.airborne || walking ? profile.lift(enemy.stride) : 0
            node.anchorPoint.y = (2 - lift) / Tune.cell
            if enemy.squash > 0 {
                enemy.squash = max(0, enemy.squash - dt)
                let k = CGFloat(enemy.squash / 0.1) * (enemy.isBoss ? 0.4 : 1)
                node.xScale = 1 + 0.2 * k
                node.yScale = 1 - 0.16 * k
                // Recoil: lean back away from the fighter, then settle.
                node.zRotation = enemy.tilt * 0.22 * k
            }
            let texture = profile.airborne || walking
                ? enemy.frames.texture(enemy.direction, phase: enemy.stride)
                : enemy.frames.resting(enemy.direction, time: clock + Double(enemy.stride))
            if node.texture !== texture {
                node.texture = texture
            }
            if enemy.flash > 0 {
                enemy.flash -= dt
                if enemy.flash <= 0 { PlayHardSpriteShader.setWhite(node, 0) }
            }
            if node.position.distance(to: player.position) < enemy.radius + 10 {
                let type = enemy.chargeState == 2 ? "Charge" : "Contact"
                if invulnerable <= 0 {
                    hurtPlayer(enemy.damage, source: "\(enemy.name) · \(type)", attacker: enemy)
                    if phase == .over { return }
                }
            }
            if !enemy.isBoss, distance > despawn {
                // Too far behind: bring it back in front of the player.
                node.position = offscreenPoint()
                enemy.fixedVelocity = nil
            }
        }
        if !bossShown, session.bossName != nil { session.bossName = nil }
        enemies.removeAll { !$0.alive }
    }

    /// Six seconds into a fight, measure how hard the build hits this boss and
    /// stretch its health so the whole fight lasts about as long as it should.
    /// It only ever grows, and keeps the damage already dealt.
    private func sizeBoss(_ boss: Enemy, dt: Double) {
        guard !boss.sized else { return }
        // The clock only runs while the player is close enough to fight.
        if (boss.node.position - player.position).length < 360 { boss.fightTime += dt }
        guard boss.fightTime >= 6 else { return }
        boss.sized = true
        let rate = boss.rawDamage / CGFloat(boss.fightTime)
        let seconds: CGFloat = boss.bossRank == 2 ? 75 : (boss.bossRank == 3 ? 20 : 45)
        let wanted = rate * seconds
        guard wanted > boss.maxHP else { return }
        boss.hp += wanted - boss.maxHP
        boss.maxHP = wanted
    }

    private func bossVelocity(_ boss: Enemy, toPlayer: CGVector, dt: Double) -> CGVector {
        if !boss.enraged, boss.hp <= boss.maxHP * 0.5 {
            boss.enraged = true
            sounds.play(.danger)
            boss.volleyTimer = min(boss.volleyTimer, 0.8)
            burst(at: boss.center, radius: 95, color: .orange, duration: 0.48, thickness: 3)
            session.toast("Fury! Watch for faster attacks", color: .orange)
        }
        let pace = boss.enraged ? 1.35 : 1.0
        boss.stateTime += dt
        if boss.burstLeft > 0 { updateBossBurst(boss, dt: dt) }
        switch boss.chargeState {
        case 1:
            if boss.stateTime >= boss.windup {
                boss.chargeState = 2
                boss.stateTime = 0
                boss.telegraph?.removeFromParent()
                boss.telegraph = nil
            }
            return .zero
        case 2:
            let remaining = 0.55 - (boss.stateTime - dt)
            if remaining <= 0 {
                boss.chargeState = 0
                boss.stateTime = 0
                boss.bossTimer = Double.random(in: 3...4.3)
                if boss.enraged { fireRing(from: boss, count: 10, speed: 145) }
            }
            let fraction = CGFloat(min(1, max(0, remaining) / max(dt, 0.0001)))
            return boss.chargeDir * ((boss.bossRank == 3 ? 480 : 560) * fraction)
        default:
            boss.bossTimer -= dt * pace
            if boss.bossRank == 3 {
                boss.volleyTimer -= dt * pace
                if boss.volleyTimer <= 0 {
                    boss.volleyTimer = 4.5
                    fireFan(from: boss, count: 5, spread: 0.7, speed: 165)
                }
            }
            if boss.bossRank == 1 || boss.bossRank == 2 {
                boss.volleyTimer -= dt * pace
                if boss.volleyTimer <= 0, boss.burstLeft == 0 {
                    boss.volleyTimer = boss.bossRank == 2 ? 2.6 : 3.6
                    bossAttack(boss)
                }
                boss.summonTimer -= dt * pace
                if boss.summonTimer <= 0 {
                    boss.summonTimer = boss.bossRank == 2 ? 9 : 12
                    summonMinions(around: boss)
                }
            }
            if boss.bossTimer <= 0, toPlayer.length < 420 {
                boss.chargeState = 1
                boss.windup = boss.enraged ? 0.67 : 0.84
                sounds.play(.danger)
                boss.stateTime = 0
                boss.chargeDir = (toPlayer + input * min(80, toPlayer.length * 0.5)).normalized
                let length: CGFloat = (boss.bossRank == 3 ? 480 : 560) * 0.55 + boss.radius + 10
                let width = (boss.radius + 10) * 2
                let danger = UIColor(red: 1, green: 0.16, blue: 0.24, alpha: 1)
                let line = SKSpriteNode(color: danger.withAlphaComponent(0.28), size: CGSize(width: length, height: width))
                line.anchorPoint = CGPoint(x: 0, y: 0.5)
                line.position = boss.node.position
                line.zRotation = atan2(boss.chargeDir.dy, boss.chargeDir.dx)
                // Danger remains above friendly attacks and below the player.
                line.zPosition = 227
                for side: CGFloat in [-1, 1] {
                    let edge = SKSpriteNode(color: .black, size: CGSize(width: length, height: 5))
                    edge.position = CGPoint(x: length / 2, y: side * width / 2)
                    let stripe = SKSpriteNode(color: .systemYellow, size: CGSize(width: length, height: 3))
                    stripe.zPosition = 0.1
                    edge.addChild(stripe)
                    line.addChild(edge)
                }
                for x in stride(from: CGFloat(24), to: length, by: 36) {
                    for side: CGFloat in [-1, 1] {
                        let wedge = SKSpriteNode(color: .white, size: CGSize(width: 12, height: 3))
                        wedge.position = CGPoint(x: x, y: side * 4)
                        wedge.zRotation = -side * .pi / 4
                        line.addChild(wedge)
                    }
                }
                let timer = SKSpriteNode(color: danger.withAlphaComponent(0.33), size: line.size)
                timer.anchorPoint = line.anchorPoint
                timer.xScale = 0
                timer.run(.scaleX(to: 1, duration: boss.windup / Tune.gameSpeed))
                line.addChild(timer)
                addChild(line)
                boss.telegraph = line
                return .zero
            }
            let pursuit = toPlayer + input * min(115, toPlayer.length * 0.55)
            let catchUp: CGFloat = toPlayer.length > 300 ? 2.7 : (boss.enraged ? 1.55 : 1.22)
            return pursuit.normalized * (boss.speed * catchUp)
        }
    }

    /// A boss calls a ring of its own kind in, closing on the player.
    private func summonMinions(around boss: Enemy) {
        let stage = species(tier: min(2, boss.bossRank))
        let count = boss.bossRank == 2 ? 10 : 7
        for index in 0..<count {
            let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
            let point = CGPoint(x: player.position.x + cos(angle) * 190, y: player.position.y + sin(angle) * 230)
            if let minion = spawnEnemy(tier: min(2, boss.bossRank), at: point, stage: stage) {
                minion.node.alpha = 0
                minion.node.run(.fadeIn(withDuration: 0.3))
                poof(at: minion.center, color: .white)
            }
        }
    }

    /// Bosses cycle through bullet patterns: aimed fans, spirals, rings and
    /// meteors that land where the red circles show.
    private func bossAttack(_ boss: Enemy) {
        let final = boss.bossRank == 2
        let cycle = final ? [0, 1, 3, 2, 0, 1, 3] : [0, 2, 1, 3]
        let kind = cycle[boss.pattern % cycle.count]
        boss.pattern += 1
        switch kind {
        case 0:
            fireFan(from: boss, count: final ? 9 : 7, spread: final ? 1.2 : 0.9, speed: final ? 180 : 160)
            if final { fireFan(from: boss, count: 8, spread: 1.05, speed: 125) }
        case 1:
            boss.burstLeft = final ? 40 : 26
            boss.burstTimer = 0
            boss.burstAngle = .random(in: 0..<(2 * .pi))
        case 2:
            fireRing(from: boss, count: final ? 18 : 13, speed: 140)
            if final { fireRing(from: boss, count: 14, speed: 100) }
        default:
            dropMeteors(from: boss, count: final ? 6 : 4)
        }
    }

    private func updateBossBurst(_ boss: Enemy, dt: Double) {
        boss.burstTimer -= dt
        let arms = boss.bossRank == 2 ? 3 : 2
        while boss.burstTimer <= 0, boss.burstLeft > 0 {
            boss.burstTimer += 0.07
            boss.burstLeft -= 1
            for arm in 0..<arms {
                let angle = boss.burstAngle + CGFloat(arm) / CGFloat(arms) * 2 * .pi
                fireBossShot(from: boss, direction: CGVector(dx: cos(angle), dy: sin(angle)), speed: 150, index: arm)
            }
            boss.burstAngle += 0.24
        }
    }

    private func fireFan(from boss: Enemy, count: Int, spread: CGFloat, speed: CGFloat) {
        let intercept = input * min(95, (player.position - boss.center).length * 0.48)
        let aim = (CGPoint(x: player.position.x, y: player.position.y + 20) + intercept - boss.center).normalized
        for index in 0..<count {
            let t = count > 1 ? CGFloat(index) / CGFloat(count - 1) - 0.5 : 0
            fireBossShot(from: boss, direction: aim.rotated(by: t * spread), speed: speed, index: index)
        }
    }

    private func fireRing(from boss: Enemy, count: Int, speed: CGFloat) {
        let offset = CGFloat.random(in: 0..<1)
        for index in 0..<count {
            let angle = (CGFloat(index) + offset) / CGFloat(count) * 2 * .pi
            fireBossShot(from: boss, direction: CGVector(dx: cos(angle), dy: sin(angle)), speed: speed, index: index)
        }
    }

    private func fireBossShot(from boss: Enemy, direction: CGVector, speed: CGFloat, index: Int) {
        guard enemyShots.count < 240 else { return }
        let color = UIColor(red: 1, green: 0.14, blue: 0.23, alpha: 1)
        let node = SKSpriteNode(texture: fx("orb", color: color), size: CGSize(width: 14, height: 14))
        let rim = SKSpriteNode(texture: fx("ring", color: .black), size: CGSize(width: 19, height: 19))
        let center = SKSpriteNode(color: .white, size: CGSize(width: 5, height: 5))
        center.zRotation = .pi / 4
        center.zPosition = 1
        node.addChild(center)
        rim.zPosition = -0.1
        node.addChild(rim)
        node.position = boss.center
        node.zPosition = 240
        node.addChild(halo(for: node, color: color, strength: 0.7))
        addChild(node)
        let damage: CGFloat = (boss.bossRank == 2 ? 16 : 13) * Tune.enemyDamageMultiplier(minutes: clock / 60)
        enemyShots.append(EnemyShot(node: node, velocity: direction * speed, damage: damage, life: 4.5))
    }

    /// Red circles mark where meteors will land a second later; one is aimed
    /// at where the player is heading.
    private func dropMeteors(from boss: Enemy, count: Int) {
        sounds.play(.danger)
        let lead = CGPoint(x: player.position.x + input.dx * 70, y: player.position.y + input.dy * 70)
        let radius: CGFloat = 34
        let damage: CGFloat = (boss.bossRank == 2 ? 22 : 18) * Tune.enemyDamageMultiplier(minutes: clock / 60)
        let color = boss.shotColors[0]
        session.toast("Get out of the red circles!", color: Color(red: 1, green: 0.5, blue: 0.5))
        for index in 0..<count {
            let spot = index == 0 ? lead
                : CGPoint(x: lead.x + .random(in: -130...130), y: lead.y + .random(in: -130...130))
            let mark = SKSpriteNode(texture: fx("shockwave", color: UIColor(red: 1, green: 0.2, blue: 0.2, alpha: 1)))
            mark.position = spot
            mark.zPosition = 227
            let warning = SKLabelNode(fontNamed: "Jersey20-Regular")
            warning.text = "!"
            warning.fontColor = .white
            warning.fontSize = 26
            warning.verticalAlignmentMode = .center
            let dot = SKSpriteNode(color: .systemRed, size: CGSize(width: 16, height: 22))
            dot.addChild(warning)
            mark.addChild(dot)
            mark.size = CGSize(width: (radius + 6) * 2, height: (radius + 6) * 2)
            mark.alpha = 0.68
            addChild(mark)
            let delay = 1.0 + Double(index) * 0.12
            mark.run(.sequence([
                .fadeAlpha(to: 1, duration: delay),
                .run { [weak self] in
                    guard let self else { return }
                    self.groundWave(at: spot, radius: radius * 1.3, color: color)
                    self.hitSpark(at: spot, color: color)
                    if self.player.position.distance(to: spot) < radius + 6 { self.hurtPlayer(damage, source: "Meteor") }
                },
                .removeFromParent()
            ]))
        }
    }

    private func updateEnemyShots(_ dt: Double) {
        for shot in enemyShots {
            guard shot.life > 0 else { shot.node.removeFromParent(); continue }
            shot.life -= dt
            shot.node.position.x += shot.velocity.dx * CGFloat(dt)
            shot.node.position.y += shot.velocity.dy * CGFloat(dt)
            let playerCenter = CGPoint(x: player.position.x, y: player.position.y + 20)
            if shot.node.position.distance(to: playerCenter) < 18 {
                hurtPlayer(shot.damage, source: "Boss shot")
                shot.life = 0
            }
            if shot.life <= 0 { shot.node.removeFromParent() }
        }
        enemyShots.removeAll { $0.life <= 0 }
    }

    // MARK: Damage

    private func hit(_ enemy: Enemy, damage: CGFloat, knock: CGVector = .zero, color: UIColor) {
        guard enemy.alive else { return }
        var amount = damage * CGFloat.random(in: 0.9...1.1)
        let crit = critChance > 0 && CGFloat.random(in: 0..<1) < critChance
        if crit { amount *= 2 }
        if enemy.isBoss {
            enemy.rawDamage += amount
            // Past the per-second cap, hits only scratch a boss.
            let full = min(amount, max(0, enemy.damageBudget))
            enemy.damageBudget -= full
            amount = full + (amount - full) * 0.15
        }
        enemy.hp -= amount
        if (crit || enemy.hp > 0), isOnScreen(enemy.node.position) {
            sounds.play(crit ? .critical : .hit, spacing: 0.108, pan: soundPan(enemy.node.position))
        }
        enemy.flash = 0.08
        enemy.squash = 0.1
        enemy.tilt = enemy.node.position.x >= player.position.x ? -1 : 1
        PlayHardSpriteShader.setWhite(enemy.node, 0.14)
        enemy.knock = enemy.knock + knock * (enemy.isBoss ? 0.05 : 1)
        damageNumber(Int(amount.rounded()), at: CGPoint(x: enemy.node.position.x, y: enemy.node.position.y + enemy.lift * 2 + 4),
                     big: crit)
        hitSpark(at: CGPoint(x: enemy.center.x + CGFloat.random(in: -4...4), y: enemy.center.y + CGFloat.random(in: -4...4)), color: color)
        if enemy.hp <= 0 { kill(enemy, color: color) }
    }

    private func soundPan(_ point: CGPoint) -> Float {
        Float((point.x - cam.position.x) / max(1, size.width * Tune.cameraScale))
    }

    private func kill(_ enemy: Enemy, color: UIColor) {
        enemy.alive = false
        if enemy.isBoss {
            sounds.play(.blast)
        } else if isOnScreen(enemy.node.position) {
            sounds.play(.knockout, spacing: 0.097, pan: soundPan(enemy.node.position))
        }
        kills += 1
        let position = enemy.node.position
        let center = enemy.center
        enemy.telegraph?.removeFromParent()
        enemy.node.removeAllActions()
        enemy.node.run(.sequence([.group([.scale(to: 0.2, duration: 0.14), .fadeOut(withDuration: 0.14)]), .removeFromParent()]))
        if enemy.isBoss {
            celebrateBoss(at: center, final: enemy.bossRank == 2)
        } else {
            poof(at: center, color: color)
        }
#if DEBUG
        if Self.isDemo, enemy.isBoss {
            PerfProbe.mark("boss.rank\(enemy.bossRank).down.after\(Int(enemy.life))s.hp\(Int(enemy.maxHP))")
        }
#endif
        if enemy.isBoss {
            for i in 0..<14 {
                let angle = CGFloat(i) / 14 * 2 * .pi
                dropGem(value: enemy.xp / 10 + 4, at: CGPoint(x: position.x + cos(angle) * 46, y: position.y + sin(angle) * 46))
            }
            dropPickup(.chest, at: position)
            shake = 0.4
            PlayHardHaptics.tap(.heavy)
            if enemy.bossRank == 2 {
                finalBossDown = true
                session.toast("You beat \(enemy.name)! Run cleared!", color: .yellow)
                run(.sequence([.wait(forDuration: 1.4), .run { [weak self] in self?.endRun(cleared: true) }]))
            } else if enemy.bossRank == 3 {
                session.toast("You beat the \(enemy.name)! Grab the prize.", color: .yellow)
            } else {
                session.toast("You beat \(enemy.name)! Grab the chest.", color: .yellow)
            }
            return
        }
        dropGem(value: enemy.xp, at: position)
        let roll = Int.random(in: 0..<1000)
        if roll < 8 { dropPickup(.berry, at: position) }
        else if roll < 10 { dropPickup(.magnet, at: position) }
        else if roll < 11 || (enemy.isElite && roll < 120) { dropPickup(enemy.isElite ? .chest : .candy, at: position) }
    }

    /// Bold 5x7 pixel digits with a black outline, like handheld damage numbers.
    private static let digitRows: [[String]] = [
        [".###.", "##.##", "##.##", "##.##", "##.##", "##.##", ".###."],
        ["..##.", ".###.", "..##.", "..##.", "..##.", "..##.", ".####"],
        [".###.", "##.##", "...##", "..##.", ".##..", "##...", "#####"],
        ["####.", "...##", "...##", ".###.", "...##", "...##", "####."],
        ["...##", "..###", ".#.##", "#..##", "#####", "...##", "...##"],
        ["#####", "##...", "####.", "...##", "...##", "##.##", ".###."],
        [".###.", "##...", "##...", "####.", "##.##", "##.##", ".###."],
        ["#####", "...##", "..##.", "..##.", ".##..", ".##..", ".##.."],
        [".###.", "##.##", "##.##", ".###.", "##.##", "##.##", ".###."],
        [".###.", "##.##", "##.##", ".####", "...##", "...##", ".###."]
    ]

    private lazy var digitTextures: [[SKTexture]] = [UIColor.white, UIColor(red: 1, green: 0.84, blue: 0.25, alpha: 1)]
        .map { color in (0...9).map { Self.digitTexture($0, color: color) } }

    private static func digitTexture(_ digit: Int, color: UIColor) -> SKTexture {
        let rows = digitRows[digit]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 7, height: 9), format: format).image { context in
            let cg = context.cgContext
            func filled(_ x: Int, _ y: Int) -> Bool {
                guard y >= 0, y < 7, x >= 0, x < 5 else { return false }
                return Array(rows[y])[x] == "#"
            }
            for y in 0..<9 {
                for x in 0..<7 {
                    let gx = x - 1, gy = y - 1
                    if filled(gx, gy) {
                        cg.setFillColor(color.cgColor)
                    } else if (-1...1).contains(where: { dx in (-1...1).contains { dy in filled(gx + dx, gy + dy) } }) {
                        cg.setFillColor(UIColor.black.cgColor)
                    } else {
                        continue
                    }
                    cg.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .nearest
        return texture
    }

    private func damageNumber(_ value: Int, at point: CGPoint, big: Bool = false) {
        let limit = gentleEffects ? 6 : (enemies.count > 90 ? 12 : 18)
        guard labels.count < limit + (big ? 3 : 0), isOnScreen(point),
              point.distance(to: player.position + CGVector(dx: 0, dy: 28)) > 42 else { return }
        let digits = String(max(0, value)).compactMap(\.wholeNumberValue)
        let set = digitTextures[value >= 40 || big ? 1 : 0]
        let node = SKNode()
        node.zPosition = 228
        node.position = CGPoint(x: (point.x + CGFloat.random(in: -6...6)).rounded(), y: point.y.rounded())
        let width = CGFloat(digits.count) * 6 + 1
        for (index, digit) in digits.enumerated() {
            let sprite = SKSpriteNode(texture: set[digit])
            sprite.anchorPoint = .zero
            sprite.position = CGPoint(x: CGFloat(index) * 6 - (width / 2).rounded(), y: 0)
            node.addChild(sprite)
        }
        addChild(node)
        labels.append(node)
        node.setScale(1.15)
        node.run(.scale(to: 1, duration: 0.08))
        node.run(.sequence([
            .group([.moveBy(x: 0, y: 16, duration: 0.45), .sequence([.wait(forDuration: 0.28), .fadeOut(withDuration: 0.17)])]),
            .run { [weak self, weak node] in
                node?.removeFromParent()
                self?.labels.removeAll { $0 === node }
            }
        ]))
    }

    // MARK: Moves

    private func addMove(_ id: String) {
        guard let move = PlayHardMove.byID[id], !moves.contains(where: { $0.move.id == id }) else { return }
        moves.append(MoveRuntime(move: move))
    }

    private func updateMoves(_ dt: Double) {
        var close = 0
        nearby(player.position, radius: 145) { foe in
            if foe.alive && foe.node.position.distance(to: self.player.position) <= 145 { close += 1 }
        }
        for runtime in moves {
            // Evolved moves run with a boost: harder, bigger, faster.
            let saved = (damageMult, areaMult, cooldownMult, extraShots)
            switch runtime.move.edge {
            case .stride where input.length > 0.65: damageMult *= 1.20
            case .steady where input.length < 0.1: damageMult *= 1.28
            case .dash where clock - lastDash < 1: damageMult *= 1.35
            case .guarded where hp > 0.75 * maxHP: damageMult *= 1.16
            case .wounded where hp < 0.5 * maxHP: damageMult *= 1.32
            case .isolated where (1...3).contains(close): damageMult *= 1.25
            case .crowd where close >= 6: areaMult *= 1.20
            default: break
            }
            if runtime.evolved {
                damageMult *= 1.30
                areaMult *= 1.12
                cooldownMult *= 0.88
            }
            defer { (damageMult, areaMult, cooldownMult, extraShots) = saved }
            switch runtime.move.archetype {
            case .orbit: updateOrbit(runtime, dt: dt)
            case .aura: updateAura(runtime, dt: dt)
            case .trail: updateTrail(runtime, dt: dt)
            default:
                if runtime.pendingBurst >= 0 {
                    runtime.pendingBurst -= dt
                    if runtime.pendingBurst < 0 { fireNova(runtime, second: true) }
                }
                runtime.cooldown -= dt
                if runtime.cooldown <= 0 { fire(runtime) }
            }
        }
    }

    private func fire(_ runtime: MoveRuntime) {
        let level = runtime.level
        let color = runtime.move.type.color
        switch runtime.move.archetype {
        case .bolt:
            sounds.play(.shot, spacing: 0.19)
            let path = runtime.path
            let count = 1 + (level >= 2 ? 1 : 0) + (level >= 5 ? 1 : 0) + extraShots + (path == 2 ? 2 : 0)
            let piercing = [.bug, .ice, .dragon].contains(runtime.move.type) ? 1 : 0
            let pierce = piercing + (level >= 4 ? 1 : 0) + (path == 1 ? 1 : 0)
            let damage = 10 * damageMult * (level >= 3 ? 1.3 : 1) * (level >= 6 ? 1.4 : 1) * (path == 2 ? 0.8 : 1)
            runtime.cooldown = 1.05 * Double(cooldownMult) * (level >= 6 ? 0.8 : 1) * (path == 1 ? 0.9 : 1)
            let targets = nearestEnemies(count, within: 340)
            for index in 0..<count {
                let dir: CGVector
                if path == 2 {
                    // Scatter: a wide fan toward the nearest foe.
                    let base = targets.first.map { ($0.center - shotOrigin).normalized } ?? facing
                    dir = base.rotated(by: (CGFloat(index) - CGFloat(count - 1) / 2) * 0.26)
                } else if !targets.isEmpty {
                    let target = targets[index % targets.count]
                    dir = (target.center - shotOrigin).normalized
                        .rotated(by: CGFloat(index / max(targets.count, 1)) * 0.18)
                } else {
                    dir = facing.rotated(by: (CGFloat(index) - CGFloat(count - 1) / 2) * 0.2)
                }
                let style = PlayHardShotStyle(runtime.move.type)
                let node = shotNode(style.rawValue, color: color)
                node.setScale(areaMult)
                node.zRotation = style.aligned ? atan2(dir.dy, dir.dx) : 0
                node.position = shotOrigin
                addChild(node)
                let projectile = Projectile(node: node, velocity: dir * 380, damage: damage, pierce: pierce,
                                            life: path == 1 ? 1.8 : 1.4, radius: 9 * areaMult)
                projectile.color = color
                projectile.affinity = runtime.move.type
                projectile.style = style
                if path == 1 {
                    projectile.homing = true
                    if !targets.isEmpty { projectile.target = targets[index % targets.count] }
                }
                projectiles.append(projectile)
            }
        case .nova:
            runtime.cooldown = 2.6 * Double(cooldownMult) * (level >= 4 ? 0.8 : 1)
                * (runtime.path == 1 ? 0.66 : runtime.path == 2 ? 1.2 : 1)
            fireNova(runtime, second: false)
            if level >= 6 { runtime.pendingBurst = 0.35 }
        case .slash:
            sounds.play(.slash, spacing: 0.19)
            let path = runtime.path
            runtime.cooldown = 1.2 * Double(cooldownMult) * (level >= 5 ? 0.8 : 1) * (path == 2 ? 1.15 : 1)
            let radius = 88 * areaMult * (level >= 4 ? 1.2 : 1) * (path == 2 ? 1.25 : 1)
            let damage = 16 * damageMult * (level >= 2 ? 1.3 : 1) * (level >= 6 ? 1.5 : 1)
                * (path == 1 ? 0.85 : path == 2 ? 1.6 : 1)
            let aim = runtime.move.edge == .isolated
                ? nearestEnemies(1, within: radius + 30).first.map { ($0.center - shotOrigin).normalized } ?? facing
                : facing
            var dirs = [aim]
            if level >= 3 { dirs.append(aim * -1) }
            if path == 1 {
                // Whirlwind: all four ways.
                dirs += [CGVector(dx: -aim.dy, dy: aim.dx), CGVector(dx: aim.dy, dy: -aim.dx)]
            }
            for dir in dirs { slash(dir: dir, radius: radius, damage: damage, color: color) }
        case .strike:
            sounds.play(.arc, spacing: 0.19)
            runtime.cooldown = 1.6 * Double(cooldownMult)
            let path = runtime.path
            let count = 2 + (level >= 2 ? 1 : 0) + (level >= 4 ? 1 : 0) + (level >= 6 ? 2 : 0) + extraShots
                - (path == 2 ? 1 : 0)
            let blast = 36 * areaMult * (level >= 5 ? 1.35 : 1) * (path == 2 ? 1.6 : 1)
            let damage = 18 * damageMult * (level >= 3 ? 1.3 : 1) * (path == 2 ? 1.5 : 1)
            var onScreen = enemies.filter { $0.alive && isOnScreen($0.node.position) }
            switch runtime.move.edge {
            case .isolated, .guarded: onScreen.sort { $0.hp > $1.hp }
            case .dash, .stride: onScreen.sort {
                $0.node.position.distance(to: player.position) < $1.node.position.distance(to: player.position)
            }
            default: onScreen.shuffle()
            }
            for index in 0..<count {
                let point: CGPoint
                if index < onScreen.count {
                    point = onScreen[index].node.position
                } else {
                    point = CGPoint(x: player.position.x + CGFloat.random(in: -150...150),
                                    y: player.position.y + CGFloat.random(in: -220...220))
                }
                strike(at: point, radius: blast, damage: damage, type: runtime.move.type, delay: Double(index) * 0.06,
                       chain: path == 1 ? 2 : 0)
            }
        case .boomerang:
            sounds.play(.spin, spacing: 0.19)
            runtime.cooldown = 1.5 * Double(cooldownMult)
            let path = runtime.path
            let count = 1 + (level >= 2 ? 1 : 0) + (level >= 5 ? 1 : 0) + extraShots + (path == 2 ? 2 : 0)
            let damage = 12 * damageMult * (level >= 3 ? 1.3 : 1) * (level >= 6 ? 1.4 : 1)
            let range = (level >= 4 ? 270 : 200) * areaMult * (path == 2 ? 0.8 : 1)
            let target = nearestEnemies(1, within: 400).first
            let base = target.map { ($0.node.position - player.position).normalized } ?? facing
            for index in 0..<count {
                let dir = base.rotated(by: (CGFloat(index) - CGFloat(count - 1) / 2) * 0.5)
                let shape = PlayHardShotStyle(runtime.move.type)
                let node = shotNode(runtime.move.type == .normal ? "star" : shape.rawValue, color: color)
                node.setScale(areaMult)
                node.position = shotOrigin
                addChild(node)
                let projectile = Projectile(node: node, velocity: dir * 330, damage: damage, pierce: 999, life: 3,
                                            radius: 13 * areaMult)
                projectile.color = color
                projectile.affinity = runtime.move.type
                projectile.style = shape
                projectile.isBoomerang = true
                projectile.origin = shotOrigin
                projectile.range = range
                projectile.spin = 14
                if path == 1 {
                    projectile.homing = true
                    projectile.target = target
                }
                projectiles.append(projectile)
            }
        default:
            break
        }
    }

    private var playerLift: CGFloat { PlayHardArt.bodySize(for: fighter.forms[formIndex]) * 0.45 }

    private var shotOrigin: CGPoint { CGPoint(x: player.position.x, y: player.position.y + playerLift) }

    private func fireNova(_ runtime: MoveRuntime, second: Bool) {
        sounds.play(.nova, spacing: 0.19)
        let level = runtime.level
        let radius = 92 * areaMult * (level >= 2 ? 1.2 : 1) * (level >= 5 ? 1.2 : 1)
            * (runtime.path == 1 ? 0.85 : runtime.path == 2 ? 1.35 : 1)
        let knock: CGFloat = runtime.path == 2 ? 280 : 90
        let damage = 14 * damageMult * (level >= 3 ? 1.3 : 1) * (second ? 0.7 : 1)
        let color = runtime.move.type.color
        let center = CGPoint(x: player.position.x, y: player.position.y + playerLift)
        novaWave(at: player.position, radius: radius, color: color)
        nearby(center, radius: radius + 30) { enemy in
            let offset = enemy.center - center
            if offset.length < radius + enemy.radius {
                if runtime.move.type == .ice || runtime.move.type == .psychic {
                    enemy.slow = max(enemy.slow, 1)
                }
                hit(enemy, damage: damage, knock: offset.normalized * knock, color: color)
            }
        }
    }

    private func slash(dir: CGVector, radius: CGFloat, damage: CGFloat, color: UIColor) {
        let center = CGPoint(x: player.position.x, y: player.position.y + playerLift)
        let angle = atan2(dir.dy, dir.dx)
        // A swept arc (the texture's arc sits 30px from its pivot), plus a fainter afterimage.
        for (index, delay) in [0.0, 0.035].enumerated() {
            let node = SKSpriteNode(texture: fx("slash", color: color))
            node.size = CGSize(width: radius * 2.2, height: radius * 2.2)
            node.anchorPoint = CGPoint(x: 24.0 / 72, y: 0.5)
            node.position = center
            node.zRotation = angle - 0.75
            node.zPosition = 210 - CGFloat(index)
            node.alpha = 0
            addChild(node)
            node.run(.sequence([
                .wait(forDuration: delay),
                .group([.rotate(byAngle: 1.5, duration: 0.15),
                        .sequence([.fadeAlpha(to: index == 0 ? 0.66 : 0.2, duration: 0.03), .wait(forDuration: 0.05),
                                   .fadeOut(withDuration: 0.12)])]),
                .removeFromParent()
            ]))
        }
        for _ in 0..<5 {
            let a = angle + CGFloat.random(in: -0.8...0.8)
            let point = center + CGVector(dx: cos(a), dy: sin(a)) * (radius * 0.9)
            emit("glow", at: point, color: color, velocity: CGVector(dx: cos(a), dy: sin(a)) * 60,
                 life: 0.25, size: 6)
        }
        nearby(center, radius: radius + 30) { enemy in
            let offset = enemy.center - center
            let d = offset.length
            guard d < radius + enemy.radius else { return }
            let cosAngle = d < 1 ? 1 : (offset.dx * dir.dx + offset.dy * dir.dy) / d
            if cosAngle > 0.35 { hit(enemy, damage: damage, knock: dir * 120, color: color) }
        }
    }

    private func strike(at point: CGPoint, radius: CGFloat, damage: CGFloat, type: PlayHardType, delay: Double,
                        chain: Int = 0) {
        let color = type.color
        run(.sequence([.wait(forDuration: delay), .run { [weak self] in
            guard let self, self.phase == .running || self.phase == .choosing else { return }
            if [.electric, .psychic, .fairy, .flying].contains(type) {
                let texture = self.fx("lightning\(Int.random(in: 0...3))", color: color)
                for (width, alpha) in [(CGFloat(23), CGFloat(0.48))] {
                    let bolt = SKSpriteNode(texture: texture, size: CGSize(width: width, height: 92))
                    bolt.anchorPoint = CGPoint(x: 0.5, y: 0)
                    bolt.position = point
                    bolt.zPosition = 220
                    bolt.alpha = 0
                    self.addChild(bolt)
                    bolt.run(.sequence([.fadeAlpha(to: alpha, duration: 0.1), .fadeOut(withDuration: 0.24), .removeFromParent()]))
                }
            } else {
                // A column of energy slamming down.
                let pillar = SKSpriteNode(texture: self.fx("pillar", color: color),
                                          size: CGSize(width: max(18, radius * 0.9), height: 92))
                pillar.anchorPoint = CGPoint(x: 0.5, y: 0)
                pillar.position = point
                pillar.zPosition = 220
                pillar.alpha = 0.44
                pillar.yScale = 0.1
                self.addChild(pillar)
                pillar.run(.sequence([.scaleY(to: 1, duration: 0.06), .wait(forDuration: 0.06),
                                      .group([.fadeOut(withDuration: 0.25), .scaleX(to: 0.3, duration: 0.25)]),
                                      .removeFromParent()]))
            }
            self.groundWave(at: point, radius: radius, color: color)
            self.scorch(at: point, radius: radius, color: color)
            let earthy = type == .rock || type == .ground || type == .steel
            for _ in 0..<6 {
                let a = CGFloat.random(in: 0.3...(.pi - 0.3))
                let v = CGVector(dx: cos(a), dy: sin(a)) * CGFloat.random(in: 60...130)
                if earthy {
                    let p = self.emit("rock", at: point, color: color, velocity: v, life: 0.5, size: 6, shrink: false)
                    p?.gravity = -420
                    p?.drag = 1
                } else {
                    self.emit("glow", at: point, color: color, velocity: v, life: 0.35, size: 6)
                }
            }
            var struck = Set<ObjectIdentifier>()
            self.nearby(point, radius: radius + 30) { enemy in
                if enemy.node.position.distance(to: point) < radius + enemy.radius {
                    struck.insert(ObjectIdentifier(enemy))
                    self.hit(enemy, damage: damage, color: color)
                }
            }
            // Chain: arcs on to the closest foes the blast missed.
            guard chain > 0 else { return }
            var from = point
            for _ in 0..<chain {
                var best: Enemy?
                var bestDistance: CGFloat = 170
                for enemy in self.enemies where enemy.alive && !struck.contains(ObjectIdentifier(enemy)) {
                    let d = enemy.node.position.distance(to: from)
                    if d < bestDistance { bestDistance = d; best = enemy }
                }
                guard let next = best else { break }
                struck.insert(ObjectIdentifier(next))
                let to = next.center
                self.arc(from: from, to: to, color: color)
                self.hit(next, damage: damage * 0.6, color: color)
                from = to
            }
        }]))
    }

    /// A quick bright line between two points (chained strikes).
    private func arc(from: CGPoint, to: CGPoint, color: UIColor) {
        let offset = to - from
        for (width, alpha) in [(CGFloat(7), CGFloat(0.4)), (3, 1)] {
            let line = SKSpriteNode(color: color, size: CGSize(width: offset.length, height: width))
            line.colorBlendFactor = 1
            line.alpha = alpha
            line.position = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            line.zRotation = atan2(offset.dy, offset.dx)
            line.zPosition = 221
            addChild(line)
            line.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()]))
        }
        emit("glow", at: to, color: color, velocity: .zero, life: 0.25, size: 10)
    }

    private func updateOrbit(_ runtime: MoveRuntime, dt: Double) {
        let level = runtime.level
        let count = 2 + (level >= 2 ? 1 : 0) + (level >= 4 ? 1 : 0) + (level >= 6 ? 1 : 0) + extraShots
        let radius = 64 * areaMult * (level >= 4 ? 1.18 : 1) * (runtime.path == 1 ? 1.4 : 1)
        let speed: CGFloat = (level >= 5 ? 4.4 : 3.2) * (runtime.path == 1 ? 1.3 : 1)
        let damage = 7 * damageMult * (level >= 3 ? 1.3 : 1) * (level >= 6 ? 1.4 : 1) * (runtime.path == 2 ? 1.2 : 1)
        let shields = runtime.path == 2
        let color = runtime.move.type.color
        let isFire = runtime.move.type == .fire
        let style = PlayHardShotStyle(runtime.move.type)
        while runtime.orbs.count < count {
            let orb: SKSpriteNode
            if isFire {
                // Spinning flames, like a fire wheel.
                let frames = ["flame0", "flame1", "flame2"].map { fx($0, color: color) }
                orb = SKSpriteNode(texture: frames[0])
                orb.size = CGSize(width: 15, height: 22)
                orb.anchorPoint = CGPoint(x: 0.5, y: 0.25)
                orb.addChild(halo(for: orb, color: color, strength: 0.7))
                orb.run(.repeatForever(.animate(with: frames.shuffled(), timePerFrame: 0.07)))
            } else {
                orb = shotNode(style.rawValue, color: color)
            }
            orb.zPosition = 205
            addChild(orb)
            runtime.orbs.append(orb)
        }
        runtime.orbAngle += speed * CGFloat(dt)
        for key in runtime.orbHits.keys { runtime.orbHits[key]! -= dt }
        let center = CGPoint(x: player.position.x, y: player.position.y + playerLift)
        for (index, orb) in runtime.orbs.enumerated() {
            let angle = runtime.orbAngle + CGFloat(index) / CGFloat(runtime.orbs.count) * 2 * .pi
            let reach: CGFloat
            switch runtime.move.type {
            case .ghost, .dark: reach = radius * (1 + 0.32 * sin(CGFloat(clock) * 2.4))
            case .electric: reach = radius * (0.8 + 0.45 * input.length)
            default: reach = radius
            }
            orb.position = CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach * 0.85)
            orb.setScale(areaMult)
            if !isFire {
                // Face along the orbit, or tumble.
                orb.zRotation = style.aligned ? angle + .pi / 2 : orb.zRotation + CGFloat(dt) * 8
            }
            if shields {
                // Shield: orbs eat enemy shots.
                let reach = 14 * areaMult
                for shot in enemyShots where shot.life > 0 && shot.node.position.distance(to: orb.position) < reach {
                    shot.life = 0
                    emit("glow", at: shot.node.position, color: color, velocity: .zero, life: 0.2, size: 9)
                }
            }
            nearby(orb.position, radius: 40) { enemy in
                let id = ObjectIdentifier(enemy)
                if (runtime.orbHits[id] ?? 0) > 0 { return }
                let target = enemy.center
                if target.distance(to: orb.position) < enemy.radius + 10 * areaMult {
                    runtime.orbHits[id] = 0.5
                    hit(enemy, damage: damage, knock: (target - center).normalized * 60, color: color)
                }
            }
        }
        runtime.trailTimer -= dt
        if runtime.trailTimer <= 0 {
            runtime.trailTimer = 0.045
            for orb in runtime.orbs {
                emit("glow", at: orb.position, color: color, velocity: .zero, life: 0.22, size: 7 * areaMult)
            }
        }
        if runtime.orbHits.count > 400 { runtime.orbHits = runtime.orbHits.filter { $0.value > 0 } }
    }

    private func updateAura(_ runtime: MoveRuntime, dt: Double) {
        let level = runtime.level
        let radius = 72 * areaMult * (level >= 2 ? 1.15 : 1) * (level >= 5 ? 1.15 : 1) * (runtime.path == 2 ? 0.8 : 1)
        let color = runtime.move.type.color
        if runtime.aura == nil {
            let aura = SKSpriteNode(texture: fx("aura", color: color))
            aura.zPosition = -50
            aura.alpha = 0.45
            addChild(aura)
            runtime.aura = aura
        }
        guard let aura = runtime.aura else { return }
        aura.position = CGPoint(x: player.position.x, y: player.position.y + 10)
        let pulse = 1 + sin(CGFloat(clock) * 5) * 0.04
        aura.size = CGSize(width: radius * 2 * pulse, height: radius * 2 * pulse)
        aura.zRotation += CGFloat(dt) * 0.8
        runtime.trailTimer -= dt
        if runtime.trailTimer <= 0 {
            // Motes drifting up inside the field.
            runtime.trailTimer = 0.07
            let a = CGFloat.random(in: 0..<(2 * .pi)), r = radius * CGFloat.random(in: 0.2...0.95)
            emit("glow", at: CGPoint(x: aura.position.x + cos(a) * r, y: aura.position.y + sin(a) * r),
                 color: color, velocity: CGVector(dx: 0, dy: 22), life: 0.7, size: 5)
        }
        runtime.auraTick -= dt
        guard runtime.auraTick <= 0 else { return }
        runtime.auraTick = runtime.path == 2 ? 0.25 : 0.5
        let damage = 5 * damageMult * (level >= 3 ? 1.3 : 1) * (level >= 6 ? 1.5 : 1)
        var touched = 0
        nearby(aura.position, radius: radius + 30) { enemy in
            if enemy.node.position.distance(to: aura.position) < radius + enemy.radius {
                hit(enemy, damage: damage, color: color)
                if level >= 4 { enemy.slow = 0.6 }
                touched += 1
            }
        }
        if runtime.path == 1, touched > 0, hp > 0, hp < maxHP {
            // Siphon: 0.5 HP a foe, at most 2 a tick (4 a second).
            hp = min(maxHP, hp + min(CGFloat(touched) * 0.5, 2))
        }
    }

    private func updateTrail(_ runtime: MoveRuntime, dt: Double) {
        let level = runtime.level
        runtime.cooldown -= dt
        let moved = player.position.distance(to: runtime.lastDrop)
        guard runtime.cooldown <= 0, moved > 10 || runtime.cooldown < -0.6 else { return }
        runtime.cooldown = (level >= 5 ? 0.24 : 0.34) * Double(cooldownMult) * (runtime.path == 2 ? 0.7 : 1)
        runtime.lastDrop = player.position
        let radius = 24 * areaMult * (level >= 4 ? 1.3 : 1) * (runtime.path == 1 ? 1.4 : 1)
        let damage = 6 * damageMult * (level >= 3 ? 1.3 : 1) * (level >= 6 ? 1.5 : 1)
        let isFire = runtime.move.type == .fire
        let color = runtime.move.type.color
        let node: SKSpriteNode
        if runtime.move.id == "slimerick-crest" {
            node = SKSpriteNode(texture: fx("wispWake", color: color),
                                size: CGSize(width: radius * 2, height: radius))
            let spirit = SKSpriteNode(texture: fx("wisp", color: color))
            spirit.setScale(min(1.4, radius / 24))
            spirit.position.y = 9
            spirit.zPosition = 1
            node.addChild(spirit)
            if !gentleEffects {
                let rise = SKAction.moveBy(x: 1, y: 4, duration: 0.56)
                rise.timingMode = .easeInEaseOut
                spirit.run(.repeatForever(.sequence([rise, rise.reversed()])))
            }
        } else if isFire {
            // Scorched ground with flames licking up from it.
            node = SKSpriteNode(texture: fx("scorch", color: color), size: CGSize(width: radius * 2.2, height: radius * 1.1))
            let frames = ["flame0", "flame1", "flame2"].map { fx($0, color: color) }
            for (index, offset) in [CGPoint(x: -radius * 0.45, y: 0), CGPoint(x: radius * 0.4, y: 2), CGPoint(x: 0, y: -3)].enumerated() {
                let flame = SKSpriteNode(texture: frames[index])
                flame.size = CGSize(width: 12, height: 18) * (index == 2 ? 1.2 : 0.95)
                flame.anchorPoint = CGPoint(x: 0.5, y: 0.1)
                flame.position = offset
                flame.zPosition = 1
                if !gentleEffects {
                    flame.run(.repeatForever(.animate(with: Array(frames[index...] + frames[..<index]), timePerFrame: 0.1)))
                }
                node.addChild(flame)
            }
            node.addChild(halo(for: node, color: color, strength: 0.45))
        } else {
            node = SKSpriteNode(texture: fx("puddle", color: color), size: CGSize(width: radius * 2.2, height: radius * 1.4))
            node.yScale = 0.72
        }
        node.position = CGPoint(x: (player.position.x + CGFloat.random(in: -4...4)).rounded(), y: (player.position.y + 2).rounded())
        node.zPosition = -40
        addChild(node)
        let life = (level >= 2 ? 3.2 : 2.2) * (runtime.path == 1 ? 1.5 : 1)
        // Age from the leading end to the tail, leaving the character's feet in focus.
        node.alpha = isFire ? 0.82 : 0.64
        let duration = life / Tune.gameSpeed
        node.run(.sequence([.fadeAlpha(to: 0.35, duration: duration - 0.32), .fadeOut(withDuration: 0.32)]))
        let zone = Zone(node: node, radius: radius, damage: damage, life: life)
        zone.color = color
        zone.slows = runtime.path == 2 || runtime.move.type == .grass || runtime.move.type == .water
        zones.append(zone)
    }

    private func updateZones(_ dt: Double) {
        for zone in zones {
            zone.life -= dt
            zone.tick -= dt
            if zone.tick <= 0 {
                zone.tick = 0.4
                let center = zone.node.position
                let color = zone.color
                nearby(center, radius: zone.radius + 30) { enemy in
                    if enemy.node.position.distance(to: center) < zone.radius + enemy.radius {
                        hit(enemy, damage: zone.damage, color: color)
                        if zone.slows { enemy.slow = max(enemy.slow, 0.6) }
                    }
                }
            }
            if zone.life <= 0 { zone.node.removeFromParent() }
        }
        zones.removeAll { $0.life <= 0 }
    }

    private func updateProjectiles(_ dt: Double) {
        let fdt = CGFloat(dt)
        for projectile in projectiles {
            projectile.life -= dt
            if projectile.isBoomerang {
                if !projectile.returning, projectile.node.position.distance(to: projectile.origin) > projectile.range {
                    projectile.returning = true
                    projectile.hit.removeAll()
                }
                if projectile.returning {
                    let back = (shotOrigin - projectile.node.position)
                    projectile.velocity = back.normalized * 380
                    if back.length < 20 { projectile.life = 0 }
                }
                projectile.node.zRotation += projectile.spin * fdt
            }
            if projectile.homing, !projectile.returning {
                if let current = projectile.target, current.alive, !projectile.hit.contains(ObjectIdentifier(current)) {
                } else {
                    projectile.target = nearestFoe(to: projectile.node.position, within: 260, skipping: projectile.hit)
                }
                if let target = projectile.target {
                    // Turn toward the foe at a fixed rate, keeping speed.
                    let speed = projectile.velocity.length
                    let want = (target.center - projectile.node.position).normalized * speed
                    let k = min(1, CGFloat(dt) * 7)
                    projectile.velocity = (projectile.velocity + (want - projectile.velocity) * k).normalized * speed
                    if projectile.style.aligned, !projectile.isBoomerang {
                        projectile.node.zRotation = atan2(projectile.velocity.dy, projectile.velocity.dx)
                    }
                }
            }
            if !projectile.isBoomerang, !projectile.style.aligned {
                projectile.node.zRotation += 10 * fdt
            }
            projectile.trailTimer -= dt
            if projectile.trailTimer <= 0 {
                projectile.trailTimer = projectile.style.trailEvery
                trail(for: projectile)
            }
            projectile.node.position.x += projectile.velocity.dx * fdt
            projectile.node.position.y += projectile.velocity.dy * fdt
            let position = projectile.node.position
            nearby(position, radius: 40) { enemy in
                guard projectile.life > 0, !projectile.hit.contains(ObjectIdentifier(enemy)) else { return }
                let target = enemy.center
                guard target.distance(to: position) < enemy.radius + projectile.radius else { return }
                projectile.hit.insert(ObjectIdentifier(enemy))
                let force: CGFloat = projectile.affinity == .water || projectile.affinity == .rock ? 145 : 70
                if projectile.affinity == .ice || projectile.affinity == .bug {
                    enemy.slow = max(enemy.slow, 0.8)
                }
                let finisher = projectile.affinity == .dark && enemy.hp < enemy.maxHP * 0.35
                hit(enemy, damage: projectile.damage * (finisher ? 1.4 : 1),
                    knock: projectile.velocity.normalized * force, color: projectile.color)
                if !projectile.isBoomerang {
                    projectile.pierce -= 1
                    if projectile.pierce < 0 { projectile.life = 0 }
                }
            }
            if projectile.life <= 0 {
                projectile.node.run(.sequence([.fadeOut(withDuration: 0.08), .removeFromParent()]))
            }
        }
        projectiles.removeAll { $0.life <= 0 }
    }

    private func nearestFoe(to point: CGPoint, within range: CGFloat, skipping: Set<ObjectIdentifier>) -> Enemy? {
        var best: Enemy?
        var bestDistance = range
        for enemy in enemies where enemy.alive && !skipping.contains(ObjectIdentifier(enemy)) {
            let d = enemy.node.position.distance(to: point)
            if d < bestDistance { bestDistance = d; best = enemy }
        }
        return best
    }

    private func nearestEnemies(_ count: Int, within range: CGFloat) -> [Enemy] {
        var best: [(CGFloat, Enemy)] = []
        for enemy in enemies where enemy.alive {
            let d = enemy.node.position.distance(to: player.position)
            guard d < range else { continue }
            best.append((d, enemy))
        }
        best.sort { $0.0 < $1.0 }
        return best.prefix(count).map(\.1)
    }

    private func isOnScreen(_ point: CGPoint) -> Bool {
        abs(point.x - cam.position.x) < size.width * Tune.cameraScale / 2 - 10
            && abs(point.y - cam.position.y) < size.height * Tune.cameraScale / 2 - 60
    }

    // MARK: Pickups

    private func dropGem(value: Int, at point: CGPoint) {
        koCredit += Double(value) * (1 - shardShare)
        // Reuse remote shards at the new KO, keeping their value. Never feed
        // a magnet that's already in flight or bank XP on a deserted screen.
        if gems.count >= Tune.gemCap {
            var lightest: Gem?
            for gem in gems where !gem.pulled {
                if gem.value < 32 && !isOnScreen(gem.node.position) {
                    lightest = gem
                    break
                }
                if gem.value < (lightest?.value ?? Int.max) { lightest = gem }
            }
            if let sink = lightest {
                sink.value += value
                if !isOnScreen(sink.node.position) { sink.node.position = point }
                sink.node.texture = gemTextures[sink.value >= 8 ? 2 : (sink.value >= 3 ? 1 : 0)]
                return
            }
        }
        let index = value >= 8 ? 2 : (value >= 3 ? 1 : 0)
        let node = SKSpriteNode(texture: gemTextures[index])
        node.position = CGPoint(x: point.x + CGFloat.random(in: -6...6), y: point.y + CGFloat.random(in: -4...8))
        node.zPosition = -30 + CGFloat(gems.count % 997) * 0.0001
        addChild(node)
        gems.append(Gem(node: node, value: value))
    }

    private func dropPickup(_ kind: PickupKind, at point: CGPoint) {
        let name: String
        switch kind {
        case .berry: name = "ph-berry"
        case .magnet: name = "ph-magnet"
        case .chest: name = "ph-chest"
        case .candy: name = "ph-candy"
        }
        let node = SKSpriteNode(texture: Self.assetTexture(name))
        node.position = point
        node.zPosition = -20
        addChild(node)
        node.run(.repeatForever(.sequence([.moveBy(x: 0, y: 3, duration: 0.5), .moveBy(x: 0, y: -3, duration: 0.5)])))
        pickups.append(Pickup(node: node, kind: kind))
    }

    private func updatePickups(_ dt: Double) {
        guard phase == .running else { return }
        if koCredit > 0 {
            gainXP(koCredit)
            koCredit = 0
        }
        let fdt = CGFloat(dt)
        let center = CGPoint(x: player.position.x, y: player.position.y + 12)
        var collectedXP = 0
        for gem in gems {
            let offset = center - gem.node.position
            let d = offset.length
            if !gem.pulled, d < (level == 1 ? 92 : pickupRadius) { gem.pulled = true }
            if gem.pulled {
                gem.speed = min(gem.speed + 900 * fdt, 620)
                let step = offset.normalized * min(d, gem.speed * fdt)
                gem.node.position = gem.node.position + step
                if d < 14 {
                    collectedXP += gem.value
                    gem.value = -gem.value - 1
                    gem.node.removeFromParent()
                    gainXP(Double(-gem.value - 1) * shardShare)
                }
            }
        }
        if collectedXP > 0 { sounds.play(collectedXP >= 3 ? .cluster : .shard, spacing: 0.078) }
        gems.removeAll { $0.value < 0 }
        for pickup in pickups {
            let offset = center - pickup.node.position
            let d = offset.length
            if !pickup.pulled, d < pickupRadius * 0.8 { pickup.pulled = true }
            if pickup.pulled {
                pickup.node.position = pickup.node.position + offset.normalized * min(d, 420 * fdt)
                if d < 16 {
                    pickup.node.removeFromParent()
                    collect(pickup.kind)
                    pickup.pulled = false
                    pickup.node.name = "gone"
                }
            }
        }
        pickups.removeAll { $0.node.name == "gone" }
    }

    private func collect(_ kind: PickupKind) {
        switch kind {
        case .berry:
            sounds.play(.heal)
            hp = min(maxHP, hp + 30)
            session.toast("Berry: +30 HP", color: Color(red: 1, green: 0.45, blue: 0.45))
        case .magnet:
            sounds.play(.magnet)
            let radius: CGFloat = 280
            var budget = Int(min(300, 0.52 * Tune.xpNeeded(level: level)) / (xpMult * shardShare))
            let nearby = gems.filter { !$0.pulled && $0.node.position.distance(to: player.position) <= radius }
                .sorted { $0.node.position.distance(to: player.position) < $1.node.position.distance(to: player.position) }
            for gem in nearby where budget > 0 {
                guard gem.value <= budget else { continue }
                budget -= gem.value
                gem.pulled = true
            }
            burst(at: player.position, radius: radius, color: .systemPurple, duration: 0.45, thickness: 3)
            session.toast("Magnet • Nearby shards", color: Color(red: 0.8, green: 0.5, blue: 1))
        case .candy:
            sounds.play(.prize)
            session.toast("Rare Candy: level up!", color: .pink)
            gainXP(max(0, Tune.xpNeeded(level: level) - xp) / xpMult + 0.01)
        case .chest:
            sounds.play(.prize)
            openChest()
        }
    }

    private func openChest() {
        if let runtime = evolvable.first {
            evolveMove(runtime)
            publish(force: true)
            return
        }
        var granted: [String] = []
        for _ in 0..<(Bool.random() ? 2 : 1) {
            let options = makeChoices(count: 1, allowNew: false)
            guard let pick = options.first, case .move = pick.kind else {
                if let pick = options.first, case .item(let kind) = pick.kind {
                    items[kind] = min((items[kind] ?? 0) + 1, kind.maxLevel)
                    applyStats()
                    granted.append("\(kind.name) Lv \(items[kind]!)")
                }
                continue
            }
            if case .move(let id) = pick.kind, let runtime = moves.first(where: { $0.move.id == id }) {
                runtime.level = min(runtime.level + 1, PlayHardMove.maxLevel)
                granted.append("\(runtime.move.name) Lv \(runtime.level)")
                if runtime.level >= PlayHardMove.pathLevel, runtime.path == 0 {
                    setPath(runtime, Int.random(in: 1...2), announce: false)
                    granted[granted.count - 1] += " (\(runtime.move.paths[runtime.path - 1].name))"
                }
            }
        }
        if granted.isEmpty { hp = min(maxHP, hp + 40) }
        session.toast(granted.isEmpty ? "Chest: +40 HP" : "Chest: " + granted.joined(separator: ", ") + "!",
                      color: .yellow)
        PlayHardHaptics.tap(.medium)
        publish(force: true)
    }

    // MARK: XP and evolution

    private func gainXP(_ amount: Double) {
        xp += amount * xpMult
        while xp >= Tune.xpNeeded(level: level) {
            xp -= Tune.xpNeeded(level: level)
            level += 1
            pendingLevels += 1
            checkEvolution()
        }
    }

    private func checkEvolution() {
        let next = formIndex + 1
        guard next < fighter.forms.count, level == fighter.evolutionLevel(forFormIndex: next) else { return }
        #if DEBUG
        if PerfProbe.updateReel { PerfProbe.mark("reel.evolve.\(fighter.forms[next].name)") }
        #endif
        var unlocked = next < fighter.unlockedCount
#if DEBUG
        unlocked = unlocked || Self.chaos
#endif
        if unlocked {
            evolve(to: next)
        } else {
            let locked = fighter.forms[next]
            trainingBonus += 0.07
            applyStats()
            if let steps = fighter.stepsToUnlock[locked.id] {
                session.toast("Walk \(steps.formatted()) more steps to unlock \(locked.name)! Power up: +7% damage.",
                              color: Color(red: 0.5, green: 0.9, blue: 1))
            } else {
                session.toast("Keep walking to unlock \(locked.name)! Power up: +7% damage.",
                              color: Color(red: 0.5, green: 0.9, blue: 1))
            }
        }
    }

    /// The reveal and radial impact share the same timing for every family.
    private func evolve(to index: Int) {
        let old = playerFrames.idle[0]
        let newFrames = walkFrames(fighter.forms[index])
        let new = newFrames.idle[0]
        phase = .evolving
        callout?.removeFromParent()
        player.childNode(withName: "locator")?.isHidden = true
        playerSprite.removeAction(forKey: "flinch")
        playerSprite.removeAction(forKey: "hurt")
        playerSprite.zRotation = 0
        playerSprite.setScale(1)
        PlayHardSpriteShader.setTint(playerSprite, .white, 0)
        let veil = SKSpriteNode(color: UIColor(red: 0.03, green: 0.07, blue: 0.14, alpha: 1), size: size * 2)
        veil.zPosition = 690
        veil.alpha = 0
        cam.addChild(veil)
        veil.run(.fadeAlpha(to: 0.64, duration: 0.24))
        sounds.play(.evolve)
        playerDirection = 0
        playerSprite.texture = old
        playerSprite.position.y = 0
        PlayHardHaptics.tap(.heavy)
        player.zPosition = 720
        playerSprite.alpha = 1
        let reveal = SKAction.run { [weak self] in
            guard let self else { return }
            self.session.formIndex = index
            self.session.level = self.level
            self.session.evolutionName = self.fighter.forms[index].name
            self.sounds.cry(name: self.fighter.forms[index].name)
        }
        let steps: [SKAction]
        if gentleEffects {
            steps = [.fadeAlpha(to: 0.28, duration: 0.32), .setTexture(new), reveal, .fadeIn(withDuration: 0.40), .wait(forDuration: 0.5)]
        } else {
            let grow = SKAction.scale(to: 1.65, duration: 0.42)
            grow.timingMode = .easeOut
            let settle = SKAction.scale(to: 1, duration: 0.25)
            settle.timingMode = .easeInEaseOut
            let lift = SKAction.moveTo(y: 17, duration: 0.42)
            lift.timingMode = .easeOut
            let land = SKAction.moveTo(y: 0, duration: 0.25)
            land.timingMode = .easeIn
            player.childNode(withName: "footShadow")?.run(.sequence([
                .scale(to: 0.55, duration: 0.42), .wait(forDuration: 0.79), .scale(to: 1, duration: 0.25)
            ]))
            steps = [.group([grow, lift, PlayHardSpriteShader.fadeWhite(from: 0, to: 1, duration: 0.42)]),
                     .wait(forDuration: 0.12), .setTexture(new), reveal,
                     PlayHardSpriteShader.fadeWhite(from: 1, to: 0, duration: 0.25),
                     .wait(forDuration: 0.42), .group([settle, land])]
        }
        playerSprite.run(.sequence(steps)) { [weak self] in
            guard let self else { return }
            veil.run(.sequence([.fadeOut(withDuration: 0.24), .removeFromParent()]))
            self.player.zPosition = 230
            let locator = self.player.childNode(withName: "locator")
            locator?.position.y = PlayHardArt.bodySize(for: self.fighter.forms[index]) + 13
            locator?.isHidden = false
            self.formIndex = index
            self.playerFrames = newFrames
            let oldMax = self.maxHP
            self.applyStats()
            self.hp = min(self.maxHP, self.hp + (self.maxHP - oldMax) + self.maxHP * 0.12)
            let origin = self.player.position
            let radius: CGFloat = 185
            let color = self.fighter.primaryType.color
            self.nextOfferTime = self.clock + 1.6
            self.specialCooldown = 0
            self.sounds.play(.blast)
            PlayHardHaptics.tap(.heavy)
            self.burst(at: origin, radius: radius, color: color, duration: 0.65, thickness: 1)
            for enemy in self.enemies where enemy.alive {
                let offset = enemy.node.position - origin
                guard offset.length <= radius + enemy.radius else { continue }
                let away = offset.length > 0 ? offset.normalized : CGVector(dx: 0, dy: 1)
                self.hit(enemy, damage: CGFloat(36 + index * 18) * self.damageMult, color: color)
                enemy.knock = away * (enemy.isBoss ? 190 : 740)
            }
            self.invulnerable = max(self.invulnerable, 1.75)
            self.run(.sequence([.wait(forDuration: 0.85), .run { [weak self] in
                self?.session.evolutionName = nil
            }]))
            self.phase = .running
            self.lastUpdate = 0
            self.publish(force: true)
        }
    }

    // MARK: Level-up choices

    private func presentDraft() {
        phase = .choosing
        var choices = fighter.openingMoves()
            .map { move in
                PlayHardSession.Choice(kind: .move(move.id), title: move.name, detail: move.blurb, symbol: move.symbol,
                                       color: move.type.swiftUIColor, level: 1, isNew: true, isRare: false,
                                       tag: move.type.rawValue)
            }
        if choices.isEmpty { choices = makeChoices() }
        session.offer = .init(title: "Pick a second move", choices: Array(choices), allowsReroll: false)
    }

    private func presentLevelUp() {
        sounds.play(.level)
        phase = .choosing
        PlayHardHaptics.tap(.light)
        let shiny = Int.random(in: 0..<100) < 9
        session.offer = .init(title: shiny ? "Shiny! Lv \(level - pendingLevels + 1): pick two"
                                : "\(fighter.forms[formIndex].name) grew to Lv \(level - pendingLevels + 1)!",
                              choices: makeChoices(focusBuild: level == 2), allowsReroll: true, isShiny: shiny,
                              awardedLevel: level - pendingLevels + 1)
        publish(force: true)
    }

    /// Moves whose recipe is complete: maxed, not yet evolved, and the item is held.
    private var evolvable: [MoveRuntime] {
        moves.filter { !$0.evolved && $0.level >= PlayHardMove.maxLevel && items[$0.move.evolveItem] != nil }
    }

    private func evolveChoice(_ runtime: MoveRuntime) -> PlayHardSession.Choice {
        let move = runtime.move
        return .init(kind: .evolve(move.id), title: move.evolvedName,
                     detail: "\(move.name) evolves! \(move.evolvedBlurb)", symbol: move.symbol,
                     color: move.type.swiftUIColor, level: PlayHardMove.maxLevel, isNew: false, isRare: false,
                     tag: "Evolve")
    }

    private func makeChoices(count: Int = 3, allowNew: Bool = true, focusBuild: Bool = false) -> [PlayHardSession.Choice] {
        var pool: [(PlayHardSession.Choice, Double)] = []
        let rare = { Int.random(in: 0..<10) == 0 }
        // A finished recipe always shows up.
        for runtime in evolvable { pool.append((evolveChoice(runtime), 50)) }
        // Items that would complete a recipe for a maxed (or nearly maxed) move.
        let wanted = Set(moves.filter { !$0.evolved && $0.level >= PlayHardMove.maxLevel - 1 }.map(\.move.evolveItem))
        for runtime in moves where runtime.level < PlayHardMove.maxLevel {
            let isRare = runtime.level + 2 <= PlayHardMove.maxLevel && rare()
            let target = runtime.level + (isRare ? 2 : 1)
            var text = isRare ? "\(runtime.move.upgradeText(toLevel: runtime.level + 1)), \(runtime.move.upgradeText(toLevel: target))"
                : runtime.move.upgradeText(toLevel: target)
            let branches = runtime.path == 0 && target >= PlayHardMove.pathLevel
            if branches {
                let names = runtime.move.paths.map(\.name)
                text = "Choose a path: \(names[0]) or \(names[1])"
            } else if target == PlayHardMove.maxLevel {
                text += ". Max level: evolves with \(runtime.move.evolveItem.name)"
            }
            pool.append((.init(kind: .move(runtime.move.id), title: runtime.move.name, detail: text,
                               symbol: runtime.move.symbol, color: runtime.move.type.swiftUIColor,
                               level: target, isNew: false, isRare: isRare, tag: branches ? "2 Paths" : nil),
                         branches ? 1.3 : 1.0))
        }
        if allowNew, moves.count < Tune.moveSlots - (level < fighter.signatureLevel ? 1 : 0) {
            let owned = Set(moves.map(\.move.id))
            for id in fighter.learnset(at: level) where !owned.contains(id) {
                if moves.count == Tune.moveSlots - 1, !owned.contains(fighter.signature), id != fighter.signature { continue }
                guard let move = PlayHardMove.byID[id] else { continue }
                let ownType = fighter.types.contains(move.type)
                pool.append((.init(kind: .move(id), title: move.name, detail: move.blurb, symbol: move.symbol,
                                   color: move.type.swiftUIColor, level: 1, isNew: true, isRare: false,
                                   tag: id == fighter.signature ? "Signature" : move.type.rawValue), ownType ? 1.0 : 0.6))
            }
        }
        for kind in itemOrder where (items[kind] ?? 0) < kind.maxLevel {
            let current = items[kind] ?? 0
            let isRare = current + 2 <= kind.maxLevel && rare()
            pool.append((.init(kind: .item(kind), title: kind.name, detail: kind.perLevel + (isRare ? " ×2" : ""),
                               symbol: kind.symbol, color: kind.color, level: current + (isRare ? 2 : 1),
                               isNew: false, isRare: isRare, tag: nil), 0.8))
        }
        if allowNew, itemOrder.count < Tune.itemSlots {
            for kind in PlayHardItemKind.allCases where items[kind] == nil {
                let recipe = moves.first { !$0.evolved && $0.move.evolveItem == kind }
                var detail = kind.perLevel
                if let recipe { detail += " · \(recipe.move.name) Lv \(PlayHardMove.maxLevel) → \(recipe.move.evolvedName)" }
                pool.append((.init(kind: .item(kind), title: kind.name, detail: detail, symbol: kind.symbol,
                                   color: kind.color, level: 1, isNew: true, isRare: false,
                                   tag: recipe == nil ? "Item" : "Recipe"),
                             wanted.contains(kind) ? 1.6 : (recipe == nil ? 0.5 : 0.75)))
            }
        }
        var picks: [PlayHardSession.Choice] = []
        var remaining = pool
        // The first upgrade offers a visible trade between the starting attack and new coverage.
        if allowNew, count >= 3, level == 2 {
            if let i = remaining.firstIndex(where: { $0.0.kind == .move(fighter.startingMoveID) }) {
                picks.append(remaining.remove(at: i).0)
            }
            let newMoves = remaining.indices.filter { i in
                if case .move = remaining[i].0.kind { return remaining[i].0.isNew }
                return false
            }
            if let i = newMoves.randomElement() { picks.append(remaining.remove(at: i).0) }
            // Teach the recipe once. A reroll can still offer a different build.
            if focusBuild, let starter = moves.first,
               let i = remaining.firstIndex(where: { $0.0.kind == .item(starter.move.evolveItem) }) {
                picks.append(remaining.remove(at: i).0)
            }
        }
        if allowNew, level == fighter.signatureLevel,
           let index = remaining.firstIndex(where: { $0.0.kind == .move(fighter.signature) }) {
            picks.append(remaining.remove(at: index).0)
        }
        while picks.count < count, !remaining.isEmpty {
            let total = remaining.reduce(0) { $0 + $1.1 }
            var roll = Double.random(in: 0..<total)
            var index = 0
            for (i, entry) in remaining.enumerated() {
                roll -= entry.1
                if roll <= 0 { index = i; break }
            }
            let picked = remaining.remove(at: index).0
            // One card per move or item.
            remaining.removeAll { $0.0.kind == picked.kind }
            picks.append(picked)
        }
        // Everything maxed: stacking boosts, never just a berry.
        if allowNew, picks.count < count {
            var boosts = PlayHardBonus.allCases.shuffled()
            if hp < maxHP * 0.5 { boosts.removeAll { $0 == .reach } }
            for bonus in boosts where picks.count < count {
                let stacks = bonuses[bonus] ?? 0
                picks.append(.init(kind: .bonus(bonus), title: bonus.title, detail: bonus.detail, symbol: bonus.symbol,
                                   color: bonus.color, level: stacks + 1, isNew: false, isRare: false, tag: "Boost"))
            }
        }
        if picks.isEmpty {
            picks = [
                .init(kind: .heal, title: "Berry", detail: "Heal 30 HP", symbol: "heart.fill", color: .red,
                      level: 1, isNew: false, isRare: false, tag: nil)
            ]
        }
        return picks
    }

    private func pathChoices(_ runtime: MoveRuntime) -> [PlayHardSession.Choice] {
        runtime.move.paths.enumerated().map { index, path in
            .init(kind: .path(runtime.move.id, index + 1), title: path.name + " " + runtime.move.name,
                  detail: path.detail, symbol: path.symbol, color: runtime.move.type.swiftUIColor,
                  level: runtime.level, isNew: false, isRare: false, tag: "Path \(index + 1)")
        }
    }

    private func setPath(_ runtime: MoveRuntime, _ path: Int, announce: Bool = true) {
        runtime.path = path
        // Orbits and auras rebuild at their new size.
        runtime.orbs.forEach { $0.removeFromParent() }
        runtime.orbs.removeAll()
        runtime.aura?.removeFromParent()
        runtime.aura = nil
        guard announce else { return }
        let color = runtime.move.type.color
        burst(at: CGPoint(x: player.position.x, y: player.position.y + playerLift), radius: 80, color: color,
              duration: 0.4, thickness: 2)
        session.toast("\(runtime.move.name) took the \(runtime.move.paths[path - 1].name) path!",
                      color: runtime.move.type.swiftUIColor)
    }

    private func evolveMove(_ runtime: MoveRuntime) {
        runtime.evolved = true
        sounds.play(.evolve)
        runtime.level = PlayHardMove.maxLevel
        // Orbits and auras rebuild at their new size.
        runtime.orbs.forEach { $0.removeFromParent() }
        runtime.orbs.removeAll()
        runtime.aura?.removeFromParent()
        runtime.aura = nil
        let color = runtime.move.type.color
        let point = CGPoint(x: player.position.x, y: player.position.y + playerLift)
        burst(at: point, radius: 120, color: color, duration: 0.5, thickness: 2)
        shake = 0.25
        session.toast("\(runtime.move.name) evolved into \(runtime.move.evolvedName)!", color: .yellow)
        PlayHardHaptics.tap(.heavy)
    }

    /// A fading copy of the fighter, left behind along a dash.
    private func dropDashGhost() {
        guard let texture = playerSprite.texture else { return }
        let ghost = SKSpriteNode(texture: texture)
        ghost.size = playerSprite.size
        ghost.anchorPoint = playerSprite.anchorPoint
        ghost.position = CGPoint(x: player.position.x + playerSprite.position.x, y: player.position.y + playerSprite.position.y)
        ghost.zPosition = player.zPosition - 0.5
        ghost.alpha = 0.55
        ghost.colorBlendFactor = 1
        ghost.color = fighter.primaryType.color
        addChild(ghost)
        ghost.run(.sequence([.fadeOut(withDuration: 0.22), .removeFromParent()]))
    }

    // MARK: Effects

    /// An expanding shockwave with sparks thrown outward. Thickness 2 is the big one.
    private func burst(at point: CGPoint, radius: CGFloat, color: UIColor, duration: Double, thickness: Int) {
        for index in 0..<thickness {
            let wave = SKSpriteNode(texture: fx("shockwave", color: color))
            wave.position = point
            wave.zPosition = 215
            wave.alpha = 0.36
            wave.size = CGSize(width: radius * 2, height: radius * 2)
            wave.setScale(0.12)
            addChild(wave)
            let time = duration * (index == 0 ? 1 : 1.3)
            let grow = SKAction.scale(to: 1, duration: time * 0.7)
            grow.timingMode = .easeOut
            wave.run(.sequence([.wait(forDuration: Double(index) * 0.08),
                                .group([grow, .sequence([.wait(forDuration: time * 0.35), .fadeOut(withDuration: time * 0.65)])]),
                                .removeFromParent()]))
        }
        let fill = SKSpriteNode(texture: softGlowTexture, size: CGSize(width: radius * 1.6, height: radius * 1.6))
        fill.color = color
        fill.colorBlendFactor = 1
        fill.position = point
        fill.zPosition = 214
        fill.alpha = 0.12
        addChild(fill)
        fill.run(.sequence([.fadeOut(withDuration: duration * 0.6), .removeFromParent()]))
        let sparks = radius < 30 || gentleEffects ? 0 : (thickness > 1 ? 8 : 4)
        for index in 0..<sparks {
            let a = CGFloat(index) / CGFloat(sparks) * 2 * .pi + CGFloat.random(in: -0.1...0.1)
            let dir = CGVector(dx: cos(a), dy: sin(a))
            emit("glow", at: point + dir * (radius * 0.2), color: color,
                 velocity: dir * (radius * CGFloat.random(in: 2.2...3.2)), life: duration * 0.9, size: 7)
        }
    }

    /// A nova's shockwave: a flat ring racing across the ground under the
    /// creatures, with dust kicked up along its edge.
    private func novaWave(at point: CGPoint, radius: CGFloat, color: UIColor) {
        let wave = SKSpriteNode(texture: fx("shockwave", color: color))
        wave.position = point
        wave.zPosition = -35
        wave.size = CGSize(width: radius * 2, height: radius * 1.4)
        wave.alpha = 0.48
        wave.setScale(0.25)
        addChild(wave)
        let grow = SKAction.scale(to: 1, duration: 0.24)
        grow.timingMode = .easeOut
        wave.run(.sequence([.group([grow, .sequence([.wait(forDuration: 0.1), .fadeOut(withDuration: 0.2)])]),
                            .removeFromParent()]))
        for index in 0..<10 {
            let a = CGFloat(index) / 10 * 2 * .pi + CGFloat.random(in: -0.2...0.2)
            let dir = CGVector(dx: cos(a), dy: sin(a) * 0.7)
            emit("smoke", at: point + dir * (radius * 0.85), color: PixelFX.mix(color, .white, 0.5),
                 velocity: dir * 40 + CGVector(dx: 0, dy: 20), life: 0.3, size: 7, alpha: 0.6)
        }
    }

    /// A flat ring across the ground (squashed for the overhead angle).
    private func groundWave(at point: CGPoint, radius: CGFloat, color: UIColor) {
        let wave = SKSpriteNode(texture: fx("shockwave", color: color))
        wave.position = point
        wave.zPosition = -35
        wave.size = CGSize(width: radius * 2.2, height: radius * 1.5)
        wave.alpha = 0.4
        wave.setScale(0.2)
        addChild(wave)
        wave.run(.sequence([.group([.scale(to: 1, duration: 0.16), .sequence([.wait(forDuration: 0.08), .fadeOut(withDuration: 0.18)])]),
                            .removeFromParent()]))
    }

    private func scorch(at point: CGPoint, radius: CGFloat, color: UIColor) {
        let mark = SKSpriteNode(texture: fx("scorch", color: color), size: CGSize(width: radius * 1.7, height: radius * 0.8))
        mark.position = CGPoint(x: point.x.rounded(), y: point.y.rounded())
        mark.zPosition = -45
        mark.alpha = 0.45
        addChild(mark)
        mark.run(.sequence([.wait(forDuration: 0.25), .fadeOut(withDuration: 0.45), .removeFromParent()]))
    }

    /// A soft glow behind a sprite.
    private func halo(for node: SKSpriteNode, color: UIColor, strength: CGFloat) -> SKSpriteNode {
        let side = max(node.size.width, node.size.height) * 1.7
        // Small halos stay pixel art; big ones use the smooth glow so they
        // don't turn into blocky squares.
        let glow = side > 16
            ? SKSpriteNode(texture: softGlowTexture, size: CGSize(width: side, height: side))
            : SKSpriteNode(texture: fx("glow", color: color), size: CGSize(width: side, height: side))
        if side > 16 {
            glow.color = color
            glow.colorBlendFactor = 1
        }
        glow.alpha = strength
        glow.zPosition = -1
        return glow
    }

    /// A projectile sprite at its texture's native size, with a glow behind it.
    private func shotNode(_ kind: String, color: UIColor) -> SKSpriteNode {
        let texture = fx(kind, color: color)
        let node = SKSpriteNode(texture: texture)
        node.size = texture.size()
        node.zPosition = 224
        node.addChild(halo(for: node, color: color, strength: 0.6))
        return node
    }

    private func trail(for projectile: Projectile) {
        let position = projectile.node.position
        let back = projectile.velocity.normalized * -1
        let jitter = CGVector(dx: CGFloat.random(in: -14...14), dy: CGFloat.random(in: -14...14))
        let color = projectile.color
        switch projectile.style {
        case .comet:
            emit("glow", at: position + back * 6, color: color, velocity: back * 50 + jitter,
                 life: Double.random(in: 0.2...0.34), size: CGFloat.random(in: 5...8))
        case .droplet:
            emit("glow", at: position + back * 5, color: PixelFX.mix(color, .white, 0.4), velocity: jitter + CGVector(dx: 0, dy: 10),
                 life: 0.3, size: 4)
        case .shard:
            emit("glow", at: position + back * 6, color: .white, velocity: back * 30, life: 0.18, size: 4)
        case .leaf, .spark:
            emit("glow", at: position, color: color, velocity: jitter * 2, life: 0.2, size: 4)
        case .shade:
            emit("smoke", at: position, color: color, velocity: jitter, life: 0.35, size: 7, alpha: 0.45)
        case .rock:
            emit("smoke", at: position, color: color, velocity: jitter, life: 0.3, size: 6, alpha: 0.4)
        }
    }

    private var hitSparks = 0

    /// A quick star flash where an attack lands.
    private func hitSpark(at point: CGPoint, color: UIColor) {
        guard hitSparks < 8, !gentleEffects else { return }
        hitSparks += 1
        let spark = SKSpriteNode(texture: fx("hit", color: color))
        spark.size = CGSize(width: 21, height: 21)
        spark.position = point
        spark.zPosition = 240
        spark.zRotation = Bool.random() ? 0 : .pi / 4
        spark.alpha = 0.42
        spark.setScale(0.5)
        addChild(spark)
        spark.run(.sequence([.group([.scale(to: 1.1, duration: 0.07), .sequence([.wait(forDuration: 0.04), .fadeOut(withDuration: 0.08)])]),
                             .removeFromParent(), .run { [weak self] in self?.hitSparks -= 1 }]))
    }

    /// The final knockout stops the gameplay clock. SpriteKit actions keep
    /// running during the 1.4-second victory hold, including their cleanup.
    private func celebrateBoss(at point: CGPoint, final: Bool) {
        let gold = UIColor(red: 1, green: 0.8, blue: 0.23, alpha: 1)
        let core = SKSpriteNode(texture: softGlowTexture)
        core.position = point
        core.color = gold
        core.colorBlendFactor = 1
        core.blendMode = .add
        core.zPosition = 216
        core.size = CGSize(width: 156, height: 156)
        addChild(core)
        if gentleEffects {
            core.alpha = 0.38
            core.run(.sequence([.fadeOut(withDuration: 0.5), .removeFromParent()]))
            return
        }
        core.setScale(0.24)
        core.run(.sequence([.scale(to: 1.1, duration: 0.09),
                            .fadeOut(withDuration: 0.24), .removeFromParent()]))
        let wave = SKSpriteNode(texture: fx("shockwave", color: gold))
        wave.zPosition = 217
        wave.position = point
        let width: CGFloat = final ? 310 : 230
        wave.size = CGSize(width: width, height: width)
        wave.setScale(0.12)
        let expand = SKAction.scale(to: 1, duration: 0.38)
        expand.timingMode = .easeOut
        addChild(wave)
        wave.run(.sequence([.group([expand, .fadeOut(withDuration: 0.42)]), .removeFromParent()]))

        // Stagger the lobes of the fireball around the contact point.
        for i in 0..<9 {
            let angle = CGFloat(i) * 2.4
            let puff = SKSpriteNode(texture: fx("smoke", color: i.isMultiple(of: 2) ? .orange : gold))
            puff.zPosition = 218
            puff.position = point
            puff.size = CGSize(width: 38, height: 38)
            puff.setScale(0)
            addChild(puff)
            let radius: CGFloat = i < 5 ? 44 : 24
            let fly = SKAction.moveBy(x: cos(angle) * radius, y: sin(angle) * radius + 10, duration: 0.34)
            fly.timingMode = .easeOut
            let burn = SKAction.sequence([.scale(to: 1.26, duration: 0.11),
                                           .group([.scale(to: 0.32, duration: 0.23), .fadeOut(withDuration: 0.23)])])
            puff.run(.sequence([.wait(forDuration: Double(i) * 0.015), .group([fly, burn]), .removeFromParent()]))
        }

        // Camera-relative showers stay visible even on a ranged knockout.
        let palette: [UIColor] = [gold, .systemTeal, .systemPink, .white, .systemGreen]
        let count = final ? 52 : 30
        for i in 0..<count {
            let side: CGFloat = i.isMultiple(of: 2) ? -1 : 1
            let bit = SKSpriteNode(color: palette[i % palette.count], size: CGSize(width: 4, height: 8))
            bit.position = CGPoint(x: side * size.width * 0.52, y: -size.height * 0.15)
            bit.zPosition = 230
            bit.alpha = 0
            cam.addChild(bit)
            let drift = -side * size.width * CGFloat.random(in: 0.18...0.93)
            let rise = size.height * CGFloat.random(in: 0.55...1.08)
            let path = CGMutablePath()
            path.move(to: .zero)
            path.addQuadCurve(to: CGPoint(x: drift, y: -size.height * 0.24),
                              control: CGPoint(x: drift * 0.6, y: rise))
            let duration = Double.random(in: 0.78...1.02)
            let arc = SKAction.follow(path, asOffset: true, orientToPath: false, duration: duration)
            let tumble = SKAction.rotate(byAngle: side * CGFloat.random(in: 6...18), duration: duration)
            let fade = SKAction.sequence([.wait(forDuration: duration - 0.25), .fadeOut(withDuration: 0.25)])
            bit.run(.sequence([.wait(forDuration: Double.random(in: 0.12...0.31)), .fadeIn(withDuration: 0.02),
                               .group([arc, tumble, fade]), .removeFromParent()]))
        }
    }

    /// The puff of smoke a beaten creature vanishes in.
    private func poof(at point: CGPoint, color: UIColor) {
        let puffs = 4
        for _ in 0..<puffs {
            let spread: CGFloat = 9
            let p = emit("smoke", at: CGPoint(x: point.x + .random(in: -spread...spread), y: point.y + .random(in: -spread...spread)),
                         color: .white, velocity: CGVector(dx: .random(in: -25...25), dy: .random(in: 10...40)),
                         life: Double.random(in: 0.3...0.45), size: 8, shrink: false, alpha: 0.85)
            p?.node.run(.scale(by: 1.5, duration: 0.4))
        }
        let sparks = 7
        for _ in 0..<sparks {
            let a = CGFloat.random(in: 0..<(2 * .pi))
            emit("glow", at: point, color: color, velocity: CGVector(dx: cos(a), dy: sin(a)) * .random(in: 60...160),
                 life: Double.random(in: 0.25...0.4), size: 5)
        }
    }

    @discardableResult
    private func emit(_ kind: String, at point: CGPoint, color: UIColor, velocity: CGVector, life: Double, size: CGFloat,
                      shrink: Bool = true, alpha: CGFloat = 1) -> Particle? {
        guard particles.count < 280 else { return nil }
        let texture = fx(kind, color: color)
        let node = SKSpriteNode(texture: texture)
        let native = texture.size()
        node.size = CGSize(width: size, height: size * native.height / max(native.width, 1))
        node.position = point
        node.zPosition = 226
        node.alpha = alpha
        addChild(node)
        let particle = Particle(node: node, velocity: velocity, life: life)
        particle.shrink = shrink
        particles.append(particle)
        return particle
    }

    private func updateParticles(_ dt: Double) {
        for particle in particles {
            particle.life -= dt
            let fdt = CGFloat(dt)
            particle.node.position.x += particle.velocity.dx * fdt
            particle.node.position.y += particle.velocity.dy * fdt
            particle.velocity.dy += particle.gravity * fdt
            particle.velocity = particle.velocity * pow(particle.drag, fdt * 60)
            let left = CGFloat(max(0, particle.life / particle.total))
            if particle.shrink { particle.node.setScale(particle.startScale * (0.3 + 0.7 * left)) }
            particle.node.alpha = particle.startAlpha * min(1, left * 1.6)
            if particle.life <= 0 { particle.node.removeFromParent() }
        }
        particles.removeAll { $0.life <= 0 }
    }

    // MARK: Map

    /// Props drawn at one pixel per point; sizes are the textures' own.
    private static let props: [(name: String, weight: Int, solid: Bool)] = [
        ("ph-tree-round-a", 4, true), ("ph-tree-round-b", 4, true), ("ph-tree-pine", 3, true),
        ("ph-bush-a", 5, false), ("ph-bush-b", 5, false), ("ph-bush-berry", 3, false),
        ("ph-rock-big", 3, true), ("ph-rock-small", 4, false), ("ph-stump", 2, false),
        ("ph-flowers-pink", 5, false), ("ph-grass-tall", 6, false), ("ph-pillar", 1, true)
    ]
    private lazy var propTextures: [SKTexture] = Self.props.map { Self.assetTexture($0.name) }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        guard player.parent != nil else { return }
        updateChunks()
        if stickTouch == nil {
            stickBase.position = CGPoint(x: 0, y: -size.height * 0.28)
            stickKnob.position = stickBase.position
        }
    }

    private func updateChunks() {
        let half = CGSize(width: size.width / 2 + Tune.chunk, height: size.height / 2 + Tune.chunk)
        let minX = Int(floor((cam.position.x - half.width) / Tune.chunk))
        let maxX = Int(floor((cam.position.x + half.width) / Tune.chunk))
        let minY = Int(floor((cam.position.y - half.height) / Tune.chunk))
        let maxY = Int(floor((cam.position.y + half.height) / Tune.chunk))
        var wanted = Set<Int64>()
        var changed = false
        for x in minX...maxX {
            for y in minY...maxY {
                let key = (Int64(x) << 32) ^ (Int64(y) & 0xffffffff)
                wanted.insert(key)
                if chunks[key] == nil { buildChunk(x: x, y: y, key: key); changed = true }
            }
        }
        for (key, nodes) in chunks where !wanted.contains(key) {
            nodes.forEach { $0.removeFromParent() }
            chunks[key] = nil
            changed = true
        }
        if changed { indexScenery() }
    }

    private struct Prop {
        let node: SKSpriteNode
        let radius: CGFloat
    }
    private var obstacles: [Int64: [Prop]] = [:]
    private var foliage: [Prop] = []

    private func indexScenery() {
        obstacles.removeAll(keepingCapacity: true)
        foliage.removeAll(keepingCapacity: true)
        for nodes in chunks.values {
            for case let node as SKSpriteNode in nodes where node.name != nil {
                let solid = node.name == "solid"
                let radius = solid ? min(14, max(7, node.size.width * 0.19)) : 0
                let prop = Prop(node: node, radius: radius)
                foliage.append(prop)
                if solid {
                    // Index each footprint in every cell that can overlap it.
                    let p = node.position
                    for x in Int64(floor((p.x-30)/64))...Int64(floor((p.x+30)/64)) {
                        for y in Int64(floor((p.y-30)/64))...Int64(floor((p.y+30)/64)) {
                            obstacles[(x << 32) ^ (y & 0xffffffff), default: []].append(prop)
                        }
                    }
                }
            }
        }
    }

    // Resolve the feet, not the canopy. Hitting a trunk at an angle keeps tangential motion.
    private func travel(from start: CGPoint, by delta: CGVector, radius: CGFloat = 9) -> CGPoint {
        // A long dash or heavy knock can cross the center of a small trunk at 30 Hz.
        // Limit each step to less than the smallest solid radius.
        let steps = max(1, Int(ceil(delta.length / 6)))
        let step = delta * (1 / CGFloat(steps))
        var p = start
        for _ in 0..<steps { p = resolveFootprint(p + step, radius: radius) }
        return p
    }

    private func resolveFootprint(_ point: CGPoint, radius: CGFloat) -> CGPoint {
        var p = point
        guard let group = obstacles[cellKey(p)] else { return p }
        for prop in group {
            let normal = p - prop.node.position
            let limit = radius + prop.radius
            let distance = normal.length
            if distance < limit {
                let away = distance > 0.001 ? normal.normalized : CGVector(dx: 0, dy: 1)
                p = prop.node.position + away * limit
            }
        }
        return p
    }

    private func updateFoliage(_ dt: Double) {
        let feet = player.position
        for prop in foliage {
            let node = prop.node
            let dy = feet.y - node.position.y
            let behind = dy >= 0 && dy < node.size.height * 0.94 &&
                         abs(feet.x - node.position.x) < node.size.width * 0.46 + 9
            if behind || node.alpha < 1 {
                let target: CGFloat = behind ? 0.32 : 1
                let step = CGFloat(dt) * 8
                // A canopy must already be translucent on its first foreground frame.
                if behind { node.alpha = min(node.alpha, 0.42) }
                node.alpha += min(step, max(-step, target - node.alpha))
                // Keep thin foliage in front of the feet without covering the locator.
                node.zPosition = behind ? 231 : depth(node.position.y)
            }
        }
    }

    // One resident, seamless texture. All scenery is installed synchronously
    // in the offscreen margin, including the very first frame of the run.
    private func buildChunk(x: Int, y: Int, key: Int64) {
        let span = PlayHardGround.span
        let u = (x + Int(groundSeed & 255)) & (span - 1)
        let v = (y + Int((groundSeed >> 8) & 255)) & (span - 1)
        let index = u + v * span
        let unit = 1 / CGFloat(span)
        if groundTiles[index] == nil {
            let rect = CGRect(x: CGFloat(u) * unit, y: CGFloat(v) * unit, width: unit, height: unit)
            let tile = SKTexture(rect: rect, in: meadow)
            tile.filteringMode = .nearest
            groundTiles[index] = tile
        }
        let ground = SKSpriteNode(texture: groundTiles[index], size: CGSize(width: Tune.chunk, height: Tune.chunk))
        ground.anchorPoint = .zero
        ground.position = CGPoint(x: CGFloat(x) * Tune.chunk, y: CGFloat(y) * Tune.chunk)
        ground.zPosition = -100
        addChild(ground)
        chunks[key] = [ground] + props(chunkX: x, chunkY: y)
    }

    private func props(chunkX x: Int, chunkY y: Int) -> [SKNode] {
        var generator = ChunkRandom(seed: UInt64(groundSeed) ^ UInt64(bitPattern: Int64(x) &* 73_856_093 ^ Int64(y) &* 19_349_663))
        var nodes: [SKNode] = []
        let origin = CGPoint(x: CGFloat(x) * Tune.chunk, y: CGFloat(y) * Tune.chunk)
        let totalWeight = Self.props.reduce(0) { $0 + $1.weight }
        // Clumps: a few props close together, like groves and rock piles.
        for _ in 0..<generator.int(1...2) {
            let center = CGPoint(x: origin.x + CGFloat(generator.double(0.1...0.9)) * Tune.chunk,
                                 y: origin.y + CGFloat(generator.double(0.1...0.9)) * Tune.chunk)
            var roll = generator.int(0...(totalWeight - 1))
            var kind = 0
            for (i, prop) in Self.props.enumerated() {
                roll -= prop.weight
                if roll < 0 { kind = i; break }
            }
            for member in 0..<generator.int(1...3) {
                let index = member == 0 ? kind : (generator.int(0...2) == 0 ? generator.int(0...(Self.props.count - 1)) : kind)
                let point = CGPoint(x: center.x + CGFloat(generator.double(-40...40)),
                                    y: center.y + CGFloat(generator.double(-30...30)))
                // Keep paths and the starting spot clear.
                if PlayHardGround.isPath(x: Double(point.x) + Double(groundSeed & 255) * Double(Tune.chunk),
                                         y: Double(point.y) + Double((groundSeed >> 8) & 255) * Double(Tune.chunk)) { continue }
                if point.length < 90 { continue }
                let texture = propTextures[index]
                let node = SKSpriteNode(texture: texture)
                let prop = Self.props[index]
                if prop.solid || index < 6 { node.name = prop.solid ? "solid" : "brush" }
                node.anchorPoint = CGPoint(x: 0.5, y: 0.06)
                node.position = CGPoint(x: point.x.rounded(), y: point.y.rounded())
                node.zPosition = depth(node.position.y)
                if generator.int(0...1) == 0 { node.xScale = -1 }
                addChild(node)
                nodes.append(node)
            }
        }
        return nodes
    }

    private func depth(_ y: CGFloat) -> CGFloat { 100 - y * 0.0005 }

    // MARK: HUD

    private func publish(force: Bool = false) {
        let s = session
        // Minimap: what's around the player, out past the screen edges.
        let range: CGFloat = 560
        var dots: [PlayHardSession.RadarDot] = []
        let origin = player.position
        for enemy in enemies where enemy.alive {
            let dx = (enemy.node.position.x - origin.x) / range, dy = (enemy.node.position.y - origin.y) / range
            if enemy.isBoss {
                let edge = max(1, abs(dx), abs(dy))
                dots.append(.init(x: Double(dx / edge), y: Double(dy / edge), kind: .boss))
            } else if dots.count < 140, abs(dx) <= 1, abs(dy) <= 1 {
                dots.append(.init(x: Double(dx), y: Double(dy), kind: .foe))
            }
        }
        for pickup in pickups where pickup.kind == .chest {
            let dx = (pickup.node.position.x - origin.x) / range, dy = (pickup.node.position.y - origin.y) / range
            if abs(dx) <= 1, abs(dy) <= 1 { dots.append(.init(x: Double(dx), y: Double(dy), kind: .prize)) }
        }
        s.radar = dots
        s.hp = Double(hp)
        s.maxHP = Double(maxHP)
        s.level = level
        s.xpFraction = min(1, xp / Tune.xpNeeded(level: level))
        s.seconds = clock
        s.kills = kills
        s.formIndex = formIndex
        s.specialReady = specialCharge >= 0 ? 0 : 1 - min(1, specialCooldown / specialDuration)
        let dash = dashCooldown <= 0 ? 1 : 1 - dashCooldown / (Tune.dashCooldown * rechargeMult)
        if abs(dash - s.dashReady) > 0.02 || (dash >= 1) != (s.dashReady >= 1) { s.dashReady = dash }
        let moveSlots = moves.map {
            PlayHardSession.Slot(id: $0.move.id, symbol: $0.move.symbol, color: $0.move.type.swiftUIColor,
                                 level: $0.level, maxLevel: PlayHardMove.maxLevel, evolved: $0.evolved,
                                 path: $0.path > 0 ? $0.move.paths[$0.path - 1].name : nil)
        }
        if moveSlots != s.moves { s.moves = moveSlots }
        let itemSlots = itemOrder.map {
            PlayHardSession.Slot(id: $0.rawValue, symbol: $0.symbol, color: $0.color, level: items[$0] ?? 0,
                                 maxLevel: $0.maxLevel)
        }
        if itemSlots != s.items { s.items = itemSlots }
    }

    private func endRun(cleared: Bool) {
        guard phase != .over else { return }
        phase = .over
        if cleared || finalBossDown {
            sounds.play(.victory)
        } else if session.lastHit != nil {
            sounds.play(.defeat)
        }
        publish(force: true)
        session.offer = nil
        session.showsPauseMenu = false
        session.result = runResult(cleared: cleared)
    }

    private func runResult(cleared: Bool) -> PlayHardResult {
        PlayHardResult(familyID: fighter.id, seconds: clock, kills: kills, level: level,
                       cleared: cleared || finalBossDown, finalFormName: fighter.forms[formIndex].name)
    }

    // MARK: Touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard phase == .running, stickTouch == nil, let touch = touches.first else { return }
        stickTouch = touch
        stickOrigin = touch.location(in: cam)
        stickBase.position = stickOrigin
        stickKnob.position = stickOrigin
        stickBase.alpha = 1
        stickKnob.alpha = 1
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if stickTouch == nil, phase == .running {
            touchesBegan(touches, with: event)
        }
        guard let touch = stickTouch, touches.contains(touch) else { return }
        let point = touch.location(in: cam)
        var offset = point - stickOrigin
        let maxRadius: CGFloat = 42
        if offset.length > maxRadius {
            // Drag the base along behind the finger, so turning around is
            // instant instead of crossing the whole pad first.
            offset = offset.normalized * maxRadius
            stickOrigin = CGPoint(x: point.x - offset.dx, y: point.y - offset.dy)
            stickBase.position = stickOrigin
        }
        stickKnob.position = stickOrigin + offset
        // Small dead zone, then a smooth ramp to full speed by half tilt.
        let deadZone: CGFloat = 5
        let ramp = min(1, max(0, (offset.length - deadZone) / (maxRadius * 0.5 - deadZone)))
        let strength = 0.35 + 0.65 * ramp * ramp * (3 - 2 * ramp)
        stickTarget = offset.length > deadZone ? offset.normalized * strength : .zero
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = stickTouch, touches.contains(touch) else { return }
        releaseStick()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = stickTouch, touches.contains(touch) else { return }
        releaseStick()
    }

    private func releaseStick() {
        stickTouch = nil
        stickTarget = .zero
        stickKnob.position = stickBase.position
        stickBase.alpha = 0.45
        stickKnob.alpha = 0.45
    }

    // MARK: Procedural pixel textures

    private func fx(_ kind: String, color: UIColor) -> SKTexture {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let key = "\(kind)-\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        if let cached = fxTextures[key] { return cached }
        let image = PixelFX.image(kind, color: color)
        let texture = SKTexture(image: image)
        texture.filteringMode = .nearest
        fxTextures[key] = texture
        return texture
    }
}

// MARK: - Helpers

/// Every family in the catalog, for enemy pools.
enum PlayHardRosterCache {
    static let allFamilies: [CreatureFamily] = CreatureCatalog.load().families
}

private struct ChunkRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.upperBound - range.lowerBound + 1))
    }
    mutating func double(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + Double(next() % 10_000) / 10_000 * (range.upperBound - range.lowerBound)
    }
}

enum PlayHardHaptics {
    static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

private extension UIColor {
    func mixed(with other: UIColor, amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount,
                       blue: b1 + (b2 - b1) * amount, alpha: a1)
    }
}

private extension CGVector {
    var length: CGFloat { sqrt(dx * dx + dy * dy) }
    var normalized: CGVector {
        let l = length
        return l > 0.0001 ? CGVector(dx: dx / l, dy: dy / l) : .zero
    }
    func rotated(by angle: CGFloat) -> CGVector {
        CGVector(dx: dx * cos(angle) - dy * sin(angle), dy: dx * sin(angle) + dy * cos(angle))
    }
    static func * (v: CGVector, s: CGFloat) -> CGVector { CGVector(dx: v.dx * s, dy: v.dy * s) }
    static func + (a: CGVector, b: CGVector) -> CGVector { CGVector(dx: a.dx + b.dx, dy: a.dy + b.dy) }
    static func - (a: CGVector, b: CGVector) -> CGVector { CGVector(dx: a.dx - b.dx, dy: a.dy - b.dy) }
}

private extension CGPoint {
    var length: CGFloat { sqrt(x * x + y * y) }
    func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGVector { CGVector(dx: a.x - b.x, dy: a.y - b.y) }
    static func + (a: CGPoint, b: CGVector) -> CGPoint { CGPoint(x: a.x + b.dx, y: a.y + b.dy) }
}

private extension CGSize {
    static func * (size: CGSize, s: CGFloat) -> CGSize { CGSize(width: size.width * s, height: size.height * s) }
}
