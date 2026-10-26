import Foundation

struct CreatureCatalog: Decodable, Sendable {
    let families: [CreatureFamily]
    /// Every hatched form in Dex order. Stored, since screens read it on every render.
    let creatureStages: [CreatureStage]
    private let dexIndexByID: [String: Int]
    private let familyIndexByID: [String: Int]

    enum CodingKeys: String, CodingKey {
        case families = "evolution_families"
    }

    init(families: [CreatureFamily]) {
        self.families = families
        creatureStages = families.flatMap(\.stages).filter { $0.stage > 0 }
        dexIndexByID = Dictionary(creatureStages.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        familyIndexByID = Dictionary(families.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(families: try container.decode([CreatureFamily].self, forKey: .families))
    }

    /// The form's 1-based position in the Dex.
    func dexNumber(of stage: CreatureStage) -> Int? {
        guard let index = dexIndexByID[stage.id], creatureStages[index] == stage else {
            return creatureStages.firstIndex(of: stage).map { $0 + 1 }
        }
        return index + 1
    }

    func family(id: String) -> CreatureFamily? {
        familyIndexByID[id].map { families[$0] }
    }

    /// Full lifecycle cost per true evolution across species that can evolve.
    /// Includes hatching and maturity; neither is counted as an evolution.
    var averageStepsPerEvolution: Int? {
        var steps = 0
        var evolutions = 0
        for (index, family) in families.enumerated() {
            let count = zip(family.stages, family.stages.dropFirst()).filter { !$0.0.isEgg }.count
            guard count > 0 else { continue }
            steps += family.stages.reduce(0) { $0 + CreatureProgressionRules.steps(familyIndex: index, stage: $1.stage) }
            evolutions += count
        }
        guard evolutions > 0 else { return nil }
        return Int(ceil(Double(steps) / Double(evolutions)))
    }

    static func load() -> CreatureCatalog {
        guard
            let url = Bundle.main.url(forResource: "creatures-by-family", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let catalog = try? JSONDecoder().decode(CreatureCatalog.self, from: data),
            !catalog.families.isEmpty
        else {
            return .fallback
        }
        return catalog
    }

    static let fallback = CreatureCatalog(families: [
        CreatureFamily(
            id: "tutorial-family-000",
            name: String(localized: "Tutoria Line"),
            stages: [
                CreatureStage(
                    familyID: "tutorial-family-000",
                    name: "Tutoria Egg",
                    imageKey: "tutorial-egg-stage-0-modern",
                    stage: 0,
                    types: ["Normal"],
                    description: String(localized: "A special egg given to new researchers.")
                ),
                CreatureStage(
                    familyID: "tutorial-family-000",
                    name: "Tutoria",
                    imageKey: "tutorial-stage-1-modern",
                    stage: 1,
                    types: ["Normal"],
                    description: String(localized: "A friendly first companion for every Nanobeast researcher.")
                )
            ]
        )
    ])
}

/// Shared by actual progression and the onboarding challenge estimate.
enum CreatureProgressionRules {
    static func steps(familyIndex: Int, stage: Int) -> Int {
        if familyIndex == 0 { return stage == 0 ? 250 : 500 }
        let base = 10_000 + 1_500 * max(familyIndex - 1, 0)
        let multiplier: Double = switch min(max(stage, 0), 3) {
        case 0: 0.30
        case 1: 0.55
        case 2: 0.75
        default: 1
        }
        let rounded = Int((Double(base) * multiplier / 100).rounded()) * 100
        return min(max(rounded, 500), 15_000)
    }
}

struct CreatureFamily: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let stages: [CreatureStage]

    enum CodingKeys: String, CodingKey {
        case id = "evolution_family_id"
        case name = "family_name"
        case stages
    }

    init(id: String, name: String, stages: [CreatureStage]) {
        self.id = id
        self.name = name
        self.stages = stages.map {
            CreatureStage(
                familyID: id,
                name: $0.name,
                imageKey: $0.imageKey,
                stage: $0.stage,
                types: $0.types,
                description: $0.description
            )
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decode(String.self, forKey: .id)
        id = decodedID
        name = try container.decode(String.self, forKey: .name)
        let rawStages = try container.decode([RawCreatureStage].self, forKey: .stages)
        stages = rawStages.map {
            CreatureStage(
                familyID: decodedID,
                name: $0.name,
                imageKey: $0.imageKey,
                stage: $0.stage,
                types: $0.types,
                description: $0.description
            )
        }
    }
}

private struct RawCreatureStage: Decodable {
    let name: String
    let imageKey: String
    let stage: Int
    let types: [String]
    let description: String

    enum CodingKeys: String, CodingKey {
        case name
        case imageKey = "image_key"
        case stage
        case types
        case description
    }
}

struct CreatureStage: Identifiable, Hashable, Sendable {
    /// Stored, not computed: discovery checks and lists compare it constantly.
    let id: String
    let familyID: String
    let name: String
    let imageKey: String
    let stage: Int
    let types: [String]
    let description: String

    init(familyID: String, name: String, imageKey: String, stage: Int, types: [String], description: String) {
        id = "\(familyID)-\(stage)-\(imageKey)"
        self.familyID = familyID
        self.name = name
        self.imageKey = imageKey
        self.stage = stage
        self.types = types
        self.description = description
    }

    var isEgg: Bool {
        stage == 0
    }
}

struct DailyStepRecord: Identifiable, Hashable, Codable, Sendable {
    let day: Date
    let steps: Int

    var id: Date { day }
}

struct HourlyStepRecord: Identifiable, Hashable, Codable, Sendable {
    let start: Date
    let steps: Int

    var id: Date { start }
}

struct DailyGoalRecord: Identifiable, Hashable, Codable, Sendable {
    let day: Date
    let goal: Int

    var id: Date { day }
}

enum CreatureDiscoveryKind: String, Codable, Hashable, Sendable {
    case eggAcquired
    case hatch
    case evolution
    case maturity

    var title: String {
        switch self {
        case .eggAcquired: String(localized: "EGG ACQUIRED")
        case .hatch: String(localized: "HATCHED")
        case .evolution: String(localized: "EVOLVED")
        case .maturity: String(localized: "FULL MATURITY")
        }
    }

    var symbol: String {
        switch self {
        case .eggAcquired: "gift.fill"
        case .hatch: "sparkles"
        case .evolution: "flask.fill"
        case .maturity: "crown.fill"
        }
    }
}

struct CreatureDiscoveryEvent: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let kind: CreatureDiscoveryKind
    let familyID: String
    let name: String
    let imageKey: String
    let stage: Int
    let types: [String]
    let description: String

    init(stage: CreatureStage, kind: CreatureDiscoveryKind, timestamp: Date = Date()) {
        id = UUID()
        self.timestamp = timestamp
        self.kind = kind
        familyID = stage.familyID
        name = stage.name
        imageKey = stage.imageKey
        self.stage = stage.stage
        types = stage.types
        description = stage.description
    }

    var creatureStage: CreatureStage {
        CreatureStage(
            familyID: familyID,
            name: name,
            imageKey: imageKey,
            stage: stage,
            types: types,
            description: description
        )
    }
}

enum HealthConnectionState: Equatable, Sendable {
    case notRequested
    case connecting
    case connected
    case unavailable
    case failed(String)

    var title: String {
        switch self {
        case .notRequested: String(localized: "Not connected")
        case .connecting: String(localized: "Connecting…")
        case .connected: String(localized: "Apple Health connected")
        case .unavailable: String(localized: "Health data unavailable")
        case .failed: String(localized: "Sync needs attention")
        }
    }
}

extension CreatureCatalog {
    /// Hatched and evolved forms in Field Dex order. Eggs are how you get a
    /// creature, so they cost steps but are not counted as discoveries.
    var discoveredCreatures: [CreatureStage] {
        families.flatMap { family in
            family.stages.sorted { $0.stage < $1.stage }.dropFirst()
        }
    }

    /// Cumulative steps needed to discover each creature in `discoveredCreatures`,
    /// using the same thresholds as live progression.
    var discoveryStepCosts: [Int] {
        var total = 0
        var costs: [Int] = []
        for (index, family) in families.enumerated() {
            let stages = family.stages.sorted { $0.stage < $1.stage }
            for (position, stage) in stages.enumerated() {
                total += CreatureProgressionRules.steps(familyIndex: index, stage: stage.stage)
                if position + 1 < stages.count { costs.append(total) }
            }
        }
        return costs
    }
}

extension CreatureStage {
    /// Lore from creatures-by-family.json, translated through Creatures.xcstrings
    /// (keyed by image key). Names stay the same in every language.
    var localizedDescription: String {
        Bundle.main.localizedString(forKey: imageKey, value: description, table: "Creatures")
    }
}
