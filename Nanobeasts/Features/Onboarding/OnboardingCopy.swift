import Foundation

/// Outcome-led copy, grounded in the user's goal and the app's walking loop.
struct OnboardingCopy {
    let paywallHeadline: String
    var paywallDetail: String
    let planHeadline: String
    var planDetail: String
    var paywallBenefits: [Benefit]
    var motivation: WalkingMotivation? = nil
    var secondaryMotivations: [WalkingMotivation] = []

    static let transition = String(localized: "That’s everything. Let’s put your walking plan together.")
    static let seePlan = String(localized: "Build my plan")
    static let meetStarter = String(localized: "Commit to your goal")
    static let eggDetail = String(localized: "Press and hold the egg to make your promise.")
    static let eggInstruction = String(localized: "Hold the egg for 2 seconds")
    static let eggConfirmed = String(localized: "Your goal. Your commitment.")
    static let targetNote = String(localized: "Adjust anytime in Settings.")

    struct Benefit: Identifiable {
        let symbol: String
        let title: String
        var detail: String = ""
        var id: String { symbol }
    }

    /// Keep the chosen outcome first; explain the obstacle through a real mechanism.
    func planOpening(blockers: Set<String>) -> (headline: String, detail: String) {
        if blockers.contains("Walking feels boring") {
            let detail = motivation == .weight || motivation == .fitness
                ? String(localized: "Here’s how we’ll help you add calorie-burning walks and turn them into a creature-collection adventure.")
                : String(localized: "Here’s how we’ll turn everyday walking into a creature-collection adventure you want to keep playing.")
            return (planHeadline, detail)
        }
        return (planHeadline, planDetail)
    }

    func commitmentPromise(name: String) -> String {
        let firstName = name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        let opening = firstName.isEmpty || firstName.caseInsensitiveCompare("Researcher") == .orderedSame
            ? String(localized: "I promise") : String(localized: "I, \(firstName), promise")
        let goal: String = switch motivation {
        case .weight: String(localized: "lose weight")
        case .fitness: String(localized: "lose fat and keep muscle")
        case .habit: String(localized: "build a daily walking habit")
        case .collection: String(localized: "grow my Nanobeasts collection")
        case nil: String(localized: "work toward my goals")
        }
        return String(localized: "\(opening) to walk more to \(goal).")
    }

    /// Connect the user's chosen outcome to Nano's Field Dex research.
    var researchInvitation: String {
        let purpose: String = switch motivation {
        case .weight:
            String(localized: "You want to walk more to lose weight.")
        case .fitness:
            String(localized: "You want to walk more to lose fat and keep muscle.")
        case .habit:
            String(localized: "You want to make walking a daily habit.")
        case .collection:
            String(localized: "You want to walk more and collect Nanobeasts.")
        case nil:
            String(localized: "You want to walk more toward your goals.")
        }
        return String(localized: "\(purpose) As your Nanobeasts evolve, you’ll unlock Field Dex entries that help my research.")
    }

    var comparisonTitle: String {
        switch motivation {
        case .weight: String(localized: "Here’s you in 30 days")
        case .fitness: String(localized: "Your next 30 days")
        case .habit: String(localized: "Watch walking become routine")
        case .collection: String(localized: "Your first month of discoveries")
        case nil: String(localized: "Here’s you in 30 days")
        }
    }

    var comparisonDetail: String { String(localized: "Within weeks, you’ll see and feel the difference.") }

    /// Body-focused goals lead the long-term projection with the energy estimate.
    var emphasizesBody: Bool { motivation == .weight || motivation == .fitness }

    var paywallAccent: String {
        switch motivation {
        case .weight: String(localized: "your weight goal")
        case .fitness: String(localized: "your momentum")
        case .habit: String(localized: "your everyday")
        case .collection: String(localized: "new discoveries")
        case nil: String(localized: "come to life")
        }
    }

    func personalizedPaywallHeadline(name: String) -> String {
        let firstName = name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        guard !firstName.isEmpty, firstName.caseInsensitiveCompare("Researcher") != .orderedSame else {
            return paywallHeadline
        }
        return String(localized: "\(firstName), \(paywallHeadline.prefix(1).lowercased())\(paywallHeadline.dropFirst())")
    }

    static func forGoals(_ goals: Set<String>, primaryGoal: String? = nil,
                         blockers: Set<String> = []) -> Self {
        let selection = WalkingGoalSelection(values: goals, preferred: primaryGoal)
        // Only the user's explicit main goal can lead a multi-goal selection.
        var copy: Self = switch selection.primary {
        case .weight:
            Self(paywallHeadline: String(localized: "Evolve your habits. Walk toward your weight goal."),
                paywallDetail: String(localized: "Make each walk a step toward your weight goal. Keep hatching and evolving creatures as you go."),
                planHeadline: String(localized: "Small walks. A step toward the body you want."),
                planDetail: String(localized: "Build a walking routine that supports your weight goal, with visible progress and a reason to keep going."),
                paywallBenefits: [
                    .init(symbol: "figure.walk", title: String(localized: "Burn more calories with daily walks"), detail: String(localized: "A personal step target helps you add movement to each day.")),
                    .init(symbol: "chart.xyaxis.line", title: String(localized: "Track progress beyond the scale"), detail: String(localized: "See your steps and estimated calories burned on recorded walks.")),
                    .init(symbol: "pawprint.fill", title: String(localized: "Make it easier to keep going"), detail: String(localized: "Grow creatures with every walk you take toward your weight-loss goal."))])
        case .fitness:
            Self(paywallHeadline: String(localized: "Evolve your routine. Find your momentum."),
                paywallDetail: String(localized: "Keep walking alongside your strength training, and turn those steps into new hatches and evolutions."),
                planHeadline: String(localized: "Make walking part of a stronger routine."),
                planDetail: String(localized: "Keep your strength routine and add walks toward your body-composition goal. Your daily target gives you a place to start."),
                paywallBenefits: [
                    .init(symbol: "figure.walk", title: String(localized: "Add calorie-burning walks between workouts"), detail: String(localized: "Your adjustable step target fits alongside your existing strength training.")),
                    .init(symbol: "chart.xyaxis.line", title: String(localized: "See what your walks burn"), detail: String(localized: "Record time, distance, and estimated active calories with each workout.")),
                    .init(symbol: "pawprint.fill", title: String(localized: "Build your routine toward a leaner body"), detail: String(localized: "Your steps grow creatures as you work toward the body you want."))])
        case .habit:
            Self(paywallHeadline: String(localized: "Evolve your habits. Change your everyday."),
                paywallDetail: String(localized: "Keep your walking habit growing, with new creatures and evolutions to look forward to."),
                planHeadline: String(localized: "Make tomorrow’s walk something to look forward to."),
                planDetail: String(localized: "Start with a target that fits your routine. See your consistency grow, one day and one creature at a time."),
                paywallBenefits: [
                    .init(symbol: "figure.walk", title: String(localized: "Build from your current routine"), detail: String(localized: "Your personal daily step target starts from your current activity.")),
                    .init(symbol: "chart.xyaxis.line", title: String(localized: "See the days you show up"), detail: String(localized: "A weekly calendar and streaks make your consistency visible.")),
                    .init(symbol: "pawprint.fill", title: String(localized: "Look forward to tomorrow’s walk"), detail: String(localized: "Your steps hatch and evolve creatures as your walking habit grows."))])
        case .collection:
            Self(paywallHeadline: String(localized: "Real steps. A world of new discoveries."),
                paywallDetail: String(localized: "Keep hatching, evolving, and discovering new creatures as your daily steps add up."),
                planHeadline: String(localized: "Your next discovery starts with a walk."),
                planDetail: String(localized: "We’ll turn your daily steps into hatching, evolution, and new entries in your Field Dex."),
                paywallBenefits: [
                    .init(symbol: "figure.walk", title: String(localized: "Walk your way to new creatures"), detail: String(localized: "Reach step milestones to hatch eggs and evolve your Nanobeasts.")),
                    .init(symbol: "chart.xyaxis.line", title: String(localized: "See your collection fill up"), detail: String(localized: "Your Field Dex records each species you unlock through walking.")),
                    .init(symbol: "pawprint.fill", title: String(localized: "Take your creature on an adventure"), detail: String(localized: "Paint your streets together, then share your route replay and stats."))])
        case nil:
            Self(paywallHeadline: String(localized: "Evolve your habits. Watch progress come to life."),
                paywallDetail: String(localized: "Keep the adventure going. Turn your daily steps into new hatches and evolutions."),
                planHeadline: String(localized: "Small steps. Something to look forward to."),
                planDetail: String(localized: "We’ll set a daily target, track your walks, and turn your steps into a creature-collection adventure."),
                paywallBenefits: [
                    .init(symbol: "figure.walk", title: String(localized: "Start with a target built for you"), detail: String(localized: "Your daily step goal starts from your current walking routine.")),
                    .init(symbol: "chart.xyaxis.line", title: String(localized: "See the walking you’re getting done"), detail: String(localized: "Track daily steps, workout distance, and estimated calories burned.")),
                    .init(symbol: "pawprint.fill", title: String(localized: "Give tomorrow’s walk a purpose"), detail: String(localized: "Hatch and evolve creatures as your daily steps add up."))])
        }
        copy.motivation = selection.primary
        copy.secondaryMotivations = selection.secondary
        copy.includeSecondaryGoals()
        copy.includeBlockers(blockers)
        return copy
    }

    private mutating func includeSecondaryGoals() {
        if motivation == .weight, secondaryMotivations.contains(.fitness) {
            planDetail = String(localized: "Keep your strength training. We’ll help you add calorie-burning walks and make them easier to repeat.")
            paywallBenefits[0].detail = String(localized: "An adjustable walking target adds movement alongside your strength training.")
        }
        if motivation == .collection, secondaryMotivations.contains(.habit) {
            paywallBenefits[2] = .init(symbol: "pawprint.fill", title: String(localized: "Make adventure a daily habit"), detail: String(localized: "Grow creatures with your steps and build streaks for daily goals."))
        }
    }

    private mutating func includeBlockers(_ blockers: Set<String>) {
        // Three stable roles: goal mechanism, evidence, and the obstacle to repeating it.
        // Several obstacles shape these rows together instead of adding more rows.
        let missesProgress = blockers.contains("No way to track progress")
        let impatient = blockers.contains("Don’t see results fast enough")
        let forgets = blockers.contains("Forget to move")
        if missesProgress || impatient {
            let title = motivation == .weight ? String(localized: "Track progress beyond the scale")
                : impatient ? String(localized: "See the effort you put in today") : String(localized: "Know whether you’re walking more")
            paywallBenefits[1] = .init(symbol: "chart.xyaxis.line", title: title,
                detail: String(localized: "Daily steps and weekly trends make your effort visible from day one."))
        } else if forgets {
            paywallBenefits[1] = .init(symbol: "chart.xyaxis.line", title: String(localized: "Keep your steps on your Home Screen"),
                detail: String(localized: "Add a Nanobeasts widget to check your steps without opening the app."))
        }
        if blockers.contains("Walking feels boring") {
            let gameIndex = motivation == .collection ? 0 : 2
            paywallBenefits[gameIndex] = .init(symbol: paywallBenefits[gameIndex].symbol,
                title: String(localized: "Turn boring walks into an adventure"),
                detail: motivation == .weight || motivation == .fitness
                    ? String(localized: "Grow Nanobeasts while you walk toward the body you want.")
                    : String(localized: "Hatch and evolve Nanobeasts with your steps, so walking feels like playing."))
        } else if blockers.contains("Hard to stay consistent") {
            paywallBenefits[2] = .init(symbol: "pawprint.fill", title: String(localized: "Keep going when motivation fades"),
                detail: motivation == .fitness
                    ? String(localized: "Grow creatures as you build a walking routine for a leaner body.")
                    : motivation == .weight
                    ? String(localized: "Grow creatures as you build the walking habit behind your weight-loss goal.")
                    : String(localized: "Daily-goal streaks and creature milestones give repeat walks something to earn."))
        }
    }
}
