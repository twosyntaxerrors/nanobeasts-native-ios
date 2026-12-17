import SwiftUI
import SDWebImage
import AVFoundation
#if DEBUG
import Darwin
#endif

// MARK: - The edit

/// Immutable once playback starts, including month, units and exact discovery identities.
/// One clock drives the player, reduced-motion stills, wallpaper and both movies.
private struct MonthFilm: Sendable {
    enum Scene: Sendable, Equatable {
        case memory, trail, hatches, evolution, team
    }
    struct Shot: Sendable {
        let scene: Scene
        let start: Double
        let duration: Double
    }

    let recap: MonthRecap
    let stages: [CreatureStage]
    let hatches: [RecapDiscovery]
    let evolution: RecapDiscovery?
    let shots: [Shot]
    let distance: String
    let hero: CreatureStage?
    let highlight: (number: String, title: String, detail: String)
    let highlightedRun: Range<Int>?
    let title: String
    let habitats: [String]
    let eggsOnly: Bool

    init(recap: MonthRecap, unit: DistanceUnitPreference) {
        self.recap = recap
        distance = recap.distance.formatted(.number.precision(.fractionLength(1))) + " " + unit.abbreviation
        let earned = recap.team
        let eggs = recap.discoveries.filter { $0.kind == .eggAcquired }
        var seen = Set<String>()
        eggsOnly = earned.isEmpty && !eggs.isEmpty
        stages = earned.isEmpty ? eggs.compactMap { seen.insert($0.stage.id).inserted ? $0.stage : nil } : earned
        hatches = recap.discoveries.filter { $0.kind == .hatch }
        evolution = recap.discoveries.last { $0.kind == .evolution && $0.previousStage != nil }
        hero = stages.first
        title = recap.label.uppercased() + (recap.isInProgress ? "  ·  SO FAR" : recap.isPartial ? "  ·  PARTIAL" : "")
        let meadow = "wildflower-meadow"
        let summit = "starfall-summit"
        let opening = hero.flatMap { HomeV3.placement(for: $0)?.creature.habitat } ?? meadow
        let evolved = evolution.flatMap { HomeV3.placement(for: $0.stage)?.creature.habitat } ?? opening
        habitats = [opening, meadow, "overgrown-ruins", evolved, summit]

        // Pick one provable memory. A single spectacular day can beat a short run of goals.
        let best = recap.best
        var consecutive = 0
        let streakEnd = recap.goalHits.indices.first { index in
            consecutive = recap.goalHits[index] ? consecutive + 1 : 0
            return consecutive >= 7 && consecutive == recap.longestGoalStreak
        }
        highlightedRun = streakEnd.map { ($0 + 1 - recap.longestGoalStreak)..<($0 + 1) }
        if let run = highlightedRun {
            let start = recap.days[run.lowerBound].date.formatted(.dateTime.month(.abbreviated).day())
            let end = recap.days[run.upperBound - 1].date.formatted(.dateTime.month(.abbreviated).day())
            highlight = ("\(recap.longestGoalStreak) days", "Goal streak", "\(start) – \(end)".uppercased())
        } else if recap.goalDays >= 5 && recap.goalDays * 2 >= recap.dayCount {
            highlight = ("\(recap.goalDays)", "Goal days", "DAILY GOAL REACHED")
        } else if let best {
            let day = best.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
            highlight = (best.steps.formatted(), "Best day", "STEPS  ·  " + day.uppercased())
        } else {
            highlight = ("", "", "")
        }
        var edit: [Shot] = []
        var cursor = 0.0
        func cut(_ scene: Scene, _ duration: Double) {
            edit.append(Shot(scene: scene, start: cursor, duration: duration))
            cursor += duration
        }
        let simple = hatches.isEmpty && evolution == nil
        let largeTeam = stages.count >= 6
        cut(.memory, simple ? 3.75 : largeTeam ? 2.75 : 3)
        if recap.totalSteps > 0 { cut(.trail, simple ? 4 : 3.25) }
        if !hatches.isEmpty { cut(.hatches, hatches.count > 6 ? 5.25 : 4.75) }
        if evolution != nil { cut(.evolution, largeTeam ? 4.25 : 4.75) }
        cut(.team, largeTeam ? 9.25 : 7.5)
        shots = edit
    }

    var finale: Shot { shots[shots.count - 1] }
    var length: Double { finale.start + finale.duration }
    var loopStart: Double { length - 5 }
    var revealDuration: Double { finale.duration - 5 }
    var lead: CreatureStage? { stages.count >= 6 ? evolution?.stage ?? hero : nil }
    func index(at time: Double) -> Int { shots.lastIndex { time >= $0.start } ?? 0 }

    func habitat(_ scene: Scene) -> String {
        switch scene {
        case .memory: habitats[0]
        case .trail: habitats[1]
        case .hatches: habitats[2]
        case .evolution: habitats[3]
        case .team: habitats[4]
        }
    }

    var teamTitle: String {
        if stages.isEmpty { return "My month" }
        if eggsOnly { return stages.count == 1 ? "My egg" : "My eggs" }
        return stages.count == 1 ? stages[0].name : "My team"
    }

    var summary: String {
        if recap.totalSteps > 0 { return recap.totalSteps.formatted() + " steps  ·  " + distance }
        if eggsOnly { return stages.count == 1 ? "Egg collected" : "Eggs collected" }
        if let first = recap.discoveries.first(where: { $0.stage.id == hero?.id && $0.kind != .eggAcquired }) {
            let day = first.date.formatted(.dateTime.month(.abbreviated).day())
            return first.kind.title + "  ·  " + day
        }
        return ""
    }

    func description(_ scene: Scene) -> String {
        switch scene {
        case .memory: return [title, summary, hero?.name].compactMap { $0 }.joined(separator: ". ")
        case .trail: return "\(highlight.title). \(highlight.number) \(highlight.detail)."
        case .hatches: return "Hatched. " + hatches.map { $0.stage.name }.joined(separator: ", ")
        case .evolution:
            guard let event = evolution, let old = event.previousStage else { return "" }
            return "\(old.name) evolved into \(event.stage.name) on \(event.date.formatted(date: .long, time: .omitted))."
        case .team:
            var lines = [title, teamTitle]
            if !eggsOnly || recap.totalSteps > 0 { lines.append(summary) }
            if recap.goalDays > 0 { lines.append(recap.goalDays == 1 ? "One goal day" : "\(recap.goalDays) goal days") }
            if stages.isEmpty {
                let active = recap.days.filter { $0.steps > 0 }.count
                lines.append(active == 1 ? "One active day" : "\(active) active days")
            } else {
                let collected = recap.discoveries.filter { $0.kind == .eggAcquired }.count
                if eggsOnly { lines.append(collected == 1 ? "One egg collected" : "\(collected) eggs collected") }
                else if stages.count > 1 { lines.append("\(stages.count) Nanobeasts") }
                if eggsOnly || stages.count > 1 { lines.append(stages.map(\.name).joined(separator: ", ")) }
            }
            return lines.joined(separator: ". ")
        }
    }
}

private extension RecapDiscovery {
    var clipKey: String? {
        let to = HomeV3.key(stage.name)
        if kind == .hatch { return to + "-hatch" }
        guard kind == .evolution, let previousStage else { return nil }
        return HomeV3.key(previousStage.name) + "-" + to + "-evo"
    }
    var clipURL: URL? {
        guard let key = clipKey else { return nil }
        if let clip = HomeV3.manifest?.transitions[key], let base = HomeV3.manifest?.baseURL {
            return base.appending(path: clip.clip)
        }
        return ExpandedRosterAssets.transition(named: key.replacingOccurrences(of: "-evo", with: "-evolution"))?.url
    }
}

// MARK: - Bounded media preparation

/// Pre-sample the source WebPs off the main thread. Decoding all full-size idles at
/// draw time makes busy months miss frames. One copy per URL even for repeat hatches.
private struct RecapStrip: Sendable {
    let frames: [UIImage]
    let bytes: Int
    func sample(_ fraction: Double) -> UIImage {
        frames[min(frames.count - 1, max(0, Int(fraction * Double(frames.count))))]
    }

    static func load(_ url: URL, pixels: Int, count: Int) async -> RecapStrip? {
        guard !Task.isCancelled, let data = try? await R2ArtworkCache.shared.data(for: url),
              !Task.isCancelled else { return nil }
        if count == 1 {
            guard let still = await NanoImageMemoryCache.shared.thumbnail(data, maxPixel: pixels,
                for: "recap:\(pixels):\(url.absoluteString)") else { return nil }
            return RecapStrip(frames: [still], bytes: data.count)
        }
        let size = CGSize(width: CGFloat(pixels), height: CGFloat(pixels))
        guard let animation = SDAnimatedImage(data: data, scale: 1,
            options: [.decodeThumbnailPixelSize: NSValue(cgSize: size)]) else { return nil }
        var ends: [Double] = []
        for index in 0..<animation.animatedImageFrameCount {
            ends.append((ends.last ?? 0) + max(0.01, animation.animatedImageDuration(at: index)))
        }
        guard let duration = ends.last, duration > 0 else { return nil }
        var frames: [UIImage] = []
        let n = min(count, ends.count)
        for i in 0..<n {
            if Task.isCancelled { return nil }
            let t = duration * Double(i) / Double(n)
            let index = ends.firstIndex { $0 > t } ?? ends.count - 1
            autoreleasepool {
                if let frame = animation.animatedImageFrame(at: UInt(index)) {
                    frames.append(frame)
                }
            }
        }
        return frames.isEmpty ? nil : RecapStrip(frames: frames, bytes: data.count)
    }
}

private struct RecapArt: Sendable {
    var backgrounds: [String: UIImage] = [:]
    var idles: [String: RecapStrip] = [:]
    var clips: [String: RecapStrip] = [:]
    var loadedBytes = 0
    var incomplete = false
    var staticStages = Set<String>()

    func sprite(_ stage: CreatureStage, _ seconds: Double) -> UIImage? {
        let cycle = seconds / 5
        return idles[stage.id]?.sample(cycle - floor(cycle))
    }

    private enum Item: Sendable {
        case habitat(String, URL)
        case idle(CreatureStage, Int, Int)
        case transition(RecapDiscovery, Int, Int)

        func load() async -> RecapStrip? {
            switch self {
            case let .habitat(_, url):
                return await RecapStrip.load(url, pixels: 1690, count: 1)
            case let .idle(stage, pixels, count):
                return await RecapStrip.load(R2AnimationManifest.url(for: stage), pixels: pixels, count: count)
            case let .transition(event, pixels, count):
                guard let url = event.clipURL else { return nil }
                return await RecapStrip.load(url, pixels: pixels, count: count)
            }
        }
    }

    /// The whole story can play with the app's own sprites, even on a first visit offline.
    static func bundled(_ film: MonthFilm, openingOnly: Bool = false) -> RecapArt {
        var art = RecapArt()
        let scenes = openingOnly ? [.memory] : film.shots.map(\.scene)
        for scene in scenes {
            let key = film.habitat(scene)
            art.backgrounds[key] = UpdateArt.image("habitat-\(key)")
        }
        for stage in [film.hero, film.evolution?.stage].compactMap({ $0 }) {
            guard let key = HomeV3.placement(for: stage)?.creature.habitat, art.backgrounds[key] == nil else { continue }
            art.backgrounds[key] = UpdateArt.image(NanoHabitat.of(stage).imageName)
        }
        let changes = film.hatches + [film.evolution].compactMap { $0 }
        let stages = openingOnly ? Array(film.stages.prefix(1)) : film.stages + changes.compactMap(\.previousStage)
        for stage in stages where art.idles[stage.id] == nil {
            guard let sprite = PixelArt.image(for: stage) else { continue }
            art.idles[stage.id] = RecapStrip(frames: [sprite], bytes: 0)
            art.staticStages.insert(stage.id)
            if !openingOnly { _ = PixelArt.feetFraction(for: stage) }
        }
        art.incomplete = stages.contains { art.idles[$0.id] == nil }
        return art
    }

    static func prepare(_ film: MonthFilm, publish: @MainActor @Sendable (RecapArt) -> Void) async -> RecapArt {
        var art = bundled(film)
        guard !Task.isCancelled else { return art }
        await publish(art)

        // Prepare in playback order. An opening hero or an entire hatch scene can go
        // live without waiting for the background members of a large team to decode.
        var queue: [Item] = []
        if let hero = film.hero { queue.append(.idle(hero, 368, 50)) }
        for key in Set(film.shots.map({ film.habitat($0.scene) })) where UpdateArt.image("habitat-\(key)") == nil {
            if let manifest = HomeV3.manifest, let scene = manifest.habitats[key] {
                queue.append(.habitat(key, manifest.baseURL.appending(path: scene.poster)))
            }
        }
        var keys = Set<String>()
        let hatchSide = min(352, Int(sqrt(4_800_000 / Double(max(1, film.hatches.count) * 48))))
        for event in film.hatches where keys.insert(event.stage.id).inserted {
            queue.append(.transition(event, hatchSide, 48))
        }
        if let event = film.evolution { queue.append(.transition(event, 400, 64)) }
        var transitionsLeft = keys.count + (film.evolution == nil ? 0 : 1)
        let members = max(film.stages.count, 1)
        let samples = members > 24 ? 40 : 60
        // ~44 MiB for the ensemble, plus the opening close-up.
        let side = Int(sqrt(11_500_000 / Double(members * samples)))
        for stage in film.stages.dropFirst() {
            let lead = stage.id == film.lead?.id
            queue.append(.idle(stage, lead ? 304 : min(352, side), lead ? 50 : samples))
        }

        // Cache reads and remote misses use the same loader as Home. Its session
        // waits for connectivity, so bound the *whole* run, including offline.
        await withTaskGroup(of: (Item?, RecapStrip?).self) { group in
            group.addTask { try? await Task.sleep(for: .seconds(12)); return (nil, nil) }
            var next = queue.makeIterator()
            var remaining = queue.count
            for _ in 0..<min(4, remaining) {
                if let item = next.next() { group.addTask { (item, await item.load()) } }
            }
            while remaining > 0, let (item, strip) = await group.next(), let item, !Task.isCancelled {
                remaining -= 1
                if let strip {
                    art.loadedBytes += strip.bytes
                    switch item {
                    case let .habitat(key, _): art.backgrounds[key] = strip.frames.first
                    case let .idle(stage, _, _):
                        art.idles[stage.id] = strip
                        art.staticStages.remove(stage.id)
                        if stage.id == film.hero?.id { await publish(art) }
                    case let .transition(event, _, _): art.clips[event.stage.id] = strip
                    }
                }
                if case .transition = item {
                    transitionsLeft -= 1
                    if transitionsLeft == 0 { await publish(art) }
                }
                if let item = next.next() { group.addTask { (item, await item.load()) } }
            }
            group.cancelAll()
        }
        // Prior eggs and forms are only needed if their transition is missing.
        let changes = film.hatches + [film.evolution].compactMap { $0 }
        let missing = changes.filter { art.clips[$0.stage.id] == nil }.compactMap(\.previousStage)
        let needed = Set((film.stages + missing).map(\.id))
        art.idles = art.idles.filter { needed.contains($0.key) }
        art.staticStages.formIntersection(needed)
        art.incomplete = film.stages.contains { art.idles[$0.id] == nil }
        return art
    }
}
// MARK: - Ensemble

/// One placement pass for the story, wallpaper and seamless five-second team loop.
/// All positions use Home's untrimmed sprite canvas, including space for tails and smoke.
@MainActor
private struct RecapEnsemble {
    private struct Member {
        let stage: CreatureStage
        let airborne: Bool
        let x, floor, lift, span, side, centerX, foot, phase, entrance: Double
    }

    // Classify the actual idle pose. A perched bird still needs its feet on the ground.
    private static let flyers: Set<String> = [
        "ampterra", "aquamity", "bloomwraith", "devicore", "draklysm", "dremir",
        "glitchlet", "jinxter", "netspark", "noctalisk", "reveri", "seraphydra",
        "slimerick", "sparklutter", "sylvernalis", "whimpergeist"
    ]
    private let cast: [Member]
    private let focus: CGPoint
    private let zoom: Double

    // Offset neighbouring tiers so each face reads in the gap between shoulders.
    private static func tiers(_ count: Int) -> [Int] {
        switch count {
        case 0: return []
        case 1, 2: return [count]
        case 3: return [1, 2]
        case 4: return [1, 3]
        case 5: return [2, 3]
        case 6: return [1, 2, 3]
        case 7: return [2, 3, 2]
        case 8: return [3, 2, 3]
        case 9: return [2, 3, 4]
        case 10: return [3, 4, 3]
        case 11: return [4, 3, 4]
        case 12: return [2, 3, 4, 3]
        case 13: return [3, 4, 3, 3]
        case 14: return [3, 4, 3, 4]
        case 15: return [4, 3, 5, 3]
        case 16: return [3, 4, 5, 4]
        default:
            let rows = Int((sqrt(Double(count)) * 0.94).rounded())
            var sizes = (0..<rows).map { (($0+1) * count / rows) - ($0 * count / rows) }
            for i in stride(from: 1, to: rows, by: 2) where sizes[i-1] == sizes[i] {
                sizes[i-1] -= 1
                sizes[i] += 1
            }
            return sizes
        }
    }

    init(stages: [CreatureStage], staticStages: Set<String>, leadID: String?) {
        let count = stages.count
        let ordered = stages.enumerated().map { i, stage in
            (stage: stage, flies: Self.flyers.contains(HomeV3.key(stage.name)), index: i)
        }.sorted { a, b in
            // Carry the last close-up into the group shot in the centre of the back tier.
            if (a.stage.id == leadID) != (b.stage.id == leadID) { return a.stage.id == leadID }
            if a.flies != b.flies { return a.flies }
            if a.stage.stage != b.stage.stage { return a.stage.stage > b.stage.stage }
            return a.index > b.index
        }
        let tiers = Self.tiers(count)
        let rows = max(1, tiers.count)
        let rise = Double(rows - 1)
        let limit = 262 / (1 + rise * 0.75)
        let back = max(187 + limit, min(303, 468 - limit * rise * 0.76)) - (rows >= 4 ? 10 : 0)
        var result: [Member] = []
        for (row, columns) in tiers.enumerated() {
            let start = result.count

            let depth = Double(row) / max(1, rise)
            let span = min(limit, 351 / Double(columns)) * (rows >= 4 ? 0.955 : 1)
            let middle = Double(columns - 1) / 2
            // Bring the heaviest in each tier to the centre. Alternate the first shoulder.
            let positions = (0..<columns).sorted { a, b in
                let dx = abs(Double(a) - middle), dy = abs(Double(b) - middle)
                return dx == dy ? (row.isMultiple(of: 2) ? a < b : a > b) : dx < dy
            }
            for (rank, column) in positions.enumerated() {
                let subject = ordered[start + rank]
                let stage = subject.stage
                let bundled = staticStages.contains(stage.id)
                let home = bundled ? nil : HomeV3.placement(for: stage)?.creature
                let foot = bundled ? PixelArt.feetFraction(for: stage) : home?.footFraction ?? 0.9
                let lateral = (Double(column) - middle) / Double(columns)
                let edge = abs(lateral) * 2
                let strideFactor = rows >= 4 && columns <= 3 ? 1.09 : 0.96
                let width = columns == 1 ? 0.0 : min(326.0, span * Double(columns) * strideFactor)
                let x = 180 + lateral * (count == 2 ? 258 : width)
                let floor: Double
                if count == 1 {
                    floor = 454
                } else if count == 2 {
                    floor = rank == 0 ? 398 : 444
                } else {
                    let arc = row.isMultiple(of: 2) ? edge : 1 - edge
                    let front = count < 6 ? 438.0 : rows >= 4 ? 466.0 : 459.0
                    let clearance = rows == 4 && row == 1 ? 10.0 : 0
                    floor = back + depth * (front - back) + span * 0.11 * arc - clearance
                }
                // The Home placement scale brings the common silhouette to 205–245 points.
                let multiplier = (stage.stage >= 3 ? 1.01 : stage.stage == 2 ? 0.98 : 0.95) * (rank == 0 ? 1.0 : 0.97)
                let side = span * (home?.size ?? 246) / 246 * multiplier
                let clearance = floor - span * (stage.stage >= 3 ? 1.05 : 0.96) - 177
                let lift = subject.flies ? max(0, min(clearance, span * (row == 0 ? 0.39 : 0.1))) : 0
                // Golden-angle offsets prevent a whole tier blinking together.
                let phase = (Double(subject.index) * 0.381966).truncatingRemainder(dividingBy: 1)
                let lead = row == 0 && rank == 0
                // Arrive from the centre out in distinct groups. A slight offset between
                // shoulders keeps even a long row from popping on as one flat layer.
                let offset = Double(rank) / Double(max(1, columns - 1))
                let cue = 0.065 + 0.54 * depth + 0.165 * offset
                let entrance = lead ? -1 : cue
                result.append(Member(stage: stage, airborne: subject.flies, x: x, floor: floor,
                                     lift: lift, span: span, side: side, centerX: home?.centerX ?? 0.5,
                                     foot: foot, phase: phase, entrance: entrance))
            }
        }
        cast = result
        focus = result.first.map { CGPoint(x: $0.x, y: $0.floor - $0.lift - 0.47 * $0.span) } ?? .zero
        zoom = min(2.45, 1.12 + Double(max(0, count - 1)) * 0.095)
    }

    func draw(in context: inout GraphicsContext, time: Double, reveal: Double, still: Bool,
              image: (CreatureStage, Double) -> UIImage?) {
        func eased(_ value: Double) -> Double {
            let t = min(1, max(0, value))
            return t * t * (3 - 2 * t)
        }
        let progress = still ? 1.0 : reveal
        let near = 1 - eased((progress - 0.07) / 0.64)
        let scale = 1 + near * (zoom - 1)
        let aimX = 180 + near * (focus.x - 180)
        let aimY = 330 + near * (focus.y - 330)
        for m in cast {
            let cue = (progress - m.entrance) / (cast.count >= 6 ? 0.105 : 0.15)
            let arrival = eased(cue)
            guard arrival > 0 else { continue }
            let cycle = still ? 0 : (time / 5 + m.phase).truncatingRemainder(dividingBy: 1)
            let angle = cycle * 2 * Double.pi
            let span = m.span * scale
            let x = 180 + (m.x - aimX) * scale
            let base = 330 + (m.floor - aimY) * scale
            let visibility = m.airborne ? arrival : eased(cue * 4)
            let alpha = visibility * eased((495 - base + m.lift * scale) / 24)
            guard alpha > 0, x + span > 0, x - span < 360 else { continue }

            var layer = context
            layer.opacity *= alpha
            // Drop from above the contact point. One small, damped rebound, then settle.
            let descent = 0.22 * (1 - pow(eased(cue / 0.65), 2))
            let rebound = cue < 0.65 || cue >= 1 ? 0 : 0.033 * sin((cue - 0.65) / 0.35 * .pi)
            let hop = m.airborne ? (1 - arrival) * 0.23 : descent + rebound
            let drift = m.airborne && !still ? 0.023 * cos(angle) : 0
            let float = m.airborne && !still ? 0.035 * sin(2 * angle) : 0
            let feet = base - m.lift * scale - (hop + float) * span
            let width = span * (m.airborne ? 0.38 : 0.61 - hop)
            let shadow = CGRect(x: x - width / 2, y: base - width * 0.08, width: width, height: width * 0.16)
            layer.fill(Path(ellipseIn: shadow), with: .color(.black.opacity(m.airborne ? 0.19 * eased((485 - base) / 15) : 0.36)))
            if !m.airborne {
                let contact = shadow.insetBy(dx: width * 0.13, dy: width * 0.039)
                layer.fill(Path(ellipseIn: contact), with: .color(.black.opacity(0.44 * arrival)))
            }
            if let frame = image(m.stage, 5 * cycle) {
                let side = m.side * scale
                let rect = CGRect(x: x + span * drift - m.centerX * side, y: feet - m.foot * side,
                                  width: side, height: side)
                layer.draw(Image(uiImage: frame).interpolation(.none), in: rect)
            } else {
                // Keep the identity visible even if neither an idle nor a poster is cached.
                let box = CGRect(x: x - span * 0.44, y: feet - span * 0.54,
                                 width: span * 0.88, height: span * 0.27)
                layer.fill(Path(roundedRect: box, cornerRadius: span * 0.05), with: .color(.black.opacity(0.82)))
                let font = min(span * 0.19, span * 1.32 / Double(max(1, m.stage.name.count)))
                let name = Text(m.stage.name).font(HomeV3Font.jersey(font)).foregroundStyle(.white)
                layer.draw(name, at: CGPoint(x: box.midX, y: box.midY))
            }
        }
    }
}
// MARK: - Portrait stage

@MainActor
private final class RecapProduction {
    let film: MonthFilm
    let art: RecapArt
    lazy var team = RecapEnsemble(stages: film.stages, staticStages: art.staticStages, leadID: film.lead?.id)

    init(film: MonthFilm, art: RecapArt) {
        self.film = film
        self.art = art
    }
}

private struct FilmFrame: View {
    let production: RecapProduction
    let time: Double
    let still: Bool

    private var film: MonthFilm { production.film }
    private var art: RecapArt { production.art }
    private var shot: MonthFilm.Shot { film.shots[film.index(at: time)] }
    private var local: Double { still ? shot.duration : time - shot.start }
    private var playhead: Double { still ? 0 : local }
    private var gold: Color { Color(hex: "FFDC76") }
    private var lime: Color { Color(hex: "CEFC81") }
    private var paper: Color { Color(hex: "FFFAE7") }
    private var night: Color { Color(hex: "090F24") }

    private func unit(_ t: Double) -> Double { min(1, max(0, t)) }
    private func settle(_ t: Double) -> Double { 1 - pow(1 - unit(t), 3) }

    var body: some View {
        Canvas(opaque: true) { context, _ in
            habitat(&context)
            switch shot.scene {
            case .memory: memory(&context)
            case .trail: trail(&context)
            case .hatches: hatches(&context)
            case .evolution: evolution(&context)
            case .team: finale(&context)
            }
        }
        .frame(width: 360, height: 640)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(film.description(shot.scene)))
    }

    /// Measure the chosen typeface, then fit the complete localized line without truncating.
    private func type(_ line: String, _ y: Double, _ size: Double, _ c: GraphicsContext,
                      color: Color? = nil, small: Bool = false, x: Double = 180,
                      width: Double = 322, anchor: UnitPoint = .center) {
        guard !line.isEmpty else { return }
        let text = Text(verbatim: line).font(small ? HomeV3Font.tiny(size) : HomeV3Font.jersey(size))
            .tracking(small ? 1.35 : 0)
        var layer = c
        var resolved = layer.resolve(text)
        let measure = resolved.measure(in: CGSize(width: 3000, height: 200))
        let scale = min(1, width / max(1, measure.width))
        layer.translateBy(x: x, y: y)
        layer.scaleBy(x: scale, y: scale)
        resolved.shading = .color(night.opacity(0.85))
        layer.draw(resolved, at: CGPoint(x: 0, y: max(1, floor(size * 0.055))), anchor: anchor)
        resolved.shading = .color(color ?? paper)
        layer.draw(resolved, at: .zero, anchor: anchor)
    }

    private func habitat(_ c: inout GraphicsContext) {
        let key = film.habitat(shot.scene)
        let isTeam = shot.scene == .team
        let bounds = CGRect(x: 0, y: 0, width: 360, height: 640)
        c.fill(Path(bounds), with: .linearGradient(Gradient(colors: [night, Color(hex: "244D65"), night]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: 640)))
        if let image = art.backgrounds[key] {
            let ground = HomeV3.manifest?.habitats[key]?.ground ?? 0.54
            let movement = still ? 0 : isTeam ? 1 - settle(local / film.revealDuration) : local / shot.duration
            let width = 360 * (1 + (isTeam ? 0.38 : 0.085) * movement)
            let height = width * image.size.height / image.size.width
            // For a nest, put the far lip of the terrace under the last row of eggs.
            // Home's single-subject horizon leaves the centre egg hovering above the path.
            let nestFloor: Double = film.hatches.count >= 3 ? 310 : 385
            let line: Double = isTeam ? 342 : shot.scene == .memory ? 427 : shot.scene == .hatches ? nestFloor : 418
            let y = min(0, max(640 - height, line - height * ground))
            c.draw(Image(uiImage: image).interpolation(.none),
                   in: CGRect(x: 180 - width / 2, y: y, width: width, height: height))
        } else {
            // Offline on a first visit. Build a stepped skyline instead of a blank stage.
            for layer in 0..<3 {
                for i in 0..<46 {
                    let y = 295 + Double(42 * layer) + 24 * sin(Double(i) / 4 + Double(layer * 3))
                    c.fill(Path(CGRect(x: i * 8, y: Int(y / 8) * 8, width: 8, height: 380)),
                           with: .color(night.opacity(0.25 + Double(layer) * 0.12)))
                }
            }
        }
        let shade = Gradient(stops: [.init(color: night.opacity(0.84), location: 0),
                                     .init(color: night.opacity(0.27), location: 0.24),
                                     .init(color: .clear, location: 0.39),
                                     .init(color: .clear, location: 0.68),
                                     .init(color: night.opacity(0.84), location: 0.85),
                                     .init(color: night, location: 1)])
        c.fill(Path(bounds), with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: 0, y: 640)))
        // Five-second periodic fireflies travel behind the silhouettes.
        for i in 0..<26 {
            let a = 2 * Double.pi * (playhead / 5 + Double(i) * 0.618)
            let x = Double((i * 71 + 7) % 358) + 6 * sin(a)
            let y = Double((i * 113 + 32) % 372 + 102) + 11 * cos(a)
            let light = (isTeam ? paper : gold).opacity(0.42 + 0.38 * sin(2 * a))
            c.fill(Path(CGRect(x: x.rounded(), y: y.rounded(), width: 2, height: 2)), with: .color(light))
            if i.isMultiple(of: 5) && sin(2 * a) > 0.3 { star(&c, x, y, 1.5, light) }
        }
    }

    private func star(_ c: inout GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ color: Color) {
        for i in -2...2 {
            let half = (i == 0 ? 2.5 : abs(i) == 1 ? 1.5 : 0.5) * r
            c.fill(Path(CGRect(x: x - half, y: y + (Double(i) - 0.5) * r,
                               width: half * 2, height: r)), with: .color(color))
        }
    }

    private func subject(_ c: inout GraphicsContext, _ stage: CreatureStage, at x: Double, feet: Double,
                         span: Double, clock: Double) {
        guard let sprite = art.sprite(stage, clock) else {
            type(stage.name, feet - span / 2, 32, c, x: x, width: span * 0.85)
            return
        }
        let bundled = art.staticStages.contains(stage.id)
        let home = bundled ? nil : HomeV3.placement(for: stage)?.creature
        let foot = bundled ? PixelArt.feetFraction(for: stage) : home?.footFraction ?? 0.88
        let side = span * (home?.size ?? 246) / 246
        c.fill(Path(ellipseIn: CGRect(x: x - span * 0.32, y: feet - span * 0.046,
                                     width: span * 0.64, height: span * 0.092)), with: .color(.black.opacity(0.42)))
        let rect = CGRect(x: x - side * (home?.centerX ?? 0.5), y: feet - side * foot,
                          width: side, height: side)
        c.draw(Image(uiImage: sprite).interpolation(.none), in: rect)
    }

    private func memory(_ c: inout GraphicsContext) {
        let recap = film.recap
        let year = recap.month.formatted(.dateTime.year())
        let status = recap.isInProgress ? "  ·  SO FAR" : recap.isPartial ? "  ·  PARTIAL" : ""
        type(year + status, 59, 18, c, color: gold, small: true)
        type(recap.monthName, 115 + 14 * (1 - settle(local / 0.45)), 84, c)
        if let hero = film.hero {
            subject(&c, hero, at: 180, feet: 429, span: 246 + 14 * playhead / shot.duration, clock: playhead)
            type(hero.name.uppercased(), 475, 17, c, color: gold, small: true)
        } else {
            path(&c, y: 385)
        }
        if recap.totalSteps > 0 {
            type(recap.totalSteps.formatted(), 537 + 15 * (1 - settle(local / 0.48)), 84, c, color: lime)
            type("STEPS  ·  " + film.distance, 591, 22, c, small: true)
        } else {
            type(film.summary, 550, 43, c, color: lime)
        }
    }

    /// Every point is a real calendar day. A gold diamond marks the best one.
    private func path(_ c: inout GraphicsContext, y: Double) {
        let days = film.recap.days
        let high = Double(max(1, film.recap.best?.steps ?? 0))
        let spacing = 302 / Double(max(1, days.count))
        for (i, day) in days.enumerated() {
            let x = 29 + Double(i) * spacing
            let amount = settle((local - Double(i) * 0.036) / 0.42)
            let height = max(3, (108 * amount * Double(day.steps) / high).rounded())
            let run = shot.scene == .trail ? film.highlightedRun : nil
            let best = run.map { $0.upperBound - 1 == i } ?? (film.recap.best?.date == day.date)
            let earned = run?.contains(i) ?? film.recap.goalHits[i]
            let otherGoal = run != nil && film.recap.goalHits[i]
            let otherColor = otherGoal ? Color(hex: "73DAEA") : paper.opacity(day.steps > 0 ? 0.65 : 0.3)
            let color = best ? gold : earned ? lime : otherColor
            let w = min(22, spacing * 0.69)
            let bar = CGRect(x: x + (spacing - w) / 2, y: y - height, width: w, height: height)
            c.fill(Path(bar.offsetBy(dx: 0, dy: 3)), with: .color(night))
            c.fill(Path(bar), with: .color(color))
            if best && amount > 0.98 { star(&c, bar.midX, bar.minY - 11, 2.6, gold) }
        }
    }

    private func trail(_ c: inout GraphicsContext) {
        let h = film.highlight
        type(h.title, 75, 44, c, color: lime, x: 24, width: 312, anchor: .leading)
        type(h.number, 157, 122, c, x: 22, width: 315, anchor: .leading)
        type(h.detail, 226, 19, c, color: gold, small: true, x: 25, width: 310, anchor: .leading)
        if let hero = film.hero {
            subject(&c, hero, at: 234 - 18 * settle(local / 1.3), feet: 421, span: 166, clock: playhead + 3)
        }
        path(&c, y: 576)
        if film.highlightedRun != nil {
            type("DAILY STEPS  ·  \(film.recap.goalDays) GOAL DAYS", 605, 16, c, small: true)
        } else {
            type(film.title, 605, 14, c, small: true)
        }
    }

    private func hatches(_ c: inout GraphicsContext) {
        let count = film.hatches.count
        guard count > 0 else { return }
        let columns = Int(ceil(sqrt(Double(count))))
        let rows = Int(ceil(Double(count) / Double(columns)))
        let cell = min(306 / Double(columns), 308 / Double(rows))
        let heading = count == 1 ? "One hatch" : "\(count) hatches"
        let spread = min(shot.duration - 2.8, 0.48 * Double(count - 1))
        func impact(_ i: Int) -> Double { 1.24 + Double(i) / Double(max(1, count - 1)) * spread }
        type(film.title, 55, 15, c, color: gold, small: true)
        type(heading, 108, 65, c)
        for (i, event) in film.hatches.enumerated() {
            let row = i / columns
            let n = min(columns, count - row * columns)
            let x = 180 + (Double(i % columns) - Double(n - 1) / 2) * cell
            let back = rows == 1 ? 346 + 0.40 * cell : rows == 2 ? 356.0 : 330.0
            let spacing = min(cell, (488 - back) / Double(max(1, rows - 1)))
            let feet = back + Double(row) * spacing
            let span = min(244, cell * 0.88, rows > 2 ? spacing * 0.96 : 244)
            // Align the real blast in each clip rather than assuming a common impact frame.
            transition(&c, event, x: x, feet: feet, span: span,
                       impact: impact(i), before: 1.3, after: 1.04, index: i)
        }
        // Give each name a fixed slot. Later hatches never move the earlier captions.
        let names = film.hatches.map(\.stage.name)
        var seen = Set<String>()
        let distinct = names.filter { seen.insert($0).inserted }
        let arrived = names.indices.prefix { impact($0) <= local }
        if arrived.isEmpty {
            let intro = film.recap.totalSteps > 0 ? "ON YOUR WALKS" : "IN THE NEST"
            type(intro, 564, 17, c, color: gold, small: true)
        } else if distinct.count <= 6 {
            let top = distinct.count <= 3 ? distinct.count : (distinct.count + 1) / 2
            for (i, name) in distinct.enumerated() {
                let n = arrived.filter { names[$0] == name }.count
                guard n > 0 else { continue }
                let slots = i < top ? top : distinct.count - top
                let col = i < top ? i : i - top
                let spacing = min(158, 330 / Double(slots))
                let x = 180 + (Double(col) - Double(slots - 1) / 2) * spacing
                let y = distinct.count <= 3 ? 565.0 : i < top ? 549.0 : 583.0
                type(n > 1 ? "\(name) ×\(n)" : name, y, 29, c, color: lime, x: x, width: spacing - 6)
            }
        } else if let latest = arrived.last {
            type(arrived.count == count ? "ALL HATCHED" : names[latest], 563, 36, c, color: lime)
        }
    }

    private func evolution(_ c: inout GraphicsContext) {
        guard let event = film.evolution, let old = event.previousStage else { return }
        let date = event.date.formatted(.dateTime.month(.wide).day())
        let impact = 1.9
        let landed = local >= impact + 0.24
        type(date.uppercased(), 60, 18, c, color: gold, small: true)
        type(landed ? event.stage.name : old.name, 119, 64, c)
        transition(&c, event, x: 180, feet: 438, span: 246, impact: impact, before: 1.9, after: shot.duration - impact, index: 0)
        type(landed ? "EVOLVED FROM" : "EVOLVING", 541, 18, c, color: gold, small: true)
        if landed { type(old.name, 578, 41, c) }
    }

    private func transition(_ c: inout GraphicsContext, _ event: RecapDiscovery, x: Double, feet: Double,
                            span: Double, impact: Double, before: Double, after: Double, index: Int) {
        let t = local - impact
        let clip = event.clipKey.flatMap { HomeV3.manifest?.transitions[$0] }
        let pivot = (clip?.blastAt ?? 2) / (clip?.seconds ?? 4)
        // The source flare often spans several dozen frames. Cross that segment
        // quickly, then ease into the high-resolution final pose of the same clip.
        let power = event.kind == .evolution ? 3.6 : 1.65
        let progress = t < 0 ? pivot * pow(unit(1 + t / before), power)
            : 1 - (1 - pivot) * pow(1 - unit(t / after), power)
        guard (!still && t < after) || event.kind == .evolution, let strip = art.clips[event.stage.id] else {
            let stage = t < 0 ? event.previousStage ?? event.stage : event.stage
            subject(&c, stage, at: x, feet: feet, span: span, clock: max(0, t - after))
            return
        }
        let from = clip?.startScale ?? 1
        let to = clip?.endScale ?? 1
        let side = span * (clip?.size ?? 300) / 246 * (from + (to - from) * unit((progress - pivot + 0.08) / 0.24))
        let foot = clip?.ff ?? 0.84
        let shadow = CGRect(x: x - span * 0.26, y: feet - span * 0.042, width: span * 0.52, height: span * 0.084)
        c.fill(Path(ellipseIn: shadow), with: .color(.black.opacity(0.42)))
        var layer = c
        layer.translateBy(x: x, y: feet)
        if event.kind == .hatch && t < -0.28 {
            let angle = 5 * sin(local * (8 + Double(index % 4)) + Double(index)) * unit((-t - 0.28) * 2)
            layer.rotate(by: .degrees(angle))
        }
        layer.draw(Image(uiImage: strip.sample(progress)).interpolation(.none),
                   in: CGRect(x: -side / 2, y: -side * foot, width: side, height: side))
    }

    private func finale(_ c: inout GraphicsContext) {
        let reveal = unit(local / film.revealDuration)
        let recap = film.recap
        type(film.title, 54, 17, c, color: gold, small: true)
        type(film.teamTitle, 108, 61, c)
        if !film.stages.isEmpty {
            // A single shower behind the team ties the arrivals together. It clears
            // completely before the loop and never overlays faces or lettering.
            if !still && reveal > 0.57 && reveal < 1 {
                for i in 0..<18 {
                    let phase = unit((reveal - 0.57 - Double(i % 3) * 0.036) / 0.35)
                    let rise = settle(phase)
                    let x = 17 + 19 * Double(i) + 6 * sin(Double(i) * 3.7) * rise
                    let y = 365 - rise * Double(116 + (i * 37) % 100)
                    let r = 2.1 * sin(phase * .pi)
                    if r > 0.1 { star(&c, x, y, r, i.isMultiple(of: 2) ? gold : paper) }
                }
            }
            production.team.draw(in: &c, time: playhead, reveal: reveal, still: still, image: art.sprite)
        } else {
            let active = recap.days.filter { $0.steps > 0 }.count
            type("\(active)", 251, 112, c, color: lime)
            type(active == 1 ? "ACTIVE DAY" : "ACTIVE DAYS", 314, 19, c, small: true)
            path(&c, y: 478)
        }
        var stats = c
        stats.opacity = film.stages.isEmpty ? 1 : settle((reveal - 0.88) / 0.12)
        let count = film.stages.count
        let achievement: String
        if film.eggsOnly {
            let n = recap.discoveries.filter { $0.kind == .eggAcquired }.count
            achievement = n == 1 ? "1 EGG COLLECTED" : "\(n) EGGS COLLECTED"
        } else if count > 1 {
            achievement = "\(count) NANOBEASTS"
        } else { achievement = "" }
        let goals = recap.goalDays == 0 ? "" : "\(recap.goalDays) GOAL " + (recap.goalDays == 1 ? "DAY" : "DAYS")
        let headline: String
        if recap.totalSteps > 0 || count == 1 && !film.eggsOnly { headline = film.summary }
        else if film.eggsOnly { headline = count == 1 ? film.stages[0].name : "In the nest" }
        else { headline = "Together" }
        type(headline, 524, 41, stats, color: paper)
        type([goals, achievement].filter { !$0.isEmpty }.joined(separator: "   ·   "), 565, 20, stats, color: gold, small: true)
        type("NANOBEASTS", 605, 16, stats, color: paper.opacity(0.9), small: true)
    }
}
// MARK: - Player and sharing

private enum RecapExport: String, CaseIterable, Identifiable {
    case story, loop, wallpaper
    var id: Self { self }
    var title: String {
        switch self {
        case .story: "Full video"
        case .loop: "Five-second loop"
        case .wallpaper: "Wallpaper"
        }
    }
    var symbol: String {
        switch self {
        case .story: "film"
        case .loop: "repeat"
        case .wallpaper: "photo"
        }
    }
}

struct StatsRecapStoryView: View {
    let recap: MonthRecap
    let distanceUnit: DistanceUnitPreference
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(AppStore.self) private var store
    @State private var production: RecapProduction?
    @State private var time = 0.0
    @State private var paused = false
    @State private var requested: RecapExport?
    @State private var progress = 0.0
    @State private var files: [RecapExport: URL] = [:]
    @State private var sharing: RecapExport?
    @State private var failed = false
    @State private var retry = 0
    @State private var preparing = true
    @State private var pending: RecapProduction?
    #if DEBUG
    @State private var probe = RecapProbe()
    #endif

    private var still: Bool { reduced || store.reduceMotion || voiceOver }
    private var running: Bool {
        guard let production else { return false }
        return !paused && !still && requested == nil && sharing == nil && phase == .active && time < production.film.length
    }

    private var opening: RecapProduction {
        let film = MonthFilm(recap: recap, unit: distanceUnit)
        return RecapProduction(film: film, art: .bundled(film, openingOnly: true))
    }

    var body: some View {
        let current = production ?? opening
        let availableArt = pending?.art ?? current.art
        let film = current.film
        let page = film.index(at: time)
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(film.shots.indices, id: \.self) { i in
                    let shot = film.shots[i]
                    let amount = still ? (page >= i ? 1.0 : 0.0) : min(1, max(0, (time - shot.start) / shot.duration))
                    Capsule().fill(.white.opacity(0.22))
                        .overlay { Capsule().fill(.white).scaleEffect(x: amount, anchor: .leading) }
                }
            }.frame(height: 4).padding(.horizontal, 18).accessibilityHidden(true)
            HStack {
                Text("MONTHLY RECAP").font(HomeV3Font.tiny(16)).tracking(2)
                Spacer()
                if !preparing && !availableArt.staticStages.isEmpty && !availableArt.incomplete {
                    Button { productionReset() } label: {
                        Image(systemName: "arrow.clockwise.icloud").frame(width: 44, height: 44)
                    }.accessibilityLabel("Retry animated artwork").disabled(requested != nil)
                }
                if !still {
                    let ended = time >= film.length
                    Button {
                        if ended { time = 0; paused = false } else { paused.toggle() }
                    } label: {
                        Image(systemName: ended ? "arrow.counterclockwise" : paused ? "play.fill" : "pause.fill")
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel(ended ? "Replay" : paused ? "Play" : "Pause")
                        .disabled(requested != nil)
                }
                close
            }.padding(.horizontal, 16)
            GeometryReader { g in
                let scale = min(g.size.width / 360, g.size.height / 640)
                FilmFrame(production: current, time: time, still: still)
                    .scaleEffect(scale)
                    .position(x: g.size.width / 2, y: g.size.height / 2)
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { p in
                        guard requested == nil else { return }
                        advance(p.x < g.size.width / 3 ? -1 : 1, film)
                    }
                    .accessibilityValue(Text("Scene \(page + 1) of \(film.shots.count)"))
                    .accessibilityAdjustableAction { direction in
                        guard requested == nil else { return }
                        advance(direction == .increment ? 1 : -1, film)
                    }
            }
            controls(current, page)
        }
        .foregroundStyle(.white).background(Color(hex: "090F24").ignoresSafeArea())
        .preferredColorScheme(.dark).statusBarHidden()
        .task(id: retry) {
            #if DEBUG
            if PerfProbe.mode == "recaptest" { probe.beginPlayback() }
            #endif
            let art = await RecapArt.prepare(film) { snapshot in
                guard !Task.isCancelled else { return }
                receive(RecapProduction(film: film, art: snapshot))
            }
            guard !Task.isCancelled else { return }
            let finished = RecapProduction(film: film, art: art)
            receive(finished)
            preparing = false
            #if DEBUG
            if PerfProbe.mode == "recaptest" { await probe.inspect(finished) }
            #endif
        }
        .onChange(of: page) { _, _ in commitPending() }
        .onChange(of: running) { _, playing in
            if playing && (page == 0 || page == film.shots.count - 1) { commitPending() }
        }
        .task(id: running) {
            guard running, let film = production?.film else { return }
            var tick = CACurrentMediaTime()
            while !Task.isCancelled && time < film.length {
                do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
                let now = CACurrentMediaTime()
                time = min(film.length, time + min(0.1, now - tick))
                tick = now
                #if DEBUG
                if PerfProbe.mode == "recaptest" { probe.observe(time: time, film: film) }
                #endif
            }
        }
        .task(id: preparing ? nil : requested) {
            guard !preparing, let kind = requested, let production = pending ?? production else { return }
            do {
                let url = try await StoryMovie.make(production, kind: kind) { progress = $0 }
                guard !Task.isCancelled else { try? FileManager.default.removeItem(at: url); return }
                files[kind] = url
                sharing = kind
            } catch { if !Task.isCancelled { failed = true } }
            if !Task.isCancelled { requested = nil; progress = 0 }
        }
        .onChange(of: phase) { _, next in
            if next == .background { requested = nil; progress = 0 }
        }
        .onDisappear {
            for url in files.values { try? FileManager.default.removeItem(at: url) }
            files.removeAll()
        }
        .sheet(item: $sharing) { kind in
            if let url = files[kind] { WorkoutReplayVideoShareSheet(url: url) }
        }
        .alert("Couldn’t prepare your recap", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: { Text("Try again when there’s enough free space.") }
    }

    private var close: some View {
        Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
            .accessibilityLabel("Close recap")
            .accessibilityIdentifier("recap.player")
    }

    private func controls(_ production: RecapProduction, _ page: Int) -> some View {
        let film = production.film
        let last = page == film.shots.count - 1
        return HStack(spacing: 8) {
            Button { advance(-1, film) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 50)
            }.disabled(page == 0 || requested != nil).accessibilityLabel("Previous scene")
            if requested != nil {
                ProgressView(value: progress).tint(.white)
                Button("Cancel") { requested = nil; progress = 0 }.frame(minHeight: 44)
            } else if last {
                if (pending?.art ?? production.art).incomplete {
                    Button("Retry missing artwork") { productionReset() }
                        .frame(maxWidth: .infinity, minHeight: 48)
                } else {
                    Menu {
                        ForEach(RecapExport.allCases) { kind in
                            Button {
                                if files[kind] != nil { sharing = kind }
                                else { requested = kind }
                            } label: { Label(kind.title, systemImage: kind.symbol) }
                        }
                    } label: {
                        Label("Share recap", systemImage: "square.and.arrow.up")
                            .font(HomeV3Font.jersey(22)).foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Color(hex: "FFDC76"), in: PixelRect(cornerRadius: 10))
                    }
                }
            } else {
                Text("\(page + 1) / \(film.shots.count)").font(HomeV3Font.jersey(22)).frame(maxWidth: .infinity)
            }
            Button { advance(1, film) } label: {
                Image(systemName: last ? "arrow.counterclockwise" : "chevron.right").frame(width: 44, height: 50)
            }.accessibilityLabel(last ? "Replay" : "Next scene").disabled(requested != nil)
        }.padding(.horizontal, 14)
    }

    /// A late download must never rewind the story, replace a paused frame,
    /// or swap a transformation halfway through its reveal.
    private func receive(_ update: RecapProduction) {
        let scene = update.film.shots[update.film.index(at: time)].scene
        if production == nil || (running && scene != .hatches && scene != .evolution) {
            production = update
            pending = nil
        } else {
            pending = update
        }
    }

    private func commitPending() {
        guard let pending else { return }
        production = pending
        self.pending = nil
    }

    private func productionReset() {
        time = 0
        paused = false
        for url in files.values { try? FileManager.default.removeItem(at: url) }
        files.removeAll()
        preparing = true
        pending = nil
        production = nil
        retry += 1
    }

    private func advance(_ delta: Int, _ film: MonthFilm) {
        let next = film.index(at: time) + delta
        if next >= film.shots.count { time = 0; paused = false }
        else {
            let shot = film.shots[max(0, next)]
            time = shot.start + (paused ? shot.duration - 0.1 : 0)
        }
    }
}

@MainActor
private enum StoryMovie {
    enum Failure: Error { case writer, frame }
    static func make(_ production: RecapProduction, kind: RecapExport, progress: (Double) -> Void) async throws -> URL {
        let film = production.film
        let url = FileManager.default.temporaryDirectory
            .appending(path: "Nanobeasts-\(kind.rawValue)-\(UUID().uuidString)")
            .appendingPathExtension(kind == .wallpaper ? "png" : "mp4")
        if kind == .wallpaper {
            let render = ImageRenderer(content: FilmFrame(production: production, time: film.length, still: true))
            render.scale = 4
            guard let data = render.uiImage?.pngData() else { throw Failure.frame }
            try data.write(to: url, options: .atomic)
            return url
        }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        defer {
            if writer.status != .completed {
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: url)
            }
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 720, AVVideoHeightKey: 1280,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000]
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 720, kCVPixelBufferHeightKey as String: 1280,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw Failure.writer }
        writer.add(input)
        guard writer.startWriting() else { throw Failure.writer }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Failure.writer }
        let start = kind == .loop ? film.loopStart : 0
        let count = Int((film.length - start) * 24)
        for index in 0..<count {
            try Task.checkCancellation()
            let time = start + Double(index) / 24
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw Failure.writer }
                try await Task.sleep(for: .milliseconds(5))
            }
            try autoreleasepool {
                var dest: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &dest) == kCVReturnSuccess,
                      let dest else { throw Failure.frame }
                CVPixelBufferLockBaseAddress(dest, [])
                defer { CVPixelBufferUnlockBaseAddress(dest, []) }
                let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
                guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(dest), width: 720, height: 1280,
                    bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(dest),
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { throw Failure.frame }
                let renderer = ImageRenderer(content: FilmFrame(production: production, time: time, still: false))
                renderer.scale = 2
                guard let cg = renderer.cgImage else { throw Failure.frame }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 720, height: 1280))
                guard adaptor.append(dest, withPresentationTime: CMTime(value: Int64(index), timescale: 24))
                    else { throw Failure.writer }
            }
            if index.isMultiple(of: 4) { progress(Double(index + 1) / Double(count)) }
            await Task.yield()
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw Failure.writer }
        return url
    }
}
#if DEBUG
/// Explicit local proof run only. During the first pass record display cadence;
/// export after playback so the encoder can't bias the frame measurements.
@MainActor
private final class RecapProbe {
    private let start = CACurrentMediaTime()
    // Aggregate byte counters only. This includes unrelated traffic on the phone,
    // unlike loadedBytes, which includes data read from the art cache.
    private let initialTraffic = RecapProbe.traffic()
    private static func traffic() -> Int64 {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return 0 }
        defer { freeifaddrs(head) }
        var bytes: Int64 = 0
        var entry: UnsafeMutablePointer<ifaddrs>? = head
        while let link = entry {
            let info = link.pointee
            entry = info.ifa_next
            guard info.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = info.ifa_data else { continue }
            let name = String(cString: info.ifa_name)
            guard name == "en0" || name.hasPrefix("pdp_ip") else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            bytes += Int64(stats.ifi_ibytes) + Int64(stats.ifi_obytes)
        }
        return bytes
    }
    private var peak = 0
    private var samples: [Double] = []
    private var end = false
    private var teamStart: Double?
    private var captured = Set<Int>()
    private let output = FileManager.default.temporaryDirectory.appending(path: "monthly-review")
    private func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }

    func observe(time: Double, film: MonthFilm) {
        if samples.isEmpty { PerfProbe.mark("monthly.playing.ms.\(Int((CACurrentMediaTime() - start) * 1000))") }
        samples.append(CACurrentMediaTime())
        peak = max(peak, footprint())
        if teamStart == nil && time >= film.finale.start { teamStart = CACurrentMediaTime() }
        end = time >= film.length
        let index = film.index(at: time)
        if ProcessInfo.processInfo.environment["NANOBEASTS_MONTHLY_SCREENS"] == "1",
           time - film.shots[index].start > film.shots[index].duration * 0.79,
           captured.insert(index).inserted,
           let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
           let window = scene.windows.first(where: \.isKeyWindow) {
            let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
            let data = renderer.jpegData(withCompressionQuality: 0.93) { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            try? data.write(to: output.appending(path: "screen-\(index).jpg"))
        }
    }

    private let clock = PerfFrameClock()

    func beginPlayback() {
        for i in 0..<5 { try? FileManager.default.removeItem(at: output.appending(path: "screen-\(i).jpg")) }
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        clock.start()
    }

    func inspect(_ production: RecapProduction) async {
        let loaded = CACurrentMediaTime()
        let begin = samples.first ?? loaded
        let art = production.art
        let film = production.film
        let full = art.idles.values.filter { $0.frames.count > 1 }.count
        PerfProbe.mark("monthly.loaded.ms.\(Int((loaded-start)*1000)).assetsBytes.\(art.loadedBytes).idles.\(full).clips.\(art.clips.count).maps.\(art.backgrounds.count).missing.\(art.incomplete).memoryMB.\(footprint()).thermal.\(ProcessInfo.processInfo.thermalState.rawValue)")
        PerfProbe.mark("monthly.deviceTrafficDelta.\(Self.traffic() - initialTraffic)")
        while !end && CACurrentMediaTime() - begin < film.length + 1 && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let finish = CACurrentMediaTime()
        let updates = zip(samples.dropFirst(), samples).map { ($0 - $1) * 1000 }.sorted()
        if !updates.isEmpty {
            PerfLog.shared.write(["event": "monthly.clock", "updates": updates.count,
                                  "p95_ms": updates[updates.count * 95 / 100], "worst_ms": updates.last ?? 0])
        }
        PerfLog.shared.write(["event": "monthly.play", "all": clock.stats(from: begin, to: finish),
                              "team": clock.stats(from: teamStart ?? begin, to: finish), "peakMiB": peak])
        for kind in [RecapExport.wallpaper, .story, .loop] {
            let before = CACurrentMediaTime()
            do {
                let url = try await StoryMovie.make(production, kind: kind) { _ in self.peak = max(self.peak, self.footprint()) }
                let target = output.appending(path: kind.rawValue).appendingPathExtension(url.pathExtension)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: url, to: target)
                PerfProbe.mark("monthly.\(kind.rawValue).ms.\(Int((CACurrentMediaTime()-before)*1000)).peakMiB.\(peak).thermal.\(ProcessInfo.processInfo.thermalState.rawValue)")
            } catch { PerfProbe.mark("monthly.failed.\(error)"); return }
        }
        PerfProbe.mark("monthly.ready")
    }
}
#endif
