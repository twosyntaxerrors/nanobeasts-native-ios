import Charts
import SwiftUI

struct StatsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTourFocus) private var tourFocus
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let historyDefaults: UserDefaults
    @State private var monthOffset = 0
    // TabView can construct this view before the launch prewarm finishes.
    // Read the cache at render time until the tab has its own fresh results.
    @State private var refreshedPresentation: StatsPresentationSnapshot?
    @State private var refreshedInsights: StatsInsights?
    private var presentation: StatsPresentationSnapshot {
        refreshedPresentation ?? StatsWarmCache.presentation ?? .empty
    }
    private var insights: StatsInsights {
        refreshedInsights ?? StatsWarmCache.insights ?? .empty
    }
    @State private var selectedMonth: Date?
    @State private var playingRecap: MonthRecap?

    private var displayedRecap: MonthRecap? {
        if let selectedMonth, let choice = insights.recaps.first(where: { $0.month == selectedMonth }) { return choice }
        // Prefer the last completed month. A new user can still watch the month so far.
        return insights.recaps.first { !$0.isInProgress } ?? insights.recaps.first
    }
    /// Live step ticks land here while a finger is on the page, so a refresh
    /// never rebuilds the chart mid-scroll.
    private final class Updates {
        var scrolling = false
        var insights: StatsInsights?
        var presentation: StatsPresentationSnapshot?
    }
    @State private var updates = Updates()

    private func setScrolling(_ active: Bool) {
        updates.scrolling = active
        guard !active else { return }
        if let latest = updates.insights { refreshedInsights = latest }
        if let latest = updates.presentation { refreshedPresentation = latest }
        updates.insights = nil
        updates.presentation = nil
    }

    init(historyDefaults: UserDefaults = .standard) {
        self.historyDefaults = historyDefaults
    }

    var body: some View {
        ZStack {
            NanoTheme.background.ignoresSafeArea()
            LabGridBackground().ignoresSafeArea()

            ScrollViewReader { proxy in
                ScrollView {
                    // Keep the chart and artwork mounted throughout the scroll.
                    VStack(alignment: .leading, spacing: 16) {
                        StatsScreenHeader()

                        StatsSectionHeader(number: 1, title: String(localized: "ACTIVITY LOG"))
                        ActivityCalendarCard(
                            monthOffset: $monthOffset,
                            records: store.analyticsHistory,
                            dailyGoal: store.dailyGoal,
                            discoveryEvents: store.discoveryEvents,
                            historyDefaults: historyDefaults,
                            importedHistoryRange: store.appleHealthImportedHistoryRange,
                            distanceUnit: store.distanceUnit,
                            currentStreak: insights.streak.current
                        )
                        .appTourTarget(.stats)
                        .id(AppTourTarget.stats)

                        // Trends is visible below the calendar on the first frame.
                        reports
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, NanobeastsTabBar.coveredHeight(for: dynamicTypeSize) + 12)
                }
                .scrollIndicators(.hidden)
                .onScrollPhaseChangeIfAvailable { setScrolling($0) }
                .onReceive(NotificationCenter.default.publisher(for: .nanoScrollToBadges)) { _ in
                    withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(AppTourTarget.badges, anchor: .center) }
                }
                .task(id: tourFocus) {
                    guard let tourFocus, tourFocus == .stats || tourFocus == .badges else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(tourFocus, anchor: tourFocus == .badges ? .bottom : .top)
                }
                .refreshable {
                    await store.refreshHealthData()
                }
                .task {
                    switch AppScreenshotScenario.active {
                    case .insights:
                        try? await Task.sleep(for: .milliseconds(420))
                        guard !Task.isCancelled else { return }
                        // Clear of the status bar, so the section header stays visible.
                        proxy.scrollTo("trends", anchor: UnitPoint(x: 0.5, y: 0.1))
                    case .featureTourStats:
                        try? await Task.sleep(for: .seconds(2.2))
                        guard !Task.isCancelled else { return }
                        withAnimation(.smooth(duration: 1.1)) {
                            proxy.scrollTo("trends", anchor: .top)
                        }
                    default:
                        return
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear { setScrolling(false) }
        .task(
            id: StatsPresentationRefreshID(
                badgeEvaluationID: store.badgeEvaluationID,
                evolutionEventID: store.evolutionEventID,
                distanceUnit: store.distanceUnit.rawValue,
                dailyGoal: store.dailyGoal,
                dailyGoalHistory: store.dailyGoalHistory,
                journeyDayCount: store.journeyDayCount
            )
        ) {
            let input = Self.presentationInput(store)

            // Commit the tab transition first, then calculate the badge catalog
            // away from the main actor. The retained snapshot makes repeat
            // visits immediate while fresh Health data is processed.
            await Task.yield()
            let prepared = await Task.detached(priority: .userInitiated) {
                StatsPresentationSnapshot(input: input)
            }.value
            guard !Task.isCancelled else { return }
            StatsWarmCache.presentation = prepared
            if updates.scrolling { updates.presentation = prepared }
            else { refreshedPresentation = prepared }
        }
        .task(id: insightRefreshID) {
            let input = Self.insightInput(store)
            await Task.yield()
            let prepared = await Task.detached(priority: .userInitiated) {
                StatsInsights(input: input)
            }.value
            guard !Task.isCancelled else { return }
            StatsWarmCache.insights = prepared
            if updates.scrolling {
                updates.insights = prepared
            } else {
                refreshedInsights = prepared
            }
        }
        #if DEBUG
        .task(id: insights.recaps.count) {
            guard PerfProbe.mode == "recaptest", let selected = displayedRecap,
                  let busy = insights.recaps.max(by: { $0.team.count < $1.team.count }) else { return }
            PerfProbe.mark("monthly.months.\(insights.recaps.count)")
            PerfProbe.mark("monthly.busy.\(busy.team.count)")
            PerfProbe.mark("monthly.selected.\(selected.team.count)")
            playingRecap = ProcessInfo.processInfo.environment["NANOBEASTS_MONTHLY_BUSY"] == "1" ? busy : selected
        }
        #endif
        .fullScreenCover(item: $playingRecap) { recap in
            StatsRecapStoryView(recap: recap, distanceUnit: store.distanceUnit)
        }
    }

    @ViewBuilder
    private var reports: some View {
        StatsSectionHeader(number: 2, title: String(localized: "TRENDS"))
        StatsTrendsCard(trends: insights.trends, dailyGoal: store.dailyGoal)
            .id("trends")

        StatsSectionHeader(number: 3, title: String(localized: "RHYTHM"))
        StatsRhythmCard(rhythm: insights.rhythm)

        StatsSectionHeader(number: 4, title: String(localized: "PERSONAL RECORDS"))
        StatsRecordsGrid(records: insights.records)

        RecentAchievementsRow(
            sections: presentation.badgeSections,
            sectionNumber: 5,
            unlockedCount: presentation.unlockedBadgeCount,
            totalCount: presentation.totalBadgeCount
        )
            .appTourTarget(.badges)
            .id(AppTourTarget.badges)

        StatsSectionHeader(number: 6, title: String(localized: "MONTHLY RECAP"))
        if let recap = displayedRecap {
            StatsRecapCard(recap: recap, months: insights.recaps) { month in
                selectedMonth = month
            } onOpen: {
                playingRecap = recap
            }
        } else {
            StatsRecapTeaser()
        }
    }

    private var insightRefreshID: StatsInsightRefreshID {
        StatsInsightRefreshID(
            today: Calendar.current.startOfDay(for: .now),
            analytics: store.analyticsHistory,
            journey: store.dailyHistory,
            hourlyCount: store.hourlyAnalyticsHistory.count,
            todaySteps: store.displayedTodaySteps,
            dailyGoal: store.dailyGoal,
            goalHistory: store.dailyGoalHistory,
            discoveries: store.discoveryEvents,
            distanceUnit: store.distanceUnit.rawValue
        )
    }
}

extension StatsView {
    fileprivate static func presentationInput(_ store: AppStore) -> StatsPresentationInput {
        StatsPresentationInput(
            journeyRecords: store.badgeEvaluationHistory,
            dailyGoal: store.dailyGoal,
            dailyGoalHistory: store.dailyGoalHistory,
            discoveredStages: store.catalog.creatureStages.filter {
                store.isDiscovered($0) || store.isCurrent($0)
            },
            discoveryEvents: store.discoveryEvents,
            distanceUnit: store.distanceUnit
        )
    }

    fileprivate static func insightInput(_ store: AppStore) -> StatsInsightInput {
        StatsInsightInput(
            records: store.analyticsHistory,
            journeyRecords: store.badgeEvaluationHistory,
            recordedJourney: store.dailyHistory,
            catalog: store.catalog,
            hourly: store.hourlyAnalyticsHistory,
            todaySteps: store.displayedTodaySteps,
            dailyGoal: store.dailyGoal,
            goalHistory: store.dailyGoalHistory,
            journeyDayCount: store.journeyDayCount,
            journeyRangeLabel: store.journeyRangeLabel,
            discoveries: store.discoveryEvents,
            distanceUnit: store.distanceUnit,
            now: .now
        )
    }

    /// Computes the Stats tab's data in the background before it's opened.
    @MainActor
    static func prewarm(_ store: AppStore) async {
        guard StatsWarmCache.insights == nil || StatsWarmCache.presentation == nil else { return }
        let presentationInput = presentationInput(store)
        let insightInput = insightInput(store)
        let (presentation, insights) = await Task.detached(priority: .utility) {
            (StatsPresentationSnapshot(input: presentationInput), StatsInsights(input: insightInput))
        }.value
        if StatsWarmCache.presentation == nil { StatsWarmCache.presentation = presentation }
        if StatsWarmCache.insights == nil { StatsWarmCache.insights = insights }
    }
}

private extension View {
    /// Reports whether the scroll view is moving (iOS 18+; a no-op before).
    @ViewBuilder
    func onScrollPhaseChangeIfAvailable(_ action: @escaping (Bool) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            onScrollPhaseChange { _, phase in action(phase.isScrolling) }
        } else {
            self
        }
    }
}

@MainActor
private enum StatsWarmCache {
    static var presentation: StatsPresentationSnapshot?
    static var insights: StatsInsights?
}

private struct StatsInsightRefreshID: Equatable {
    let today: Date
    let analytics: [DailyStepRecord]
    let journey: [DailyStepRecord]
    let hourlyCount: Int
    let todaySteps: Int
    let dailyGoal: Int
    let goalHistory: [DailyGoalRecord]
    let discoveries: [CreatureDiscoveryEvent]
    let distanceUnit: String
}

private struct StatsPresentationRefreshID: Equatable {
    let badgeEvaluationID: UUID
    let evolutionEventID: UUID
    let distanceUnit: String
    let dailyGoal: Int
    let dailyGoalHistory: [DailyGoalRecord]
    let journeyDayCount: Int
}

private struct StatsPresentationInput: Sendable {
    let journeyRecords: [DailyStepRecord]
    let dailyGoal: Int
    let dailyGoalHistory: [DailyGoalRecord]
    let discoveredStages: [CreatureStage]
    let discoveryEvents: [CreatureDiscoveryEvent]
    let distanceUnit: DistanceUnitPreference
}

private struct StatsPresentationSnapshot {
    let unlockedBadgeCount: Int
    let totalBadgeCount: Int
    let badgeSections: [StatsBadgeSection]

    static let empty = StatsPresentationSnapshot(
        unlockedBadgeCount: 0,
        totalBadgeCount: 0,
        badgeSections: []
    )

    init(input: StatsPresentationInput) {
        let badgeSections = StatsBadgeCatalog.make(
            records: input.journeyRecords,
            dailyGoal: input.dailyGoal,
            dailyGoalHistory: input.dailyGoalHistory,
            discoveredStages: input.discoveredStages,
            distanceUnit: input.distanceUnit,
            discoveryEvents: input.discoveryEvents
        )
        let allBadges = badgeSections.flatMap(\.badges)

        unlockedBadgeCount = allBadges.lazy.filter(\.unlocked).count
        totalBadgeCount = allBadges.count
        self.badgeSections = badgeSections
    }

    private init(
        unlockedBadgeCount: Int,
        totalBadgeCount: Int,
        badgeSections: [StatsBadgeSection]
    ) {
        self.unlockedBadgeCount = unlockedBadgeCount
        self.totalBadgeCount = totalBadgeCount
        self.badgeSections = badgeSections
    }
}
