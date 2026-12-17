import SwiftUI

private struct LabPreviewKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var labPreview: Bool {
        get { self[LabPreviewKey.self] }
        set { self[LabPreviewKey.self] = newValue }
    }
}

enum LabPalette {
    static let blue = Color(red: 0.45, green: 0.68, blue: 1)
    static let button = Color(red: 0.12, green: 0.35, blue: 0.85)
    static let ink = Color(red: 0.035, green: 0.068, blue: 0.15)
    static let panel = Color(red: 0.064, green: 0.118, blue: 0.235)
    static func type(_ size: CGFloat) -> Font { .custom("Jersey20-Regular", size: size, relativeTo: .body) }
}

#if DEBUG
import SDWebImage

/// A stable sequence keeps progress from moving backwards when a second goal
/// enables the focus question. Single-goal setups pass that marker automatically.
enum LabMilestone: Int, CaseIterable {
    case demo, welcome, goal, focus, blocker, activity, specimen, evolution, research, name
    case preparing, target, comparison, commitment, checkout, egg

    init(_ draft: OnboardingDraft) {
        switch draft.phase.current {
        case .demo: self = .demo
        case .chat:
            switch draft.chatStep.current {
            case .welcome: self = .welcome
            case .goal: self = .goal
            case .focus: self = .focus
            case .blocker: self = .blocker
            case .activity, .steps: self = .activity
            case .specimen: self = .specimen
            case .evolution: self = .evolution
            case .research: self = .research
            case .name: self = .name
            case .plan: self = .preparing
            case .health, .location, .reminders: self = .commitment
            }
        case .preparing: self = .preparing
        case .profile, .projection, .building, .plan: self = draft.planPage == .comparison ? .comparison : .target
        case .connections, .commitment: self = .commitment
        }
    }
}

struct LabProgress: View {
    let milestone: LabMilestone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store

    var body: some View {
        let count = LabMilestone.allCases.count
        let filled = milestone.rawValue + 1
        let percentage = (Double(filled) / Double(count)).formatted(.percent.precision(.fractionLength(0)))
        HStack(spacing: 8) {
            Text("PREVIEW").font(HomeV3Font.tiny(15)).fixedSize()
            HStack(spacing: 2) {
                ForEach(0..<count, id: \.self) { i in
                    Rectangle().fill(i < filled ? LabPalette.blue : LabPalette.blue.opacity(0.24))
                }
            }
            .frame(height: 9)
            .animation(reduceMotion || store.reduceMotion ? nil : .easeOut(duration: 0.18), value: filled)
            Text(percentage).font(HomeV3Font.jersey(19)).fixedSize()
        }
        .foregroundStyle(LabPalette.blue)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Onboarding progress")
        .accessibilityValue(percentage)
    }
}

/// The same setup flow as a fresh install, hosted by an isolated replay store.
struct RetroLabPreview: View {
    static let capturePage = Notification.Name("RetroLabPreview.capturePage")
    private enum Screen { case setup, checkout, egg, home }
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var live
    @State private var replay = AppStore.makeOnboardingReplay()
    @State private var screen = Screen.setup
    @State private var tab = AppTab.lab
    @State private var health = false
    @State private var tour = false

    var body: some View {
        Group {
            switch screen {
            case .setup:
                OnboardingFlowView(previewDraft: OnboardingDraft()) { profile in
                    replay.saveOnboardingProfile(playerName: profile.playerName,
                        selectedGoals: profile.selectedGoals, primaryGoal: profile.primaryGoal,
                        selectedBlockers: profile.selectedBlockers, dailyGoal: profile.dailyGoal,
                        wantsHealth: profile.wantsHealth, wantsReminders: profile.wantsReminders)
                    screen = .checkout
                }
            case .checkout:
                RevenueCatPaywallScreen(playerName: replay.playerName, selectedGoals: replay.onboardingGoals,
                    primaryGoal: replay.onboardingPrimaryGoal, selectedBlockers: replay.onboardingBlockers,
                    isPreview: true, onPreviewPurchase: { assignEgg(true) }, onPreviewClose: { assignEgg(false) })
            case .egg:
                EvolutionLifecycleExperience(catalog: replay.catalog,
                    event: CreatureDiscoveryEvent(stage: replay.currentStage, kind: .eggAcquired),
                    nextEggs: [], allowsDismissal: false, onChooseEgg: nil, dismissesOnCompletion: false,
                    onCompleted: enterHome)
            case .home:
                MainTabView(selectedTab: $tab, openWorkouts: {}, defersHomeCelebrations: true,
                    onHomePresentationChanged: { _ in }, onExitReplay: { dismiss() },
                    showsTour: tour, onTourFinished: { dismiss() })
                    .allowsHitTesting(tour)
            }
        }
        .environment(replay)
        .defaultAppStorage(replay.replayPreferences)
        .environment(\.labPreview, true)
        .preferredColorScheme(.dark)
        .foregroundStyle(.white)
        .tint(LabPalette.blue)
        .background(LabPalette.ink.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            if screen != .home && screen != .setup {
                HStack {
                    LabProgress(milestone: screen == .checkout ? .checkout : .egg)
                        .padding(.trailing, 12)
                    Button("Exit") { dismiss() }.font(LabPalette.type(20)).frame(minWidth: 44, minHeight: 44)
                }.padding(.horizontal, 18).foregroundStyle(LabPalette.blue).background(LabPalette.ink)
            }
        }
        .onAppear {
            replay.reduceMotion = live.reduceMotion
        }
        .sheet(isPresented: $health, onDismiss: { tour = true }) {
            HealthAccessView(onPreviewCompletion: {
                Task {
                    await replay.requestHealthAccess()
                    health = false
                }
            }).environment(replay).environment(\.labPreview, true)
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.capturePage)) { note in
            guard PerfProbe.mode == "labpreview", let id = note.object as? Int else { return }
            if id == 17, screen == .checkout { assignEgg(false) }
            if id == 18, screen == .egg { enterHome() }
            if id == 19 { health = false }
        }
    }

    private func assignEgg(_ purchased: Bool) {
        replay.completeOnboarding()
        replay.updateOnboardingReplay(steps: 0, revealed: false, purchased: purchased)
        screen = .egg
    }

    private func enterHome() {
        screen = .home
        if replay.onboardingWantsHealth { health = true } else { tour = true }
    }
}

struct LabButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(LabPalette.type(22)).multilineTextAlignment(.center)
            .foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background {
                PixelRect(cornerRadius: 10).fill(LabPalette.button)
                    .overlay(PixelRect(cornerRadius: 10).strokeBorder(LabPalette.blue, lineWidth: 1.5))
            }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.45)
    }
}

struct PreviewChatHeader: View {
    let title: String
    let back: () -> Void
    var detail: String = ""
    var body: some View {
        HStack(spacing: 10) {
            Button(action: back) {
                Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44)
                    .background(LabPalette.panel, in: PixelRect(cornerRadius: 10))
            }.accessibilityLabel("Back")
            Text(title).font(LabPalette.type(21))
            Spacer(minLength: 0)
            Text(detail).font(LabPalette.type(19)).foregroundStyle(LabPalette.blue)
        }.padding(.horizontal, 16).padding(.bottom, 6)
    }
}

struct LabChat<Choices: View>: View {
    let step: ChatStep
    let title: String
    let detail: String
    let counter: String
    let canContinue: Bool
    let back: () -> Void
    let next: () -> Void
    @ViewBuilder var choices: Choices
    @Environment(\.accessibilityReduceMotion) private var systemStill
    @Environment(\.scenePhase) private var phase
    @Environment(AppStore.self) private var store
    @State private var reveal: LabReveal?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var completed = false
    @State private var beamWidth: CGFloat = 0
    @State private var beamHeight: CGFloat = 0
    private var instant: Bool { still || voiceOver || completed }
    private var poweringOn: Bool { step == .welcome && !instant }
    private var still: Bool { systemStill || store.reduceMotion }
    private var story: Bool { step.isStory && step != .research }
    private var label: LocalizedStringKey {
        switch step {
        case .welcome: "Let’s find your start"
        case .name, .plan: "Build my walking plan"
        default: step.isStory ? "Continue" : "Next"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PreviewChatHeader(title: step.title, back: back, detail: step == .welcome || step == .name ? "" : counter)
            GeometryReader { g in
                ScrollView {
                    VStack(spacing: 0) {
                        if step == .research {
                            Text("Here’s how it works").font(LabPalette.type(30)).padding(.vertical, 10)
                            OnboardingDailyLoopPreview()
                                .frame(width: min(g.size.width - 32, max(240, g.size.height - 70) * OnboardingDemoMedia.walkthroughAspectRatio))
                                .clipShape(PixelRect(cornerRadius: 16))
                                .overlay(PixelRect(cornerRadius: 16).strokeBorder(LabPalette.blue))
                                .frame(maxWidth: .infinity)
                        } else {
                            if story || step == .name {
                                LabStage(page: step == .welcome ? 0 : step == .specimen ? 2 : step == .evolution ? 3 : 4,
                                         still: still || phase != .active, reveal: reveal, finish: { _ in reveal = nil })
                                    .frame(height: min(g.size.width * 1.28, max(200, g.size.height * (step == .welcome ? 0.59 : story ? 0.64 : 0.51))))
                                    .mask {
                                        Rectangle().scaleEffect(x: poweringOn ? beamWidth : 1,
                                                                y: poweringOn ? beamHeight : 1)
                                    }
                                    .overlay {
                                        if poweringOn && beamHeight < 1 {
                                            Rectangle().fill(.white).frame(height: 2)
                                                .shadow(color: LabPalette.blue, radius: 6)
                                                .scaleEffect(x: beamWidth, y: 1)
                                        }
                                    }
                                    .background(.black)
                                    .contentShape(Rectangle())
                                    .onTapGesture { completed = true }
                                    .accessibilityHidden(true)
                            }
                            LabDialogue(title: title, detail: detail, story: story, instant: instant,
                                        ready: phase == .active && (!poweringOn || beamHeight == 1))
                                .contentShape(Rectangle())
                                .onTapGesture { completed = true }
                                .padding(.horizontal, 16).padding(.top, story || step == .name ? -10 : 8)
                            choices.padding(.horizontal, 16).padding(.top, 12)
                        }
                    }.padding(.bottom, 10)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            if step.current != .health {
                Button(action: { if reveal != nil { reveal = nil } else { next() } }) {
                    Text(reveal == nil ? label : "Skip animation")
                }.buttonStyle(LabButton()).disabled(!canContinue)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .task(id: poweringOn && phase == .active) {
            guard poweringOn, phase == .active, beamHeight < 1 else { return }
            withAnimation(.easeOut(duration: 0.18)) { beamWidth = 1 }
            try? await Task.sleep(for: .milliseconds(230))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.26)) { beamHeight = 1 }
        }
        .onAppear {
            guard !still else { return }
            if step == .specimen { reveal = .hatch }
            if step == .evolution { reveal = .evolution }
        }
        .onChange(of: still) { if still { reveal = nil } }
    }
}

// Keep the full line breaks while revealing whole graphemes. Only this card
// updates on each tick, leaving the animated lab and choices undisturbed.
private struct LabDialogue: View {
    let title: String
    let detail: String
    let story: Bool
    let instant: Bool
    let ready: Bool
    @State private var count = 0

    private func line(_ value: String, offset: Int) -> Text {
        var text = AttributedString(value)
        if !instant {
            let visible = min(value.count, max(0, count - offset))
            let end = text.characters.index(text.startIndex, offsetBy: visible)
            text[end...].foregroundColor = .clear
        }
        return Text(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            line(title, offset: 0)
                .font(LabPalette.type(story ? 25 : 26))
                .foregroundStyle(LabPalette.blue)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding-question")
            if !detail.isEmpty {
                line(detail, offset: title.count)
                    .font(LabPalette.type(21))
                    .foregroundStyle(.white.opacity(0.94)).lineSpacing(3)
                    .accessibilityLabel(detail)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading).padding(17)
        .background(LabPalette.panel, in: PixelRect(cornerRadius: 14))
        .overlay(PixelRect(cornerRadius: 14).strokeBorder(LabPalette.blue.opacity(0.76), lineWidth: 1.5))
        .task(id: ready && !instant) {
            guard ready, !instant else { return }
            let length = title.count + detail.count
            do {
                while count < length {
                    try Task.checkCancellation()
                    count += 1
                    try await Task.sleep(for: .milliseconds(count == title.count ? 120 : 21))
                }
            } catch { return }
        }
    }
}

struct LabCalculation: View {
    let name: String
    let goal: String?
    let elapsed: TimeInterval
    let still: Bool
    private static let frames: [UIImage] = {
        guard let image = UpdateArt.image("nano-typing.png")?.cgImage else { return [] }
        let side = image.width / 2
        return (0..<4).compactMap { i in
            let rect = CGRect(x: i % 2 * side + 4, y: i / 2 * side + 4, width: side - 8, height: side - 8)
            return image.cropping(to: rect).map { UIImage(cgImage: $0) }
        }
    }()

    var body: some View {
        let plan = WalkingPlanPreparation(elapsed: elapsed)
        let sequence = [0, 1, 2, 1, 0, 2, 1, 2, 0, 1, 2, 3, 1, 0, 2, 1, 1, 0, 2, 1, 2, 0]
        let frame = still || plan.stage == 3 ? 1 : sequence[Int(elapsed * 11) % sequence.count]
        let first = name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        VStack(spacing: 14) {
            if Self.frames.count == 4 {
                Image(uiImage: Self.frames[frame]).resizable().interpolation(.none).scaledToFit()
                    .frame(maxWidth: 374).clipShape(PixelRect(cornerRadius: 16))
                    .accessibilityLabel("Professor Nano types your walking plan.")
            }
            Text(first.isEmpty || first == "Researcher" ? "Putting your plan together" : "Putting your plan together, \(first)")
                .font(LabPalette.type(28))
            if let goal { Text("Built around your goal: \(goal.lowercased()).").font(LabPalette.type(20)) }
            HStack(spacing: 4) {
                ForEach(0..<20) { n in
                    Rectangle().fill(Double(n) < plan.progress * 20 ? LabPalette.blue : LabPalette.panel)
                        .frame(height: 13)
                }
                Text("\(Int(plan.progress * 100))%").font(HomeV3Font.jersey(21)).frame(width: 48)
            }
            Text(plan.stage == 0 ? "Starting with your walking routine"
                 : plan.stage == 1 ? "Setting a challenge that moves you forward"
                 : plan.stage == 2 ? "Connecting your steps to creature growth" : "Your walking plan is ready")
                .font(LabPalette.type(20)).foregroundStyle(LabPalette.blue)
        }.multilineTextAlignment(.center).padding(.horizontal, 16)
    }
}

private enum LabReveal: Int {
    case hatch = 1, evolution
    var reel: String { self == .hatch ? "glitchlet-hatch" : "glitchlet-devicore-evo" }
}

private struct LabStage: View {
    let page: Int
    let still: Bool
    let reveal: LabReveal?
    let finish: (LabReveal) -> Void
    @State private var start = Date.now

    private var specimen: String? {
        switch page {
        case 1: "glitchlet-egg"
        case 2: "glitchlet"
        case 3: "devicore"
        default: nil
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let x = w * (specimen == nil ? 0.5 : 0.32)
            let feet = h * 0.91
            ZStack(alignment: .topLeading) {
                UpdateArt.view("nano-laboratory").resizable().interpolation(.none)
                    .scaledToFill().frame(width: w, height: h, alignment: .top).clipped()
                TimelineView(.animation(minimumInterval: 1/12, paused: still)) { clock in
                    let tick = still ? 0 : max(0, Int(clock.date.timeIntervalSince(start) * 12))
                    ZStack(alignment: .topLeading) {
                        LabInstruments(tick: tick).frame(width: w, height: w * 1.5)
                        if reveal == nil {
                            Ellipse().fill(.black.opacity(0.48)).frame(width: h * 0.32, height: h * 0.046)
                                .position(x: x, y: feet - 6)
                            NanoCels(welcome: page == 0 || page == 5, tick: tick)
                                .frame(width: h * 0.72 * 504 / 928, height: h * 0.72)
                                .position(x: x, y: feet - h * 0.36)
                        }
                    }.frame(width: w, height: h, alignment: .topLeading)
                }
                if let reveal {
                    LabSpotlight(clip: reveal, paused: still, finish: finish)
                        .frame(width: w, height: h)
                        .transition(.opacity)
                } else if let specimen {
                    let size = w * (page == 3 ? 0.47 : 0.36)
                    Ellipse().fill(.black.opacity(0.4))
                        .frame(width: size * 0.52, height: h * 0.034)
                        .position(x: w * 0.71, y: feet - 4)
                    Group {
                        if still {
                            UpdateArt.view("pixel-" + specimen).resizable().interpolation(.none).scaledToFit()
                                .padding(size * 0.1)
                        } else {
                            LabReel(name: specimen + "-idle", paused: false)
                        }
                    }
                    .frame(width: size, height: size)
                    .position(x: w * 0.71, y: feet - size * (page == 1 ? 0.36 : 0.45))
                    .id(specimen)
                }
            }
            .clipped()
            .animation(still ? nil : .easeInOut(duration: 0.32), value: reveal)
            .animation(still ? nil : .easeInOut(duration: 0.28), value: page)
            .onChange(of: page) { start = .now }
        }
    }
}

private struct LabSpotlight: View {
    let clip: LabReveal
    let paused: Bool
    let finish: (LabReveal) -> Void
    @State private var progress = 0.0

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let peak = clip == .hatch ? 0.58 : 0.32
            let light = max(0, 1 - abs(progress - peak) / 0.25)
            let tint = clip == .hatch ? Color.blue : Color.purple
            ZStack {
                Color(red: 0.01, green: 0.025, blue: 0.10).opacity(0.77)
                RadialGradient(colors: [tint.opacity(0.52 + light * 0.4), .clear],
                               center: .center, startRadius: 0, endRadius: side * 0.58)
                Ellipse().fill(tint.opacity(0.3)).blur(radius: 10)
                    .frame(width: side * 0.62, height: 20).offset(y: side * 0.34)
                LabReel(name: clip.reel, paused: paused, progress: { progress = $0 },
                        completion: { finish(clip) })
                    .frame(width: side, height: side)
                    .scaleEffect(0.84 + min(progress * 0.45, 0.16))
            }
        }
    }
}

/// Advance only when SDWebImage displays the final frame. No timer races decoding.
private struct LabReel: UIViewRepresentable {
    let name: String
    let paused: Bool
    var progress: ((Double) -> Void)?
    var completion: (() -> Void)?

    final class Coordinator {
        var player: SDAnimatedImagePlayer?
        var finished = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.layer.magnificationFilter = .nearest
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        let owner = context.coordinator
        guard let data = UpdateArt.data(name + ".webp"),
              let image = SDAnimatedImage(data: data),
              let player = SDAnimatedImagePlayer(provider: image) else {
            view.image = UpdateArt.image("pixel-" + name.replacingOccurrences(of: "-idle", with: ""))
            DispatchQueue.main.async { completion?() }
            return view
        }
        owner.player = player
        let frames = player.totalFrameCount
        player.maxBufferSize = 12 * 1024 * 1024
        player.totalLoopCount = completion == nil ? 0 : 1
        player.animationFrameHandler = { [weak view] index, frame in
            view?.image = frame
            progress?(Double(index) / Double(max(1, frames - 1)))
        }
        if let completion {
            player.animationLoopHandler = { [weak owner] _ in
                owner?.finished = true
                completion()
            }
        }
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        guard let player = context.coordinator.player, !context.coordinator.finished else { return }
        if paused { player.pausePlaying() }
        else if !player.isPlaying { player.startPlaying() }
    }

    static func dismantleUIView(_ view: UIImageView, coordinator: Coordinator) {
        coordinator.player?.animationLoopHandler = nil
        coordinator.player?.animationFrameHandler = nil
        coordinator.player?.stopPlaying()
    }
}

private struct LabInstruments: View {
    let tick: Int
    var body: some View {
        Canvas { c, size in
            c.scaleBy(x: size.width / 1024, y: size.height / 1536)
            func block(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: Color) {
                c.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(color))
            }
            // The CRT sweep and its returning echo are confined to the glass.
            let sweep = tick % 24
            for i in 0..<16 {
                let a = Double(sweep) * .pi / 23
                block(119 - Int(cos(a) * Double(i * 2)), 677 - Int(sin(a) * Double(i * 2)),
                      4, 4, .mint.opacity(0.85))
            }
            if (6...11).contains(sweep) { block(103, 661, 6, 6, .white) }
            // Incubator bubbles, scanning band, and alternating relay LEDs.
            for i in 0..<5 {
                let lift = (tick * 2 + i * 29) % 132
                let x = [890, 903, 972, 985, 910][i] + [0, 3, 3, 0, -3, -3][lift / 6 % 6]
                block(x, 680 - lift, 4, 6, .white.opacity(0.68))
            }
            block(881, 546 + tick % 34 * 4, 120, 3, .white.opacity(0.32))
            block(728, 680, 16, 5, tick % 12 < 8 ? .blue : .white)
            block(749, 701, 11, 5, tick % 16 < 4 ? .orange : .indigo)
        }
    }
}

/// Cel coordinates follow the two 504 × 928 source poses. Draw moving details on
/// a six-pixel grid so the eyes, fingers and pencil stay crisp at phone scale.
private struct NanoCels: View {
    let welcome: Bool
    let tick: Int

    var body: some View {
        Canvas { c, size in
            c.scaleBy(x: size.width / 504, y: size.height / 928)
            let sprite = UpdateArt.view(welcome ? "nano-greeting" : "nano-research")
            let wave = [0, 1, 2, 3, 2, 1, 0, -1, -2, -3, -2, -1, 0, 1, 2, 1, 0]
            let pen = [0, 1, 2, 1, 3, 4, 3, 5, 6, 6, 4, 2, 0]
            let f = tick % 48
            let writing = tick % 26
            let pose = welcome ? wave[min(f, wave.count - 1)] : pen[min(writing, pen.count - 1)]
            var base = c
            if welcome && pose != 0 {
                base.clip(to: Path(CGRect(x: 8, y: 186, width: 159, height: 146)), options: .inverse)
            } else if !welcome {
                var pencil = Path()
                pencil.move(to: CGPoint(x: 100, y: 240))
                pencil.addLines([CGPoint(x: 145, y: 240), CGPoint(x: 174, y: 320),
                                 CGPoint(x: 155, y: 339), CGPoint(x: 127, y: 309)])
                pencil.closeSubpath()
                base.clip(to: pencil, options: .inverse)
            }
            base.draw(sprite, in: CGRect(x: 0, y: 0, width: 504, height: 928))
            let outline = Color(uiColor: UIColor(hex: 0x150B18))
            let shadow = Color(uiColor: UIColor(hex: 0xAA5538))
            let skin = Color(uiColor: UIColor(hex: 0xE89362))
            let glint = Color(uiColor: UIColor(hex: 0xFFC08D))
            func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: Color) {
                c.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(color))
            }
            if welcome {
                if pose != 0 {
                    // A six-pixel cell is one sprite pixel. Anchor the wrist at the cuff.
                    let rows = [
                        ".........###.........",
                        ".....###.#gh#..##....",
                        "....#ghs##gh#.#gh#...",
                        "....#ghs##hs#.#hs#...",
                        ".##.#hhs##hs#.#hs#...",
                        "#gh#.#hs##hs##hs#....",
                        "#ghs##hs##hs##hs#....",
                        ".#hs##hs#shs#shs#....",
                        ".#hhs#hhsghshhhs#.##.",
                        "..#hshhhhhhhhhhs##gh#",
                        "..#hhhhhggghhhhs#ghs#",
                        "...#hhhhhhhhhhhhhhs#.",
                        "...#hhhhsshsshhhhs#..",
                        "...#shhhhhhhhhhs##...",
                        "....#hhhhhhhshhs#....",
                        "....#shhhhhhsss#.....",
                        ".....#shhhsss##......",
                        ".....#ssssss#........",
                        "......#sssss#........",
                    ]
                    let palette: [Character: Color] = ["#": outline, "g": glint, "h": skin, "s": shadow]
                    for (i, row) in rows.enumerated() {
                        let lean = Int((Double(pose * (18 - i)) / 17).rounded())
                        for (j, code) in row.enumerated() {
                            guard let color = palette[code] else { continue }
                            box(32 + (j + lean) * 7, 200 + i * 7, 8, 8, color)
                        }
                    }
                }
            } else {
                // The pencil pivots around the grip and lays down short strokes.
                let lift = (9...11).contains(writing) ? 9 : 0
                for row in 0...13 {
                    let x = 111 + row * 3 + pose * (row - 10) / 3
                    let y = 250 + row * 6 - lift
                    box(x, y, 27, 10, outline)
                    if row > 0 {
                        box(x + 6, y, 15, 7, row < 3 ? .pink : row < 5 ? .gray : .orange)
                        box(x + 6, y, 6, 7, row < 5 ? .white : .yellow)
                    }
                }
                box(146, 330 - lift, 14, 12, .orange)
                box(158 + pose * 2, 353 - lift, 6, 8, outline)
                box(159, 366, 6 + pose * 3, 4, Color(uiColor: UIColor(hex: 0x235A9C)))
                box(116 + pose, 322, 18, 6, glint)
            }
            let blink = tick % 53
            if (18...20).contains(blink) || blink == 43 {
                let shut = blink == 19 || blink == 43
                let eyes = welcome ? [(184, 160, 43), (263, 151, 53)] : [(171, 191, 33), (238, 180, 54)]
                for (x, y, width) in eyes {
                    let depth = shut ? 42 : 20
                    box(x, y, width, depth, skin)
                    let lash = y + (shut ? 24 : 17)
                    box(x, lash, width, 7, outline)
                    box(x + 6, lash + 6, width - 12, 5, outline)
                }
            }
        }
    }
}
#endif
