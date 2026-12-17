import Observation
import SwiftUI

/// What the HUD draws. The scene writes it about ten times a second, and
/// immediately for level-ups, toasts and the end of a run.
@Observable
final class PlayHardSession {
    struct Slot: Identifiable, Equatable {
        let id: String
        let symbol: String
        let color: Color
        let level: Int
        let maxLevel: Int
        var evolved = false
        /// The path name once the move has split at Lv 4.
        var path: String?
    }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let color: Color
    }

    enum ChoiceKind: Equatable {
        case move(String)
        case item(PlayHardItemKind)
        /// A maxed move whose recipe item is held turns into its evolved form.
        case evolve(String)
        /// Small stacking boosts once nothing else is left to level.
        case bonus(PlayHardBonus)
        /// Path 1 or 2 for a move that just reached its branching level.
        case path(String, Int)
        case heal
    }

    struct Choice: Identifiable, Equatable {
        let id = UUID()
        let kind: ChoiceKind
        let title: String
        let detail: String
        let symbol: String
        let color: Color
        /// The level this choice brings it to; 1 for something new.
        let level: Int
        let isNew: Bool
        /// Rare picks give two levels at once.
        let isRare: Bool
        let tag: String?
    }

    struct Offer: Equatable {
        let title: String
        let choices: [Choice]
        let allowsReroll: Bool
        /// Shiny level-ups let you take two of the cards.
        var isShiny = false
        /// The queued reward can be for a level below the current HUD level.
        var awardedLevel: Int? = nil
    }

    let fighter: PlayHardFighter

    var hp: Double = 100
    var maxHP: Double = 100
    var level = 1
    var xpFraction: Double = 0
    var seconds: Double = 0
    var kills = 0
    var moves: [Slot] = []
    var items: [Slot] = []
    var formIndex = 0
    var specialReady: Double = 1
    var dashReady: Double = 1
    var bossName: String?
    var bossFraction: Double = 0
    var toasts: [Toast] = []
    var offer: Offer?
    var rerolls = 2
    var result: PlayHardResult?
    var evolutionName: String?
    var lastHit: String?
    var showsPauseMenu = false
    /// Minimap dots around the player, -1...1 on each axis.
    var radar: [RadarDot] = []

    struct RadarDot: Equatable {
        enum Kind { case foe, boss, prize }
        let x: Double
        let y: Double
        let kind: Kind
    }

    init(fighter: PlayHardFighter) {
        self.fighter = fighter
    }

    var form: CreatureStage { fighter.forms[min(formIndex, fighter.forms.count - 1)] }

    var clock: String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    func toast(_ text: String, color: Color = .white) {
        guard !toasts.contains(where: { $0.text == text }) else { return }
        let toast = Toast(text: text, color: color)
        toasts.append(toast)
        if toasts.count > 3 { toasts.removeFirst(toasts.count - 3) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            self?.toasts.removeAll { $0.id == toast.id }
        }
    }
}

/// Stacking boosts offered when every move and item is maxed.
enum PlayHardBonus: String, Equatable, CaseIterable {
    case might, vigor, haste, reach

    var title: String {
        switch self {
        case .might: "Might"
        case .vigor: "Vigor"
        case .haste: "Haste"
        case .reach: "Reach"
        }
    }

    var detail: String {
        switch self {
        case .might: "+6% damage to all moves"
        case .vigor: "+15 max HP and heal 15"
        case .haste: "Moves recharge 5% faster"
        case .reach: "+6% attack size"
        }
    }

    var symbol: String {
        switch self {
        case .might: "flame.circle.fill"
        case .vigor: "heart.circle.fill"
        case .haste: "timer"
        case .reach: "circle.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .might: Color(red: 1.0, green: 0.45, blue: 0.3)
        case .vigor: Color(red: 0.4, green: 0.9, blue: 0.5)
        case .haste: Color(red: 1.0, green: 0.85, blue: 0.3)
        case .reach: Color(red: 0.7, green: 0.55, blue: 1.0)
        }
    }
}
