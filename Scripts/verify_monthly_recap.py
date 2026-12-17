#!/usr/bin/env python3
"""Exercise the production monthly archive with synthetic calendar and discovery histories."""
from pathlib import Path
import subprocess
import json
import re
import tempfile

root = Path(__file__).resolve().parents[1]
models = root / 'Nanobeasts/Models'
app_store = (models / 'AppStore.swift').read_text()
units = app_store[app_store.index('enum DistanceUnitPreference:'):app_store.index('@MainActor\n@Observable\nfinal class AppStore')]
engine = root / 'Nanobeasts/Features/Stats/StatsInsightEngine.swift'
# Check source identities against R2 fallbacks and all 100 transparent effects.
resources = root / 'Nanobeasts/Resources'
manifest = json.loads((resources / 'home-v3-manifest.json').read_text())
retro = json.loads((root / 'AppStoreReview/R2-1.1.json').read_text())['Retro.plist']['assets']
sprites = [*manifest['creatures'].values(), *manifest['eggs'].values()]
for entry in sprites:
    slug = re.sub('[^a-z0-9]+', '-', entry['name'].lower()).strip('-')
    assert f'pixel-{slug}' in retro, entry['name']
for key in ('starfall-summit', 'overgrown-ruins', 'wildflower-meadow'):
    assert f'habitat-{key}' in retro
for family in json.loads((resources / 'creatures-by-family.json').read_text())['evolution_families']:
    stages = family['stages']
    for prev, stage in zip(stages, stages[1:]):
        key = lambda x: ''.join(c for c in x['name'].lower() if c.isalpha())
        slug = key(stage) + '-hatch' if prev['stage'] == 0 else key(prev) + '-' + key(stage) + '-evo'
        clip = manifest['transitions'][slug]
        assert clip['clip'].endswith('.webp') and 0 < clip['blastAt'] < clip['seconds'], slug
print(f"Verified {len(sprites)} R2 sprites and {len(manifest['transitions'])} transition records")
# Exercise the real edit without booting iOS. Only the habitat lookup is stubbed.
story = (engine.parent / 'StatsRecapStory.swift').read_text()
plan = story[story.index('private struct MonthFilm:'):story.index('private extension RecapDiscovery')]
plan = plan.replace('private struct MonthFilm:', 'struct MonthFilm:')
plan += """
enum HomeV3 {
    struct Creature { let habitat: String }
    struct Placement { let creature: Creature }
    static func placement(for stage: CreatureStage) -> Placement? { nil }
}
"""
# Use the player’s own running and seek functions with synthetic lifecycle events.
start = story.index('    private var running: Bool')
clock = story[start:story.index('\n    }', start) + len('\n    }')] + '\n'
updates = story[story.index('    private func receive('):story.index('    private func productionReset(')]
advance = story[story.index('    private func advance('):story.index('\n}', story.index('    private func advance('))]
plan += """
final class StoryControls {
    enum Phase { case active, inactive, background }
    final class RecapProduction {
        let film: MonthFilm
        init(film: MonthFilm) { self.film = film }
    }
    var paused = false, still = false
    var requested: Int?, sharing: Int?
    var time = 0.0
    var phase = Phase.active
    var production: RecapProduction?, pending: RecapProduction?
""" + clock.replace('private var running', 'var running') + (updates + advance).replace('private func ', 'func ') + "\n}\n"
checks = r'''
var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ label: String) {
    precondition(condition(), label)
    checks += 1
}
let calendar = Calendar.autoupdatingCurrent
func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}
let today = date(2026, 1, 19, 12)
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let catalog = try JSONDecoder().decode(CreatureCatalog.self, from: Data(contentsOf: url))
let family = catalog.families.first { $0.stages.count == 4 }!.stages
func event(_ stage: CreatureStage, _ kind: CreatureDiscoveryKind, _ date: Date) -> CreatureDiscoveryEvent {
    CreatureDiscoveryEvent(stage: stage, kind: kind, timestamp: date)
}
func archive(_ records: [DailyStepRecord] = [], journey: [DailyStepRecord] = [],
             events: [CreatureDiscoveryEvent] = [], goals: [DailyGoalRecord] = [],
             unit: DistanceUnitPreference = .kilometers) -> [MonthRecap] {
    // These hidden recording offsets must have no effect on a shareable recap.
    let preview = DailyStepRecord(day: today, steps: 999_999)
    return StatsInsights(input: .init(
        records: records, journeyRecords: journey + [preview], recordedJourney: journey,
        catalog: catalog, hourly: [], todaySteps: preview.steps, dailyGoal: 8000,
        goalHistory: goals, journeyDayCount: journey.count, journeyRangeLabel: "test",
        discoveries: events, distanceUnit: unit, now: today)).recaps
}
check(archive().isEmpty, "Empty history, no synthetic preview")
let dec = date(2025, 12, 31, 23)
let jan = date(2026, 1, 1)
let egg = event(family[0], .eggAcquired, dec)
let hatch = event(family[1], .hatch, jan)
let evolution = event(family[2], .evolution, date(2026, 1, 10))
let final = event(family[3], .evolution, date(2026, 1, 13))
let maturity = event(family[3], .maturity, date(2026, 1, 15))
let repeatHatch = event(family[1], .hatch, today)
let future = event(family[2], .evolution, date(2026, 1, 19, 13))
let months = archive(events: [evolution, repeatHatch, egg, future, maturity, final, hatch])
check(months.map(\.month) == [jan, date(2025, 12, 1)], "Older months survive the seventh and a year boundary")
check(months[1].team.isEmpty && months[1].discoveries.count == 1, "Collected egg never credited as a hatch")
check(months[1].best == nil && !months[1].isInProgress && months[1].isPartial, "Event-only month")
let current = months[0]
check(current.isInProgress && current.isPartial && current.dayCount == 19, "Current month through today")
check(current.discoveries.map(\.id) == [hatch.id, evolution.id, final.id, maturity.id, repeatHatch.id],
      "Chronological repeated events preserved and future events excluded")
check(current.team == Array(family.dropFirst()), "Repeated forms and maturity occupy one place each")
check(current.discoveries.map(\.previousStage) == [family[0], family[1], family[2], nil, family[0]],
      "Egg matched across months, evolution matched within family, maturity has no transformation")
check(current.evolutionCount == 2 && current.newForms.count == 4, "Maturity never inflates an evolution count")
check(archive(events: [maturity])[0].team == [family[3]], "Solo maturity is a team milestone")
check(archive(events: [hatch])[0].team == [family[1]], "Solo hatch")
let legacy = CreatureStage(familyID: "unknown", name: "Legacy", imageKey: "missing", stage: 1,
                           types: [], description: "")
let unknown = archive(events: [event(legacy, .hatch, jan)])[0]
check(unknown.team == [legacy] && unknown.discoveries[0].previousStage == nil, "Missing art or catalog entry preserves identity")
let busy = catalog.creatureStages.map { event($0, $0.stage == 1 ? .hatch : .evolution, jan) }
let crowded = archive(events: busy)[0]
check(crowded.team == catalog.creatureStages, "All forms, including equal-time records in stable order")
check(crowded.discoveries.allSatisfy { $0.previousStage?.stage == $0.stage.stage - 1 &&
    $0.previousStage?.familyID == $0.stage.familyID }, "Every real catalog transition")
let old = DailyStepRecord(day: date(2023, 4, 2), steps: 1200)
let early = DailyStepRecord(day: date(2022, 6, 2), steps: 9000)
let source = DailyStepRecord(day: jan, steps: 9000)
let updated = DailyStepRecord(day: jan, steps: 8100)
let data = archive([early, source, DailyStepRecord(day: date(2026, 2, 1), steps: 123)],
                   journey: [old, updated], goals: [.init(day: jan, goal: 8000)])
check(data.map(\.totalSteps) == [8100, 1200, 9000], "Out-of-window journey retained, overlapping totals counted once")
check(data[0].team.isEmpty && data[0].best?.steps == 8100, "Activity-only month, no borrowed companion")
check(data.last?.goalDays == 0, "Imported activity before goal history earns no goals")
check(data[0].distance == DistanceUnitPreference.kilometers.value(forSteps: 8100), "Kilometers")
check(archive([source], unit: .miles)[0].distance == DistanceUnitPreference.miles.value(forSteps: 9000), "Miles")
func days(_ year: Int, _ month: Int, _ steps: Int) -> [DailyStepRecord] {
    calendar.range(of: .day, in: .month, for: date(year, month, 1))!.map {
        DailyStepRecord(day: date(year, month, $0), steps: steps)
    }
}
let november = days(2025, 11, 8000)
let december = days(2025, 12, 10000)
let full = archive(november + december + [source])
check(full[0].previousMonthDelta == nil, "Current month cannot compare with a complete month")
check(full[1].previousMonthDelta == 25 && !full[1].isPartial, "Compare average days across unequal month lengths")
check(archive(Array(november.dropFirst()) + december)[0].previousMonthDelta == nil, "No partial comparison baseline")
check(archive(november + december.dropLast())[0].previousMonthDelta == nil, "No partial comparison result")
check(archive(days(2025, 10, 8000) + december)[0].previousMonthDelta == nil, "No comparison over a missing month")
let leap = days(2024, 2, 9000)
let changed = archive(leap + days(2024, 3, 9000).filter { $0.day != date(2024, 3, 16) },
    goals: [.init(day: date(2024, 2, 1), goal: 7000), .init(day: date(2024, 2, 11), goal: 10000),
            .init(day: date(2024, 3, 1), goal: 8000)])
check(changed[1].dayCount == 29 && changed[1].goalDays == 10 && changed[1].longestGoalStreak == 10,
      "Leap year and historical goal changes")
check(changed[0].goalDays == 30 && changed[0].longestGoalStreak == 15, "Missing day breaks streak across DST")
func film(_ month: MonthRecap) -> MonthFilm { MonthFilm(recap: month, unit: .kilometers) }
let noCast = film(data[0])
check(noCast.hero == nil && noCast.shots.map(\.scene) == [.memory, .trail, .team], "Empty scenes skipped, no false attribution")
check(film(months[1]).eggsOnly && film(months[1]).stages == [family[0]], "Acquisition alone never shows a hatch")
let earned = film(current)
check(earned.stages.count == 3 && earned.hatches.count == 2, "Repeated hatches stay events, one place per form")
check(earned.evolution?.stage == family[3] && earned.evolution?.previousStage == family[2], "Featured transformation is real")
check(!earned.shots.map(\.scene).contains(.trail), "No chart with missing days and zero steps")
let mixed = film(archive(november + december + [source], events: busy)[0])
check(mixed.revealDuration > noCast.revealDuration && mixed.lead?.id == mixed.evolution?.stage.id, "Busy teams carry the hero into a longer entrance")
check(mixed.stages.count == catalog.creatureStages.count, "Full lineup in film")
check(mixed.shots.map(\.scene) == [.memory, .trail, .hatches, .evolution, .team], "Full story path")
check(mixed.hatches.count == catalog.creatureStages.filter { $0.stage == 1 }.count, "Every shell gets a reveal")
for edit in [mixed, noCast, earned, film(unknown), film(months[1])] {
    check(edit.length <= 25 && edit.loopStart - edit.finale.start == edit.revealDuration, "Bounded runtime with pullback")
    check(edit.index(at: edit.length) == edit.shots.count - 1, "Boundary holds final portrait")
    check(edit.shots.enumerated().allSatisfy { edit.index(at: $0.element.start) == $0.offset }, "Skip targets match edit")
    check(edit.shots.allSatisfy { !edit.description($0.scene).isEmpty }, "All scenes have a spoken summary")
}
let controls = StoryControls()
check(!controls.running, "Clock waits for the bundled cast")
let bundled = StoryControls.RecapProduction(film: mixed)
let heroReady = StoryControls.RecapProduction(film: mixed)
let castReady = StoryControls.RecapProduction(film: mixed)
controls.receive(bundled)
check(controls.running && controls.production === bundled, "Local sprites start playback before animation loads")
controls.time = 0.5
controls.receive(heroReady)
check(controls.production === heroReady && controls.time == 0.5, "Opening animation arrives without restarting")
controls.paused = true
controls.receive(castReady)
check(controls.production === heroReady && controls.pending === castReady, "Loading never replaces a paused frame")
controls.paused = false
controls.commitPending()
check(controls.production === castReady && controls.pending == nil, "Resume picks up the latest artwork")
for shot in mixed.shots where shot.scene == .hatches || shot.scene == .evolution {
    controls.time = shot.start + 0.5
    let update = StoryControls.RecapProduction(film: mixed)
    let before = controls.production
    controls.receive(update)
    check(controls.production === before, "Keep transformation frames consistent")
    controls.advance(1, mixed)
    controls.commitPending()
    check(controls.production === update && controls.time == shot.start + shot.duration, "Next scene uses the new frames")
}
controls.time = 1.25
controls.phase = .inactive
check(!controls.running, "Inactive scene freezes time")
controls.phase = .background
check(!controls.running, "Background freezes time")
controls.phase = .active
check(controls.running && controls.time == 1.25, "Foreground can resume from same time")
controls.paused = true
for _ in 1..<mixed.shots.count { controls.advance(1, mixed) }
check(!controls.running && controls.time >= mixed.loopStart, "Paused skip sees a fully settled team")
controls.advance(1, mixed)
check(controls.running && controls.time == 0, "Replay from last scene")
controls.still = true
controls.advance(1, mixed)
check(!controls.running && controls.time == mixed.shots[1].start, "VoiceOver and reduced motion advance manually")
controls.still = false
controls.requested = 1
check(!controls.running, "Export pauses playback")
controls.requested = nil
controls.sharing = 1
check(!controls.running, "Share sheet pauses playback")
controls.sharing = nil
controls.time = mixed.length
check(!controls.running, "No unexpected replay")
let run = film(changed[1]).highlightedRun!
check(run.count == 10 && changed[1].goalHits[run].allSatisfy { $0 }, "Bar highlight matches the exact goal streak")
print("Passed \(checks) monthly recap checks including \(busy.count) distinct forms")
'''
with tempfile.TemporaryDirectory(prefix='nano-recap-checks-') as folder:
    directory = Path(folder)
    source = directory / 'main.swift'
    source.write_text('import Foundation\n' + units + plan + checks)
    executable = directory / 'checks'
    subprocess.run(['xcrun', 'swiftc', '-module-cache-path', str(directory / 'cache'),
                    str(models / 'CreatureModels.swift'), str(models / 'StreakHistorySummary.swift'),
                    str(engine), str(source), '-o', str(executable)], check=True)
    subprocess.run([str(executable), str(root / 'Nanobeasts/Resources/creatures-by-family.json')], check=True)
