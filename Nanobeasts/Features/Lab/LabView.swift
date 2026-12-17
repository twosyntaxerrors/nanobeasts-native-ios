import SwiftUI
import UIKit

struct LabView: View {
    @Environment(\.habitatPresentation) private var presentation
    @Environment(AppStore.self) private var store
    @Environment(FriendsStore.self) private var friends: FriendsStore?
    @Environment(\.appTourFocus) private var tourFocus
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var onReplayNameTap: (() -> Void)? = nil
    /// The replay opens its own scripted paywall instead of the live one.
    var onReplayUpgradeTap: (() -> Void)? = nil
    var defersCelebrations = false
    var onPresentationStateChanged: (Bool) -> Void = { _ in }

    /// Where the Home creature's feet are on screen, for pinning its scene.
    @State private var creatureFeetY: CGFloat?
    @State private var showStepsRemaining = false
    @State private var activeSheet: LabSheet?
    @State private var animatedTodaySteps = 0.0
    @State private var animatedHatchProgress = 0.0
    @State private var hasInitializedActivityAnimation = false
    @State private var stepAnimationEnergy = 0.0
    @State private var goalConfettiID: UUID?
    @State private var showsDailyGoalCard = false
    @State private var pendingDailyGoalCelebration = false
    @State private var showsProgressionPaywall = false
    @AppStorage("nanobeasts.lastDailyGoalCelebration")
    private var lastDailyGoalCelebration = ""

    var body: some View {
        ZStack {
            NanoTheme.background.ignoresSafeArea()
            if let v3 = HomeV3.placement(for: homeCreatureStage) {
                homeV3(v3)
            } else {
            if let scene = HomeScene.of(homeCreatureStage) {
                // The creature's own painted scene fills the screen, its ground
                // pinned under the creature's feet.
                HomeSceneBackdrop(scene: scene, feetY: creatureFeetY)
            } else {
                RetroHabitatBackdrop(habitat: NanoHabitat.of(homeCreatureStage),
                                     animates: !(store.reduceMotion || systemReduceMotion))
            }

            GeometryReader { proxy in
                let usesCompactHeight = proxy.size.height < 760
                let heroDiameter = min(
                    proxy.size.width - 96,
                    min(290, max(170, proxy.size.height * 0.40))
                )
                let headerToWeekSpacing: CGFloat = usesCompactHeight ? 8 : 11
                // The tab bar floats over Home without shrinking this space, so
                // Home stops above it and the stats panel always shows in full.
                let bottomScrollClearance = NanobeastsTabBar.coveredHeight(for: dynamicTypeSize) + 12

                ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        LabHeader(
                            greeting: greeting,
                            playerName: store.playerName,
                            streak: store.displayedCurrentStreak,
                            onStreakTap: { activeSheet = .streak },
                            onNameTap: onReplayNameTap,
                            friendsReadout: friendsReadout,
                            onFriendsTap: { activeSheet = .leaderboard }
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        .id(AppTourTarget.streak)

                        Color.clear
                            .frame(height: headerToWeekSpacing)
                            .accessibilityHidden(true)

                        Button {
                            activeSheet = .streak
                        } label: {
                            WeekProgressStrip(
                                records: store.displayedRecentWeek,
                                dailyGoal: store.dailyGoal
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: false, vertical: true)
                        .appTourTarget(.week)

                        // Flexible gaps: Home fills the screen down to the tab bar. A painted
                        // scene needs its sky clear of the week strip, so it gets more room.
                        Spacer(minLength: HomeScene.of(homeCreatureStage) == nil
                               ? (usesCompactHeight ? 4 : 8) : (usesCompactHeight ? 14 : 34))

                        RetroCreatureHero(
                            stage: homeCreatureStage,
                            progress: animatedHatchProgress,
                            stepsRemaining: max(
                                store.currentTarget - store.hatchProgressSteps,
                                0
                            ),
                            nextMilestone: homeCreatureNextMilestone,
                            isSyncingSteps: store.isSyncingSteps,
                            isEvolutionLocked: store.isEvolutionLocked,
                            uncountedSteps: store.uncountedTodaySteps,
                            animationEnergy: stepAnimationEnergy,
                            showStepsRemaining: showStepsRemaining,
                            spriteSize: heroDiameter,
                            animates: !(store.reduceMotion || systemReduceMotion),
                            onEXPBadgeTap: {
                                if store.isEvolutionLocked {
                                    if let onReplayUpgradeTap { onReplayUpgradeTap() }
                                    else { showsProgressionPaywall = true }
                                } else {
                                    // The badge always eases between its two readouts; an
                                    // instant swap of the rolling digits looks broken.
                                    withAnimation(.easeInOut(duration: 0.24)) {
                                        showStepsRemaining.toggle()
                                    }
                                }
                            },
                            onCreatureTap: { activeSheet = .creature },
                            onNameTap: onReplayNameTap
                        )
                        // The creature grows into the free space before the gaps do.
                        .layoutPriority(1)
                        .id(AppTourTarget.ring)

                        Spacer(minLength: usesCompactHeight ? 8 : 12)

                        RetroTodayPanel(
                            steps: RetroTodayPanel.previewSteps ?? animatedTodaySteps,
                            dailyGoal: RetroTodayPanel.previewGoal ?? store.dailyGoal,
                            animationEnergy: stepAnimationEnergy,
                            distanceKilometers: RetroTodayPanel.previewDistanceKilometers ?? store.distanceKilometersToday,
                            distanceUnit: store.distanceUnit,
                            calories: RetroTodayPanel.previewCalories ?? store.caloriesToday,
                            activeMinutes: RetroTodayPanel.previewActiveMinutes ?? store.activeMinutesToday
                        )
                        // Rigid: the panel always shows whole; only the creature gives way.
                        .fixedSize(horizontal: false, vertical: true)
                        .id(AppTourTarget.todaySteps)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 2)
                    .padding(.bottom, bottomScrollClearance)
                    .frame(height: max(proxy.size.height - 2, 560), alignment: .top)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onPreferenceChange(CreatureFeetKey.self) { creatureFeetY = $0 }
                .refreshable {
                    await refresh()
                }
                .task(id: tourFocus) {
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    switch tourFocus {
                    case .ring: scroll.scrollTo(AppTourTarget.ring, anchor: .center)
                    case .expBadge: scroll.scrollTo(AppTourTarget.expBadge, anchor: .center)
                    case .streak, .none: scroll.scrollTo(AppTourTarget.streak, anchor: .top)
                    case .todaySteps: scroll.scrollTo(AppTourTarget.todaySteps, anchor: .top)
                    default: break
                    }
                }
                }
            }

            }

            if let goalConfettiID {
                MaturityConfettiBurst()
                    .id(goalConfettiID)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
                    .zIndex(50)
            }

            if showsDailyGoalCard {
                Color.black.opacity(0.56)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .zIndex(51)

                DailyGoalCompletionCard(
                    goal: store.dailyGoal,
                    creatureName: homeCreatureStage.name,
                    evolutionLocked: store.isEvolutionLocked
                ) {
                    withAnimation(.easeOut(duration: 0.22)) {
                        showsDailyGoalCard = false
                    }
                }
                .padding(.horizontal, 24)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .zIndex(52)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            guard !hasInitializedActivityAnimation else { return }
            animatedTodaySteps = Double(store.displayedTodaySteps)
            animatedHatchProgress = store.hatchProgress
            hasInitializedActivityAnimation = true
        }
        .task {
            guard !store.isOnboardingReplay, let friends else { return }
            friends.attach(to: store)
            await friends.refresh()
        }
        .onChange(of: friends?.leaderboardRequestID) {
            guard !store.isOnboardingReplay else { return }
            activeSheet = .leaderboard
        }
        .onChange(of: store.evolutionEventID) {
            guard store.hapticsEnabled else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        .onChange(of: homeCreatureStage.id) {
            animatedHatchProgress = store.hatchProgress
            showStepsRemaining = false
            stepAnimationEnergy = 0
        }
        .task(id: expBadgeCycleID) {
            guard !store.isSyncingSteps, !store.isEvolutionLocked else {
                return
            }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.24)) {
                showStepsRemaining.toggle()
            }
        }
        .task {
            guard AppScreenshotScenario.active == .featureTourHome else { return }

            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            activeSheet = .streak

            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            activeSheet = nil

            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            for _ in 0..<12 {
                await store.addTestingSteps(1_200)
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
            }
        }
        .task(id: store.stepSyncAnimationID) {
            guard store.consumeStepSyncAnimationIfNeeded() else {
                animatedTodaySteps = Double(store.displayedTodaySteps)
                animatedHatchProgress = store.hatchProgress
                hasInitializedActivityAnimation = true
                stepAnimationEnergy = 0
                return
            }

            animatedTodaySteps = Double(store.stepSyncFromTodaySteps)
            animatedHatchProgress = store.stepSyncFromHatchProgress
            hasInitializedActivityAnimation = true
            stepAnimationEnergy = 1
            await Task.yield()
            withAnimation(.smooth(duration: store.stepSyncDuration)) {
                animatedTodaySteps = Double(store.displayedTodaySteps)
                animatedHatchProgress = store.hatchProgress
            }
            try? await Task.sleep(for: .seconds(store.stepSyncDuration * 0.72))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.46)) {
                stepAnimationEnergy = 0
            }
        }
        .task(id: store.dailyGoalCelebrationID) {
            guard store.dailyGoalCelebrationID != nil else { return }
            let revealDelay = max(store.stepSyncDuration * 0.72, 0.2)
            try? await Task.sleep(for: .seconds(revealDelay))
            guard !Task.isCancelled else { return }
            presentDailyGoalCelebrationIfNeeded()
        }
        .onChange(of: store.pendingLifecycleEvents.count) {
            guard pendingDailyGoalCelebration, store.pendingLifecycleEvents.isEmpty else {
                return
            }
            pendingDailyGoalCelebration = false
            presentDailyGoalCelebrationIfNeeded()
        }
        .onChange(of: activeSheet != nil || showsDailyGoalCard || showsProgressionPaywall, initial: true) {
            onPresentationStateChanged(activeSheet != nil || showsDailyGoalCard || showsProgressionPaywall)
        }
        .onChange(of: defersCelebrations) {
            if !defersCelebrations, pendingDailyGoalCelebration {
                pendingDailyGoalCelebration = false
                presentDailyGoalCelebrationIfNeeded()
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .streak:
                StreakSummaryView(
                    records: store.badgeEvaluationHistory,
                    dailyGoal: store.dailyGoal,
                    dailyGoalHistory: store.dailyGoalHistory,
                    hapticsEnabled: store.hapticsEnabled,
                    reducesMotion: store.reduceMotion
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
            case .creature:
                CreatureDetailView(stage: homeCreatureStage, isLocked: false)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            case .leaderboard:
                LeaderboardView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.hidden)
                }
        }
        .fullScreenCover(isPresented: showsWeeklyResults) {
            WeeklyResultsView { friends?.dismissWeeklyResults() }
        }
        .fullScreenCover(isPresented: $showsProgressionPaywall) {
            RevenueCatPaywallScreen(playerName: store.playerName, selectedGoals: store.onboardingGoals, primaryGoal: store.onboardingPrimaryGoal, selectedBlockers: store.onboardingBlockers)
        }
    }

    private var friendsReadout: FriendsReadout? {
        // The App Store Home shot shows the readout as a new, signed-in player sees it.
        if AppScreenshotScenario.active == .homeStory || AppScreenshotScenario.active == .homeClimb { return .invite }
        guard let friends, !store.isOnboardingReplay, AppScreenshotScenario.active == nil else { return nil }
        guard friends.isSignedIn else { return .race }
        guard friends.hasFriends, let rank = friends.weeklyRank else { return .invite }
        return .rank(rank)
    }

    /// Last week's results take over Home once, on Sunday or Monday.
    private var showsWeeklyResults: Binding<Bool> {
        Binding(
            get: {
                guard let friends, !store.isOnboardingReplay, !defersCelebrations else { return false }
                return friends.weeklyResultsDue && activeSheet == nil && !showsDailyGoalCard
                    && !showsProgressionPaywall
            },
            set: { if !$0 { friends?.dismissWeeklyResults() } }
        )
    }

    private var greeting: String {
        let hour = Calendar.autoupdatingCurrent.component(.hour, from: Date())
        switch hour {
        case 5..<12: return String(localized: "Good morning")
        case 12..<17: return String(localized: "Good afternoon")
        default: return String(localized: "Good evening")
        }
    }

    /// Progression advances the persisted stage before SwiftUI can present the
    /// lifecycle cover. Keep Home on the previous form until that event is
    /// acknowledged so the reveal only happens inside the hatch/evolution flow.
    /// Home v3: the creature in its animated habitat, laid out as in the mockup.
    private func homeV3(_ placement: HomeV3.Placement) -> some View {
        GeometryReader { proxy in
            ScrollViewReader { scroll in
                ScrollView {
                    HomeV3Screen(
                        placement: placement,
                        stage: homeCreatureStage,
                        greeting: greeting,
                        playerName: store.playerName,
                        streak: store.displayedCurrentStreak,
                        friendsReadout: friendsReadout,
                        records: store.displayedRecentWeek,
                        dailyGoal: presentation.demoSteps != nil ? 10_000 : (RetroTodayPanel.previewGoal ?? store.dailyGoal),
                        progress: presentation.charging ? 1 : (presentation.demoProgress ?? animatedHatchProgress),
                        stepsRemaining: max(store.currentTarget - store.hatchProgressSteps, 0),
                        nextMilestone: homeCreatureNextMilestone,
                        isSyncingSteps: store.isSyncingSteps,
                        isEvolutionLocked: store.isEvolutionLocked,
                        uncountedSteps: store.uncountedTodaySteps,
                        showStepsRemaining: showStepsRemaining && !presentation.charging,
                        animationEnergy: stepAnimationEnergy,
                        steps: presentation.demoSteps ?? RetroTodayPanel.previewSteps ?? animatedTodaySteps,
                        distanceKilometers: presentation.demoSteps.map { $0 * 0.00076 } ?? RetroTodayPanel.previewDistanceKilometers ?? store.distanceKilometersToday,
                        distanceUnit: store.distanceUnit,
                        calories: presentation.demoSteps.map { Int($0 * 0.041) } ?? RetroTodayPanel.previewCalories ?? store.caloriesToday,
                        activeMinutes: presentation.demoSteps.map { Int($0 / 108) } ?? RetroTodayPanel.previewActiveMinutes ?? store.activeMinutesToday,
                        animates: !(store.reduceMotion || systemReduceMotion),
                        onStreakTap: { activeSheet = .streak },
                        onFriendsTap: { activeSheet = .leaderboard },
                        onNameTap: onReplayNameTap,
                        onWeekTap: { activeSheet = .streak },
                        onCreatureTap: { activeSheet = .creature },
                        onEXPBadgeTap: handleEXPBadgeTap
                    )
                    .frame(width: proxy.size.width,
                           height: max(proxy.size.height, proxy.size.width / 390 * 844))
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .ignoresSafeArea()
                .refreshable {
                    await refresh()
                }
                .task(id: tourFocus) {
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    switch tourFocus {
                    case .ring: scroll.scrollTo(AppTourTarget.ring, anchor: .center)
                    case .expBadge: scroll.scrollTo(AppTourTarget.expBadge, anchor: .center)
                    case .streak, .none: scroll.scrollTo(AppTourTarget.streak, anchor: .top)
                    case .todaySteps: scroll.scrollTo(AppTourTarget.todaySteps, anchor: .top)
                    default: break
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    private func handleEXPBadgeTap() {
        if store.isEvolutionLocked {
            if let onReplayUpgradeTap { onReplayUpgradeTap() }
            else { showsProgressionPaywall = true }
        } else {
            // The badge always eases between its two readouts; an
            // instant swap of the rolling digits looks broken.
            withAnimation(.easeInOut(duration: 0.24)) {
                showStepsRemaining.toggle()
            }
        }
    }

    private var homeCreatureStage: CreatureStage { store.homeDisplayStage(presentation) }

    private var homeCreatureNextMilestone: ProgressMilestone {
        if homeCreatureStage.isEgg {
            return .hatch
        }
        if homeCreatureStage.id == store.currentFamily.stages.last?.id {
            return .mature
        }
        return .evolve
    }

    private var expBadgeCycleID: String {
        [
            showStepsRemaining.description,
            store.isSyncingSteps.description,
            store.isEvolutionLocked.description,
            homeCreatureStage.id,
        ].joined(separator: "-")
    }

    private func refresh() async {
        await store.refreshHealthData()
    }

    private func presentDailyGoalCelebrationIfNeeded() {
        guard !defersCelebrations, store.pendingLifecycleEvents.isEmpty else {
            pendingDailyGoalCelebration = true
            return
        }

        let components = Calendar.autoupdatingCurrent.dateComponents(
            [.year, .month, .day],
            from: Date()
        )
        let celebrationKey = "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
        guard lastDailyGoalCelebration != celebrationKey else { return }

        if !store.hasTestingActivityPreview {
            lastDailyGoalCelebration = celebrationKey
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if !store.reduceMotion {
            goalConfettiID = UUID()
        }
        withAnimation(.spring(response: 0.44, dampingFraction: 0.82)) {
            showsDailyGoalCard = true
        }
        UIAccessibility.post(
            notification: .announcement,
            argument: String(localized: "Daily step goal complete. \(store.dailyGoal.formatted()) steps.")
        )
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            goalConfettiID = nil
        }
    }
}

private struct DailyGoalCompletionCard: View {
    let goal: Int
    let creatureName: String
    let evolutionLocked: Bool
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(NanoTheme.teal.opacity(0.12))
                    .frame(width: 74, height: 74)
                    .overlay {
                        Circle()
                            .stroke(NanoTheme.teal.opacity(0.48), lineWidth: 1)
                    }
                Image(systemName: "checkmark")
                    .font(.system(size: 31, weight: .black))
                    .foregroundStyle(NanoTheme.background)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(NanoTheme.teal))
                    .shadow(color: NanoTheme.teal.opacity(0.55), radius: 18)
            }

            VStack(spacing: 8) {
                Text("DAILY GOAL COMPLETE")
                    .font(NanoFont.aldrich(12))
                    .tracking(1.6)
                    .foregroundStyle(NanoTheme.teal)

                Text("\(goal.formatted()) steps reached")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(NanoTheme.text)
                    .multilineTextAlignment(.center)

                Text(
                    evolutionLocked
                        ? "Today counts toward your streak. Upgrade to Pro to put your steps toward \(creatureName)’s evolution."
                        : "Today counts toward your streak. Every extra step still powers \(creatureName)’s evolution."
                )
                .font(NanoFont.aldrich(10))
                .foregroundStyle(NanoTheme.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
            }

            Button(action: onDismiss) {
                Text("KEEP MOVING")
                    .font(NanoFont.aldrich(12))
                    .tracking(1)
                    .foregroundStyle(NanoTheme.background)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        PixelRect(cornerRadius: 8)
                            .fill(NanoTheme.teal)
                            .shadow(color: NanoTheme.teal.opacity(0.34), radius: 14)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(22)
        .background(
            PixelRect(cornerRadius: 26, style: .continuous)
                .fill(NanoTheme.surface.opacity(0.97))
                .stroke(NanoTheme.teal.opacity(0.62), lineWidth: 1)
                .shadow(color: NanoTheme.shadow.opacity(0.55), radius: 30, y: 14)
        )
        .accessibilityElement(children: .combine)
    }
}

private enum LabSheet: String, Identifiable {
    case streak
    case creature
    case leaderboard

    var id: String { rawValue }
}

// Hallmark · component: streak readout · genre: atmospheric · theme: Nanobeasts
// Pre-emit critique: P5 H4 E5 S5 R5 V4 · contrast: pass · touch target: 44pt
struct LabHeader: View {
    let greeting: String
    let playerName: String
    let streak: Int
    let onStreakTap: () -> Void
    var onNameTap: (() -> Void)? = nil
    var friendsReadout: FriendsReadout? = nil
    var onFriendsTap: () -> Void = {}

    @State private var flameAnimationTrigger = 0

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(greeting),")
                    .font(NanoFont.pixel(9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.bottom, 4)
                    .foregroundStyle(NanoTheme.text.opacity(0.88))
                    .shadow(color: .black.opacity(0.7), radius: 3)
                if let onNameTap {
                    Button(action: onNameTap) { researcherName }
                        .buttonStyle(.plain)
                        .accessibilityHint("Adds 100 simulated steps")
                } else {
                    researcherName
                }
            }

            Spacer(minLength: 4)

            if let friendsReadout {
                Button(action: onFriendsTap) {
                    FriendsReadoutLabel(readout: friendsReadout)
                }
                .buttonStyle(StreakReadoutButtonStyle())
                .accessibilityLabel(friendsReadout.accessibilityLabel)

                Rectangle()
                    .fill(NanoTheme.text.opacity(0.25))
                    .frame(width: 2, height: 30)
                    .accessibilityHidden(true)
            }

            Button {
                flameAnimationTrigger &+= 1
                onStreakTap()
            } label: {
                HStack(alignment: .center, spacing: 6) {
                    StreakFlameMark(
                        size: 22,
                        animationTrigger: flameAnimationTrigger
                    )

                    Text(streak.formatted())
                        .font(NanoFont.pixel(20))
                        .monospacedDigit()
                        .foregroundStyle(NanoTheme.text)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(streak == 1 ? String(localized: "DAY") : String(localized: "DAYS"))
                        Text("STREAK")
                    }
                    .font(NanoFont.pixel(7))
                    .foregroundStyle(NanoTheme.text.opacity(0.9))
                }
                .shadow(color: .black.opacity(0.7), radius: 3)
                .frame(minWidth: 78, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(StreakReadoutButtonStyle())
            .appTourTarget(.streak)
            .accessibilityLabel(
                "\(streak) days streak. Show weekly streak details."
            )
        }
        .onAppear {
            flameAnimationTrigger &+= 1
        }
        .onChange(of: streak) {
            flameAnimationTrigger &+= 1
        }
    }

    private var researcherName: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(playerName.isEmpty ? String(localized: "RESEARCHER") : playerName.localizedForDisplay.uppercased())
                .font(NanoFont.pixel(22))
                .foregroundStyle(NanoTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.75), radius: 0, x: 2, y: 2)
            Rectangle()
                .fill(NanoTheme.teal)
                .frame(width: 52, height: 4)
        }
        .padding(.top, 4)
        .contentShape(Rectangle())
    }
}

enum FriendsReadout: Equatable {
    /// Signed out: opens Sign in with Apple.
    case race
    /// Signed in without friends yet.
    case invite
    case rank(Int)

    var accessibilityLabel: String {
        switch self {
        case .race: String(localized: "Walk with friends. Open the leaderboard.")
        case .invite: String(localized: "Invite friends to your leaderboard.")
        case let .rank(rank): String(localized: "Ranked number \(rank) this week. Open the leaderboard.")
        }
    }
}

/// Mirrors the streak readout: a small label, a value, and the accent underline.
private struct FriendsReadoutLabel: View {
    let readout: FriendsReadout

    var body: some View {
        if readout == .race || readout == .invite {
            // Just the friends icon; the leaderboard says the rest.
            Image(systemName: "person.2.fill")
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(NanoTheme.teal)
                .shadow(color: .black.opacity(0.6), radius: 3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        } else {
            rankReadout
        }
    }

    private var rankReadout: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(title)
                .font(NanoFont.aldrich(8))
                .tracking(1.4)
                .foregroundStyle(NanoTheme.secondaryText)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                switch readout {
                case let .rank(rank):
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(red: 0.96, green: 0.78, blue: 0.29))
                    Text("#\(rank)")
                        .font(NanoFont.spaceMono(16, bold: true))
                        .monospacedDigit()
                        .foregroundStyle(NanoTheme.text)
                    Text("WEEK")
                        .font(NanoFont.aldrich(8))
                        .tracking(0.8)
                        .foregroundStyle(NanoTheme.secondaryText)
                case .race, .invite:
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(NanoTheme.teal)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                }
            }
            .frame(minHeight: 21)

            HStack(spacing: 3) {
                Rectangle()
                    .fill(NanoTheme.teal.opacity(0.30))
                    .frame(width: 24, height: 1)
                Rectangle()
                    .fill(NanoTheme.teal.opacity(0.82))
                    .frame(width: 5, height: 2)
            }
        }
        .frame(minWidth: 64, minHeight: 44, alignment: .trailing)
        .contentShape(Rectangle())
    }

    private var title: String {
        if case .rank = readout { return String(localized: "RANK") }
        return String(localized: "FRIENDS")
    }
}

private struct StreakReadoutButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.62 : 1)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.12),
                value: configuration.isPressed
            )
    }
}

private struct StreakFlameMark: View {
    let size: CGFloat
    let animationTrigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                flame
            } else {
                KeyframeAnimator(
                    initialValue: AnimationValues(),
                    trigger: animationTrigger
                ) { values in
                    flame
                        .scaleEffect(
                            x: values.scaleX,
                            y: values.scaleY,
                            anchor: .bottom
                        )
                } keyframes: { _ in
                    KeyframeTrack(\.scaleX) {
                        LinearKeyframe(0.93, duration: 0.08)
                        CubicKeyframe(1.05, duration: 0.11)
                        CubicKeyframe(0.98, duration: 0.10)
                        CubicKeyframe(1, duration: 0.12)
                    }
                    KeyframeTrack(\.scaleY) {
                        LinearKeyframe(1.12, duration: 0.08)
                        CubicKeyframe(0.96, duration: 0.11)
                        CubicKeyframe(1.04, duration: 0.10)
                        CubicKeyframe(1, duration: 0.12)
                    }
                }
            }
        }
        .frame(width: size, height: size)
    }

    private var flame: some View {
        Image(systemName: "flame.fill")
            .resizable()
            .scaledToFit()
            .foregroundStyle(NanoTheme.orange)
            .frame(width: size * 0.78, height: size)
    }

    private struct AnimationValues {
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
    }
}

struct WeekProgressStrip: View {
    let records: [DailyStepRecord]
    let dailyGoal: Int

    private struct Day: Identifiable {
        let date: Date
        let steps: Int

        var id: Date { date }
    }

    private var week: [Day] {
        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
        let stepsByDay = Dictionary(
            records.map { (calendar.startOfDay(for: $0.day), $0.steps) },
            uniquingKeysWith: { _, latest in latest }
        )

        return (0..<7).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: start) else {
                return nil
            }
            return Day(date: date, steps: stepsByDay[date] ?? 0)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(week) { day in
                let isToday = Calendar.autoupdatingCurrent.isDateInToday(day.date)
                let metGoal = day.steps >= dailyGoal
                VStack(spacing: 7) {
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .font(NanoFont.pixel(10))
                        .foregroundStyle(isToday ? NanoTheme.teal : NanoTheme.text)
                        .shadow(color: .black.opacity(0.7), radius: 2)

                    ZStack {
                        PixelRect(cornerRadius: 10)
                            .fill(metGoal ? NanoTheme.teal : NanoTheme.background.opacity(0.6))
                        PixelRect(cornerRadius: 10)
                            .stroke(isToday || metGoal ? NanoTheme.teal : NanoTheme.teal.opacity(day.steps > 0 ? 0.55 : 0.3),
                                    lineWidth: 2)
                        if metGoal {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .black))
                                .foregroundStyle(NanoTheme.background)
                        } else if isToday {
                            Rectangle()
                                .fill(NanoTheme.teal.opacity(0.55))
                                .padding(6)
                        }
                    }
                    .frame(width: 30, height: 30)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
    }
}

enum ProgressMilestone: String {
    case hatch = "HATCH"
    case evolve = "EVOLVE"
    case mature = "MATURE"

    var accessibilityName: String {
        rawValue.lowercased()
    }
}

struct CreatureResearchHero: View {
    let stage: CreatureStage
    let progress: Double
    let stepsRemaining: Int
    let nextMilestone: ProgressMilestone
    let isSyncingSteps: Bool
    let isEvolutionLocked: Bool
    /// Shown while locked: today's steps since evolution locked.
    var uncountedSteps = 0
    let animationEnergy: Double
    @Binding var showStepsRemaining: Bool
    let ringDiameter: CGFloat
    let onEXPBadgeTap: () -> Void
    let onCreatureTap: () -> Void
    var onNameTap: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                ProgressRing(
                    progress: progress,
                    stage: stage,
                    energy: animationEnergy
                )
                    .frame(width: ringDiameter, height: ringDiameter)
                    .appTourTarget(.ring)
                    .contentShape(Circle())
                    .onTapGesture(perform: onCreatureTap)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Open \(stage.name) specimen profile")

                VStack(spacing: 3) {
                    Text("STAGE \(stage.stage)")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.9)
                        .foregroundStyle(NanoTheme.secondaryText)

                    Button(action: onEXPBadgeTap) {
                        HStack(spacing: 7) {
                            if isSyncingSteps {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(NanoTheme.teal)
                            } else if isEvolutionLocked {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 11, weight: .black))
                            }

                            Text(
                                isSyncingSteps
                                    ? "SYNCING STEPS"
                                    : isEvolutionLocked
                                        ? "UPGRADE TO EVOLVE"
                                    : showStepsRemaining
                                        ? "\(stepsRemaining.formatted()) TO \(nextMilestone.rawValue.localizedForDisplay)"
                                        : "\(Int(progress * 100))% EXP"
                            )
                            .font(
                                .system(
                                    size: isEvolutionLocked ? 12 : 14,
                                    weight: .bold,
                                    design: .rounded
                                )
                                .monospacedDigit()
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        }
                        .tracking(1.0)
                        .foregroundStyle(isEvolutionLocked ? NanoTheme.orange : NanoTheme.teal)
                        .contentTransition(.numericText())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(
                            PixelRect(cornerRadius: 8)
                                .fill(NanoTheme.background.opacity(0.90))
                                .stroke(
                                    (isEvolutionLocked ? NanoTheme.orange : NanoTheme.teal)
                                        .opacity(0.62),
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .appTourTarget(.expBadge)
                    .id(AppTourTarget.expBadge)
                    .accessibilityLabel(
                        isEvolutionLocked
                            ? "Evolution is locked. Upgrade to Pro to evolve \(stage.name)."
                            : "\(stepsRemaining) steps to \(nextMilestone.accessibilityName)"
                    )
                }
                .offset(y: 20)
            }
            .padding(.bottom, 24)

            if let onNameTap {
                Button(action: onNameTap) { creatureName }
                    .buttonStyle(.plain)
                    .accessibilityHint("Adds 100 simulated steps")
            } else {
                creatureName
            }
            if isEvolutionLocked {
                // One line that never wraps, so it can't push Home down.
                Text(uncountedSteps > 0
                     ? "\(uncountedSteps.formatted()) steps aren’t counting toward evolution."
                     : "Upgrade so your steps count toward evolution.")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NanoTheme.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText(value: Double(uncountedSteps)))
                    .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var creatureName: some View {
        Text(stage.name)
            .font(.system(size: 24, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }
}

struct TodayStepsSection: View {
    let steps: Double
    let dailyGoal: Int
    let animationEnergy: Double

    var body: some View {
        VStack(spacing: 6) {
            Text("TODAY'S STEPS")
                .font(.system(size: 11, weight: .semibold))
                .tracking(2.7)
                .foregroundStyle(NanoTheme.teal.opacity(0.88))

            HStack(alignment: .lastTextBaseline, spacing: 5) {
                EnergizedStepCounter(
                    value: steps,
                    energy: animationEnergy
                )
                    .font(.system(size: 52, weight: .semibold).monospacedDigit())
                    .foregroundStyle(NanoTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Text("/ \(dailyGoal.formatted())")
                    .font(.system(size: 18, weight: .regular, design: .rounded).monospacedDigit())
                    .foregroundStyle(NanoTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

        }
    }
}

private struct EnergizedStepCounter: View {
    let value: Double
    let energy: Double

    var body: some View {
        ZStack {
            CountingStepText(value: value)

            CountingStepText(value: value)
                .foregroundStyle(NanoTheme.cyan)
                .opacity(energy * 0.24)
                .blur(radius: 5 + 5 * energy)
                .blendMode(.plusLighter)
        }
        .scaleEffect(1 + 0.018 * energy)
        .shadow(
            color: NanoTheme.teal.opacity(0.46 * energy),
            radius: 8 + 10 * energy
        )
    }
}

private struct CountingStepText: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(max(0, Int(value.rounded(.down))).formatted())
    }
}

struct DailyMetricsPanel: View {
    let distanceKilometers: Double
    let distanceUnit: DistanceUnitPreference
    let calories: Int
    let activeMinutes: Int

    var body: some View {
        HStack(spacing: 0) {
            MetricColumn(
                icon: "point.bottomleft.forward.to.point.topright.scurvepath",
                value: distanceUnit.value(fromKilometers: distanceKilometers)
                    .formatted(.number.precision(.fractionLength(1))),
                unit: distanceUnit.abbreviation,
                title: String(localized: "DISTANCE"),
                color: NanoTheme.teal
            )
            Divider().overlay(NanoTheme.teal.opacity(0.22)).frame(height: 62)
            MetricColumn(
                icon: "flame.fill",
                value: calories.formatted(),
                unit: String(localized: "KCAL"),
                title: String(localized: "CALORIES"),
                color: NanoTheme.orange
            )
            Divider().overlay(NanoTheme.teal.opacity(0.22)).frame(height: 62)
            MetricColumn(
                icon: "timer",
                value: activeMinutes.formatted(),
                unit: "MIN",
                title: String(localized: "ACTIVE TIME"),
                color: NanoTheme.green
            )
        }
        .padding(.vertical, 14)
        .background(
            PixelRect(cornerRadius: 20, style: .continuous)
                .fill(NanoTheme.teal.opacity(0.05))
                .stroke(NanoTheme.teal.opacity(0.35), lineWidth: 1.1)
        )
    }
}

private struct MetricColumn: View {
    let icon: String
    let value: String
    let unit: String
    let title: String
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(color)
            Text(value)
                .lineLimit(1).minimumScaleFactor(0.75)
                .font(.system(size: 21, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.62), value: value)
            Text(unit)
                .lineLimit(1).minimumScaleFactor(0.75)
                .font(.system(size: 8, weight: .black))
                .tracking(1.1)
                .foregroundStyle(NanoTheme.secondaryText)
            Text(title)
                .font(.system(size: 7, weight: .black))
                .tracking(0.9)
                .foregroundStyle(NanoTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Home redesign preview

/// A live preview of the proposed Home (creature on an evolution platform, one
/// Today card, and the friends leaderboard), opened from Settings › Developer.
/// It reads the real store but changes nothing, so the current Home stays as is.
struct HomeRedesignPreview: View {
    @Environment(AppStore.self) private var store
    @Environment(FriendsStore.self) private var friends: FriendsStore?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var activeSheet: LabSheet?

    private var reducesMotion: Bool { systemReduceMotion || store.reduceMotion }

    var body: some View {
        ZStack {
            NanoTheme.background.ignoresSafeArea()
            LabGridBackground().ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    header
                    HomePreviewEvolutionPlatform(
                        stage: store.currentStage,
                        progress: store.hatchProgress,
                        milestone: milestone,
                        isLocked: store.isEvolutionLocked,
                        animates: !reducesMotion,
                        onTap: { activeSheet = .creature }
                    )
                    .padding(.top, 4)
                    nameRow
                        .padding(.top, 14)
                    HomePreviewTodayCard(
                        steps: store.displayedTodaySteps,
                        dailyGoal: store.dailyGoal,
                        distanceKilometers: store.distanceKilometersToday,
                        distanceUnit: store.distanceUnit,
                        calories: store.caloriesToday,
                        activeMinutes: store.activeMinutesToday,
                        records: store.displayedRecentWeek
                    )
                    .padding(.top, 12)
                    HomePreviewFriendsCard(
                        friends: friends,
                        myStage: store.currentStage,
                        myWeekSteps: myWeekSteps,
                        catalog: store.catalog,
                        onOpen: { activeSheet = .leaderboard }
                    )
                    .padding(.top, 10)
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // The real tab bar, so the preview shows exactly what fits above it.
                // There is no close button on top of the design: leaving Home
                // (Stats, Dex, Settings or the walk button) leaves the preview.
                NanobeastsTabBar(
                    selectedTab: Binding(get: { .lab }, set: { _ in dismiss() }),
                    homeIconName: store.currentStage.isEgg ? "HomeEggTabIcon" : "HomeEvolutionTabIcon",
                    reduceMotion: reducesMotion,
                    hapticsEnabled: store.hapticsEnabled,
                    accent: NanoTheme.teal,
                    openWorkouts: { dismiss() }
                )
                .accessibilityHint("Closes the Home preview")
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .streak:
                StreakSummaryView(
                    records: store.badgeEvaluationHistory,
                    dailyGoal: store.dailyGoal,
                    dailyGoalHistory: store.dailyGoalHistory,
                    hapticsEnabled: store.hapticsEnabled,
                    reducesMotion: store.reduceMotion
                )
                .presentationDetents([.large])
            case .creature:
                CreatureDetailView(stage: store.currentStage, isLocked: false)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            case .leaderboard:
                LeaderboardView()
                    .presentationDetents([.large])
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(greeting),")
                    .font(.system(size: 13, weight: .regular))
                    .tracking(1.4)
                    .foregroundStyle(NanoTheme.secondaryText)
                Text(store.playerName.isEmpty ? String(localized: "RESEARCHER") : store.playerName.localizedForDisplay.uppercased())
                    .font(.system(size: 23, weight: .bold))
                    .tracking(2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            Spacer(minLength: 8)
            HomePreviewStreakPill(streak: store.displayedCurrentStreak) { activeSheet = .streak }
        }
    }

    private var nameRow: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(store.currentStage.name)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 8)
            if store.isEvolutionLocked {
                Text("Upgrade to keep evolving")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NanoTheme.orange)
            } else {
                Text("**\(stepsRemaining.formatted())** steps to \(milestone.accessibilityName)")
                    .font(.system(size: 12))
                    .foregroundStyle(NanoTheme.secondaryText)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var stepsRemaining: Int { max(store.currentTarget - store.hatchProgressSteps, 0) }

    private var milestone: ProgressMilestone {
        if store.currentStage.isEgg { return .hatch }
        if store.currentStage.id == store.currentFamily.stages.last?.id { return .mature }
        return .evolve
    }

    /// This week's steps, Sunday (or the locale's first day) through today.
    private var myWeekSteps: Int {
        let calendar = Calendar.autoupdatingCurrent
        guard let start = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else { return 0 }
        return store.displayedRecentWeek.filter { $0.day >= start }.reduce(0) { $0 + $1.steps }
    }

    private var greeting: String {
        switch Calendar.autoupdatingCurrent.component(.hour, from: Date()) {
        case 5..<12: String(localized: "Good morning")
        case 12..<17: String(localized: "Good afternoon")
        default: String(localized: "Good evening")
        }
    }
}

/// The Home streak readout (flame, Space Mono count, Aldrich label) on one line,
/// spelled out as "180 DAY STREAK" so the number is never ambiguous.
private struct HomePreviewStreakPill: View {
    let streak: Int
    let action: () -> Void
    @State private var trigger = 0

    var body: some View {
        Button {
            trigger &+= 1
            action()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                StreakFlameMark(size: 15, animationTrigger: trigger)
                Text(streak.formatted())
                    .font(NanoFont.spaceMono(16, bold: true))
                    .monospacedDigit()
                    .foregroundStyle(NanoTheme.text)
                Text("DAY STREAK")
                    .font(NanoFont.aldrich(9))
                    .tracking(0.8)
                    .foregroundStyle(NanoTheme.secondaryText)
            }
            .lineLimit(1)
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StreakReadoutButtonStyle())
        .accessibilityLabel("\(streak) day streak. Show streak details.")
        .onAppear { trigger &+= 1 }
        .onChange(of: streak) { trigger &+= 1 }
    }
}

/// The creature stands on its lab platform; the platform's rim fills toward the
/// next hatch or evolution, so it never reads as a second "today" bar.
private struct HomePreviewEvolutionPlatform: View {
    let stage: CreatureStage
    let progress: Double
    let milestone: ProgressMilestone
    let isLocked: Bool
    let animates: Bool
    let onTap: () -> Void

    private var clamped: Double { min(max(progress, 0), 1) }

    private var label: String {
        if isLocked { return String(localized: "EVOLUTION LOCKED") }
        let percent = "\(Int(clamped * 100))%"
        switch milestone {
        case .hatch: return String(localized: "HATCHING \(percent)")
        case .evolve: return String(localized: "EVOLUTION \(percent)")
        case .mature: return String(localized: "MATURITY \(percent)")
        }
    }

    var body: some View {
        let tint = isLocked ? NanoTheme.orange : NanoTheme.teal
        Button(action: onTap) {
            ZStack(alignment: .bottom) {
                ZStack {
                    Ellipse().fill(tint.opacity(0.07))
                    Ellipse().fill(Color.black.opacity(0.5)).padding(.horizontal, 36).padding(.vertical, 11)
                    Ellipse().stroke(NanoTheme.elevated, lineWidth: 6)
                    Ellipse()
                        .trim(from: 0, to: clamped)
                        .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        // Start at the left rim and sweep across the front.
                        .scaleEffect(x: -1, y: 1)
                        .shadow(color: tint.opacity(0.8), radius: 6)
                }
                .frame(width: 248, height: 54)
                .padding(.bottom, 14)

                AnimatedCreatureArtworkView(stage: stage, isPlaying: animates)
                    .frame(width: 200, height: 200)
                    .padding(.bottom, 36)

                Text(label)
                    .font(NanoFont.aldrich(11)).tracking(1.3)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(NanoTheme.background, in: PixelRect(cornerRadius: 8))
                    .overlay(PixelRect(cornerRadius: 8).stroke(tint.opacity(0.55), lineWidth: 1))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 240)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(stage.name). \(label.capitalized). Opens specimen profile.")
    }
}

/// Today's steps, distance, calories, active minutes and the week, in one card.
private struct HomePreviewTodayCard: View {
    let steps: Int
    let dailyGoal: Int
    let distanceKilometers: Double
    let distanceUnit: DistanceUnitPreference
    let calories: Int
    let activeMinutes: Int
    let records: [DailyStepRecord]

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(steps.formatted())
                        .font(.system(size: 36, weight: .bold))
                        .monospacedDigit()
                    Text("/ \(dailyGoal.formatted()) steps")
                        .font(.system(size: 13))
                        .foregroundStyle(NanoTheme.secondaryText)
                }
                Spacer()
                Text("TODAY")
                    .font(NanoFont.aldrich(10)).tracking(1.6)
                    .foregroundStyle(NanoTheme.teal)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    PixelRect(cornerRadius: 8).fill(NanoTheme.elevated)
                    PixelRect(cornerRadius: 8)
                        .fill(LinearGradient(colors: [NanoTheme.teal, NanoTheme.cyan], startPoint: .leading, endPoint: .trailing))
                        .frame(width: proxy.size.width * min(Double(steps) / Double(max(dailyGoal, 1)), 1))
                }
            }
            .frame(height: 6)
            HStack {
                metric("point.bottomleft.forward.to.point.topright.scurvepath", NanoTheme.teal,
                       distanceUnit.value(fromKilometers: distanceKilometers).formatted(.number.precision(.fractionLength(1))),
                       distanceUnit.abbreviation.lowercased())
                Spacer()
                metric("flame.fill", NanoTheme.orange, calories.formatted(), "kcal")
                Spacer()
                metric("timer", NanoTheme.green, activeMinutes.formatted(), "min")
            }
            Rectangle().fill(NanoTheme.elevated).frame(height: 1)
            weekRow
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(NanoTheme.surface, in: PixelRect(cornerRadius: 26, style: .continuous))
        .overlay(PixelRect(cornerRadius: 26, style: .continuous).stroke(NanoTheme.border, lineWidth: 1))
    }

    private func metric(_ symbol: String, _ color: Color, _ value: String, _ unit: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
            Text(value).font(.system(size: 14, weight: .semibold)).foregroundStyle(NanoTheme.text)
            + Text(" \(unit)").font(.system(size: 13)).foregroundStyle(NanoTheme.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private var weekRow: some View {
        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: Date())
        let offset = (calendar.component(.weekday, from: today) - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
        let stepsByDay = Dictionary(records.map { (calendar.startOfDay(for: $0.day), $0.steps) },
                                    uniquingKeysWith: { _, latest in latest })
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let steps = stepsByDay[day] ?? 0
                let isToday = calendar.isDateInToday(day)
                VStack(spacing: 4) {
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(NanoFont.aldrich(10))
                        .foregroundStyle(isToday ? NanoTheme.teal : NanoTheme.secondaryText)
                    ZStack {
                        if steps >= dailyGoal {
                            Circle().fill(NanoTheme.teal.opacity(0.4))
                        } else if isToday || steps > 0 {
                            Circle().stroke(NanoTheme.elevated, lineWidth: 2)
                            Circle()
                                .trim(from: 0, to: min(Double(steps) / Double(max(dailyGoal, 1)), 1))
                                .stroke(NanoTheme.teal, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        } else {
                            Circle().stroke(NanoTheme.elevated, lineWidth: 1.5)
                        }
                    }
                    .frame(width: 16, height: 16)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week's daily goals")
    }
}

/// This week's friends standings. With no friends yet it shows the player and
/// "Add Friend" slots, like StepsApp, so the leaderboard is never hidden.
private struct HomePreviewFriendsCard: View {
    let friends: FriendsStore?
    let myStage: CreatureStage
    let myWeekSteps: Int
    let catalog: CreatureCatalog
    let onOpen: () -> Void

    private struct Row: Identifiable {
        let id: String
        let rank: Int
        let name: String?
        let stage: CreatureStage?
        let steps: Int?
        let isMe: Bool
    }

    private var rows: [Row] {
        guard let friends, friends.isSignedIn, friends.hasFriends else {
            return [Row(id: "me", rank: 1, name: String(localized: "You"), stage: myStage, steps: myWeekSteps, isMe: true),
                    Row(id: "add-2", rank: 2, name: nil, stage: nil, steps: nil, isMe: false),
                    Row(id: "add-3", rank: 3, name: nil, stage: nil, steps: nil, isMe: false)]
        }
        let ranking = Array(friends.weekRanking.enumerated())
        var shown = Array(ranking.prefix(3))
        // Always keep the player in view: the top two, then them.
        if !shown.contains(where: { $0.element.isMe }), let me = ranking.first(where: { $0.element.isMe }) {
            shown = Array(ranking.prefix(2)) + [me]
        }
        var result = shown.map { index, entry in
            Row(id: entry.id, rank: index + 1, name: entry.isMe ? String(localized: "You") : entry.displayName,
                stage: catalog.stage(forImageKey: entry.avatarKey), steps: entry.week, isMe: entry.isMe)
        }
        while result.count < 3 {
            result.append(Row(id: "add-\(result.count + 1)", rank: result.count + 1, name: nil, stage: nil, steps: nil, isMe: false))
        }
        return result
    }

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 8) {
                HStack {
                    Label("Friends this week", systemImage: "trophy.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(NanoTheme.text)
                        .labelStyle(HomePreviewTintedIconLabel())
                    Spacer()
                    Text("Leaderboard ›")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NanoTheme.teal)
                }
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        Text("\(row.rank)")
                            .font(NanoFont.spaceMono(13))
                            .foregroundStyle(row.isMe ? NanoTheme.teal : NanoTheme.secondaryText)
                            .frame(width: 16, alignment: .leading)
                        if let name = row.name {
                            FriendAvatar(stage: row.stage, size: 28)
                            Text(name)
                                .font(.system(size: 14, weight: row.isMe ? .semibold : .regular))
                                .foregroundStyle(row.isMe ? NanoTheme.teal : NanoTheme.text)
                                .lineLimit(1)
                            Spacer()
                            Text((row.steps ?? 0).formatted())
                                .font(.system(size: 14, weight: row.isMe ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(row.isMe ? NanoTheme.teal : NanoTheme.secondaryText)
                        } else {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(NanoTheme.secondaryText)
                                .frame(width: 28, height: 28)
                                .overlay(Circle().stroke(NanoTheme.secondaryText.opacity(0.6),
                                                         style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])))
                            Text("Add Friend")
                                .font(.system(size: 14))
                                .foregroundStyle(NanoTheme.secondaryText)
                            Spacer()
                        }
                    }
                    .frame(height: 32)
                    .padding(.horizontal, row.isMe ? 8 : 0)
                    .background(row.isMe ? NanoTheme.teal.opacity(0.10) : .clear,
                                in: PixelRect(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, row.isMe ? -8 : 0)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(NanoTheme.surface, in: PixelRect(cornerRadius: 26, style: .continuous))
            .overlay(PixelRect(cornerRadius: 26, style: .continuous).stroke(NanoTheme.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the friends leaderboard")
    }
}

private struct HomePreviewTintedIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) {
            configuration.icon.foregroundStyle(NanoTheme.teal)
            configuration.title
        }
    }
}

// MARK: - Retro Home

/// The active creature's habitat, full screen behind Home, darkened at the top
/// and bottom so the header and panels stay readable.
struct RetroHabitatBackdrop: View {
    let habitat: NanoHabitat
    var animates = true

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Color.clear
            .overlay {
                UpdateArt.view(habitat.imageName)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFill()
            }
            .overlay {
                if let ambience = HabitatAmbience.of(habitat) {
                    HabitatAmbienceLayer(ambience: ambience, animates: animates && scenePhase == .active)
                }
            }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.55), location: 0),
                        .init(color: .black.opacity(0), location: 0.22),
                        .init(color: .black.opacity(0), location: 0.62),
                        .init(color: .black.opacity(0.35), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The pixel creature standing (or floating) in its habitat, with its name,
/// stage and a segmented EXP bar.
struct RetroCreatureHero: View {
    let stage: CreatureStage
    let progress: Double
    let stepsRemaining: Int
    let nextMilestone: ProgressMilestone
    let isSyncingSteps: Bool
    let isEvolutionLocked: Bool
    var uncountedSteps = 0
    let animationEnergy: Double
    let showStepsRemaining: Bool
    let spriteSize: CGFloat
    let animates: Bool
    let onEXPBadgeTap: () -> Void
    let onCreatureTap: () -> Void
    var onNameTap: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                sprite(side: min(proxy.size.width, proxy.size.height))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
                .frame(minHeight: 110, maxHeight: spriteSize)
                .contentShape(Rectangle())
                .onTapGesture(perform: onCreatureTap)
                .appTourTarget(.ring)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Open \(stage.name) specimen profile")

            Group {
                if let onNameTap {
                    Button(action: onNameTap) { creatureName }
                        .buttonStyle(.plain)
                        .accessibilityHint("Adds 100 simulated steps")
                } else {
                    creatureName
                }
            }
            .padding(.top, 10)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                // A soft shade behind the name so it reads over any scene.
                Ellipse()
                    .fill(RadialGradient(colors: [.black.opacity(0.5), .black.opacity(0.25), .clear],
                                         center: .center, startRadius: 0, endRadius: 170))
                    .frame(width: 340, height: 110)
                    .offset(y: 18)
                    .allowsHitTesting(false)
            }

            Text("STAGE \(stage.stage)")
                .font(NanoFont.pixel(9))
                .tracking(3)
                .foregroundStyle(NanoTheme.text.opacity(0.9))
                .shadow(color: .black.opacity(0.8), radius: 2)
                .padding(.top, 8)

            expRow
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)

            if isEvolutionLocked {
                Text(uncountedSteps > 0
                     ? "\(uncountedSteps.formatted()) steps aren’t counting toward evolution."
                     : "Upgrade so your steps count toward evolution.")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NanoTheme.orange)
                    .shadow(color: .black.opacity(0.8), radius: 2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func sprite(side spriteSize: CGFloat) -> some View {
        // Every creature stands on the ground: no hovering or bobbing, just a
        // short swell when steps come in, anchored at its feet.
        let feet = spriteSize * PixelArt.feetFraction(for: stage)
        return ZStack {
            artwork
                .frame(width: spriteSize, height: spriteSize)
                .scaleEffect(1 + 0.03 * animationEnergy, anchor: UnitPoint(x: 0.5, y: feet / spriteSize))
            if let foreground = HomeScene.of(stage)?.foreground {
                UpdateArt.view(foreground)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: spriteSize, height: spriteSize)
                    .scaleEffect(1 + 0.03 * animationEnergy, anchor: UnitPoint(x: 0.5, y: feet / spriteSize))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: spriteSize, height: spriteSize)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: CreatureFeetKey.self,
                                       value: proxy.frame(in: .global).minY + feet)
            }
        }
    }

    @ViewBuilder
    private var artwork: some View {
        if let name = HomeScene.of(stage)?.idleAnimation, let data = UpdateArt.data(name) {
            PixelAnimationView(data: data)
        } else if let image = PixelArt.image(for: stage) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            CreatureArtworkView(stage: stage)
        }
    }

    private var creatureName: some View {
        Text(stage.name.uppercased())
            .font(NanoFont.pixel(24))
            .foregroundStyle(NanoTheme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .shadow(color: .black.opacity(0.85), radius: 0, x: 2, y: 2)
            .shadow(color: .black.opacity(0.5), radius: 6)
    }

    private var expLabel: String {
        if isSyncingSteps { return String(localized: "SYNCING") }
        if isEvolutionLocked { return String(localized: "UPGRADE") }
        if showStepsRemaining {
            return "\(stepsRemaining.formatted()) TO \(nextMilestone.rawValue.localizedForDisplay)"
        }
        return "\(Int(progress * 100))% EXP"
    }

    private var expRow: some View {
        HStack(spacing: 10) {
            PixelSegmentBar(progress: progress, segments: 10,
                            tint: isEvolutionLocked ? NanoTheme.orange : NanoTheme.teal)
                .frame(height: 18)

            Button(action: onEXPBadgeTap) {
                HStack(spacing: 6) {
                    if isSyncingSteps {
                        ProgressView().controlSize(.mini).tint(NanoTheme.background)
                    } else if isEvolutionLocked {
                        Image(systemName: "lock.fill").font(.system(size: 10, weight: .black))
                    }
                    Text(expLabel)
                        .font(NanoFont.pixel(10))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                }
                .foregroundStyle(NanoTheme.background)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(PixelRect(cornerRadius: 10).fill(isEvolutionLocked ? NanoTheme.orange : NanoTheme.teal))
            }
            .buttonStyle(.plain)
            .appTourTarget(.expBadge)
            .id(AppTourTarget.expBadge)
            .accessibilityLabel(
                isEvolutionLocked
                    ? "Evolution is locked. Upgrade to Pro to evolve \(stage.name)."
                    : "\(stepsRemaining) steps to \(nextMilestone.accessibilityName)"
            )
        }
        .padding(.horizontal, 18)
    }
}

/// A chunky, segmented progress bar.
struct PixelSegmentBar: View {
    let progress: Double
    var segments = 10
    var tint: Color = NanoTheme.teal

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(progress, 0), 1)
            let inner = max(0, proxy.size.width - 8)
            ZStack(alignment: .leading) {
                PixelRect(cornerRadius: 8)
                    .fill(NanoTheme.background.opacity(0.85))
                PixelRect(cornerRadius: 8)
                    .stroke(tint, lineWidth: 2)
                Rectangle()
                    .fill(tint)
                    .frame(width: inner * clamped)
                    .padding(4)
                HStack(spacing: 0) {
                    ForEach(1..<segments, id: \.self) { _ in
                        Spacer(minLength: 0)
                        Rectangle()
                            .fill(NanoTheme.background.opacity(0.85))
                            .frame(width: 2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(4)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Today's steps and the day's other metrics in one solid panel, so the data
/// never gets lost in the art behind it.
struct RetroTodayPanel: View {
    let steps: Double
    let dailyGoal: Int
    let animationEnergy: Double
    let distanceKilometers: Double
    let distanceUnit: DistanceUnitPreference
    let calories: Int
    let activeMinutes: Int

    #if DEBUG
    /// Development only, for layout checks: launch with NANOBEASTS_PREVIEW_STEPS,
    /// _GOAL, _DISTANCE_KM, _CALORIES or _ACTIVE_MINUTES to show those numbers in
    /// the panel. Display only; nothing is saved.
    private static let previewEnvironment = ProcessInfo.processInfo.environment
    static let previewSteps = previewEnvironment["NANOBEASTS_PREVIEW_STEPS"].flatMap(Double.init)
    static let previewGoal = previewEnvironment["NANOBEASTS_PREVIEW_GOAL"].flatMap(Int.init)
    static let previewDistanceKilometers = previewEnvironment["NANOBEASTS_PREVIEW_DISTANCE_KM"].flatMap(Double.init)
    static let previewCalories = previewEnvironment["NANOBEASTS_PREVIEW_CALORIES"].flatMap(Int.init)
    static let previewActiveMinutes = previewEnvironment["NANOBEASTS_PREVIEW_ACTIVE_MINUTES"].flatMap(Int.init)
    #else
    static let previewSteps: Double? = nil
    static let previewGoal: Int? = nil
    static let previewDistanceKilometers: Double? = nil
    static let previewCalories: Int? = nil
    static let previewActiveMinutes: Int? = nil
    #endif

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 9) {
                Text("TODAY'S STEPS")
                    .font(NanoFont.Silk.pixel(10))
                    .tracking(1.2)
                    .foregroundStyle(NanoTheme.text.opacity(0.92))
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    RetroStepCount(value: steps)
                        .font(NanoFont.Silk.pixel(34))
                        .foregroundStyle(Color(red: 0.97, green: 0.95, blue: 0.88))
                        .shadow(color: NanoTheme.teal.opacity(0.6 * animationEnergy), radius: 10)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    Text("/ \(dailyGoal.formatted())")
                        .font(NanoFont.Silk.pixel(17))
                        .foregroundStyle(NanoTheme.text.opacity(0.78))
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity)

                Text("Every step brings evolution closer.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(NanoTheme.text.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(PixelRect(cornerRadius: 20).fill(Color(red: 0.01, green: 0.05, blue: 0.045).opacity(0.72)))
            .overlay(PixelRect(cornerRadius: 20).stroke(NanoTheme.teal.opacity(0.5), lineWidth: 2))
            .appTourTarget(.todaySteps)

            HStack(spacing: 0) {
                metric(icon: "mappin.circle.fill", tint: NanoTheme.teal,
                       value: distanceUnit.value(fromKilometers: distanceKilometers)
                        .formatted(.number.precision(.fractionLength(1))),
                       unit: distanceUnit.abbreviation, title: String(localized: "DISTANCE"))
                metricDivider
                metric(icon: "flame.fill", tint: NanoTheme.orange, value: calories.formatted(),
                       unit: String(localized: "KCAL"), title: String(localized: "CALORIES"))
                metricDivider
                metric(icon: "stopwatch", tint: NanoTheme.teal, value: activeMinutes.formatted(),
                       unit: "MIN", title: String(localized: "ACTIVE TIME"))
            }
            .padding(.vertical, 10)
            .background(PixelRect(cornerRadius: 12).fill(Color(red: 0.01, green: 0.05, blue: 0.045).opacity(0.58)))
            .appTourTarget(.metrics)
        }
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(NanoTheme.teal.opacity(0.3))
            .frame(width: 2, height: 40)
            .accessibilityHidden(true)
    }

    private func metric(icon: String, tint: Color, value: String, unit: String, title: String) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .lastTextBaseline, spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(tint)
                    .fixedSize()
                (Text(value)
                    .font(NanoFont.Silk.pixel(16))
                    .foregroundStyle(NanoTheme.text)
                 + Text(" \(unit)")
                    .font(NanoFont.Silk.pixel(8))
                    .foregroundStyle(NanoTheme.text.opacity(0.85)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .contentTransition(.numericText())
                    .animation(.smooth(duration: 0.62), value: value)
            }
            .padding(.horizontal, 4)
            Text(title)
                .font(NanoFont.Silk.pixel(8))
                .tracking(0.4)
                .foregroundStyle(NanoTheme.teal.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A square with stepped, pixel-cut corners: reads as round from afar, blocky up close.
private struct PixelDot: Shape {
    func path(in rect: CGRect) -> Path {
        let u = max(1, (min(rect.width, rect.height) / 8).rounded())
        let x0 = rect.minX, y0 = rect.minY, x1 = rect.maxX, y1 = rect.maxY
        var p = Path()
        p.addLines([
            CGPoint(x: x0 + u, y: y0), CGPoint(x: x1 - u, y: y0),
            CGPoint(x: x1 - u, y: y0 + u), CGPoint(x: x1, y: y0 + u),
            CGPoint(x: x1, y: y1 - u), CGPoint(x: x1 - u, y: y1 - u),
            CGPoint(x: x1 - u, y: y1), CGPoint(x: x0 + u, y: y1),
            CGPoint(x: x0 + u, y: y1 - u), CGPoint(x: x0, y: y1 - u),
            CGPoint(x: x0, y: y0 + u), CGPoint(x: x0 + u, y: y0 + u),
        ])
        p.closeSubpath()
        return p
    }
}

/// Bracket corners and dot trims that frame a retro panel instead of a full border.
private struct PanelCornerTrim: View {
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 7
            let arm: CGFloat = 22
            let line: CGFloat = 3
            let bend: CGFloat = 9
            var brackets = Path()
            brackets.move(to: CGPoint(x: inset, y: inset + arm))
            brackets.addArc(tangent1End: CGPoint(x: inset, y: inset),
                            tangent2End: CGPoint(x: inset + arm, y: inset), radius: bend)
            brackets.addLine(to: CGPoint(x: inset + arm, y: inset))
            brackets.move(to: CGPoint(x: size.width - inset, y: size.height - inset - arm))
            brackets.addArc(tangent1End: CGPoint(x: size.width - inset, y: size.height - inset),
                            tangent2End: CGPoint(x: size.width - inset - arm, y: size.height - inset), radius: bend)
            brackets.addLine(to: CGPoint(x: size.width - inset - arm, y: size.height - inset))
            context.stroke(brackets, with: .color(tint), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))

            let dot: CGFloat = 5
            for index in 0..<3 {
                let step = CGFloat(index) * (dot + 4)
                context.fill(Path(roundedRect: CGRect(x: size.width - 20 - dot - step, y: 14, width: dot, height: dot), cornerRadius: 1.5),
                             with: .color(tint.opacity(0.9)))
                context.fill(Path(roundedRect: CGRect(x: 20 + step, y: size.height - 14 - dot, width: dot, height: dot), cornerRadius: 1.5),
                             with: .color(tint.opacity(0.9)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Counts up as the step sync animates.
struct RetroStepCount: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(max(0, Int(value.rounded(.down))).formatted())
    }
}

// MARK: - Habitat ambience

/// Signature ambient animations drawn over each habitat's still 852 × 1846
/// pixel art: branching lightning & storm rain, undulating aurora curtains,
/// flowing waterfalls & water ripples, volumetric moonbeams, racing neon
/// circuits, rising steam/smoke plumes, spirit wisps, tumbling petals/leaves,
/// shooting stars, 4-point sparkles, flickering flames, and floating motes.
struct HabitatAmbience {
    struct Glow {
        enum Kind { case flame, pulse, flow }
        let x: CGFloat
        let y: CGFloat
        let radius: CGFloat
        let color: Color
        let kind: Kind
        var intensity: Double = 1
        var phaseOffset: Double = 0
    }

    struct Mist {
        let y: CGFloat
        let height: CGFloat
        let opacity: Double
        let drift: CGFloat
        let speed: Double
    }

    struct Plume {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
        let color: Color
        var opacity: Double = 0.26
        var speed: Double = 0.20
        var drift: CGFloat = 10
    }

    struct Waterfall {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
        let color: Color
        var speed: Double = 1.1
        var bands: Int = 14
    }

    struct Ripple {
        let x: CGFloat
        let y: CGFloat
        let maxRadius: CGFloat
        let color: Color
        var period: Double = 3.2
        var phase: Double = 0
    }

    struct LightBeam {
        let topX: CGFloat
        let topY: CGFloat
        let bottomX: CGFloat
        let bottomY: CGFloat
        let topWidth: CGFloat
        let bottomWidth: CGFloat
        let color: Color
        var opacity: Double = 0.14
        var speed: Double = 0.35
    }

    struct LightningBolt {
        /// Normalized points tracing a bolt path in 0...1 artwork space.
        let points: [(CGFloat, CGFloat)]
        /// Optional side forks branching from the bolt.
        let forks: [[(CGFloat, CGFloat)]]
        let color: Color
        let period: Double
        let phase: Double
        /// Sky-wide sheet flash intensity (0 = local arc only, >0 = illuminates upper storm sky).
        var skyFlash: Double = 0.32
    }

    struct Rain {
        let color: Color
        var count: Int = 34
        var angle: CGFloat = 0.24
        var band: ClosedRange<CGFloat> = 0.02...0.56
        var opacity: Double = 0.34
    }

    struct Aurora {
        let startX: CGFloat
        let endX: CGFloat
        let baseY: CGFloat
        let height: CGFloat
        let primaryColor: Color
        let secondaryColor: Color
        var opacity: Double = 0.42
        var speed: Double = 0.55
    }

    struct CircuitPulse {
        let points: [(CGFloat, CGFloat)]
        let color: Color
        let period: Double
        let phase: Double
    }

    struct Sparkle {
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let color: Color
        var speed: Double = 1.6
        var phase: Double = 0
    }

    struct LeafPetal {
        let colors: [Color]
        var count: Int = 14
        var band: ClosedRange<CGFloat> = 0.18...0.95
        var windX: CGFloat = 0.32
        var fallY: CGFloat = 0.45
    }

    struct SpiritWisp {
        let x: CGFloat
        let y: CGFloat
        let rise: CGFloat
        let sway: CGFloat
        let color: Color
        let period: Double
        let phase: Double
    }

    struct Meteor {
        let startX: CGFloat
        let startY: CGFloat
        let endX: CGFloat
        let endY: CGFloat
        let color: Color
        let period: Double
        let phase: Double
    }

    enum MoteMotion { case rise, drift, fall }

    var glows: [Glow] = []
    var mists: [Mist] = []
    var mistColor: Color = .white
    var plumes: [Plume] = []
    var waterfalls: [Waterfall] = []
    var ripples: [Ripple] = []
    var beams: [LightBeam] = []
    var lightning: [LightningBolt] = []
    var rain: Rain?
    var auroras: [Aurora] = []
    var circuits: [CircuitPulse] = []
    var sparkles: [Sparkle] = []
    var leaves: LeafPetal?
    var wisps: [SpiritWisp] = []
    var meteors: [Meteor] = []
    var moteColors: [Color] = []
    var moteCount = 0
    var moteBand: ClosedRange<CGFloat> = 0.3...0.95
    var moteMotion: MoteMotion = .rise
    var moteSpeed: Double = 1

    static func of(_ habitat: NanoHabitat) -> HabitatAmbience? {
        switch habitat {
        case .moonlitWoodland:
            let moonlight = Color(red: 0.76, green: 0.94, blue: 1.0)
            let firefly = Color(red: 0.62, green: 1.0, blue: 0.44)
            let warmGold = Color(red: 0.94, green: 0.98, blue: 0.56)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.685, y: 0.125, radius: 60, color: moonlight, kind: .pulse, intensity: 0.72),
                    Glow(x: 0.095, y: 0.725, radius: 28, color: firefly, kind: .flame, intensity: 0.85),
                    Glow(x: 0.175, y: 0.895, radius: 24, color: firefly, kind: .pulse, intensity: 0.8),
                    Glow(x: 0.875, y: 0.655, radius: 24, color: warmGold, kind: .pulse, intensity: 0.75),
                    Glow(x: 0.940, y: 0.715, radius: 28, color: firefly, kind: .flame, intensity: 0.85),
                    Glow(x: 0.855, y: 0.815, radius: 26, color: firefly, kind: .pulse, intensity: 0.8),
                ],
                mists: [
                    Mist(y: 0.44, height: 115, opacity: 0.13, drift: 32, speed: 0.045),
                ],
                mistColor: Color(red: 0.52, green: 0.90, blue: 0.86),
                beams: [
                    LightBeam(topX: 0.68, topY: 0.12, bottomX: 0.36, bottomY: 0.50, topWidth: 0.05, bottomWidth: 0.20, color: moonlight, opacity: 0.16, speed: 0.42),
                    LightBeam(topX: 0.70, topY: 0.13, bottomX: 0.54, bottomY: 0.49, topWidth: 0.06, bottomWidth: 0.22, color: moonlight, opacity: 0.18, speed: 0.34),
                    LightBeam(topX: 0.72, topY: 0.14, bottomX: 0.70, bottomY: 0.46, topWidth: 0.04, bottomWidth: 0.15, color: moonlight, opacity: 0.12, speed: 0.48),
                ],
                sparkles: [
                    Sparkle(x: 0.220, y: 0.048, size: 5, color: moonlight, speed: 1.5, phase: 0.2),
                    Sparkle(x: 0.485, y: 0.058, size: 5, color: moonlight, speed: 1.9, phase: 1.4),
                    Sparkle(x: 0.840, y: 0.075, size: 5, color: moonlight, speed: 1.6, phase: 2.8),
                ],
                moteColors: [firefly, firefly, warmGold],
                moteCount: 24,
                moteBand: 0.30...0.94
            )

        case .lotusWetlands:
            let foam = Color(red: 0.84, green: 0.99, blue: 1.0)
            let aqua = Color(red: 0.42, green: 0.94, blue: 0.92)
            let lotusPink = Color(red: 1.0, green: 0.64, blue: 0.82)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.285, y: 0.495, radius: 46, color: foam, kind: .pulse, intensity: 0.72),
                    Glow(x: 0.715, y: 0.455, radius: 40, color: foam, kind: .pulse, intensity: 0.65),
                    Glow(x: 0.790, y: 0.358, radius: 34, color: foam, kind: .pulse, intensity: 0.6),
                    Glow(x: 0.105, y: 0.890, radius: 32, color: lotusPink, kind: .pulse, intensity: 0.45),
                    Glow(x: 0.835, y: 0.915, radius: 32, color: lotusPink, kind: .pulse, intensity: 0.45),
                ],
                plumes: [
                    Plume(x: 0.285, y: 0.498, width: 54, height: 48, color: foam, opacity: 0.30, speed: 0.34, drift: 8),
                    Plume(x: 0.715, y: 0.460, width: 46, height: 38, color: foam, opacity: 0.26, speed: 0.30, drift: 7),
                    Plume(x: 0.795, y: 0.362, width: 38, height: 34, color: foam, opacity: 0.25, speed: 0.32, drift: 6),
                ],
                waterfalls: [
                    Waterfall(x: 0.795, y: 0.245, width: 0.088, height: 0.118, color: foam, speed: 1.35, bands: 12),
                    Waterfall(x: 0.275, y: 0.365, width: 0.135, height: 0.132, color: foam, speed: 1.45, bands: 18),
                    Waterfall(x: 0.715, y: 0.388, width: 0.132, height: 0.072, color: foam, speed: 1.30, bands: 14),
                ],
                ripples: [
                    Ripple(x: 0.290, y: 0.505, maxRadius: 46, color: foam, period: 2.2, phase: 0.0),
                    Ripple(x: 0.715, y: 0.468, maxRadius: 40, color: foam, period: 2.4, phase: 0.9),
                    Ripple(x: 0.540, y: 0.518, maxRadius: 34, color: aqua, period: 3.6, phase: 1.7),
                    Ripple(x: 0.540, y: 0.735, maxRadius: 40, color: aqua, period: 4.1, phase: 0.5),
                    Ripple(x: 0.365, y: 0.845, maxRadius: 36, color: aqua, period: 3.8, phase: 2.3),
                ],
                sparkles: [
                    Sparkle(x: 0.48, y: 0.51, size: 5, color: foam, speed: 2.2, phase: 0.4),
                    Sparkle(x: 0.63, y: 0.71, size: 5, color: foam, speed: 1.9, phase: 1.6),
                    Sparkle(x: 0.42, y: 0.78, size: 4, color: foam, speed: 2.4, phase: 2.9),
                    Sparkle(x: 0.68, y: 0.85, size: 5, color: foam, speed: 2.1, phase: 3.8),
                ],
                moteColors: [aqua, foam, lotusPink],
                moteCount: 14,
                moteBand: 0.28...0.92,
                moteSpeed: 0.85
            )

        case .volcanicCaldera:
            let gold = Color(red: 1.0, green: 0.86, blue: 0.38)
            let lava = Color(red: 1.0, green: 0.46, blue: 0.14)
            let ember = Color(red: 1.0, green: 0.26, blue: 0.06)
            let ash = Color(red: 0.86, green: 0.50, blue: 0.32)
            return HabitatAmbience(
                glows: [
                    // Flowing magma pulse wave traveling downhill from crater -> river -> foreground fissures
                    Glow(x: 0.775, y: 0.355, radius: 52, color: gold, kind: .flame, intensity: 1.0),
                    Glow(x: 0.540, y: 0.350, radius: 95, color: ember, kind: .pulse, intensity: 0.48),
                    Glow(x: 0.620, y: 0.405, radius: 38, color: lava, kind: .flow, intensity: 0.95, phaseOffset: 0.0),
                    Glow(x: 0.495, y: 0.432, radius: 42, color: gold, kind: .flow, intensity: 0.95, phaseOffset: 0.6),
                    Glow(x: 0.630, y: 0.462, radius: 44, color: lava, kind: .flow, intensity: 0.95, phaseOffset: 1.2),
                    Glow(x: 0.525, y: 0.488, radius: 52, color: gold, kind: .flow, intensity: 1.0, phaseOffset: 1.8),
                    Glow(x: 0.070, y: 0.665, radius: 58, color: lava, kind: .flow, intensity: 1.0, phaseOffset: 2.5),
                    Glow(x: 0.945, y: 0.660, radius: 56, color: lava, kind: .flow, intensity: 1.0, phaseOffset: 2.5),
                    Glow(x: 0.910, y: 0.765, radius: 52, color: gold, kind: .flow, intensity: 0.95, phaseOffset: 3.2),
                    Glow(x: 0.065, y: 0.775, radius: 44, color: ember, kind: .flow, intensity: 0.9, phaseOffset: 3.2),
                    Glow(x: 0.180, y: 0.855, radius: 38, color: lava, kind: .flow, intensity: 0.85, phaseOffset: 3.9),
                    Glow(x: 0.875, y: 0.850, radius: 40, color: lava, kind: .flow, intensity: 0.85, phaseOffset: 3.9),
                ],
                plumes: [
                    Plume(x: 0.775, y: 0.340, width: 70, height: 175, color: ash, opacity: 0.34, speed: 0.16, drift: 22),
                    Plume(x: 0.760, y: 0.355, width: 42, height: 110, color: lava, opacity: 0.24, speed: 0.24, drift: 14),
                ],
                moteColors: [gold, lava, ember],
                moteCount: 30,
                moteBand: 0.18...0.96,
                moteSpeed: 1.55
            )

        case .ancientFoundry:
            let furnaceGold = Color(red: 1.0, green: 0.82, blue: 0.34)
            let forgeAmber = Color(red: 1.0, green: 0.50, blue: 0.14)
            let steam = Color(red: 0.95, green: 0.90, blue: 0.82)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.175, y: 0.465, radius: 70, color: furnaceGold, kind: .flame, intensity: 1.0),
                    Glow(x: 0.175, y: 0.440, radius: 36, color: Color(red: 1.0, green: 0.94, blue: 0.65), kind: .flame, intensity: 0.9),
                    Glow(x: 0.530, y: 0.455, radius: 36, color: forgeAmber, kind: .flame, intensity: 0.78),
                    Glow(x: 0.640, y: 0.460, radius: 52, color: forgeAmber, kind: .flame, intensity: 0.92),
                    Glow(x: 0.900, y: 0.465, radius: 50, color: furnaceGold, kind: .flame, intensity: 0.95),
                    Glow(x: 0.075, y: 0.780, radius: 52, color: forgeAmber, kind: .flame, intensity: 0.95),
                    Glow(x: 0.955, y: 0.815, radius: 48, color: forgeAmber, kind: .flame, intensity: 0.9),
                ],
                plumes: [
                    Plume(x: 0.200, y: 0.550, width: 46, height: 115, color: steam, opacity: 0.34, speed: 0.28, drift: 10),
                    Plume(x: 0.895, y: 0.550, width: 46, height: 115, color: steam, opacity: 0.34, speed: 0.26, drift: -10),
                    Plume(x: 0.245, y: 0.315, width: 38, height: 95, color: steam, opacity: 0.26, speed: 0.22, drift: 12),
                    Plume(x: 0.495, y: 0.345, width: 40, height: 100, color: steam, opacity: 0.26, speed: 0.21, drift: 8),
                    Plume(x: 0.680, y: 0.145, width: 48, height: 110, color: steam, opacity: 0.28, speed: 0.19, drift: 14),
                ],
                moteColors: [furnaceGold, forgeAmber, Color(red: 1.0, green: 0.95, blue: 0.70)],
                moteCount: 24,
                moteBand: 0.28...0.92,
                moteSpeed: 1.4
            )

        case .hauntedMarsh:
            let green = Color(red: 0.42, green: 1.0, blue: 0.70)
            let violet = Color(red: 0.74, green: 0.52, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.180, y: 0.371, radius: 46, color: green, kind: .flame),
                    Glow(x: 0.737, y: 0.379, radius: 30, color: green, kind: .flame),
                    Glow(x: 0.921, y: 0.344, radius: 26, color: violet, kind: .flame),
                    Glow(x: 0.964, y: 0.478, radius: 42, color: violet, kind: .flame),
                    Glow(x: 0.076, y: 0.705, radius: 62, color: green, kind: .pulse),
                    Glow(x: 0.920, y: 0.715, radius: 56, color: violet, kind: .pulse),
                    Glow(x: 0.132, y: 0.825, radius: 50, color: violet, kind: .pulse),
                    Glow(x: 0.905, y: 0.890, radius: 64, color: green, kind: .pulse),
                ],
                moteColors: [green, green, violet],
                moteCount: 18
            )

        case .dreamCrystalGrotto:
            let violet = Color(red: 0.76, green: 0.56, blue: 1.0)
            let lilac = Color(red: 0.98, green: 0.66, blue: 1.0)
            let iceAqua = Color(red: 0.62, green: 0.96, blue: 1.0)
            let glint = Color(red: 1.0, green: 0.92, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.195, y: 0.105, radius: 32, color: violet, kind: .pulse, intensity: 0.85),
                    Glow(x: 0.805, y: 0.115, radius: 30, color: violet, kind: .pulse, intensity: 0.85),
                    Glow(x: 0.320, y: 0.300, radius: 36, color: iceAqua, kind: .pulse, intensity: 0.75),
                    Glow(x: 0.635, y: 0.275, radius: 46, color: lilac, kind: .pulse, intensity: 0.9),
                    Glow(x: 0.135, y: 0.365, radius: 60, color: lilac, kind: .pulse, intensity: 0.95),
                    Glow(x: 0.905, y: 0.365, radius: 60, color: lilac, kind: .pulse, intensity: 0.95),
                    Glow(x: 0.105, y: 0.620, radius: 62, color: violet, kind: .pulse, intensity: 1.0),
                    Glow(x: 0.930, y: 0.630, radius: 60, color: violet, kind: .pulse, intensity: 1.0),
                    Glow(x: 0.075, y: 0.815, radius: 50, color: lilac, kind: .pulse, intensity: 0.9),
                    Glow(x: 0.945, y: 0.835, radius: 48, color: lilac, kind: .pulse, intensity: 0.9),
                ],
                mists: [
                    Mist(y: 0.34, height: 105, opacity: 0.12, drift: 26, speed: 0.035),
                ],
                mistColor: lilac,
                ripples: [
                    Ripple(x: 0.125, y: 0.478, maxRadius: 34, color: iceAqua, period: 3.4, phase: 0.2),
                    Ripple(x: 0.905, y: 0.482, maxRadius: 32, color: iceAqua, period: 3.8, phase: 1.5),
                    Ripple(x: 0.120, y: 0.735, maxRadius: 38, color: iceAqua, period: 3.2, phase: 2.1),
                    Ripple(x: 0.895, y: 0.752, maxRadius: 38, color: iceAqua, period: 3.6, phase: 0.8),
                ],
                sparkles: [
                    Sparkle(x: 0.135, y: 0.335, size: 9, color: glint, speed: 2.2, phase: 0.1),
                    Sparkle(x: 0.895, y: 0.338, size: 9, color: glint, speed: 1.9, phase: 1.4),
                    Sparkle(x: 0.635, y: 0.258, size: 8, color: glint, speed: 2.5, phase: 2.3),
                    Sparkle(x: 0.115, y: 0.595, size: 9, color: glint, speed: 2.0, phase: 3.1),
                    Sparkle(x: 0.920, y: 0.605, size: 9, color: glint, speed: 2.3, phase: 0.9),
                    Sparkle(x: 0.080, y: 0.790, size: 8, color: glint, speed: 1.8, phase: 2.0),
                    Sparkle(x: 0.945, y: 0.815, size: 8, color: glint, speed: 2.1, phase: 3.7),
                    Sparkle(x: 0.200, y: 0.105, size: 7, color: glint, speed: 1.7, phase: 1.1),
                    Sparkle(x: 0.805, y: 0.115, size: 7, color: glint, speed: 2.0, phase: 2.7),
                ],
                moteColors: [lilac, violet, iceAqua],
                moteCount: 22,
                moteBand: 0.14...0.92,
                moteSpeed: 0.8
            )

        case .wildflowerMeadow:
            let peach = Color(red: 1.0, green: 0.76, blue: 0.50)
            let warmGold = Color(red: 1.0, green: 0.94, blue: 0.54)
            let petalPink = Color(red: 1.0, green: 0.74, blue: 0.86)
            let petalWhite = Color(red: 1.0, green: 0.97, blue: 0.92)
            let starlight = Color(red: 0.90, green: 0.95, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.260, y: 0.295, radius: 115, color: peach, kind: .pulse, intensity: 0.44),
                    Glow(x: 0.760, y: 0.305, radius: 95, color: peach, kind: .pulse, intensity: 0.36),
                    Glow(x: 0.150, y: 0.595, radius: 28, color: warmGold, kind: .pulse, intensity: 0.55),
                    Glow(x: 0.815, y: 0.655, radius: 28, color: warmGold, kind: .pulse, intensity: 0.55),
                    Glow(x: 0.185, y: 0.805, radius: 34, color: petalPink, kind: .pulse, intensity: 0.55),
                    Glow(x: 0.850, y: 0.840, radius: 32, color: warmGold, kind: .pulse, intensity: 0.55),
                ],
                sparkles: [
                    Sparkle(x: 0.165, y: 0.065, size: 6, color: starlight, speed: 1.6, phase: 0.2),
                    Sparkle(x: 0.440, y: 0.048, size: 6, color: starlight, speed: 1.9, phase: 1.3),
                    Sparkle(x: 0.735, y: 0.078, size: 5, color: starlight, speed: 1.5, phase: 2.4),
                    Sparkle(x: 0.880, y: 0.052, size: 6, color: starlight, speed: 2.1, phase: 3.1),
                    Sparkle(x: 0.310, y: 0.115, size: 5, color: starlight, speed: 1.8, phase: 0.8),
                ],
                leaves: LeafPetal(colors: [petalPink, petalWhite, warmGold], count: 16, band: 0.22...0.95, windX: 0.42, fallY: 0.30),
                moteColors: [warmGold, warmGold, petalPink],
                moteCount: 18,
                moteBand: 0.34...0.94,
                moteMotion: .drift,
                moteSpeed: 0.9
            )

        case .geothermalSprings:
            let turquoise = Color(red: 0.34, green: 0.96, blue: 0.94)
            let steam = Color(red: 0.88, green: 0.99, blue: 0.99)
            let fissureAmber = Color(red: 1.0, green: 0.56, blue: 0.20)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.340, y: 0.240, radius: 26, color: fissureAmber, kind: .flame, intensity: 0.8),
                    Glow(x: 0.555, y: 0.258, radius: 32, color: fissureAmber, kind: .flame, intensity: 0.9),
                    Glow(x: 0.810, y: 0.248, radius: 26, color: fissureAmber, kind: .flame, intensity: 0.8),
                    Glow(x: 0.105, y: 0.405, radius: 46, color: turquoise, kind: .pulse, intensity: 0.72),
                    Glow(x: 0.250, y: 0.460, radius: 50, color: turquoise, kind: .pulse, intensity: 0.72),
                    Glow(x: 0.865, y: 0.415, radius: 46, color: turquoise, kind: .pulse, intensity: 0.72),
                    Glow(x: 0.765, y: 0.455, radius: 48, color: turquoise, kind: .pulse, intensity: 0.72),
                    Glow(x: 0.145, y: 0.745, radius: 56, color: turquoise, kind: .pulse, intensity: 0.72),
                    Glow(x: 0.870, y: 0.715, radius: 50, color: turquoise, kind: .pulse, intensity: 0.68),
                    Glow(x: 0.885, y: 0.810, radius: 50, color: turquoise, kind: .pulse, intensity: 0.72),
                ],
                mists: [
                    Mist(y: 0.40, height: 95, opacity: 0.12, drift: 26, speed: 0.035),
                ],
                mistColor: steam,
                plumes: [
                    Plume(x: 0.140, y: 0.390, width: 46, height: 105, color: steam, opacity: 0.34, speed: 0.22, drift: 12),
                    Plume(x: 0.285, y: 0.440, width: 44, height: 100, color: steam, opacity: 0.32, speed: 0.25, drift: 10),
                    Plume(x: 0.805, y: 0.415, width: 46, height: 105, color: steam, opacity: 0.34, speed: 0.21, drift: -12),
                    Plume(x: 0.150, y: 0.700, width: 52, height: 115, color: steam, opacity: 0.32, speed: 0.20, drift: 10),
                    Plume(x: 0.880, y: 0.760, width: 50, height: 110, color: steam, opacity: 0.32, speed: 0.21, drift: -10),
                ],
                ripples: [
                    Ripple(x: 0.105, y: 0.408, maxRadius: 26, color: steam, period: 2.6, phase: 0.1),
                    Ripple(x: 0.255, y: 0.460, maxRadius: 28, color: steam, period: 2.9, phase: 1.1),
                    Ripple(x: 0.865, y: 0.418, maxRadius: 26, color: steam, period: 2.7, phase: 2.0),
                    Ripple(x: 0.145, y: 0.745, maxRadius: 34, color: steam, period: 2.8, phase: 0.7),
                    Ripple(x: 0.885, y: 0.812, maxRadius: 30, color: steam, period: 2.5, phase: 1.8),
                ],
                moteColors: [turquoise, steam, fissureAmber],
                moteCount: 16,
                moteBand: 0.28...0.92,
                moteSpeed: 0.95
            )

        case .mineralQuarry:
            let gold = Color(red: 1.0, green: 0.82, blue: 0.36)
            let amber = Color(red: 0.98, green: 0.64, blue: 0.22)
            let glint = Color(red: 1.0, green: 0.96, blue: 0.74)
            let duskStar = Color(red: 0.88, green: 0.94, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.625, y: 0.285, radius: 28, color: gold, kind: .flame, intensity: 0.95),
                    Glow(x: 0.735, y: 0.315, radius: 32, color: amber, kind: .flame, intensity: 0.8),
                    Glow(x: 0.045, y: 0.415, radius: 38, color: gold, kind: .pulse, intensity: 0.9),
                    Glow(x: 0.735, y: 0.415, radius: 30, color: amber, kind: .pulse, intensity: 0.7),
                    Glow(x: 0.955, y: 0.430, radius: 40, color: gold, kind: .pulse, intensity: 0.9),
                    Glow(x: 0.100, y: 0.695, radius: 44, color: gold, kind: .pulse, intensity: 0.95),
                    Glow(x: 0.935, y: 0.745, radius: 40, color: amber, kind: .pulse, intensity: 0.8),
                ],
                mists: [
                    Mist(y: 0.28, height: 90, opacity: 0.09, drift: 28, speed: 0.03),
                ],
                mistColor: Color(red: 0.66, green: 0.78, blue: 0.92),
                sparkles: [
                    Sparkle(x: 0.240, y: 0.095, size: 5, color: duskStar, speed: 1.5, phase: 0.4),
                    Sparkle(x: 0.615, y: 0.115, size: 5, color: duskStar, speed: 1.8, phase: 1.7),
                    Sparkle(x: 0.830, y: 0.085, size: 5, color: duskStar, speed: 1.6, phase: 2.9),
                    Sparkle(x: 0.045, y: 0.415, size: 9, color: glint, speed: 2.1, phase: 0.3),
                    Sparkle(x: 0.955, y: 0.430, size: 9, color: glint, speed: 2.4, phase: 1.5),
                    Sparkle(x: 0.100, y: 0.695, size: 10, color: glint, speed: 2.0, phase: 2.4),
                    Sparkle(x: 0.935, y: 0.745, size: 9, color: glint, speed: 2.2, phase: 3.3),
                    Sparkle(x: 0.625, y: 0.285, size: 8, color: glint, speed: 2.6, phase: 0.9),
                ],
                moteColors: [gold, amber, glint],
                moteCount: 18,
                moteBand: 0.24...0.92,
                moteMotion: .drift,
                moteSpeed: 0.75
            )

        case .overgrownRuins:
            let emerald = Color(red: 0.56, green: 0.98, blue: 0.54)
            let paleGold = Color(red: 0.98, green: 0.94, blue: 0.58)
            let mistTeal = Color(red: 0.52, green: 0.92, blue: 0.84)
            let starlight = Color(red: 0.86, green: 0.96, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.275, y: 0.425, radius: 28, color: paleGold, kind: .flame, intensity: 0.9),
                    Glow(x: 0.325, y: 0.455, radius: 26, color: emerald, kind: .pulse, intensity: 0.8),
                    Glow(x: 0.780, y: 0.450, radius: 28, color: paleGold, kind: .flame, intensity: 0.9),
                    Glow(x: 0.640, y: 0.480, radius: 60, color: mistTeal, kind: .pulse, intensity: 0.45),
                    Glow(x: 0.145, y: 0.765, radius: 34, color: emerald, kind: .pulse, intensity: 0.6),
                    Glow(x: 0.885, y: 0.785, radius: 34, color: emerald, kind: .pulse, intensity: 0.6),
                ],
                mists: [
                    Mist(y: 0.45, height: 115, opacity: 0.13, drift: 28, speed: 0.038),
                ],
                mistColor: mistTeal,
                beams: [
                    LightBeam(topX: 0.28, topY: 0.16, bottomX: 0.44, bottomY: 0.56, topWidth: 0.06, bottomWidth: 0.20, color: mistTeal, opacity: 0.14, speed: 0.36),
                    LightBeam(topX: 0.56, topY: 0.16, bottomX: 0.68, bottomY: 0.54, topWidth: 0.07, bottomWidth: 0.22, color: paleGold, opacity: 0.12, speed: 0.30),
                ],
                sparkles: [
                    Sparkle(x: 0.370, y: 0.120, size: 5, color: starlight, speed: 1.6, phase: 0.3),
                    Sparkle(x: 0.580, y: 0.085, size: 6, color: starlight, speed: 1.9, phase: 1.5),
                    Sparkle(x: 0.690, y: 0.155, size: 5, color: starlight, speed: 1.7, phase: 2.7),
                ],
                leaves: LeafPetal(colors: [emerald, Color(red: 0.38, green: 0.80, blue: 0.42), paleGold], count: 14, band: 0.06...0.94, windX: 0.24, fallY: 0.42),
                moteColors: [emerald, paleGold, mistTeal],
                moteCount: 20,
                moteBand: 0.24...0.92,
                moteSpeed: 0.85
            )

        case .spectralCourtyard:
            let spectralCyan = Color(red: 0.48, green: 0.96, blue: 1.0)
            let paleIce = Color(red: 0.84, green: 0.99, blue: 1.0)
            let spectralViolet = Color(red: 0.74, green: 0.62, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.485, y: 0.425, radius: 86, color: spectralCyan, kind: .pulse, intensity: 1.0),
                    Glow(x: 0.485, y: 0.400, radius: 46, color: paleIce, kind: .flame, intensity: 0.9),
                    Glow(x: 0.265, y: 0.340, radius: 28, color: spectralViolet, kind: .flame, intensity: 0.65),
                    Glow(x: 0.655, y: 0.340, radius: 28, color: spectralViolet, kind: .flame, intensity: 0.65),
                    Glow(x: 0.835, y: 0.275, radius: 30, color: spectralCyan, kind: .flame, intensity: 0.7),
                    Glow(x: 0.215, y: 0.625, radius: 40, color: spectralCyan, kind: .pulse, intensity: 0.5),
                    Glow(x: 0.790, y: 0.675, radius: 40, color: spectralCyan, kind: .pulse, intensity: 0.5),
                ],
                mists: [
                    Mist(y: 0.61, height: 105, opacity: 0.16, drift: 38, speed: 0.048),
                    Mist(y: 0.84, height: 120, opacity: 0.15, drift: 44, speed: 0.036),
                ],
                mistColor: spectralCyan,
                sparkles: [
                    Sparkle(x: 0.150, y: 0.075, size: 5, color: paleIce, speed: 1.6, phase: 0.4),
                    Sparkle(x: 0.420, y: 0.095, size: 5, color: paleIce, speed: 1.9, phase: 1.6),
                    Sparkle(x: 0.680, y: 0.065, size: 5, color: paleIce, speed: 1.5, phase: 2.8),
                ],
                wisps: [
                    SpiritWisp(x: 0.485, y: 0.435, rise: 0.19, sway: 0.045, color: paleIce, period: 4.8, phase: 0.0),
                    SpiritWisp(x: 0.460, y: 0.440, rise: 0.16, sway: -0.055, color: spectralCyan, period: 5.6, phase: 1.7),
                    SpiritWisp(x: 0.515, y: 0.440, rise: 0.17, sway: 0.050, color: spectralViolet, period: 6.2, phase: 3.1),
                    SpiritWisp(x: 0.490, y: 0.430, rise: 0.14, sway: -0.040, color: spectralCyan, period: 4.2, phase: 2.4),
                ],
                moteColors: [spectralCyan, paleIce, spectralViolet],
                moteCount: 18,
                moteBand: 0.22...0.92,
                moteSpeed: 0.9
            )

        case .neonRelayBasin:
            let cyan = Color(red: 0.30, green: 0.90, blue: 1.0)
            let neonViolet = Color(red: 0.80, green: 0.48, blue: 1.0)
            let iceWhite = Color(red: 0.84, green: 0.98, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.065, y: 0.370, radius: 48, color: cyan, kind: .pulse, intensity: 0.95),
                    Glow(x: 0.955, y: 0.365, radius: 48, color: cyan, kind: .pulse, intensity: 0.95),
                    Glow(x: 0.205, y: 0.420, radius: 28, color: neonViolet, kind: .pulse, intensity: 0.8),
                    Glow(x: 0.805, y: 0.420, radius: 28, color: neonViolet, kind: .pulse, intensity: 0.8),
                    Glow(x: 0.495, y: 0.400, radius: 70, color: cyan, kind: .pulse, intensity: 0.52),
                    Glow(x: 0.115, y: 0.630, radius: 38, color: cyan, kind: .pulse, intensity: 0.85),
                    Glow(x: 0.895, y: 0.630, radius: 38, color: cyan, kind: .pulse, intensity: 0.85),
                ],
                waterfalls: [
                    Waterfall(x: 0.115, y: 0.578, width: 0.056, height: 0.072, color: iceWhite, speed: 1.4, bands: 10),
                    Waterfall(x: 0.895, y: 0.578, width: 0.056, height: 0.072, color: iceWhite, speed: 1.4, bands: 10),
                ],
                ripples: [
                    Ripple(x: 0.115, y: 0.642, maxRadius: 24, color: cyan, period: 2.0, phase: 0.0),
                    Ripple(x: 0.895, y: 0.642, maxRadius: 24, color: cyan, period: 2.0, phase: 1.0),
                    Ripple(x: 0.495, y: 0.405, maxRadius: 42, color: cyan, period: 3.8, phase: 0.5),
                ],
                circuits: [
                    // Left & right pylon data pulses racing upward
                    CircuitPulse(points: [(0.068, 0.438), (0.075, 0.370), (0.052, 0.305)], color: iceWhite, period: 2.2, phase: 0.0),
                    CircuitPulse(points: [(0.950, 0.438), (0.942, 0.370), (0.962, 0.302)], color: iceWhite, period: 2.2, phase: 1.1),
                    // Floor energy conduits racing toward foreground
                    CircuitPulse(points: [(0.160, 0.655), (0.105, 0.740), (0.040, 0.870)], color: cyan, period: 2.6, phase: 0.4),
                    CircuitPulse(points: [(0.825, 0.655), (0.885, 0.740), (0.950, 0.870)], color: cyan, period: 2.6, phase: 1.7),
                    // Violet secondary relay pulses
                    CircuitPulse(points: [(0.205, 0.440), (0.195, 0.380), (0.175, 0.325)], color: neonViolet, period: 3.0, phase: 0.8),
                    CircuitPulse(points: [(0.805, 0.440), (0.815, 0.380), (0.835, 0.325)], color: neonViolet, period: 3.0, phase: 2.1),
                ],
                sparkles: [
                    Sparkle(x: 0.140, y: 0.075, size: 5, color: iceWhite, speed: 1.6, phase: 0.2),
                    Sparkle(x: 0.480, y: 0.090, size: 5, color: iceWhite, speed: 1.9, phase: 1.4),
                    Sparkle(x: 0.760, y: 0.065, size: 5, color: iceWhite, speed: 1.7, phase: 2.5),
                ],
                moteColors: [cyan, iceWhite, neonViolet],
                moteCount: 18,
                moteBand: 0.24...0.93,
                moteSpeed: 1.15
            )

        case .thunderPlateau:
            let boltWhite = Color(red: 0.88, green: 0.97, blue: 1.0)
            let electricBlue = Color(red: 0.38, green: 0.78, blue: 1.0)
            let stormGold = Color(red: 1.0, green: 0.90, blue: 0.38)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.045, y: 0.415, radius: 42, color: electricBlue, kind: .pulse, intensity: 0.95),
                    Glow(x: 0.955, y: 0.425, radius: 40, color: electricBlue, kind: .pulse, intensity: 0.95),
                    Glow(x: 0.060, y: 0.585, radius: 40, color: electricBlue, kind: .pulse, intensity: 0.95),
                    Glow(x: 0.945, y: 0.585, radius: 38, color: electricBlue, kind: .pulse, intensity: 0.9),
                    Glow(x: 0.105, y: 0.695, radius: 48, color: boltWhite, kind: .pulse, intensity: 1.0),
                    Glow(x: 0.930, y: 0.755, radius: 48, color: boltWhite, kind: .pulse, intensity: 1.0),
                ],
                lightning: [
                    // Primary dramatic right-sky bolt tracing the painted Thunder Plateau strike + forks
                    LightningBolt(
                        points: [(0.875, 0.135), (0.830, 0.180), (0.855, 0.212), (0.805, 0.258), (0.818, 0.292), (0.785, 0.340)],
                        forks: [
                            [(0.830, 0.180), (0.775, 0.210), (0.725, 0.245)],
                            [(0.855, 0.212), (0.900, 0.242), (0.925, 0.275)],
                            [(0.805, 0.258), (0.755, 0.285), (0.720, 0.312)],
                        ],
                        color: boltWhite,
                        period: 3.8,
                        phase: 0.5,
                        skyFlash: 0.38
                    ),
                    // Secondary distant left-cloud lightning strike alternating across the storm front
                    LightningBolt(
                        points: [(0.235, 0.095), (0.270, 0.145), (0.245, 0.188), (0.285, 0.238), (0.262, 0.285)],
                        forks: [
                            [(0.270, 0.145), (0.325, 0.180), (0.355, 0.210)],
                            [(0.245, 0.188), (0.195, 0.222)],
                        ],
                        color: electricBlue,
                        period: 5.4,
                        phase: 2.6,
                        skyFlash: 0.26
                    ),
                    // Crackling crystal electric arcs on foreground charged crystals
                    LightningBolt(
                        points: [(0.085, 0.675), (0.115, 0.692), (0.095, 0.718), (0.135, 0.728)],
                        forks: [],
                        color: boltWhite,
                        period: 2.5,
                        phase: 1.1,
                        skyFlash: 0
                    ),
                    LightningBolt(
                        points: [(0.910, 0.735), (0.942, 0.752), (0.918, 0.778), (0.955, 0.785)],
                        forks: [],
                        color: boltWhite,
                        period: 2.9,
                        phase: 0.2,
                        skyFlash: 0
                    ),
                ],
                rain: Rain(color: Color(red: 0.74, green: 0.88, blue: 1.0), count: 38, angle: 0.26, band: 0.02...0.56, opacity: 0.32),
                sparkles: [
                    Sparkle(x: 0.045, y: 0.410, size: 8, color: boltWhite, speed: 3.1, phase: 0.2),
                    Sparkle(x: 0.955, y: 0.420, size: 8, color: boltWhite, speed: 2.8, phase: 1.1),
                    Sparkle(x: 0.105, y: 0.690, size: 9, color: boltWhite, speed: 3.4, phase: 2.0),
                    Sparkle(x: 0.930, y: 0.750, size: 9, color: boltWhite, speed: 3.0, phase: 0.7),
                ],
                moteColors: [electricBlue, boltWhite, stormGold],
                moteCount: 20,
                moteBand: 0.26...0.92,
                moteSpeed: 1.5
            )

        case .auroraGlacier:
            let auroraMint = Color(red: 0.36, green: 1.0, blue: 0.74)
            let auroraTeal = Color(red: 0.38, green: 0.88, blue: 1.0)
            let auroraViolet = Color(red: 0.72, green: 0.50, blue: 1.0)
            let frostWhite = Color(red: 0.92, green: 0.98, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.240, y: 0.435, radius: 44, color: auroraTeal, kind: .pulse, intensity: 0.8),
                    Glow(x: 0.785, y: 0.425, radius: 38, color: auroraTeal, kind: .pulse, intensity: 0.7),
                    Glow(x: 0.055, y: 0.895, radius: 52, color: auroraTeal, kind: .pulse, intensity: 0.9),
                ],
                auroras: [
                    Aurora(startX: 0.42, endX: 1.0, baseY: 0.19, height: 0.16, primaryColor: auroraMint, secondaryColor: auroraTeal, opacity: 0.52, speed: 0.65),
                    Aurora(startX: 0.48, endX: 0.96, baseY: 0.15, height: 0.13, primaryColor: auroraViolet, secondaryColor: auroraMint, opacity: 0.38, speed: 0.45),
                ],
                sparkles: [
                    Sparkle(x: 0.120, y: 0.060, size: 6, color: frostWhite, speed: 1.7, phase: 0.2),
                    Sparkle(x: 0.270, y: 0.095, size: 6, color: frostWhite, speed: 2.0, phase: 1.3),
                    Sparkle(x: 0.380, y: 0.050, size: 6, color: frostWhite, speed: 1.6, phase: 2.5),
                    Sparkle(x: 0.240, y: 0.425, size: 9, color: frostWhite, speed: 2.4, phase: 0.6),
                    Sparkle(x: 0.785, y: 0.420, size: 8, color: frostWhite, speed: 2.1, phase: 1.8),
                    Sparkle(x: 0.055, y: 0.880, size: 10, color: frostWhite, speed: 2.2, phase: 2.9),
                    Sparkle(x: 0.835, y: 0.785, size: 7, color: frostWhite, speed: 1.9, phase: 0.9),
                ],
                moteColors: [frostWhite, frostWhite, auroraTeal],
                moteCount: 30,
                moteBand: 0.04...0.96,
                moteMotion: .fall,
                moteSpeed: 0.85
            )

        case .starfallSummit:
            let starGold = Color(red: 1.0, green: 0.90, blue: 0.60)
            let starWhite = Color(red: 0.96, green: 0.97, blue: 1.0)
            let nebulaViolet = Color(red: 0.74, green: 0.56, blue: 1.0)
            return HabitatAmbience(
                glows: [
                    Glow(x: 0.835, y: 0.215, radius: 58, color: starGold, kind: .pulse, intensity: 0.9),
                    Glow(x: 0.480, y: 0.180, radius: 96, color: nebulaViolet, kind: .pulse, intensity: 0.38),
                    Glow(x: 0.240, y: 0.240, radius: 82, color: nebulaViolet, kind: .pulse, intensity: 0.34),
                    Glow(x: 0.075, y: 0.640, radius: 28, color: nebulaViolet, kind: .pulse, intensity: 0.55),
                    Glow(x: 0.915, y: 0.645, radius: 28, color: nebulaViolet, kind: .pulse, intensity: 0.55),
                    Glow(x: 0.895, y: 0.840, radius: 30, color: nebulaViolet, kind: .pulse, intensity: 0.55),
                ],
                sparkles: [
                    Sparkle(x: 0.135, y: 0.135, size: 10, color: starWhite, speed: 2.1, phase: 0.1),
                    Sparkle(x: 0.275, y: 0.055, size: 8, color: starGold, speed: 1.8, phase: 1.0),
                    Sparkle(x: 0.495, y: 0.095, size: 9, color: starWhite, speed: 2.3, phase: 1.9),
                    Sparkle(x: 0.680, y: 0.050, size: 8, color: starWhite, speed: 1.7, phase: 2.7),
                    Sparkle(x: 0.885, y: 0.095, size: 8, color: starGold, speed: 2.0, phase: 3.4),
                    Sparkle(x: 0.385, y: 0.175, size: 9, color: starWhite, speed: 2.2, phase: 0.6),
                    Sparkle(x: 0.625, y: 0.165, size: 8, color: starGold, speed: 1.9, phase: 1.4),
                    Sparkle(x: 0.215, y: 0.245, size: 8, color: starWhite, speed: 2.4, phase: 2.3),
                    Sparkle(x: 0.905, y: 0.280, size: 7, color: starGold, speed: 1.8, phase: 3.1),
                ],
                meteors: [
                    Meteor(startX: 0.74, startY: 0.22, endX: 0.50, endY: 0.31, color: starWhite, period: 3.6, phase: 0.4),
                    Meteor(startX: 0.56, startY: 0.05, endX: 0.24, endY: 0.19, color: starGold, period: 5.2, phase: 2.1),
                    Meteor(startX: 0.92, startY: 0.07, endX: 0.64, endY: 0.18, color: starWhite, period: 6.8, phase: 4.3),
                ],
                moteColors: [starGold, starWhite, nebulaViolet],
                moteCount: 18,
                moteBand: 0.05...0.90,
                moteMotion: .fall,
                moteSpeed: 0.6
            )
        }
    }
}

struct HabitatAmbienceLayer: View {
    let ambience: HabitatAmbience
    let animates: Bool

    private static let artSize = CGSize(width: 852, height: 1846)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animates)) { timeline in
            let t = animates ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) : 0
            Canvas { context, size in
                let scale = max(size.width / Self.artSize.width, size.height / Self.artSize.height)
                let origin = CGPoint(x: (size.width - Self.artSize.width * scale) / 2,
                                     y: (size.height - Self.artSize.height * scale) / 2)
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: origin.x + x * Self.artSize.width * scale,
                            y: origin.y + y * Self.artSize.height * scale)
                }

                // 1. Mist: soft bands sliding slowly side to side.
                for (index, mist) in ambience.mists.enumerated() {
                    let sway = CGFloat(sin(t * mist.speed * 2 * .pi + Double(index) * 1.7)) * mist.drift
                    let center = point(0.5, mist.y)
                    let width = size.width * 1.5
                    let rect = CGRect(x: center.x - width / 2 + sway, y: center.y - mist.height / 2,
                                      width: width, height: mist.height)
                    let breathe = 0.75 + 0.25 * sin(t * 0.21 + Double(index))
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .radialGradient(
                            Gradient(colors: [ambience.mistColor.opacity(mist.opacity * breathe),
                                              ambience.mistColor.opacity(0)]),
                            center: CGPoint(x: rect.midX, y: rect.midY),
                            startRadius: 0, endRadius: width / 2
                        )
                    )
                }

                // 2. Plumes: rising wisps of steam, smoke, or waterfall spray.
                for (index, plume) in ambience.plumes.enumerated() {
                    let base = point(plume.x, plume.y)
                    for puff in 0..<6 {
                        let phase = Double(index) * 0.37 + Double(puff) / 6.0
                        let progress = (t * plume.speed + phase).truncatingRemainder(dividingBy: 1)
                        let fade = sin(progress * .pi)
                        guard fade > 0.02 else { continue }
                        let sway = CGFloat(sin(progress * .pi * 2 + Double(index + puff))) * plume.width * 0.24
                            + CGFloat(progress) * plume.drift
                        let center = CGPoint(x: base.x + sway, y: base.y - CGFloat(progress) * plume.height)
                        let radius = plume.width * (0.38 + 0.65 * CGFloat(progress))
                        context.fill(
                            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                   width: radius * 2, height: radius * 2)),
                            with: .radialGradient(
                                Gradient(colors: [plume.color.opacity(plume.opacity * fade),
                                                  plume.color.opacity(plume.opacity * 0.35 * fade),
                                                  plume.color.opacity(0)]),
                                center: center, startRadius: 0, endRadius: radius
                            )
                        )
                    }
                }

                // 3. Tumbling petals & falling leaves (normal blend so colors read crisply over grass/sky).
                if let leaves = ambience.leaves, !leaves.colors.isEmpty {
                    let bandSpan = leaves.band.upperBound - leaves.band.lowerBound
                    for i in 0..<leaves.count {
                        let seed = Double(i + 1) * 23.17
                        let rand = { (n: Double) in (sin(seed * n) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude }
                        let period = 8.5 + rand(1.3) * 6.5
                        let progress = ((t + rand(2.1) * period) / period).truncatingRemainder(dividingBy: 1)
                        let fade = sin(progress * .pi)
                        guard fade > 0.04 else { continue }
                        let x = (CGFloat(rand(3.1)) + CGFloat(progress) * leaves.windX
                                 + CGFloat(sin(t * (1.4 + rand(4.3)) + seed)) * 0.025).truncatingRemainder(dividingBy: 1)
                        let y = leaves.band.lowerBound + (CGFloat(rand(5.1)) * 0.45 + CGFloat(progress) * leaves.fallY) * bandSpan
                        guard y <= leaves.band.upperBound else { continue }
                        let p = point(x, y)
                        let flutter = abs(cos(t * (2.8 + rand(6.1) * 2.0) + seed))
                        let w: CGFloat = 4
                        let h: CGFloat = max(1.5, 3 * CGFloat(flutter))
                        let color = leaves.colors[i % leaves.colors.count]
                        context.fill(
                            Path(CGRect(x: (p.x - w / 2).rounded(), y: (p.y - h / 2).rounded(), width: w, height: h)),
                            with: .color(color.opacity(0.9 * fade))
                        )
                    }
                }

                context.blendMode = .plusLighter

                // 4. Volumetric light beams (moonbeams, forest rays).
                for (index, beam) in ambience.beams.enumerated() {
                    let top = point(beam.topX, beam.topY)
                    let bottom = point(beam.bottomX, beam.bottomY)
                    let topHalf = beam.topWidth * Self.artSize.width * scale * 0.5
                    let botHalf = beam.bottomWidth * Self.artSize.width * scale * 0.5
                    let sway = CGFloat(sin(t * beam.speed + Double(index) * 1.9)) * 8
                    let breathe = 0.65 + 0.35 * sin(t * (beam.speed * 1.3) + Double(index) * 2.4)
                    var path = Path()
                    path.move(to: CGPoint(x: top.x - topHalf, y: top.y))
                    path.addLine(to: CGPoint(x: top.x + topHalf, y: top.y))
                    path.addLine(to: CGPoint(x: bottom.x + botHalf + sway, y: bottom.y))
                    path.addLine(to: CGPoint(x: bottom.x - botHalf + sway, y: bottom.y))
                    path.closeSubpath()
                    context.fill(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [
                                beam.color.opacity(beam.opacity * breathe),
                                beam.color.opacity(beam.opacity * 0.45 * breathe),
                                beam.color.opacity(0),
                            ]),
                            startPoint: top,
                            endPoint: bottom
                        )
                    )
                }

                // 5. Aurora curtains: undulating vertical ribbons across the polar sky.
                for (index, aurora) in ambience.auroras.enumerated() {
                    let cols = 24
                    let x0 = point(aurora.startX, aurora.baseY).x
                    let x1 = point(aurora.endX, aurora.baseY).x
                    let colW = max((x1 - x0) / CGFloat(cols), 2)
                    let curtainH = aurora.height * Self.artSize.height * scale
                    let baseY = point(aurora.startX, aurora.baseY).y
                    for col in 0..<cols {
                        let u = CGFloat(col) / CGFloat(cols - 1)
                        let edgeFade = sin(Double(u) * .pi)
                        let wave1 = sin(Double(u) * 5.2 - t * aurora.speed * 1.6 + Double(index) * 2.1)
                        let wave2 = sin(Double(u) * 9.5 + t * aurora.speed * 1.1 + Double(index))
                        let shimmer = 0.55 + 0.45 * (0.65 * wave1 + 0.35 * wave2)
                        let alpha = aurora.opacity * edgeFade * shimmer
                        guard alpha > 0.02 else { continue }
                        let cx = x0 + u * (x1 - x0)
                        let yShift = CGFloat(wave1) * curtainH * 0.14
                        let h = curtainH * (0.72 + 0.28 * CGFloat(shimmer))
                        let rect = CGRect(x: cx - colW * 0.9, y: baseY - h * 0.65 + yShift, width: colW * 1.8, height: h)
                        context.fill(
                            Path(rect),
                            with: .linearGradient(
                                Gradient(colors: [
                                    aurora.secondaryColor.opacity(0),
                                    aurora.secondaryColor.opacity(alpha * 0.55),
                                    aurora.primaryColor.opacity(alpha),
                                    aurora.primaryColor.opacity(0),
                                ]),
                                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                            )
                        )
                    }
                }

                // 6. Waterfalls: continuously scrolling pixel foam bands.
                for (index, wf) in ambience.waterfalls.enumerated() {
                    let topLeft = point(wf.x - wf.width / 2, wf.y)
                    let bottomRight = point(wf.x + wf.width / 2, wf.y + wf.height)
                    let spanW = max(bottomRight.x - topLeft.x, 2)
                    let spanH = max(bottomRight.y - topLeft.y, 2)
                    for b in 0..<wf.bands {
                        let seed = Double(index * 41 + b + 1) * 17.73
                        let rand = { (n: Double) in (sin(seed * n) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude }
                        let speed = wf.speed * (0.75 + rand(1.3) * 0.5)
                        let progress = (t * speed + rand(2.9)).truncatingRemainder(dividingBy: 1)
                        let fade = sin(progress * .pi)
                        guard fade > 0.04 else { continue }
                        let dx = (topLeft.x + CGFloat(rand(3.7)) * (spanW - 3)).rounded()
                        let dy = (topLeft.y + CGFloat(progress) * spanH).rounded()
                        let w: CGFloat = b % 3 == 0 ? 3 : 2
                        let h: CGFloat = 8 + CGFloat(Int(rand(4.1) * 12))
                        context.fill(
                            Path(CGRect(x: dx, y: dy - h / 2, width: w, height: h)),
                            with: .color(wf.color.opacity(0.62 * fade))
                        )
                    }
                }

                // 7. Expanding water ripples (perspective ellipses).
                for ripple in ambience.ripples {
                    let center = point(ripple.x, ripple.y)
                    for ring in 0..<2 {
                        let progress = ((t + ripple.phase + Double(ring) * ripple.period * 0.5) / ripple.period).truncatingRemainder(dividingBy: 1)
                        let fade = (1 - progress) * sin(min(progress * 4, 1) * .pi / 2)
                        guard fade > 0.02 else { continue }
                        let rx = ripple.maxRadius * (0.2 + 0.8 * CGFloat(progress))
                        let ry = rx * 0.36
                        let rect = CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)
                        context.stroke(
                            Path(ellipseIn: rect),
                            with: .color(ripple.color.opacity(0.45 * fade)),
                            lineWidth: 1.5
                        )
                    }
                }

                // 8. Racing neon circuit pulses.
                for pulse in ambience.circuits where pulse.points.count >= 2 {
                    let u = CGFloat(((t + pulse.phase) / pulse.period).truncatingRemainder(dividingBy: 1))
                    let fade = sin(Double(u) * .pi)
                    guard fade > 0.02 else { continue }
                    let pts = pulse.points.map { point($0.0, $0.1) }
                    func sample(_ frac: CGFloat) -> CGPoint {
                        let clamped = max(0, min(1, frac))
                        let segCount = pts.count - 1
                        let scaled = clamped * CGFloat(segCount)
                        let idx = min(Int(scaled), segCount - 1)
                        let local = scaled - CGFloat(idx)
                        let a = pts[idx], b = pts[idx + 1]
                        return CGPoint(x: a.x + (b.x - a.x) * local, y: a.y + (b.y - a.y) * local)
                    }
                    let tailU = max(0, u - 0.28)
                    let steps = 6
                    var path = Path()
                    for s in 0...steps {
                        let p = sample(tailU + (u - tailU) * CGFloat(s) / CGFloat(steps))
                        if s == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    let head = sample(u)
                    let tail = sample(tailU)
                    context.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [pulse.color.opacity(0), pulse.color.opacity(0.95 * fade)]),
                            startPoint: tail, endPoint: head
                        ),
                        lineWidth: 2.5
                    )
                    let halo: CGFloat = 10
                    context.fill(
                        Path(ellipseIn: CGRect(x: head.x - halo, y: head.y - halo, width: halo * 2, height: halo * 2)),
                        with: .radialGradient(Gradient(colors: [pulse.color.opacity(0.75 * fade), pulse.color.opacity(0)]),
                                              center: head, startRadius: 0, endRadius: halo)
                    )
                }

                // 9. Spirit wisps drifting upward in sinuous curves.
                for wisp in ambience.wisps {
                    let progress = ((t + wisp.phase) / wisp.period).truncatingRemainder(dividingBy: 1)
                    let fade = sin(progress * .pi)
                    guard fade > 0.03 else { continue }
                    var path = Path()
                    let segments = 10
                    var headPoint = CGPoint.zero
                    var tailPoint = CGPoint.zero
                    for s in 0...segments {
                        let local = max(0, progress - Double(segments - s) * 0.025)
                        let wx = wisp.x + sin(CGFloat(local) * .pi * 2.5) * wisp.sway
                        let wy = wisp.y - CGFloat(local) * wisp.rise
                        let p = point(wx, wy)
                        if s == 0 {
                            path.move(to: p)
                            tailPoint = p
                        } else {
                            path.addLine(to: p)
                        }
                        if s == segments { headPoint = p }
                    }
                    context.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [wisp.color.opacity(0), wisp.color.opacity(0.75 * fade)]),
                            startPoint: tailPoint, endPoint: headPoint
                        ),
                        lineWidth: 3
                    )
                    let halo: CGFloat = 14
                    context.fill(
                        Path(ellipseIn: CGRect(x: headPoint.x - halo, y: headPoint.y - halo, width: halo * 2, height: halo * 2)),
                        with: .radialGradient(Gradient(colors: [wisp.color.opacity(0.65 * fade), wisp.color.opacity(0)]),
                                              center: headPoint, startRadius: 0, endRadius: halo)
                    )
                }

                // 10. Storm rain: wind-slanted pixel streaks.
                if let rain = ambience.rain {
                    let bandSpan = rain.band.upperBound - rain.band.lowerBound
                    for i in 0..<rain.count {
                        let seed = Double(i + 1) * 31.41
                        let rand = { (n: Double) in (sin(seed * n) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude }
                        let speed = 1.6 + rand(1.1) * 1.0
                        let progress = (t * speed + rand(2.3)).truncatingRemainder(dividingBy: 1)
                        let fade = sin(progress * .pi)
                        guard fade > 0.04 else { continue }
                        let x = (CGFloat(rand(3.7)) - CGFloat(progress) * rain.angle + 1).truncatingRemainder(dividingBy: 1)
                        let y = rain.band.lowerBound + CGFloat(progress) * bandSpan
                        let p = point(x, y)
                        let len: CGFloat = 12 + CGFloat(rand(4.7) * 10)
                        var path = Path()
                        path.move(to: p)
                        path.addLine(to: CGPoint(x: p.x - len * rain.angle * 1.4, y: p.y + len))
                        context.stroke(path, with: .color(rain.color.opacity(rain.opacity * fade)), lineWidth: 1.2)
                    }
                }

                // 11. Glows: flames flicker, pulses breathe, lava flows sequentially.
                for (index, glow) in ambience.glows.enumerated() {
                    let phase = Double(index) * 2.31
                    let level: Double
                    var center = point(glow.x, glow.y)
                    var radius = glow.radius
                    switch glow.kind {
                    case .flame:
                        let flicker = 0.5 * sin(t * 7.3 + phase) + 0.3 * sin(t * 11.9 + phase * 1.6) + 0.2 * sin(t * 3.1 + phase)
                        level = (0.42 + 0.16 * flicker) * glow.intensity
                        center.y += CGFloat(sin(t * 1.4 + phase)) * 2
                        radius *= 1 + 0.06 * CGFloat(sin(t * 5 + phase))
                    case .pulse:
                        level = (0.26 + 0.14 * sin(t * 1.25 + phase)) * glow.intensity
                    case .flow:
                        let wave = 0.5 + 0.5 * sin(t * 2.4 - glow.phaseOffset)
                        let flicker = 0.15 * sin(t * 8.5 + phase)
                        level = (0.22 + 0.34 * wave + flicker) * glow.intensity
                        radius *= 0.94 + 0.14 * CGFloat(wave)
                    }
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                        with: .radialGradient(
                            Gradient(colors: [glow.color.opacity(level), glow.color.opacity(level * 0.35), glow.color.opacity(0)]),
                            center: center, startRadius: 0, endRadius: radius
                        )
                    )
                }

                // 12. Branching lightning bolts + storm-cloud sheet flash.
                for (index, bolt) in ambience.lightning.enumerated() where bolt.points.count >= 2 {
                    let w = (t + bolt.phase).truncatingRemainder(dividingBy: bolt.period)
                    guard w < 0.55 else { continue }
                    let s1 = exp(-pow((w - 0.06) / 0.04, 2))
                    let s2 = 0.85 * exp(-pow((w - 0.20) / 0.055, 2))
                    let s3 = 0.45 * exp(-pow((w - 0.36) / 0.06, 2))
                    let strength = max(s1, max(s2, s3))
                    guard strength > 0.04 else { continue }

                    // Sky-wide storm illumination when major bolts strike.
                    if bolt.skyFlash > 0 {
                        let first = point(bolt.points[0].0, bolt.points[0].1)
                        let flashRadius = size.width * 0.95
                        context.fill(
                            Path(ellipseIn: CGRect(x: first.x - flashRadius, y: first.y - flashRadius * 0.7,
                                                   width: flashRadius * 2, height: flashRadius * 1.4)),
                            with: .radialGradient(
                                Gradient(colors: [
                                    bolt.color.opacity(bolt.skyFlash * strength),
                                    bolt.color.opacity(bolt.skyFlash * 0.35 * strength),
                                    bolt.color.opacity(0),
                                ]),
                                center: first, startRadius: 0, endRadius: flashRadius
                            )
                        )
                    }

                    // Slight per-strike jitter so consecutive strikes feel electric & alive.
                    let jitterX = CGFloat(sin(floor((t + bolt.phase) / bolt.period) * 13.7 + Double(index))) * 4
                    func boltPath(_ raw: [(CGFloat, CGFloat)]) -> Path {
                        var p = Path()
                        for (i, pt) in raw.enumerated() {
                            let c = point(pt.0, pt.1)
                            let j = i == 0 ? 0 : jitterX * CGFloat(sin(Double(i) * 2.1))
                            let q = CGPoint(x: c.x + j, y: c.y)
                            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                        }
                        return p
                    }

                    let mainPath = boltPath(bolt.points)
                    // Wide electric-blue outer glow
                    context.stroke(mainPath, with: .color(Color(red: 0.35, green: 0.76, blue: 1.0).opacity(0.42 * strength)),
                                   style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .miter))
                    // Mid cyan halo
                    context.stroke(mainPath, with: .color(bolt.color.opacity(0.75 * strength)),
                                   style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .miter))
                    // Razor-bright white core
                    context.stroke(mainPath, with: .color(Color.white.opacity(0.98 * strength)),
                                   style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .miter))

                    for fork in bolt.forks where fork.count >= 2 {
                        let fp = boltPath(fork)
                        context.stroke(fp, with: .color(Color(red: 0.38, green: 0.78, blue: 1.0).opacity(0.35 * strength)),
                                       style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .miter))
                        context.stroke(fp, with: .color(Color.white.opacity(0.88 * strength)),
                                       style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .miter))
                    }
                }

                // 13. Crisp pixel-art 4-point sparkles (crystals, geodes, ice, stars).
                for sp in ambience.sparkles {
                    let wave = 0.5 + 0.5 * sin(t * sp.speed + sp.phase)
                    let sharp = pow(wave, 3)
                    guard sharp > 0.05 else { continue }
                    let p = point(sp.x, sp.y)
                    let arm = sp.size * (0.4 + 0.75 * CGFloat(sharp))
                    let halo = arm * 1.9
                    context.fill(
                        Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo, width: halo * 2, height: halo * 2)),
                        with: .radialGradient(Gradient(colors: [sp.color.opacity(0.55 * sharp), sp.color.opacity(0)]),
                                              center: p, startRadius: 0, endRadius: halo)
                    )
                    // Crisp horizontal & vertical pixel cross
                    context.fill(
                        Path(CGRect(x: (p.x - arm).rounded(), y: (p.y - 1).rounded(), width: (arm * 2).rounded(), height: 2)),
                        with: .color(sp.color.opacity(0.95 * sharp))
                    )
                    context.fill(
                        Path(CGRect(x: (p.x - 1).rounded(), y: (p.y - arm).rounded(), width: 2, height: (arm * 2).rounded())),
                        with: .color(sp.color.opacity(0.95 * sharp))
                    )
                }

                // 14. Meteors: shooting stars streaking across the cosmic sky.
                for meteor in ambience.meteors {
                    let cycle = (t + meteor.phase).truncatingRemainder(dividingBy: meteor.period)
                    let duration = 0.78
                    guard cycle < duration else { continue }
                    let u = CGFloat(cycle / duration)
                    let fade = sin(Double(u) * .pi)
                    guard fade > 0.02 else { continue }
                    let start = point(meteor.startX, meteor.startY)
                    let end = point(meteor.endX, meteor.endY)
                    let tailU = max(0, u - 0.30)
                    let head = CGPoint(x: start.x + (end.x - start.x) * u, y: start.y + (end.y - start.y) * u)
                    let tail = CGPoint(x: start.x + (end.x - start.x) * tailU, y: start.y + (end.y - start.y) * tailU)
                    var path = Path()
                    path.move(to: tail)
                    path.addLine(to: head)
                    context.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [meteor.color.opacity(0), meteor.color.opacity(0.95 * fade)]),
                            startPoint: tail, endPoint: head
                        ),
                        lineWidth: 2.5
                    )
                    let halo: CGFloat = 8
                    context.fill(
                        Path(ellipseIn: CGRect(x: head.x - halo, y: head.y - halo, width: halo * 2, height: halo * 2)),
                        with: .radialGradient(Gradient(colors: [meteor.color.opacity(0.85 * fade), meteor.color.opacity(0)]),
                                              center: head, startRadius: 0, endRadius: halo)
                    )
                    context.fill(
                        Path(CGRect(x: (head.x - 1.5).rounded(), y: (head.y - 1.5).rounded(), width: 3, height: 3)),
                        with: .color(Color.white.opacity(fade))
                    )
                }

                // 15. Motes: pixel-square fireflies, embers, pollen, or frost glints.
                let speedScale = max(ambience.moteSpeed, 0.1)
                for index in 0..<ambience.moteCount {
                    let seed = Double(index) * 12.9898
                    let rand = { (n: Double) in (sin(seed * n) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude }
                    let period = (14 + rand(1.1) * 12) / speedScale
                    let progress = ((t + rand(2.3) * period) / period).truncatingRemainder(dividingBy: 1)
                    let band = ambience.moteBand
                    let x: CGFloat
                    let y: CGFloat
                    switch ambience.moteMotion {
                    case .rise:
                        y = band.upperBound - (band.upperBound - band.lowerBound) * CGFloat(progress)
                        x = CGFloat(rand(3.7)) + CGFloat(sin(t * (0.4 + rand(4.1) * 0.5) + seed)) * 0.03
                    case .fall:
                        y = band.lowerBound + (band.upperBound - band.lowerBound) * CGFloat(progress)
                        x = CGFloat(rand(3.7)) + CGFloat(sin(t * (0.35 + rand(4.1) * 0.45) + seed)) * 0.035
                    case .drift:
                        x = CGFloat((rand(3.7) + progress * 0.42).truncatingRemainder(dividingBy: 1))
                        y = band.lowerBound + (band.upperBound - band.lowerBound) * CGFloat(rand(2.9))
                            + CGFloat(sin(t * (0.5 + rand(4.1) * 0.5) + seed)) * 0.02
                    }
                    let fade = sin(progress * .pi) * (0.55 + 0.45 * sin(t * (2 + rand(5.3) * 3) + seed))
                    guard fade > 0.02 else { continue }
                    let color = ambience.moteColors[index % max(ambience.moteColors.count, 1)]
                    let p = point(x, y)
                    let halo: CGFloat = 7
                    context.fill(
                        Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo, width: halo * 2, height: halo * 2)),
                        with: .radialGradient(Gradient(colors: [color.opacity(0.45 * fade), color.opacity(0)]),
                                              center: p, startRadius: 0, endRadius: halo)
                    )
                    let pixel: CGFloat = index % 3 == 0 ? 3 : 2
                    context.fill(Path(CGRect(x: (p.x - pixel / 2).rounded(), y: (p.y - pixel / 2).rounded(), width: pixel, height: pixel)),
                                 with: .color(color.opacity(0.95 * fade)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The global y of the Home creature's feet.
struct CreatureFeetKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

/// A creature's painted scene, covering the whole screen with its ground line
/// under the creature's feet. It scales up just enough to leave no gaps.
struct HomeSceneBackdrop: View {
    let scene: HomeScene
    let feetY: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let feet = feetY ?? size.height * scene.groundY
            let g = scene.groundY
            let height = max(size.width * scene.aspect, feet / g, (size.height - feet) / (1 - g))
            let width = height / scene.aspect
            UpdateArt.view(scene.imageName)
                .resizable()
                .frame(width: width, height: height)
                .position(x: size.width / 2, y: feet - g * height + height / 2)
            HomeAmbience(feet: feet)
        }
        .background(scene.fill)
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Slow ambient life over a Home scene: glowing spores rising off the ground
/// and low mist drifting across it. Drawn over the art, never changing it.
private struct HomeAmbience: View {
    let feet: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || scenePhase != .active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400)
            Canvas { ctx, size in
                drawMist(ctx, size: size, t: t)
                drawSpores(ctx, size: size, t: t)
            }
        }
    }

    /// Stable pseudo-random 0..<1 per particle and property.
    private func rand(_ i: Int, _ k: Int) -> Double {
        let x = sin(Double(i * 127 + k * 311) * 12.9898) * 43_758.5453
        return x - floor(x)
    }

    private func drawMist(_ ctx: GraphicsContext, size: CGSize, t: Double) {
        let mist = Color(red: 0.62, green: 0.86, blue: 0.78)
        for j in 0..<3 {
            let w = size.width * (1.1 + 0.25 * Double(j))
            let h = 26.0 + 10.0 * Double(j)
            let span = size.width + w
            let u = (t / (46 + 14 * Double(j)) + 0.37 * Double(j)).truncatingRemainder(dividingBy: 1)
            let cx = (j.isMultiple(of: 2) ? u : 1 - u) * span - w / 2
            let cy = feet - 10 + 12 * Double(j)
            var c = ctx
            c.translateBy(x: cx, y: cy)
            c.scaleBy(x: 1, y: h / w)
            c.fill(Path(ellipseIn: CGRect(x: -w / 2, y: -w / 2, width: w, height: w)),
                   with: .radialGradient(Gradient(colors: [mist.opacity(0.13), mist.opacity(0)]),
                                         center: .zero, startRadius: 0, endRadius: w / 2))
        }
    }

    private func drawSpores(_ ctx: GraphicsContext, size: CGSize, t: Double) {
        let warm = Color(red: 0.86, green: 0.97, blue: 0.48)
        let cool = Color(red: 0.60, green: 0.98, blue: 0.86)
        for i in 0..<28 {
            let period = 9 + 7 * rand(i, 0)
            let u = (t / period + rand(i, 1)).truncatingRemainder(dividingBy: 1)
            let start = feet + size.height * (-0.04 + 0.12 * rand(i, 3))
            let y = start - u * size.height * (0.22 + 0.26 * rand(i, 4))
            let sway = sin(t * (0.5 + 0.6 * rand(i, 5)) + 6.28 * rand(i, 6)) * (5 + 9 * rand(i, 7))
            let x = size.width * (0.03 + 0.94 * rand(i, 2)) + sway
            let flicker = 0.65 + 0.35 * sin(t * (1.5 + 2 * rand(i, 8)) + 6.28 * rand(i, 9))
            let alpha = sin(.pi * u) * flicker
            let side: CGFloat = rand(i, 10) < 0.35 ? 3 : 2
            let color = rand(i, 11) < 0.25 ? cool : warm
            let glow = side * 3.5
            ctx.fill(Path(ellipseIn: CGRect(x: x - glow, y: y - glow, width: glow * 2, height: glow * 2)),
                     with: .radialGradient(Gradient(colors: [color.opacity(0.28 * alpha), color.opacity(0)]),
                                           center: CGPoint(x: x, y: y), startRadius: 0, endRadius: glow))
            ctx.fill(Path(CGRect(x: (x - side / 2).rounded(), y: (y - side / 2).rounded(), width: side, height: side)),
                     with: .color(color.opacity(0.9 * alpha)))
        }
    }
}
