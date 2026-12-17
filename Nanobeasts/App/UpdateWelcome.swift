import SwiftUI

struct UpdateWelcome<Content: View>: View {
    @Environment(AppStore.self) private var store
    @AppStorage("nanobeasts.intro.1.1") private var seen = false
    @State private var artReady = UpdateArt.ready("Retro")
    @State private var waiting = true
    @State private var returning: Bool?
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            if returning == true && !seen {
                UpdateMovie { seen = true }
            } else if returning == nil || (waiting && !artReady) {
                ZStack {
                    Color.black.ignoresSafeArea()
                    ProgressView("Nanobeasts").tint(.white).foregroundStyle(.white)
                }
            } else {
                content()
            }
        }
        .onAppear {
            guard returning == nil else { return }
            returning = store.onboardingCompleted
            if !store.onboardingCompleted { seen = true }
            if artReady { UpdateArt.fonts() }
        }
        .task {
            if !artReady {
                artReady = await UpdateArt.load("Retro")
                if artReady { UpdateArt.fonts() }
            }
            waiting = false
        }
        .task {
            try? await Task.sleep(for: .seconds(5))
            waiting = false
        }
        .task { _ = await UpdateArt.load("LaunchGlitchletStride") }
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.environment["NB_TUTORIAL"] == nil {
                _ = await UpdateArt.load("LabReels")
            }
        }
        #endif
    }
}

private struct UpdateMovie: View {
    let finish: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var status = DemoVideoState.loading
    @State private var paused = false
    @State private var left: Int?
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RemoteLoopingVideoView(url: UpdateArt.base.appending(path: "whats-new.mp4"),
                isPlaying: !paused && phase == .active, state: $status,
                onSecondsRemaining: { left = $0 })
                .aspectRatio(OnboardingDemoMedia.aspectRatio, contentMode: .fit)
                .accessibilityLabel("What’s new in Nanobeasts 1.1")
            if status == .loading { ProgressView().tint(.white) }
            if status == .failed {
                VStack(spacing: 20) {
                    Text("What’s new").font(.title.bold())
                    Text("Explore animated habitats on Home, try Swarm Mode under Modes, and find your monthly recap in Stats.")
                }.multilineTextAlignment(.center).padding(32)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                if status == .ready {
                    Button { paused.toggle() } label: {
                        Label(paused ? "Play" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                    }
                }
                Spacer()
                Button("Continue", action: finish).buttonStyle(.borderedProminent)
            }.padding(.horizontal, 22).frame(height: 54).background(.black)
        }
        .foregroundStyle(.white).background(.black)
        .onChange(of: left) { old, new in
            if new == 0 || ((old ?? 100) <= 2 && (new ?? 0) > 10) { finish() }
        }
    }
}

#if DEBUG
/// Capture only the app's own replay, with no access to live progress.
struct TutorialRecording: View {
    @State private var replay = AppStore.makeOnboardingReplay()
    @State private var tab = AppTab.lab
    @State private var started = false
    @State private var loaded = false
    var body: some View {
        if !loaded {
            ProgressView().task {
                _ = await UpdateArt.load("Retro")
                UpdateArt.fonts()
                loaded = true
            }
        } else {
            MainTabView(selectedTab: $tab, openWorkouts: {}, defersHomeCelebrations: true,
                        onHomePresentationChanged: { _ in }, showsTour: started)
                .environment(replay).defaultAppStorage(replay.replayPreferences)
                .preferredColorScheme(.dark)
                .task {
                    replay.completeOnboarding()
                    replay.updateOnboardingReplay(steps: 0, revealed: false, purchased: false)
                    NanoHabitatPreference.sync(for: replay.currentStage, home: HomeV3.paletteSource(for: replay.currentStage))
                    try? await Task.sleep(for: .seconds(3))
                    started = true
                }
        }
    }
}
#endif
