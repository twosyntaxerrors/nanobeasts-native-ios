import Combine
import ActivityKit
import UIKit
import SwiftUI
import StoreKit

enum AppTab: Hashable {
    case lab
    case stats
    case dex
    case settings
}

private enum AppSheet: Identifiable {
    case onboardingPaywall
    case health

    var id: String {
        switch self {
        case .onboardingPaywall: "onboarding-paywall"
        case .health: "health"
        }
    }
}

private enum AppWorkoutPresentation: Identifiable {
    case new
    case resume(sessionID: String)

    var id: String {
        switch self {
        case .new: "new-workout"
        case let .resume(sessionID): "active-workout-\(sessionID)"
        }
    }

    var sessionID: String? {
        guard case let .resume(sessionID) = self else { return nil }
        return sessionID
    }
}

struct AppRootView: View {
    @Environment(AppStore.self) private var store
    @Environment(FriendsStore.self) private var friends: FriendsStore?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @AppStorage("nanobeasts.didCompleteAppTour") private var didCompleteAppTour = false
    @State private var selectedTab: AppTab = .lab
    @State private var activeSheet: AppSheet?
    @State private var workoutPresentation: AppWorkoutPresentation?
    @State private var presentedWatchSessionID: UUID?
    @StateObject private var zoneCelebrations = WorkoutZoneCelebrations.shared
    @State private var completesOnboardingAfterPaywall = false
    @State private var showsOnboardingPaywall = false
    @State private var onboardingResumeID = UUID()
    @State private var paywallWasBackgrounded = false
    private var subscriptionIsReady: Bool {
        store.hasResolvedInitialSubscription || AppScreenshotScenario.active != nil
    }
    private var hasAppAccess: Bool {
        subscriptionIsReady && store.onboardingCompleted
    }
    /// Launch work is done and what sits under the splash can be shown: Home
    /// with a resolved subscription, or onboarding.
    private var launchContentIsReady: Bool {
        finishedLaunchBootstrap && (hasAppAccess || !store.onboardingCompleted)
    }
    @State private var activeEvolutionEvent: CreatureDiscoveryEvent?
    /// Bumped when the creature's colours become the accent, to redraw the tabs in them.
    @State private var creaturePaletteRevision = 0
    @State private var pendingCreaturePalette: CreaturePalette?
    @AppStorage("nanobeasts.interface-accent.chosen") private var accentChosen = false
    @State private var presentedLifecycleEventID: UUID?
    @State private var presentedLifecycleEventKind: CreatureDiscoveryKind?
    @State private var activeBadgeAward: StatsBadge?
    @State private var requestedBadgeID: String?
    /// Celebrations already shown this launch. A celebration closed by anything
    /// other than its own buttons (e.g. a subscription refresh) must not reappear.
    @State private var badgesShownThisSession: Set<String> = []
    @State private var homePresentationIsBusy = false
    @State private var showsAppTour = false
    @State private var appTourPendingAfterHealth = false
    @State private var onboardingContinuationPending = false
    @State private var showsLaunchSplash = true
    @State private var finishedLaunchBootstrap = false
    @State private var reviewRequestPending = false
    @State private var showsScreenshotBadgeCollection =
        AppScreenshotScenario.active == .badges
            || AppScreenshotScenario.active == .collectionBadges
            || AppScreenshotScenario.active == .featureTourBadges

    init() {
        switch AppScreenshotScenario.active {
        case .badges, .collectionBadges, .featureTourBadges, .featureTourStats,
             .stats, .insights:
            _selectedTab = State(initialValue: .stats)
        case .dex, .dexDetail, .featureTourDex:
            _selectedTab = State(initialValue: .dex)
        case .evolution, .finalEvolution, .eggSelection, .tutorialLoop,
             .featureTourHome, .homeStory, .homeClimb, nil:
            break
        }
        if AppScreenshotScenario.active != nil {
            _showsLaunchSplash = State(initialValue: false)
        }
    }

    var body: some View {
        ZStack {
            creaturePaletteSync
            MainTabView(
                selectedTab: $selectedTab,
                openWorkouts: { if hasAppAccess { workoutPresentation = .new } },
                defersHomeCelebrations: activeBadgeAward != nil || activeEvolutionEvent != nil,
                onHomePresentationChanged: { homePresentationIsBusy = $0 },
                showsTour: hasAppAccess && showsAppTour,
                onTourFinished: {
                    didCompleteAppTour = true
                    showsAppTour = false
                }
            )
                .id("\(store.interfaceAccent.rawValue)-\(accentChosen)-\(creaturePaletteRevision)")
                .opacity(hasAppAccess ? 1 : 0)
                .allowsHitTesting(hasAppAccess)
                .accessibilityHidden(!hasAppAccess)

            if !store.onboardingCompleted {
                OnboardingFlowView(onFinished: showOnboardingPaywall)
                    .id(onboardingResumeID)
                    .transition(.opacity)
            }

            if store.onboardingCompleted, !subscriptionIsReady {
                ZStack {
                    NanoTheme.background.ignoresSafeArea()
                    ProgressView("Checking subscription…")
                        .tint(NanoTheme.teal)
                }
            }

            if showsLaunchSplash {
                NanobeastsLaunchSplash(isAppReady: launchContentIsReady) {
                    withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.18)) {
                        showsLaunchSplash = false
                    }
                }
                .transition(.opacity)
                .zIndex(100)
            }
        }
        .animation(.easeInOut(duration: 0.28), value: store.onboardingCompleted)
        .perfBenchmarkHost(
            isInteractive: hasAppAccess && !showsLaunchSplash,
            host: PerfHost(selectTab: { selectedTab = $0 },
                           showWorkouts: { workoutPresentation = $0 ? .new : nil })
        )
        .task {
            // Repair older Watch/Health routes before opening any workout UI.
            // This also makes the recovered territory durable on first launch.
            PerfProbe.mark("territory.begin")
            WorkoutLocationTracker.shared.restoreSavedTerritory(await WorkoutHistoryStore().loadSavedTerritoryRoutes())
            PerfProbe.mark("bootstrap.begin")
            await bootstrap()
            PerfProbe.mark("bootstrap.end")
            finishedLaunchBootstrap = true
            WorkoutHistoryStore().repairCompanions(events: store.discoveryEvents, catalog: store.catalog)
            WorkoutWatchBridge.shared.updateCompanion(store.workoutCompanionStage, dailyGoal: store.dailyGoal, evolution: store.workoutCompanionProgress)
            presentPendingWorkoutNotificationIfNeeded()
            presentActiveWorkoutIfNeeded()
            WorkoutWatchBridge.shared.refreshFromWatch()
            presentActiveWatchWorkoutIfNeeded()
            await WorkoutHistoryStore().refreshHealthTotals()
        }
        .task { await store.observeSubscriptionUpdates() }
        .task(id: store.discoveryEvents.count, priority: .utility) {
            // Decode Stats/Dex artwork in the background shortly after launch, so
            // badges and creatures are already on screen when those tabs open.
            // Utility priority: anything this awaits runs at the task's priority.
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            let badgeURLs = StatsBadge.recentUnlocked(in: currentBadgeSections).prefix(6).compactMap(\.artworkURL)
            let stages = store.catalog.families.flatMap(\.stages).filter { store.isDiscovered($0) || store.isCurrent($0) }
            await StatsView.prewarm(store)
            await BadgeArtworkImageCache.shared.prefetch(urls: badgeURLs)
            await NanoImageMemoryCache.shared.prewarm(stages)
            // Tile saved walks now, so the workout map opens without doing it.
            let explored = WorkoutLocationTracker.shared.exploredRoutes
            await Task.detached(priority: .utility) { _ = WorkoutHexGrid.tiles(routes: explored) }.value
        }
        .task(id: rewardPresentationState) {
            guard rewardPresentationState.isReady else { return }
            // Native dismissals finish before another presentation is requested.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, rewardPresentationState.isReady else { return }
            queueNewBadgeAwards()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: WorkoutInactivityResponseStore.didChangeNotification
            )
        ) { _ in
            presentPendingWorkoutNotificationIfNeeded()
        }
        .onOpenURL { url in
            // Invites are kept until sign-in, so they're handled before the access check.
            if friends?.handleInviteURL(url) == true {
                if hasAppAccess { selectedTab = .lab }
                return
            }
            guard url.scheme?.lowercased() == "nanobeasts" else { return }
            guard hasAppAccess else { return }
            switch url.host?.lowercased() {
            case "stats":
                selectedTab = .stats
            case "dex":
                selectedTab = .dex
            case "settings":
                selectedTab = .settings
            case "badge":
                selectedTab = .lab
                requestedBadgeID = url.pathComponents.dropFirst().first
                scheduleNextQueuedExperience()
            case "workout":
                let components = Array(url.pathComponents.dropFirst())
                guard components.first == "session", components.count > 1 else {
                    selectedTab = .lab
                    workoutPresentation = .new
                    return
                }
                selectedTab = .lab
                showsLaunchSplash = false
                workoutPresentation = .resume(sessionID: components[1])
            default:
                selectedTab = .lab
            }
        }
        .onChange(of: store.onboardingCompleted) {
            guard !store.onboardingCompleted else { return }
            selectedTab = .lab
            showsAppTour = false
            appTourPendingAfterHealth = false
            onboardingContinuationPending = false
            activeSheet = nil
            activeEvolutionEvent = nil
            presentedLifecycleEventID = nil
            presentedLifecycleEventKind = nil
            activeBadgeAward = nil
            requestedBadgeID = nil
            badgesShownThisSession = []
            reviewRequestPending = false
            didCompleteAppTour = false
            showsLaunchSplash = true
        }
        .onChange(of: store.dailyGoal) {
            WorkoutWatchBridge.shared.updateCompanion(store.workoutCompanionStage, dailyGoal: store.dailyGoal, evolution: store.workoutCompanionProgress)
            queueNewBadgeAwards()
        }
        .onChange(of: store.currentStage.id) {
            WorkoutWatchBridge.shared.updateCompanion(store.workoutCompanionStage, dailyGoal: store.dailyGoal, evolution: store.workoutCompanionProgress)
            queueNewBadgeAwards()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                paywallWasBackgrounded = showsOnboardingPaywall
                let draft = OnboardingDraft.load()
                Task { await NanoNotifications.shared.scheduleOnboardingReminders(
                    name: draft.playerName, planReady: draft.reachedPaywall,
                    completed: store.onboardingCompleted, premium: store.isPremium) }
            }
            if phase == .active {
                if paywallWasBackgrounded, !store.isPremium {
                    showsOnboardingPaywall = false
                    onboardingResumeID = UUID()
                }
                paywallWasBackgrounded = false
                Task { await store.refreshSubscriptionStatus(forceRefresh: true) }
                WorkoutWatchBridge.shared.refreshFromWatch()
                presentActiveWatchWorkoutIfNeeded()
                WorkoutWatchBridge.shared.updateCompanion(store.workoutCompanionStage, dailyGoal: store.dailyGoal, evolution: store.workoutCompanionProgress)
                Task { await WorkoutHealthSync.shared.refresh() }
                if !store.isLoading, !store.isSyncingSteps {
                    Task { await store.refreshHealthData() }
                }
            }
        }
        .onReceive(WorkoutWatchBridge.shared.$snapshot) { snapshot in
            if let snapshot, snapshot.id != presentedWatchSessionID { presentActiveWatchWorkoutIfNeeded(snapshot) }
            guard let snapshot, snapshot.phase != .failed else { return }
            store.creditRecordedWorkoutSteps(snapshot.steps, anchor: snapshot.evolutionAnchor,
                startedAt: snapshot.startedAt, observedAt: snapshot.updatedAt)
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            Task { await store.refreshSubscriptionStatus() }
        }
        .onChange(of: store.isPremium, initial: true) {
            WorkoutZoneAccess.shared.update(isPremium: store.isPremium)
        }
        .onChange(of: store.isPremium) {
            if store.isPremium {
                NanoNotifications.shared.cancelOnboardingReminders()
                if !store.onboardingCompleted, OnboardingDraft.load().reachedPaywall {
                    completesOnboardingAfterPaywall = true
                    if showsOnboardingPaywall { showsOnboardingPaywall = false }
                    else { handlePaywallDismissed() }
                }
            }
        }
        .onChange(of: store.evolutionEventID) {
            presentNextLifecycleEventIfPossible()
        }
        .onChange(of: store.badgeEvaluationID) {
            queueNewBadgeAwards()
        }
        .fullScreenCover(isPresented: $showsOnboardingPaywall, onDismiss: handlePaywallDismissed) {
            RevenueCatPaywallScreen(playerName: store.playerName, selectedGoals: store.onboardingGoals, primaryGoal: store.onboardingPrimaryGoal, selectedBlockers: store.onboardingBlockers)
        }
        // Watch walks synced while no workout screen is open still get their celebration.
        .background {
            Color.clear.fullScreenCover(item: zoneCelebrations.binding(
                when: workoutPresentation == nil && activeEvolutionEvent == nil && activeBadgeAward == nil
                    && !showsOnboardingPaywall && store.onboardingCompleted)) { completion in
                WorkoutZoneCelebrationView(completion: completion)
            }
        }
        .fullScreenCover(item: $workoutPresentation) { presentation in
            WorkoutView(resumingSessionID: presentation.sessionID)
                .environment(store)
        }
        .fullScreenCover(item: $activeEvolutionEvent, onDismiss: lifecyclePresentationDismissed) { event in
            EvolutionLifecycleExperience(
                catalog: store.catalog,
                event: event,
                nextEggs: store.nextEggCandidates,
                allowsDismissal: false,
                onChooseEgg: { egg in
                    store.chooseNextEgg(egg)
                },
                automaticallyAdvances:
                    AppScreenshotScenario.active == .tutorialLoop
                    || AppScreenshotScenario.active == .featureTourHome,
                onCompleted: {
                    // Reveal the new form on Home while the cover is still
                    // closing, instead of swapping it in after the cover is gone.
                    // Maturity is consumed by egg selection, never here.
                    if event.kind == .hatch || event.kind == .evolution {
                        store.acknowledgeLifecycleEvent(event.id)
                    }
                }
            )
            .environment(store)
        }
        .fullScreenCover(item: $activeBadgeAward, onDismiss: badgePresentationDismissed) { badge in
            BadgeAwardCelebrationView(
                badge: badge,
                onAcknowledged: {
                    store.markBadgeAwardPresented(badge.id,
                                                  earnedWithoutPreview: isEarnedWithoutPreview(badge.id))
                    // Dismiss through the binding as well as the environment
                    // dismiss action so the parent cannot immediately present
                    // the same award again while the cover is winding down.
                    activeBadgeAward = nil
                }
            )
            .environment(store)
            .presentationBackground(.clear)
        }
        .sheet(isPresented: $showsScreenshotBadgeCollection) {
            BadgeCollectionView(
                sections: screenshotBadgeSections,
                highlightBadgeID:
                    AppScreenshotScenario.active == .featureTourBadges
                        ? "collection-25"
                        : nil
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        }
        .sheet(item: $activeSheet, onDismiss: presentPendingAppTour) { sheet in
            switch sheet {
            case .onboardingPaywall:
                EmptyView()
            case .health:
                HealthAccessView()
                    .environment(store)
            }
        }
    }

    private func showOnboardingPaywall(_ profile: OnboardingProfile) {
        store.saveOnboardingProfile(
            playerName: profile.playerName,
            selectedGoals: profile.selectedGoals,
            primaryGoal: profile.primaryGoal,
            selectedBlockers: profile.selectedBlockers,
            dailyGoal: profile.dailyGoal,
            wantsHealth: profile.wantsHealth,
            wantsReminders: profile.wantsReminders
        )
        completesOnboardingAfterPaywall = true
        didCompleteAppTour = false
        if store.isPremium { handlePaywallDismissed() }
        else { showsOnboardingPaywall = true }
    }

    private func handlePaywallDismissed() {
        guard completesOnboardingAfterPaywall else { return }
        completesOnboardingAfterPaywall = false
        // Closing the paywall continues on the free plan: the whole app, with
        // 2,000 steps a day counting toward evolution until they upgrade.
        guard !store.onboardingCompleted else { return }
        store.completeOnboarding()
        onboardingContinuationPending = store.awardInitialResearchEggIfNeeded()

        guard onboardingContinuationPending else {
            continueAfterInitialEggAssignment()
            return
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            presentNextLifecycleEventIfPossible()
        }
    }

    private func continueAfterInitialEggAssignment() {
        guard store.onboardingWantsHealth, !store.hasRequestedHealthAccess else {
            Task { await store.activateJourneyTracking() }
            presentAppTourIfNeeded()
            return
        }
        selectedTab = .lab
        appTourPendingAfterHealth = true
        Task { @MainActor in
            // Let Home and the tutorial egg settle before explaining step access.
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, hasAppAccess, !store.hasRequestedHealthAccess else { return }
            activeSheet = .health
        }
    }

    private func presentPendingAppTour() {
        guard appTourPendingAfterHealth else { return }
        appTourPendingAfterHealth = false
        Task { await store.activateJourneyTracking() }
        presentAppTourIfNeeded()
    }

    private func presentAppTourIfNeeded() {
        guard hasAppAccess, !didCompleteAppTour else { return }
        selectedTab = .lab
        withAnimation(.easeOut(duration: 0.28)) {
            showsAppTour = true
        }
    }

    private func bootstrap() async {
        await store.bootstrap()
        if store.isPremium, !store.onboardingCompleted, OnboardingDraft.load().reachedPaywall {
            completesOnboardingAfterPaywall = true
            handlePaywallDismissed()
        }
        guard hasAppAccess else { return }
        if
            store.onboardingCompleted,
            !didCompleteAppTour,
            store.pendingLifecycleEvents.first?.kind == .eggAcquired
        {
            onboardingContinuationPending = true
        }
        presentNextLifecycleEventIfPossible()
        queueNewBadgeAwards()

        if AppScreenshotScenario.active == .tutorialLoop {
            await runTutorialLoopRecording()
            return
        }

        guard !onboardingContinuationPending else { return }
        guard
            store.onboardingCompleted,
            store.onboardingWantsHealth,
            !store.hasRequestedHealthAccess,
            store.healthState != .unavailable
        else {
            return
        }
        activeSheet = .health
    }

    private func presentPendingWorkoutNotificationIfNeeded() {
        guard
            hasAppAccess,
            workoutPresentation == nil,
            let response = WorkoutInactivityResponseStore.load()
        else { return }
        selectedTab = .lab
        showsLaunchSplash = false
        workoutPresentation = .resume(sessionID: response.sessionID)
    }

    private func presentActiveWorkoutIfNeeded() {
        guard hasAppAccess, workoutPresentation == nil else { return }
        let liveSessionID = Activity<WorkoutActivityAttributes>.activities.first(where: {
            !$0.content.state.isComplete
        })?.attributes.sessionID
        guard let sessionID = liveSessionID
                ?? WorkoutLocationTracker.persistedActiveSessionID
        else { return }

        selectedTab = .lab
        showsLaunchSplash = false
        workoutPresentation = .resume(sessionID: sessionID)
    }

    /// A walk started on the Apple Watch opens the same live map, zones and
    /// tiles as one started from this iPhone, whenever the app is opened.
    private func presentActiveWatchWorkoutIfNeeded(_ snapshot: WatchWorkoutSnapshot? = nil) {
        guard hasAppAccess, workoutPresentation == nil, scenePhase == .active,
              let state = snapshot ?? WorkoutWatchBridge.shared.snapshot,
              state.phase == .running || state.phase == .paused else { return }
        presentedWatchSessionID = state.id
        selectedTab = .lab
        showsLaunchSplash = false
        workoutPresentation = .resume(sessionID: "watch-\(state.id.uuidString)")
    }

    private var currentBadgeSections: [StatsBadgeSection] {
        let discoveredStages = store.catalog.creatureStages.filter {
            store.isDiscovered($0) || store.isCurrent($0)
        }
        return StatsBadgeCatalog.make(
            records: store.badgeEvaluationHistory,
            dailyGoal: store.dailyGoal,
            dailyGoalHistory: store.dailyGoalHistory,
            discoveredStages: discoveredStages,
            distanceUnit: store.distanceUnit,
            discoveryEvents: store.discoveryEvents
        )
    }

    /// Whether the real journey (without the hidden step preview) earned this badge.
    private func isEarnedWithoutPreview(_ badgeID: String) -> Bool {
        guard store.hasTestingActivityPreview else { return true }
        let discoveredStages = store.catalog.creatureStages.filter {
            store.isDiscovered($0) || store.isCurrent($0)
        }
        return StatsBadgeCatalog.make(
            records: store.dailyHistory,
            dailyGoal: store.dailyGoal,
            dailyGoalHistory: store.dailyGoalHistory,
            discoveredStages: discoveredStages,
            distanceUnit: store.distanceUnit,
            discoveryEvents: store.discoveryEvents
        ).flatMap(\.badges).contains { $0.id == badgeID && $0.unlocked }
    }

    private var screenshotBadgeSections: [StatsBadgeSection] {
        guard
            AppScreenshotScenario.active == .collectionBadges
                || AppScreenshotScenario.active == .featureTourBadges
        else {
            return currentBadgeSections
        }
        guard let collection = currentBadgeSections.first(where: { $0.id == "collection" })
        else {
            return currentBadgeSections
        }
        return [collection] + currentBadgeSections.filter { $0.id != "collection" }
    }

    private func runTutorialLoopRecording() async {
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }

        for _ in 0..<10 {
            await store.addTestingSteps(25)
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
        }
        await waitForRecordedLifecycleToFinish()

        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }

        for _ in 0..<20 {
            await store.addTestingSteps(25)
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled else { return }
        }
        await waitForRecordedLifecycleToFinish()
    }

    private func waitForRecordedLifecycleToFinish() async {
        var observedLifecycle = false
        for _ in 0..<240 {
            if !store.pendingLifecycleEvents.isEmpty || activeEvolutionEvent != nil {
                observedLifecycle = true
            }
            if
                observedLifecycle,
                store.pendingLifecycleEvents.isEmpty,
                activeEvolutionEvent == nil
            {
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
        }
    }

    private func presentNextLifecycleEventIfPossible() {
        guard
            rewardPresentationState.isReady,
            let event = store.pendingLifecycleEvents.first
        else {
            return
        }
        presentedLifecycleEventID = event.id
        presentedLifecycleEventKind = event.kind
        activeEvolutionEvent = event
    }

    private func lifecyclePresentationDismissed() {
        if presentedLifecycleEventKind == .maturity,
           store.pendingLifecycleEvents.contains(where: { $0.id == presentedLifecycleEventID }) {
            // Selection consumes its specific maturity event atomically. A new
            // lineage may already be mature after releasing saved steps.
            presentedLifecycleEventID = nil
            presentedLifecycleEventKind = nil
            activeEvolutionEvent = nil
            scheduleNextQueuedExperience()
            return
        }

        let completedInitialEggAssignment =
            presentedLifecycleEventKind == .eggAcquired && !didCompleteAppTour
        if let presentedLifecycleEventKind,
           store.recordLifecycleCompletionForReview(presentedLifecycleEventKind) {
            reviewRequestPending = true
        }
        if let presentedLifecycleEventID {
            store.acknowledgeLifecycleEvent(presentedLifecycleEventID)
        }
        presentedLifecycleEventID = nil
        presentedLifecycleEventKind = nil
        activeEvolutionEvent = nil
        if
            (onboardingContinuationPending || completedInitialEggAssignment),
            store.pendingLifecycleEvents.isEmpty
        {
            onboardingContinuationPending = false
            continueAfterInitialEggAssignment()
            return
        }
        scheduleNextQueuedExperience()
    }

    /// The creature's own colours are the accent until the player picks one.
    /// A change waits until any evolution or badge celebration has finished,
    /// because applying it redraws the tabs.
    private var creaturePaletteSync: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: store.currentStage.id) {
                if let palette = await CreatureColors.resolve(store.currentStage) {
                    pendingCreaturePalette = palette
                    applyPendingCreaturePalette()
                }
            }
            .onChange(of: activeEvolutionEvent?.id) { applyPendingCreaturePalette() }
            .onChange(of: activeBadgeAward?.id) { applyPendingCreaturePalette() }
    }

    private func applyPendingCreaturePalette() {
        guard let palette = pendingCreaturePalette,
              activeEvolutionEvent == nil, activeBadgeAward == nil else { return }
        pendingCreaturePalette = nil
        guard palette != NanoAccentPreference.creaturePalette else { return }
        NanoAccentPreference.creaturePalette = palette
        if !NanoAccentPreference.isChosen { creaturePaletteRevision += 1 }
    }

    private func queueNewBadgeAwards() {
        // Derive pending awards from earned badges and persisted acknowledgements.
        // A failed/blocked presentation can no longer consume an in-memory queue.
        presentNextQueuedExperience()
    }

    private var rewardPresentationState: RewardPresentationState {
        RewardPresentationState(
            hasAccess: hasAppAccess, isHome: selectedTab == .lab,
            isActive: scenePhase == .active, isLoading: store.isLoading,
            showsSplash: showsLaunchSplash, showsTour: showsAppTour,
            showsWorkout: workoutPresentation != nil, showsSheet: activeSheet != nil,
            homeIsBusy: homePresentationIsBusy, showsPaywall: showsOnboardingPaywall,
            // The cover clears its binding before it finishes closing. Until its
            // onDismiss runs, treat it as on screen so the same event is not
            // presented a second time mid-dismissal.
            showsEvolution: activeEvolutionEvent != nil || presentedLifecycleEventID != nil,
            showsBadge: activeBadgeAward != nil
        )
    }

    private func badgePresentationDismissed() {
        // Clear the item binding before scheduling another reward. Keeping the
        // dismissed badge in the item binding can immediately re-present the
        // same full-screen cover on iOS, trapping the user on Home.
        activeBadgeAward = nil
        scheduleNextQueuedExperience()
    }

    private func scheduleNextQueuedExperience() {
        Task { @MainActor in
            // Let the outgoing full-screen cover finish before presenting the
            // next queued lifecycle or achievement experience.
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            presentNextQueuedExperience()
        }
    }

    private func presentNextQueuedExperience() {
        if store.silencesBadgeBacklog {
            store.acknowledgeBadgeBacklog(Set(currentBadgeSections.flatMap(\.badges).filter(\.unlocked).map(\.id)))
        }
        guard rewardPresentationState.isReady else { return }
        if !store.pendingLifecycleEvents.isEmpty {
            presentNextLifecycleEventIfPossible()
            return
        }
        let badges = currentBadgeSections.flatMap(\.badges)
        store.repairLegacyBadgeAcknowledgements(unlockedIDs: Set(badges.filter(\.unlocked).map(\.id)))
        if let requestedBadgeID {
            self.requestedBadgeID = nil
            if let badge = badges.first(where: { $0.id == requestedBadgeID && $0.unlocked }) {
                badgesShownThisSession.insert(badge.id)
                activeBadgeAward = badge
                return
            }
        }
        let pendingIDs = BadgeAwardDelivery.pendingIDs(badges.map {
            .init(id: $0.id, completedAt: $0.completedAt, unlocked: $0.unlocked,
                  acknowledged: store.hasPresentedBadgeAward($0.id) || badgesShownThisSession.contains($0.id))
        })
        if AppScreenshotScenario.active == nil, let nextID = pendingIDs.first,
           let badge = badges.first(where: { $0.id == nextID }) {
            badgesShownThisSession.insert(badge.id)
            activeBadgeAward = badge
            return
        }
        guard reviewRequestPending else { return }
        reviewRequestPending = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(850))
            guard store.onboardingCompleted else { return }
            requestReview()
        }
    }
}

enum AppTourTarget: Hashable {
    case ring, expBadge, streak, week, todaySteps, metrics, workout, stats, badges, dex, settingsGoal
    case statsTab, dexTab, settingsTab

    var navigationTabTarget: Self? {
        switch self {
        case .stats, .badges: .statsTab
        case .dex: .dexTab
        case .settingsGoal: .settingsTab
        default: nil
        }
    }
}

struct AppTourAnchors: PreferenceKey {
    static var defaultValue: [AppTourTarget: Anchor<CGRect>] = [:]
    static func reduce(value: inout [AppTourTarget: Anchor<CGRect>],
                       nextValue: () -> [AppTourTarget: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

private struct AppTourFocusKey: EnvironmentKey {
    static let defaultValue: AppTourTarget? = nil
}

extension EnvironmentValues {
    var appTourFocus: AppTourTarget? {
        get { self[AppTourFocusKey.self] }
        set { self[AppTourFocusKey.self] = newValue }
    }
}

extension View {
    func appTourTarget(_ target: AppTourTarget?) -> some View {
        anchorPreference(key: AppTourAnchors.self, value: .bounds) { anchor in
            target.map { [$0: anchor] } ?? [:]
        }
    }
}

/// Place the card in the larger clear region, never over the highlighted content.
struct AppTourPlacement {
    let card: CGRect
    let target: CGRect

    init(viewport: CGSize, targets: [CGRect], preferredHeight: CGFloat, avoiding: [CGRect] = []) {
        let margin: CGFloat = 16
        let gap: CGFloat = 14
        guard !targets.isEmpty else { target = .zero; card = .zero; return }
        target = targets.reduce(CGRect.null) { $0.union($1) }
        if !avoiding.isEmpty {
            // The tab is a separate highlight, not part of the component's pointer target.
            // Find room between the component and tab as well as above or below them.
            let obstacles = (targets + avoiding).sorted { $0.minY < $1.minY }
            var cursor = margin
            var spaces: [CGRect] = []
            let width = max(0, viewport.width - margin * 2)
            for obstacle in obstacles {
                let end = min(obstacle.minY - gap, viewport.height - margin)
                if end > cursor {
                    spaces.append(CGRect(x: margin, y: cursor, width: width, height: end - cursor))
                }
                cursor = max(cursor, obstacle.maxY + gap)
            }
            if cursor < viewport.height - margin {
                spaces.append(CGRect(x: margin, y: cursor, width: width,
                                     height: viewport.height - margin - cursor))
            }
            let targetBottom = target.maxY
            let space = spaces.first(where: { $0.minY >= targetBottom && $0.height >= preferredHeight })
                ?? spaces.max(by: { $0.height < $1.height })
                ?? .zero
            let height = min(preferredHeight, space.height)
            let y = space.maxY <= target.minY ? space.maxY - height : space.minY
            card = CGRect(x: space.minX, y: y, width: space.width, height: height)
            return
        }
        let above = max(0, target.minY - margin - gap)
        let below = max(0, viewport.height - margin - target.maxY - gap)
        let goesBelow = below >= preferredHeight || below >= above
        let height = min(preferredHeight, goesBelow ? below : above)
        let y = goesBelow ? target.maxY + gap : target.minY - gap - height
        card = CGRect(x: margin, y: y, width: max(0, viewport.width - margin * 2), height: height)
    }
}

private struct AppTourScrim: Shape {
    let holes: [CGRect]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect.insetBy(dx: -100, dy: -100))
        for hole in holes {
            path.addRoundedRect(in: hole, cornerSize: CGSize(width: 16, height: 16))
        }
        return path
    }
}

private struct AppTourPointer: Shape {
    let card: CGRect
    let target: CGRect
    func path(in rect: CGRect) -> Path {
        let above = card.maxY < target.minY
        let x = min(max(target.midX, card.minX + 22), card.maxX - 22)
        let start = CGPoint(x: x, y: above ? card.maxY : card.minY)
        let tip = CGPoint(x: x, y: above ? target.minY - 2 : target.maxY + 2)
        let direction: CGFloat = above ? -1 : 1
        var path = Path()
        path.move(to: start)
        path.addLine(to: tip)
        path.move(to: CGPoint(x: x - 4, y: tip.y + direction * 5))
        path.addLine(to: tip)
        path.addLine(to: CGPoint(x: x + 4, y: tip.y + direction * 5))
        return path
    }
}

struct AppTourOverlay: View {
    @Binding var selectedTab: AppTab
    let frames: [AppTourTarget: CGRect]
    let onFocusChanged: (AppTourTarget?) -> Void
    let onFinished: () -> Void
    var highlightsNavigationTabs = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var cardHasFocus: Bool
    @State private var step = 0

    private struct Page {
        let tab: AppTab
        let targets: [AppTourTarget]
        let label: String
        let title: String
        let copy: String
    }

    private let pages: [Page] = [
        .init(tab: .lab, targets: [.ring], label: String(localized: "YOUR NANOBEAST"),
              title: String(localized: "Your steps help it grow."),
              copy: String(localized: "This ring fills as you walk toward your Nanobeast’s next hatch or evolution.")),
        .init(tab: .lab, targets: [.expBadge], label: String(localized: "EXP & NEXT MILESTONE"),
              title: String(localized: "See how close you are."),
              copy: String(localized: "This badge alternates between EXP and steps remaining. Try tapping the highlighted badge to switch it.")),
        .init(tab: .lab, targets: [.streak, .week], label: String(localized: "GOALS & STREAKS"),
              title: String(localized: "Build your daily streak."),
              copy: String(localized: "Reach today’s step goal to earn a checkmark in this week’s circles and keep your streak going.")),
        .init(tab: .lab, targets: [.todaySteps, .metrics], label: String(localized: "TODAY’S MOVEMENT"),
              title: String(localized: "Your day, at a glance."),
              copy: String(localized: "Your steps and daily goal are here, with distance, calories, and active time just below.")),
        .init(tab: .lab, targets: [.workout], label: String(localized: "WORKOUT TRACKER"),
              title: String(localized: "Take your Nanobeast outside."),
              copy: String(localized: "Use this walking button to start a workout. Your steps power growth while outdoor sessions uncover your map.")),
        .init(tab: .stats, targets: [.stats], label: String(localized: "ACTIVITY LOG"),
              title: String(localized: "Every day you walked, at a glance."),
              copy: String(localized: "Days you hit your goal light up, with your current and best streak above. Tap any day for its field report. Trends, your walking rhythm, and personal records are just below.")),
        .init(tab: .stats, targets: [.badges], label: String(localized: "ACHIEVEMENTS"),
              title: String(localized: "Find your next badge."),
              copy: String(localized: "Earn badges for walking milestones, streaks, and discoveries. Tap View All to see every badge and how to earn it. Your monthly recap appears at the end of each month.")),
        .init(tab: .dex, targets: [.dex], label: String(localized: "FIELD DEX"),
              title: String(localized: "Collect every Nanobeast."),
              copy: String(localized: "Discovered creatures appear in color, and the next form you can unlock shows as a silhouette. Tap any entry for its profile, or switch to Families to see each creature’s evolutions.")),
        .init(tab: .settings, targets: [.settingsGoal], label: String(localized: "YOUR DAILY GOAL"),
              title: String(localized: "Choose a goal that fits you."),
              copy: String(localized: "Set your daily step goal here. Changes start tomorrow. Appearance, notifications, Apple Health, and units are just below."))
    ]

    var body: some View {
        GeometryReader { geometry in
            let viewport = CGRect(origin: .zero, size: geometry.size)
            let navigationTargets = highlightsNavigationTabs
                ? pages[step].targets.compactMap(\.navigationTabTarget) : []
            let navigationHoles = navigationTargets.compactMap { target -> CGRect? in
                guard let frame = frames[target] else { return nil }
                let visible = frame.insetBy(dx: -7, dy: -7).intersection(viewport.insetBy(dx: 4, dy: 4))
                return visible.isNull || visible.isEmpty ? nil : visible
            }
            // Clip scrolled content above the tab spotlight so the two scrim cutouts never overlap.
            let contentBottom = navigationHoles.map(\.minY).min().map { $0 - 8 } ?? viewport.maxY
            let contentViewport = CGRect(x: 4, y: 4, width: viewport.width - 8,
                                         height: max(0, min(contentBottom, viewport.maxY - 4) - 4))
            let componentHoles = pages[step].targets.compactMap { target -> CGRect? in
                guard let frame = frames[target] else { return nil }
                let visible = frame.insetBy(dx: -7, dy: -7).intersection(contentViewport)
                return visible.isNull || visible.isEmpty ? nil : visible
            }
            let holes = componentHoles + navigationHoles
            let ready = componentHoles.count == pages[step].targets.count
                && navigationHoles.count == navigationTargets.count
            let placement = AppTourPlacement(viewport: geometry.size, targets: componentHoles,
                                             preferredHeight: dynamicTypeSize.isAccessibilitySize ? 330 : 218,
                                             avoiding: navigationHoles)
            ZStack(alignment: .topLeading) {
                AppTourScrim(holes: ready ? holes : [])
                    .fill(.black.opacity(0.72), style: FillStyle(eoFill: true))
                    .contentShape(AppTourScrim(holes: ready ? holes : []), eoFill: true)
                    .onTapGesture {}
                    .accessibilityHidden(true)

                if ready {
                    ForEach(Array(holes.enumerated()), id: \.offset) { _, hole in
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(NanoTheme.teal, lineWidth: 2)
                            .frame(width: hole.width, height: hole.height)
                            .position(x: hole.midX, y: hole.midY)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        // Only the EXP badge is interactive during its demonstration.
                        if pages[step].targets != [.expBadge] {
                            Color.clear
                                .frame(width: hole.width, height: hole.height)
                                .contentShape(Rectangle())
                                .onTapGesture {}
                                .position(x: hole.midX, y: hole.midY)
                                .accessibilityHidden(true)
                        }
                    }
                    AppTourPointer(card: placement.card, target: placement.target)
                        .stroke(NanoTheme.teal, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    tourCard
                        .frame(width: placement.card.width, height: placement.card.height)
                        .background(RoundedRectangle(cornerRadius: 22).fill(NanoTheme.surface))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(NanoTheme.teal.opacity(0.55)))
                        .position(x: placement.card.midX, y: placement.card.midY)
                } else {
                    ProgressView().tint(NanoTheme.teal)
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                        .accessibilityLabel("Finding the next tour highlight")
                }
            }
        }
        .onAppear { focusCurrentPage() }
    }

    private var tourCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(pages[step].label)
                    .font(NanoFont.aldrich(10)).tracking(0.8)
                    .foregroundStyle(NanoTheme.teal)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Text("\(step + 1)/\(pages.count)")
                    .font(.caption).foregroundStyle(NanoTheme.secondaryText)
                if step < pages.count - 1 {
                    Button("Skip", action: finish)
                        .font(.caption.weight(.semibold))
                        .tint(NanoTheme.teal)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Skip tour")
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    Text(pages[step].title).font(.headline)
                    Text(pages[step].copy)
                        .font(.subheadline).foregroundStyle(NanoTheme.secondaryText)
                        .lineSpacing(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityElement(children: .combine)
            .accessibilityFocused($cardHasFocus)

            HStack(spacing: 10) {
                if step > 0 {
                    Button("Back") { move(to: step - 1) }
                        .frame(minWidth: 54, minHeight: 44)
                        .tint(NanoTheme.secondaryText)
                }
                Button {
                    if step == pages.count - 1 {
                        finish()
                    } else { move(to: step + 1) }
                } label: {
                    Text(step == pages.count - 1 ? "Start Walking" : "Next")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.black)
                        .background(NanoTheme.teal, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .padding(16)
    }

    private func focusCurrentPage() {
        selectedTab = pages[step].tab
        onFocusChanged(pages[step].targets.first)
        cardHasFocus = true
    }

    /// Ends the tour back on the Lab, whether finished or skipped.
    private func finish() {
        onFocusChanged(nil)
        selectedTab = .lab
        onFinished()
    }

    private func move(to next: Int) {
        step = next
        focusCurrentPage()
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

private struct NanobeastsLaunchSplash: View {
    let isAppReady: Bool
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasFinished = false
    /// The walk's first frame; cycle boundaries are counted from here.
    @State private var walkStart = Date.now
    /// Mirrors `isAppReady` so the running completion task reads the current value.
    @State private var appReady = false

    var body: some View {
        ZStack {
            Color.black
            LabGridBackground()
            VStack(spacing: 24) {
                LaunchGlitchletWalker(isPlaying: scenePhase == .active && !accessibilityReduceMotion,
                                      startDate: walkStart)
                LaunchNanobeastsWordmark(isPlaying: scenePhase == .active)
            }
            .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nanobeasts")
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("launch-splash")
        .onChange(of: isAppReady, initial: true) { appReady = isAppReady }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            do {
                if accessibilityReduceMotion {
                    // Reduced motion shows a still pose.
                    try await Task.sleep(for: .milliseconds(350))
                } else {
                    // At least one full walk cycle, then the first cycle boundary at
                    // which launch is done; never more than three cycles. The walk is
                    // paused (on its first frame) until now, so it restarts here.
                    let start = Date.now
                    walkStart = start
                    for cycle in 1...Self.maximumCycles {
                        let boundary = start.addingTimeInterval(LaunchGlitchletWalker.cycleDuration * Double(cycle))
                        try await Task.sleep(for: .seconds(max(boundary.timeIntervalSinceNow, 0)))
                        if appReady { break }
                    }
                }
                try Task.checkCancellation()
                finish()
            } catch {
                // Leaving the active scene cancels the splash completion timer.
            }
        }
    }

    private static let maximumCycles = 3

    private func finish() {
        guard !hasFinished else { return }
        hasFinished = true
        PerfProbe.mark("splash.end")
        #if DEBUG
        print("[LaunchSplash] pixel Glitchlet completed")
        #endif
        onFinished()
    }
}

private struct LaunchNanobeastsWordmark: View {
    let isPlaying: Bool

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @State private var revealedCount = 0
    private let letters = Array("NANOBEASTS")

    var body: some View {
        HStack(spacing: 3) {
            ForEach(letters.indices, id: \.self) { index in
                let isVisible = accessibilityReduceMotion || index < revealedCount
                Text(String(letters[index]))
                    .opacity(isVisible ? 1 : 0)
                    .offset(y: isVisible ? 0 : 4)
            }
        }
        .font(NanoFont.aldrich(24))
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nanobeasts")
        .task(id: isPlaying && !accessibilityReduceMotion) {
            guard isPlaying, !accessibilityReduceMotion else { return }
            do {
                if revealedCount == 0 { try await Task.sleep(for: .milliseconds(120)) }
                // Keep every letter's space reserved so the word stays centered.
                while revealedCount < letters.count {
                    try Task.checkCancellation()
                    withAnimation(.easeOut(duration: 0.18)) { revealedCount += 1 }
                    if revealedCount < letters.count { try await Task.sleep(for: .milliseconds(85)) }
                }
                #if DEBUG
                print("[LaunchSplash] wordmark revealed \(revealedCount) letters")
                #endif
            } catch {
                // Pause the reveal when the app becomes inactive or the splash leaves.
            }
        }
    }
}

/// Pixel-art Glitchlet rigged from one body and one foot sprite. Each foot follows the same
/// 8-frame stride half a cycle apart, so the feet genuinely pass each other.
private struct LaunchGlitchletWalker: View {
    let isPlaying: Bool
    let startDate: Date
    var pixel: CGFloat = 2

    static let frameDuration = 0.1
    static let cycleDuration = frameDuration * Double(stride.count)

    // Layout in sprite pixels.
    private static let stage = CGSize(width: 56, height: 62)
    private static let bodyOrigin = CGPoint(x: 10, y: 2)
    private static let bodySize = CGSize(width: 37, height: 50)
    private static let bodyCenterX: CGFloat = 26.5
    private static let footSize = CGSize(width: 9, height: 6)
    private static let footTop: CGFloat = 51
    private static let ground: CGFloat = 57
    private static let hips: (far: CGFloat, near: CGFloat) = (24, 29)
    // Four planted frames sliding back at 3px/frame, then four airborne frames arcing forward.
    private static let stride: [(x: CGFloat, y: CGFloat)] = [
        (5, 0), (2, 0), (-1, 0), (-4, 0), (-3, -2), (0, -3), (3, -3), (5, -1)
    ]
    // The body rises a pixel while the feet pass each other.
    private static let bob: [CGFloat] = [0, -1, -1, 0, 0, -1, -1, 0]

    var body: some View {
        TimelineView(.animation(minimumInterval: Self.frameDuration, paused: !isPlaying)) { timeline in
            let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
            let frame = isPlaying ? Int(elapsed / Self.frameDuration) % Self.stride.count : 0
            ZStack(alignment: .topLeading) {
                groundLayer(frame: frame)
                foot(phase: (frame + Self.stride.count / 2) % Self.stride.count, hip: Self.hips.far)
                    .colorMultiply(Color(red: 0.68, green: 0.68, blue: 0.72))
                foot(phase: frame, hip: Self.hips.near)
                sprite("LaunchGlitchletWalkBody", size: Self.bodySize,
                       at: CGPoint(x: Self.bodyOrigin.x, y: Self.bodyOrigin.y + Self.bob[frame]))
            }
            .frame(width: Self.stage.width * pixel, height: Self.stage.height * pixel, alignment: .topLeading)
        }
        .accessibilityHidden(true)
    }

    private func foot(phase: Int, hip: CGFloat) -> some View {
        let step = Self.stride[phase]
        return sprite("LaunchGlitchletWalkFoot", size: Self.footSize,
                      at: CGPoint(x: hip - 4 + step.x, y: Self.footTop + step.y))
    }

    private func sprite(_ name: String, size: CGSize, at origin: CGPoint) -> some View {
        Image(name).interpolation(.none).resizable()
            .frame(width: size.width * pixel, height: size.height * pixel)
            .offset(x: origin.x * pixel, y: origin.y * pixel)
    }

    /// Pixel shadow plus a dashed track that scrolls at the planted foot's speed, so the feet never slide.
    private func groundLayer(frame: Int) -> some View {
        Canvas { context, _ in
            let pixel = self.pixel
            func fill(_ x: Int, _ y: CGFloat, _ color: Color) {
                context.fill(Path(CGRect(x: CGFloat(x) * pixel, y: y * pixel, width: pixel, height: pixel)),
                             with: .color(color))
            }
            let radius: CGFloat = Self.bob[frame] == 0 ? 12 : 11
            let width = Int(Self.stage.width)
            for x in 0..<width {
                let distance = abs(CGFloat(x) + 0.5 - Self.bodyCenterX) / radius
                if distance <= 1 { fill(x, Self.ground - 1, .black.opacity(0.35)) }
                if distance <= 0.8 { fill(x, Self.ground, .black.opacity(0.35)) }
                if x > 4, x < width - 4, (x + 3 * frame) % 8 < 3 {
                    let edgeFade = min(1, CGFloat(min(x - 4, width - 4 - x)) / 10)
                    fill(x, Self.ground + 2, .white.opacity(0.16 * edgeFade))
                }
            }
        }
        .frame(width: Self.stage.width * pixel, height: Self.stage.height * pixel)
    }
}

struct MainTabView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Binding var selectedTab: AppTab
    let openWorkouts: () -> Void
    let defersHomeCelebrations: Bool
    let onHomePresentationChanged: (Bool) -> Void
    var onReplayNameTap: (() -> Void)? = nil
    var onReplayUpgradeTap: (() -> Void)? = nil
    var onExitReplay: (() -> Void)? = nil
    var showsTour = false
    var onTourFinished: () -> Void = {}
    @State private var tourFocus: AppTourTarget?

    private var homeTabIconName: String {
        let isHatching = store.pendingLifecycleEvents.first?.kind == .hatch
        return store.currentStage.isEgg || isHatching
            ? "HomeEggTabIcon"
            : "HomeEvolutionTabIcon"
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                HomeTabRoot(onReplayNameTap: onReplayNameTap,
                            onReplayUpgradeTap: onReplayUpgradeTap,
                            defersCelebrations: defersHomeCelebrations,
                            onPresentationStateChanged: onHomePresentationChanged)
                    .equatable()
            }
            .tabItem {
                Label("Home", image: homeTabIconName)
                    .id(homeTabIconName)
            }
            .tag(AppTab.lab)

            NavigationStack {
                StatsView(historyDefaults: store.isOnboardingReplay ? store.replayPreferences : .standard)
            }
            .tabItem {
                Label("Stats", systemImage: "chart.bar.fill")
            }
            .tag(AppTab.stats)

            NavigationStack {
                DexView()
            }
            .tabItem {
                Label("Dex", systemImage: "square.grid.2x2.fill")
            }
            .tag(AppTab.dex)

            NavigationStack {
                SettingsTabRoot(isTourPreview: store.isOnboardingReplay, onExitReplay: onExitReplay)
                    .equatable()
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape.fill")
            }
            .tag(AppTab.settings)
        }
        .accessibilityHidden(showsTour)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NanobeastsTabBar(
                selectedTab: $selectedTab,
                homeIconName: homeTabIconName,
                reduceMotion: accessibilityReduceMotion,
                hapticsEnabled: store.hapticsEnabled,
                accent: NanoTheme.teal,
                openWorkouts: openWorkouts
            )
            .accessibilityHidden(showsTour)
        }
        .environment(\.appTourFocus, showsTour ? tourFocus : nil)
        .overlayPreferenceValue(AppTourAnchors.self) { anchors in
            if showsTour {
                GeometryReader { geometry in
                    AppTourOverlay(selectedTab: $selectedTab,
                        frames: anchors.mapValues { geometry[$0] },
                        onFocusChanged: { tourFocus = $0 }, onFinished: onTourFinished,
                        highlightsNavigationTabs: store.isOnboardingReplay)
                }
            }
        }
        .tint(NanoTheme.teal)
        .background(NanoTheme.background.ignoresSafeArea())
    }
}

/// The app root re-renders on every tab switch and hands the tab roots fresh
/// closures. Closures never compare equal, so SwiftUI re-ran Home's and
/// Settings' whole bodies on each switch, even when they were off screen.
/// These wrappers compare only the value inputs; the closures always call
/// back into the root's own state, so an earlier copy behaves the same.
private struct HomeTabRoot: View, Equatable {
    var onReplayNameTap: (() -> Void)?
    var onReplayUpgradeTap: (() -> Void)?
    var defersCelebrations: Bool
    var onPresentationStateChanged: (Bool) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.defersCelebrations == rhs.defersCelebrations
            && (lhs.onReplayNameTap == nil) == (rhs.onReplayNameTap == nil)
            && (lhs.onReplayUpgradeTap == nil) == (rhs.onReplayUpgradeTap == nil)
    }

    var body: some View {
        LabView(onReplayNameTap: onReplayNameTap,
                onReplayUpgradeTap: onReplayUpgradeTap,
                defersCelebrations: defersCelebrations,
                onPresentationStateChanged: onPresentationStateChanged)
    }
}

private struct SettingsTabRoot: View, Equatable {
    var isTourPreview: Bool
    var onExitReplay: (() -> Void)?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isTourPreview == rhs.isTourPreview && (lhs.onExitReplay == nil) == (rhs.onExitReplay == nil)
    }

    var body: some View {
        SettingsView(isTourPreview: isTourPreview, onExitReplay: onExitReplay)
    }
}

struct NanobeastsTabBar: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var selectedTab: AppTab
    let homeIconName: String
    let reduceMotion: Bool
    let hapticsEnabled: Bool
    let accent: Color
    let openWorkouts: () -> Void

    private var railHeight: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 68 : 52
    }

    var body: some View {
        ZStack(alignment: .top) {
            Capsule()
                .fill(NanoTheme.surface.opacity(0.98))
                .overlay {
                    Capsule()
                        .stroke(NanoTheme.teal.opacity(0.20), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.36), radius: 18, y: 8)
                .frame(height: railHeight)
                .padding(.top, 12)

            HStack(spacing: 0) {
                tabButton(.lab, title: String(localized: "Home"), imageName: homeIconName)
                tabButton(.stats, title: String(localized: "Stats"), systemImage: "chart.bar.fill")
                    .appTourTarget(.statsTab)

                Color.clear
                    .frame(width: 64, height: railHeight)
                    .accessibilityHidden(true)

                tabButton(.dex, title: String(localized: "Dex"), systemImage: "square.grid.2x2.fill")
                    .appTourTarget(.dexTab)
                tabButton(.settings, title: String(localized: "Settings"), systemImage: "gearshape.fill")
                    .appTourTarget(.settingsTab)
            }
            .frame(height: railHeight)
            .padding(.top, 12)

            WorkoutTabActionButton(
                accent: accent,
                reduceMotion: reduceMotion,
                action: startWorkout
            )
            .appTourTarget(.workout)
        }
        .frame(height: railHeight + 12)
        .padding(.horizontal, 14)
        .background(NanoTheme.background.opacity(0.96).ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder
    private func tabButton(
        _ tab: AppTab,
        title: String,
        systemImage: String? = nil,
        imageName: String? = nil
    ) -> some View {
        let isSelected = selectedTab == tab

        Button {
            select(tab)
        } label: {
            VStack(spacing: 3) {
                Group {
                    if let imageName {
                        Image(imageName)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                    } else if let systemImage {
                        Image(systemName: systemImage)
                    }
                }
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 22, height: 22)

                Text(title)
                    .font(.caption2.weight(isSelected ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
            }
            .foregroundStyle(isSelected ? NanoTheme.teal : NanoTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func select(_ tab: AppTab) {
        guard selectedTab != tab else { return }
        if hapticsEnabled {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            selectedTab = tab
        }
    }

    private func startWorkout() {
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .medium)
                .impactOccurred(intensity: 0.62)
        }
        openWorkouts()
    }
}

private struct WorkoutTabActionButton: View {
    let accent: Color
    let reduceMotion: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                liquidGlassButton
            } else {
                fallbackGlassButton
            }
        }
        .accessibilityLabel("Start workout")
        .accessibilityHint("Choose a walk, run, or HIIT workout")
    }

    @available(iOS 26.0, *)
    private var liquidGlassButton: some View {
        Button(action: action) {
            workoutGlyph
                .background {
                    Circle()
                        .fill(accent.opacity(0.12))
                }
                .glassEffect(
                    .regular
                        .tint(accent.opacity(0.50))
                        .interactive(),
                    in: .circle
                )
                .shadow(color: Color.black.opacity(0.34), radius: 9, y: 5)
                .modifier(WorkoutButtonCradle(accent: accent))
        }
        .buttonStyle(.plain)
    }

    private var fallbackGlassButton: some View {
        Button(action: action) {
            workoutGlyph
                .background { fallbackGlassSurface }
                .overlay { lensRim }
                .shadow(color: Color.black.opacity(0.34), radius: 9, y: 5)
                .modifier(WorkoutButtonCradle(accent: accent))
        }
        .buttonStyle(
            WorkoutGlassPressStyle(reduceMotion: reduceMotion)
        )
    }

    private var workoutGlyph: some View {
        Image(systemName: "figure.walk.motion")
            .font(.system(size: 21, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(Color.white)
            .frame(width: 50, height: 50)
            .contentShape(Circle())
    }

    @ViewBuilder
    private var fallbackGlassSurface: some View {
        ZStack {
            if reduceTransparency {
                Circle()
                    .fill(NanoTheme.elevated)
            } else {
                Circle()
                    .fill(.ultraThinMaterial)
            }

            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            accent.opacity(0.34),
                            accent.opacity(0.15),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
    }

    private var lensRim: some View {
        Circle()
            .stroke(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.58),
                        accent.opacity(0.48),
                        Color.white.opacity(0.10),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
    }
}

private struct WorkoutButtonCradle: ViewModifier {
    let accent: Color

    func body(content: Content) -> some View {
        content
            .padding(4)
            .background(
                Circle()
                    .fill(NanoTheme.background.opacity(0.92))
            )
            .overlay {
                Circle()
                    .stroke(accent.opacity(0.20), lineWidth: 1)
            }
    }
}

private struct WorkoutGlassPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.90 : 1)
            .animation(
                reduceMotion
                    ? nil
                    : .easeOut(
                        duration: configuration.isPressed ? 0.12 : 0.10
                    ),
                value: configuration.isPressed
            )
    }
}
