import AVFoundation
import SpriteKit
import SwiftUI

// MARK: - Mode chooser

/// Choosing a mode doesn't start GPS or a game session.
struct PlayHardModeChooser: View {
    let onWalk: () -> Void
    let onPlay: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(AppStore.self) private var store

    private var still: Bool { reduceMotion || store.reduceMotion || phase != .active }

    var body: some View {
        GeometryReader { proxy in
            let height = min(275, max(148, (proxy.size.height - 290) / 2))
            VStack(spacing: 14) {
                HStack {
                    Text("CHOOSE YOUR MODE")
                        .font(HomeV3Font.jersey(32)).tracking(1.5).foregroundStyle(NanoTheme.text)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .bold))
                            .foregroundStyle(NanoTheme.text).frame(width: 44, height: 44)
                            .background(NanoTheme.panel, in: PixelRect(cornerRadius: 12))
                    }
                    .accessibilityLabel("Close")
                }
                .padding(.horizontal, 18)
                ScrollView {
                    VStack(spacing: 18) {
                        modeCard(title: "Walk More", detail: "Walk or run outside to capture zones on your map.",
                                 tint: NanoTheme.teal, height: height, action: onWalk) {
                            footage("walk-hard")
                        }
                        modeCard(title: "Swarm Mode", detail: "Fight with a Nanobeast you hatched. Dodge, evolve and beat the bosses.",
                                 tint: NanoTheme.orange, height: height, action: onPlay) {
                            footage("play-hard")
                        }
                    }
                    .padding(.horizontal, 18).padding(.bottom, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.top, 8)
            .frame(maxWidth: 580, maxHeight: .infinity, alignment: .top)
            .frame(maxWidth: .infinity)
        }
        .background(NanoTheme.background.ignoresSafeArea())
    }

    /// Use the R2 poster alone with Reduce Motion.
    private func footage(_ name: String) -> some View {
        Color.black.overlay {
            AsyncImage(url: UpdateArt.base.appending(path: name + "-poster.jpg")) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                if let poster = UpdateArt.image(name + "-poster.jpg") {
                    Image(uiImage: poster).resizable().scaledToFill()
                }
            }
        }
        .overlay {
            if !still { ModeFootage(name: name) }
        }
    }

    private func modeCard<Preview: View>(title: String, detail: String, tint: Color, height: CGFloat,
                                         action: @escaping () -> Void, @ViewBuilder preview: () -> Preview) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                preview().frame(maxWidth: .infinity).frame(height: height).clipped()
                    .allowsHitTesting(false)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(title.uppercased()).font(HomeV3Font.jersey(30)).tracking(1.5).foregroundStyle(tint)
                        Text(detail).font(HomeV3Font.jersey(20))
                            .foregroundStyle(NanoTheme.text).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 18, weight: .heavy)).foregroundStyle(NanoTheme.onAccent)
                        .frame(width: 40, height: 40).background(tint, in: PixelRect(cornerRadius: 9))
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
            }
            .background(NanoTheme.panel)
            .clipShape(PixelRect(cornerRadius: 16))
            .overlay(PixelRect(cornerRadius: 16).strokeBorder(tint.opacity(0.6), lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title)).accessibilityHint(Text(detail))
    }
}

/// Bundled recordings, available offline: the iPhone SpriteKit run
/// (play-hard) and the workout map filling in zones, zooming and tilting
/// (walk-hard, captured with NANOBEASTS_PERF=walkclip).
private struct ModeFootage: UIViewRepresentable {
    let name: String

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        let layer = view.layer as! AVPlayerLayer
        layer.videoGravity = .resizeAspectFill
        layer.player = view.player
        view.player.isMuted = true
        view.player.preventsDisplaySleepDuringVideoPlayback = false
        let url = UpdateArt.base.appending(path: name + "-preview.mp4")
        view.looper = AVPlayerLooper(player: view.player, templateItem: AVPlayerItem(url: url))
#if DEBUG
        if PerfProbe.mode == "modes" {
            for delay in [0.6, 1.6] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak view] in
                    guard let view, let layer = view.layer as? AVPlayerLayer else { return }
                    PerfProbe.mark("preview.\(name).ready.\(layer.isReadyForDisplay).seconds.\(view.player.currentTime().seconds).size.\(view.bounds.size)")
                }
            }
        }
#endif
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.player.rate == 0 { view.player.play() }
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        view.player.pause()
        view.looper?.disableLooping()
        view.player.removeAllItems()
    }
}

// MARK: - Root

/// Swarm Mode, full screen: pick a creature, run, see the results.
struct PlayHardRootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var records = PlayHardRecords.load()
    @State private var run: PlayHardRun?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            PlayHardSelectView(records: records, onClose: { dismiss() }, onPlay: start)
                .opacity(run == nil ? 1 : 0)
                .allowsHitTesting(run == nil)
                .accessibilityHidden(run != nil)
            if let run {
                PlayHardGameView(run: run, onFinish: { result in
#if DEBUG
                    if PerfProbe.mode == "playhard" || PerfProbe.updateReel { return }
#endif
                    records.record(result)
                    records.save()
                }, onChooseFighter: { self.run = nil }, onExit: { dismiss() }, onReplay: start)
                .transition(.opacity)
                .id(run.id)
            }
        }
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion || store.reduceMotion ? nil : .easeInOut(duration: 0.2), value: run != nil)
#if DEBUG
        .onAppear {
            // Performance/screenshot runs start straight into a run with the
            // creature that has the most forms reached.
            let reelName = PerfProbe.reelFighter ?? "Glitchlet"
            if PerfProbe.updateReel, PerfProbe.reelForm != nil, run == nil,
               let family = store.catalog.families.first(where: { $0.stages.contains { $0.name.caseInsensitiveCompare(reelName) == .orderedSame } }) {
                let forms = family.stages.filter { !$0.isEgg }.sorted { $0.stage < $1.stage }
                run = PlayHardRun(fighter: PlayHardFighter(family: family, forms: forms,
                                                         unlockedCount: forms.count, stepsToUnlock: [:]))
                return
            }
            guard PerfProbe.mode == "playhard", run == nil else { return }
            let playable = PlayHardRoster.fighters(store: store).playable
            // NANOBEASTS_PH_FIGHTER=slimerick picks a family by its first form's name.
            let wanted = ProcessInfo.processInfo.environment["NANOBEASTS_PH_FIGHTER"]?.lowercased()
            if let wanted, let fighter = playable.first(where: { $0.forms[0].name.lowercased() == wanted }) {
                run = PlayHardRun(fighter: fighter)
            } else if let fighter = playable.max(by: { $0.unlockedCount < $1.unlockedCount }) {
                run = PlayHardRun(fighter: fighter)
            }
        }
#endif
        .onAppear { PlayHardSounds.shared.prepare() }
        .onDisappear { PlayHardSounds.shared.stop() }
        .statusBarHidden(run != nil)
        .persistentSystemOverlays(run != nil ? .hidden : .automatic)
    }

    private func start(_ fighter: PlayHardFighter) {
        records.lastFamilyID = fighter.id
        records.save()
        run = PlayHardRun(fighter: fighter, previousBest: records.best[fighter.id])
    }
}

/// One run's scene and the HUD state it writes.
final class PlayHardRun: Identifiable {
    let id = UUID()
    let session: PlayHardSession
    let scene: PlayHardScene

    // Kept on the run so recording the result cannot erase a personal best comparison.
    let previousBest: PlayHardRecords.Best?

    init(fighter: PlayHardFighter, previousBest: PlayHardRecords.Best? = nil) {
        self.previousBest = previousBest
        session = PlayHardSession(fighter: fighter)
        scene = PlayHardScene(fighter: fighter, session: session, size: UIScreen.main.bounds.size)
    }
}

// MARK: - Fighter presentation

private extension PlayHardFighter.Style {
    /// The same word and glyph appear on the roster, in the draft and under the player's thumb.
    var special: String {
        switch self {
        case .rush: "Burst"
        case .guardBreak: "Smash"
        case .frost: "Freeze"
        case .storm: "Chain"
        case .bloom: "Drain"
        case .hunt: "Mark"
        }
    }

    var symbol: String {
        switch self {
        case .rush: "burst"
        case .guardBreak: "hammer.fill"
        case .frost: "snowflake"
        case .storm: "chain"
        case .bloom: "drain"
        case .hunt: "scope"
        }
    }

    var tactic: String {
        switch self {
        case .rush: "Dash through foes to refill Burst."
        case .guardBreak: "Smash hits harder up close."
        case .frost: "Freeze the pack to open a route."
        case .storm: "Keep moving for a stronger Chain."
        case .bloom: "Drain a crowd to recover HP."
        case .hunt: "Mark the toughest foe in reach."
        }
    }
}

private enum GameColors {
    // Follow the active Home habitat, including when the player returns with a new creature.
    static var backdrop: Color { NanoTheme.background }
    static var panel: Color { NanoTheme.surface }
    static var panelDeep: Color { NanoTheme.panel }
    static var accent: Color {
        guard let source = NanoHabitatPreference.paletteSource else { return NanoTheme.teal }
        let base = UIColor(hex: source.accentHex)
        // Violet, blue and red habitats need a lighter tint on dark panels.
        return Color(uiColor: base.mixed(with: .white, 0.32))
    }
    static var dim: Color { NanoTheme.secondaryText }
    static let xp = Color(hex: "#62CBFF")
    static let hp = Color(hex: "#77F693")
    static let rare = Color(hex: "#91C8FF")
    static let warning = Color(hex: "#FF958D")
}

private extension Font {
    static func swarm(_ size: CGFloat) -> Font {
        .custom("Jersey20-Regular", size: size, relativeTo: .body)
    }
}

// The habitat is part of the fighter portrait. Crop the panorama independently of the
// foreground sprite, so long translated labels never change the creature's proportions.
private struct BattleLandscape: View {
    let stage: CreatureStage
    var body: some View {
        GeometryReader { proxy in
            UpdateArt.view(NanoHabitat.of(stage).imageName)
                .resizable().scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private extension GameColors {
    static let ink = Color(hex: "#090D1D")
    static let night = Color(hex: "#12192B")
    static let shelf = Color(hex: "#242E47")
    static let line = Color(hex: "#455472")
    static let light = Color(hex: "#C6D4ED")
    static let gold = Color(hex: "#FFDA66")
    static let cream = Color(hex: "#FFF6D4")
}

// Raised edges, a small specular line and a physical press shared across the game.
private struct BattlePlate: View {
    var tint = GameColors.line
    var primary = false
    var depth: CGFloat = 3

    var body: some View {
        let shape = PixelRect(cornerRadius: 12)
        ZStack {
            shape.fill(primary ? Color(hex: "#AC5221") : GameColors.ink).offset(y: depth)
            shape.fill(primary
                       ? LinearGradient(colors: [GameColors.cream, GameColors.gold, Color(hex: "#FFAD39")],
                                        startPoint: .top, endPoint: .bottom)
                       : LinearGradient(colors: [GameColors.shelf, GameColors.night], startPoint: .top, endPoint: .bottom))
            if !primary { shape.fill(tint.opacity(0.10)) }
            shape.strokeBorder(primary ? GameColors.cream : tint, lineWidth: 1.5)
            shape.inset(by: 2).strokeBorder(
                LinearGradient(colors: [.white.opacity(primary ? 0.55 : 0.13), .clear, .clear],
                               startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

private struct BattleTitle: View {
    let title: String
    var size: CGFloat = 34
    var color: Color = GameColors.gold

    var body: some View {
        Text(title).font(.swarm(size)).tracking(0.7)
            .foregroundStyle(LinearGradient(colors: [.white, color, color], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.8), radius: 0, y: 2)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct BattleBanner: View {
    let stage: CreatureStage
    let title: String
    let subtitle: String
    var color = GameColors.gold
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 10) {
            if !typeSize.isAccessibilitySize {
                creatureImage(stage, locked: false)
                    .frame(width: 82, height: 82)
                    .shadow(color: .black.opacity(0.6), radius: 3, y: 3)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                BattleTitle(title: title, size: 34, color: color)
                Text(subtitle).font(.swarm(21)).foregroundStyle(.white)
                    .shadow(color: .black, radius: 1, y: 1)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 9)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .background {
            BattleLandscape(stage: stage)
                .overlay(LinearGradient(stops: [
                    .init(color: GameColors.ink.opacity(typeSize.isAccessibilitySize ? 0.84 : 0.05), location: 0),
                    .init(color: GameColors.ink.opacity(0.84), location: 0.38),
                    .init(color: GameColors.ink.opacity(0.91), location: 1)
                ], startPoint: .leading, endPoint: .trailing))
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(LinearGradient(colors: [.clear, color, .clear], startPoint: .leading, endPoint: .trailing))
                .frame(height: 2)
        }
        .padding(.horizontal, -12).padding(.top, -12)
    }
}

private struct PlayHardSelectView: View {
    @AppStorage("playHardMuted") private var muted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cryPulse = 0
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    let records: PlayHardRecords
    let onClose: () -> Void
    let onPlay: (PlayHardFighter) -> Void
    @State private var selectedID: String?
    @AppStorage("nanobeasts.playHard.guideSeen") private var guideSeen = false
    @State private var showGuide = false
    @State private var showAll = false

    var body: some View {
        let roster = PlayHardRoster.fighters(store: store)
        let selected = roster.playable.first { $0.id == (selectedID ?? records.lastFamilyID) }
            ?? roster.playable.first { $0.family.id == store.currentFamily.id }
            ?? roster.playable.first
        VStack(spacing: 0) {
            header(hasFighter: selected != nil)
            if let selected {
                ScrollView {
                    VStack(spacing: 8) {
                        if showGuide { guide(selected.style) }
                        if !showAll { hero(selected) }
                        rosterPicker(roster.playable, lockedCount: roster.lockedCount, selected: selected)
                        if !showAll {
                            detail(selected)
                            evolutionChain(selected)
                            if let best = records.best[selected.id], best.runs > 0 {
                                record(best)
                            }
                            if !guideSeen && !showGuide { guide(selected.style) }
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 16)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(showAll ? "roster" : showGuide ? "guide" : "fighter")
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !showAll { playButton(selected) }
                }
                .onChange(of: records.lastFamilyID) { _, id in selectedID = id }
            } else {
                empty
            }
        }
        .background(GameColors.ink.ignoresSafeArea())
    }

    private func header(hasFighter: Bool) -> some View {
        HStack(spacing: 4) {
            BattleTitle(title: "SWARM MODE", size: 31)
                .lineLimit(1).minimumScaleFactor(0.74)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if hasFighter {
                Button {
                    PlayHardSounds.shared.setMuted(!muted)
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(muted ? GameColors.light : GameColors.gold)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Swarm sound effects")
                .accessibilityValue(muted ? "Off" : "On")
                Button {
                    PlayHardSounds.shared.play(.tap)
                    showAll = false
                    showGuide.toggle()
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(GameColors.light).frame(width: 44, height: 44)
                }
                .accessibilityLabel("How to play")
                .accessibilityValue(showGuide ? "Expanded" : "Collapsed")
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(BattlePlate())
            }
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16).padding(.vertical, 3)
    }

    private func guide(_ style: PlayHardFighter.Style) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HOW TO PLAY").font(.swarm(23)).foregroundStyle(GameColors.accent)
            Text("Drag to move. Attacks fire automatically. Grab gems to level up and choose upgrades.")
            Text("Aim with your drag and tap Dash to dodge. Tap \(style.special) when its ring fills.")
            panelButton("Got it", primary: true) {
                guideSeen = true
                showGuide = false
            }
        }
        .font(.swarm(20)).foregroundStyle(.white).padding(14)
        .background(BattlePlate())
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "egg.fill").font(.system(size: 44)).foregroundStyle(GameColors.accent)
                Text("Hatch your first Nanobeast").font(.swarm(30)).foregroundStyle(.white)
                Text("Walk to hatch your egg. Every Nanobeast you hatch can fight in Swarm Mode.")
                    .font(.swarm(22)).foregroundStyle(GameColors.dim)
            }
            .multilineTextAlignment(.center).padding(30).padding(.top, 60)
        }
    }

    private func rosterPicker(_ playable: [PlayHardFighter], lockedCount: Int, selected: PlayHardFighter) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text("FIGHTERS  \(playable.count)/\(playable.count + lockedCount)")
                    .font(.swarm(21)).foregroundStyle(GameColors.light)
                    .accessibilityLabel("\(playable.count) of \(playable.count + lockedCount) fighters unlocked")
                Spacer(minLength: 4)
                if playable.count > 3 {
                    Button {
                        PlayHardSounds.shared.play(.tap)
                        showAll.toggle()
                        showGuide = false
                    } label: {
                        Label(showAll ? "Back" : "View all", systemImage: showAll ? "chevron.left" : "square.grid.2x2.fill")
                            .font(.swarm(20)).foregroundStyle(GameColors.accent).frame(minHeight: 44)
                    }
                }
            }
            if showAll {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 145 : 94), spacing: 8)], spacing: 8) {
                    ForEach(playable) { fighter in
                        rosterButton(fighter, active: selected.id == fighter.id)
                    }
                }
            } else {
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 8) {
                            ForEach(playable) { fighter in
                                rosterButton(fighter, active: selected.id == fighter.id)
                                    .frame(width: typeSize.isAccessibilitySize ? 158 : 94)
                                    .id(fighter.id)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .padding(.bottom, 3)
                    .scrollClipDisabled()
                    .padding(.horizontal, 16)
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.96), .init(color: .clear, location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                    }
                    .padding(.horizontal, -16)
                    .onChange(of: selected.id, initial: true) { _, id in scroll.scrollTo(id, anchor: .center) }
                }
            }
            if lockedCount > 0 && (showAll || playable.count < 2) {
                Text("Walk to hatch more fighters.").font(.swarm(19)).foregroundStyle(GameColors.dim)
            }
        }
    }

    private func rosterButton(_ fighter: PlayHardFighter, active: Bool) -> some View {
        let first = fighter.forms[0]
        return Button {
            previewCry(first)
            selectedID = fighter.id
            showAll = false
            PlayHardHaptics.tap(.light)
        } label: {
            VStack(spacing: 1) {
                creatureImage(first, locked: false).frame(width: 48, height: 48)
                Text(first.name).font(.swarm(18)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                if showAll {
                    Text(fighter.style.special.uppercased()).font(.swarm(16))
                        .foregroundStyle(active ? GameColors.gold : GameColors.light)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(maxWidth: .infinity).padding(.vertical, 4).padding(.horizontal, 3)
            .background(BattlePlate(tint: active ? GameColors.gold : GameColors.line))
            .overlay(PixelRect(cornerRadius: 12).strokeBorder(active ? GameColors.gold : .clear, lineWidth: 2))
            .overlay(alignment: .topLeading) {
                if !showAll {
                    SwarmGlyph(symbol: fighter.style.symbol, color: GameColors.gold, size: 18).padding(4)
                }
            }
            .overlay(alignment: .topTrailing) {
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .bold)).foregroundStyle(GameColors.ink, GameColors.gold).padding(4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableCard())
        .accessibilityLabel("\(first.name), \(fighter.style.special)")
        .accessibilityHint(fighter.style.tactic)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("swarm.fighter.\(fighter.id)")
    }

    private func previewCry(_ stage: CreatureStage) {
        PlayHardSounds.shared.cry(name: stage.name)
        if !muted && !reduceMotion && !store.reduceMotion { cryPulse += 1 }
    }

    private func hero(_ fighter: PlayHardFighter) -> some View {
        let first = fighter.forms[0]
        let stats = [fighter.types.map(\.rawValue).joined(separator: " / "),
                     "\(Int(fighter.startingHP.rounded())) HP", fighter.style.modifier].compactMap { $0 }
        return VStack(spacing: 2) {
            Button {
                previewCry(first)
                PlayHardHaptics.tap(.light)
            } label: {
                ZStack(alignment: .bottom) {
                    Ellipse().fill(.black.opacity(0.45)).frame(width: 116, height: 15)
                    creatureImage(first, locked: false)
                        .frame(width: 126, height: 126)
                        .shadow(color: .black.opacity(0.66), radius: 4, y: 3)
                        .keyframeAnimator(initialValue: CGFloat.zero, trigger: cryPulse) { content, lift in
                            content.offset(y: -lift)
                        } keyframes: { _ in
                            CubicKeyframe(9, duration: 0.11)
                            CubicKeyframe(0, duration: 0.14)
                            CubicKeyframe(2, duration: 0.06)
                            CubicKeyframe(0, duration: 0.08)
                        }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !muted {
                        Image(systemName: "waveform")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundStyle(GameColors.cream)
                            .frame(width: 36, height: 32).background(BattlePlate())
                            .offset(x: 22, y: -10)
                    }
                }
                .padding(.horizontal, 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableCard())
            .disabled(muted)
            .accessibilityLabel("Play \(first.name)’s cry")
            BattleTitle(title: first.name.uppercased(), size: 32, color: .white)
            Text(stats.joined(separator: "  ·  "))
                .multilineTextAlignment(.center)
                .font(.swarm(19)).foregroundStyle(GameColors.cream)
                .shadow(color: .black, radius: 2, y: 1)
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        .background {
            BattleLandscape(stage: first)
                .overlay(LinearGradient(stops: [
                    .init(color: GameColors.ink.opacity(0.6), location: 0),
                    .init(color: .clear, location: 0.32),
                    .init(color: .clear, location: 0.55),
                    .init(color: GameColors.ink.opacity(0.84), location: 0.77),
                    .init(color: GameColors.ink, location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .padding(.horizontal, -16)
        }
    }

    private func detail(_ fighter: PlayHardFighter) -> some View {
        let style = fighter.style
        return VStack(spacing: 7) {
            ability(symbol: style.symbol, tint: GameColors.gold,
                    title: style.special, role: "Special", detail: style.hint)
            if let move = PlayHardMove.byID[fighter.startingMoveID] {
                ability(symbol: move.symbol, tint: move.type.swiftUIColor,
                        title: move.name, role: "Auto", detail: move.blurb)
            }
            if let move = PlayHardMove.byID[fighter.signature] {
                ability(symbol: move.symbol, tint: move.type.swiftUIColor,
                        title: move.name, role: "Lv \(fighter.signatureLevel)", detail: move.blurb)
                    .accessibilityHint("Signature move available to pick from level \(fighter.signatureLevel)")
            }
        }
    }

    private func ability(symbol: String, tint: Color, title: String, role: String, detail: String) -> some View {
        HStack(spacing: 10) {
            SlotIcon(symbol: symbol, color: tint, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title).font(.swarm(23)).foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Text(role.uppercased()).font(.swarm(17)).foregroundStyle(GameColors.gold)
                }
                Text(detail).font(.swarm(18)).foregroundStyle(GameColors.light)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(BattlePlate(tint: GameColors.line))
        .accessibilityElement(children: .combine)
    }

    private func evolutionChain(_ fighter: PlayHardFighter) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 6))
        return VStack(alignment: .leading, spacing: 6) {
            if fighter.forms.count > 1 {
                Text("EVOLUTIONS").font(.swarm(21)).foregroundStyle(NanoTheme.text)
                layout {
                    ForEach(fighter.forms.indices, id: \.self) { index in
                        let form = fighter.forms[index]
                        let locked = index >= fighter.unlockedCount
                        let gate = index == 0 ? "Start" : "Lv \(fighter.evolutionLevel(forFormIndex: index))"
                        VStack(spacing: 2) {
                            ZStack {
                                creatureImage(form, locked: locked).frame(width: 52, height: 52)
                                if locked { Image(systemName: "lock.fill").font(.headline).foregroundStyle(.white) }
                            }
                            Text(form.name).font(.swarm(18)).foregroundStyle(.white)
                            Text(locked ? lockText(fighter, form) : gate).font(.swarm(17))
                                .foregroundStyle(locked ? GameColors.accent : GameColors.dim)
                        }
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(BattlePlate())
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func lockText(_ fighter: PlayHardFighter, _ form: CreatureStage) -> String {
        if let steps = fighter.stepsToUnlock[form.id] { return "Walk \(steps.formatted()) steps" }
        return "Walk to unlock"
    }

    private func record(_ best: PlayHardRecords.Best) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("BEST IN \(best.runs) \(best.runs == 1 ? "RUN" : "RUNS")").font(.swarm(21)).foregroundStyle(NanoTheme.text)
            SwarmStats(seconds: best.seconds, kills: best.kills, level: best.level)
        }
    }

    private func playButton(_ fighter: PlayHardFighter) -> some View {
        Button {
            guideSeen = true
            PlayHardSounds.shared.play(.choice)
            PlayHardHaptics.tap(.medium)
            onPlay(fighter)
        } label: {
            HStack(spacing: 10) {
                PixelIcon.start(.black).frame(width: 18, height: 18)
                Text("Start as \(fighter.forms[0].name)").font(.swarm(27))
                    .multilineTextAlignment(.center)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(BattlePlate(primary: true, depth: 4))
        }
        .buttonStyle(PressableCard())
        .accessibilityLabel("Start run with \(fighter.forms[0].name)")
        .accessibilityIdentifier("swarm.start")
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        .background(GameColors.ink.ignoresSafeArea())
    }
}

@ViewBuilder
private func creatureImage(_ stage: CreatureStage, locked: Bool) -> some View {
    if let image = PlayHardArt.creatureImage(for: stage, side: 160) {
        if locked {
            Image(uiImage: image).resizable().renderingMode(.template).interpolation(.none)
                .foregroundStyle(.black.opacity(0.75)).scaledToFit()
        } else {
            Image(uiImage: image).resizable().interpolation(.medium).scaledToFit()
        }
    } else {
        Image(systemName: "questionmark").foregroundStyle(.white)
    }
}

// MARK: - Game

private struct PlayHardSpriteView: UIViewRepresentable {
    let scene: SKScene

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        // Draw order must stay stable frame to frame, or overlapping sprites flicker.
        view.ignoresSiblingOrder = false
        view.preferredFramesPerSecond = 60
        view.isMultipleTouchEnabled = true
        view.presentScene(scene)
        return view
    }

    func updateUIView(_ uiView: SKView, context: Context) {}
}

private struct PlayHardGameView: View {
    let run: PlayHardRun
    let onFinish: (PlayHardResult) -> Void
    let onChooseFighter: () -> Void
    let onExit: () -> Void
    let onReplay: (PlayHardFighter) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDimFlashingLights) private var dimFlashes
    private var session: PlayHardSession { run.session }

    var body: some View {
        let gentle = reduceMotion || dimFlashes || store.reduceMotion
        let covered = session.offer != nil || session.showsPauseMenu || session.result != nil
        ZStack {
            PlayHardSpriteView(scene: run.scene)
                .ignoresSafeArea()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battlefield")
                .accessibilityHint("Drag to steer your fighter")
                .accessibilityDirectTouch(true)
                .accessibilityHidden(covered)
                .allowsHitTesting(!covered)
            SwarmHUD(run: run)
                .accessibilityHidden(covered)
                .allowsHitTesting(!covered)
            if let result = session.result {
                ResultsPanel(result: result, session: session, previous: run.previousBest,
                             onReplay: onReplay, onChooseFighter: onChooseFighter, onExit: onExit)
                    .transition(.opacity.animation(gentle ? nil : .easeOut(duration: 0.15).delay(session.hp <= 0 ? 0.36 : 0)))
            } else if session.showsPauseMenu {
                PausePanel(session: session, onResume: { run.scene.setMenuPaused(false) }, onQuit: {
                    guard let result = run.scene.quit() else { return }
                    onFinish(result)
                    onExit()
                })
            } else if let offer = session.offer {
                LevelUpPanel(offer: offer, session: session,
                             onChoose: { run.scene.choose($0) },
                             onReroll: { run.scene.reroll() })
                    .transition(.opacity)
            }
        }
        .animation(gentle ? nil : .easeOut(duration: 0.15), value: covered)
        .onChange(of: gentle, initial: true) { _, value in run.scene.gentleEffects = value }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { run.scene.setMenuPaused(true) }
        }
        .onChange(of: session.result) { _, result in
            if let result { onFinish(result) }
        }
    }
}

// MARK: - Combat readouts

/// Keep the center clear and the movement thumb free. Frequent HP, XP, radar and cooldown
/// updates are observed in their own views, separate from the SpriteKit host and draft.
private struct SwarmHUD: View {
    let run: PlayHardRun
    private var session: PlayHardSession { run.session }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                FighterStatus(session: session)
                Button {
                    PlayHardSounds.shared.play(.tap)
                    run.scene.setMenuPaused(true)
                } label: {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 17, weight: .black)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(NanoTheme.elevated, in: PixelRect(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause")
            }
            .padding(6)
            .background(GameColors.ink.opacity(0.94), in: PixelRect(cornerRadius: 12))
            .overlay(PixelRect(cornerRadius: 12).strokeBorder(GameColors.line, lineWidth: 1))
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    if let name = session.bossName { bossBar(name) }
                    HStack(spacing: 5) {
                        LoadoutRow(slots: session.moves, size: 22)
                        Spacer(minLength: 0)
                    }
                    if !session.items.isEmpty { LoadoutRow(slots: session.items, size: 19) }
                }
                PlayHardMinimap(session: session)
            }
            .allowsHitTesting(false)
            if let evolved = session.evolutionName {
                evolutionBanner(evolved)
            } else {
                notices
            }
            Spacer(minLength: 0)
            CombatControls(run: run)
        }
        .padding(.horizontal, 10).padding(.bottom, 4)
    }

    private func bossBar(_ name: String) -> some View {
        VStack(spacing: 3) {
            Text("\(name.uppercased())  ·  \(Int(ceil(session.bossFraction * 100)))%")
                .font(HomeV3Font.jersey(18)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            MeterBar(fraction: session.bossFraction, color: GameColors.warning)
                .frame(height: 6)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(GameColors.backdrop.opacity(0.94), in: PixelRect(cornerRadius: 7))
    }

    private func evolutionBanner(_ name: String) -> some View {
        VStack(spacing: 0) {
            Text("EVOLVED").font(HomeV3Font.tiny(15)).tracking(2).foregroundStyle(GameColors.accent)
            Text(name.uppercased()).font(HomeV3Font.jersey(32)).foregroundStyle(.white)
            if session.specialReady == 1 {
                Text("\(session.fighter.style.special) ready").font(HomeV3Font.jersey(19)).foregroundStyle(GameColors.accent)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 8)
        .background(GameColors.backdrop, in: PixelRect(cornerRadius: 12))
        .overlay(PixelRect(cornerRadius: 12).strokeBorder(GameColors.accent, lineWidth: 2))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Evolved into \(name)")
        .onAppear {
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: "Evolved into \(name)")
            }
        }
    }

    private var notices: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(session.toasts.suffix(2)) { toast in
                HStack(spacing: 7) {
                    Rectangle().fill(toast.color).frame(width: 4)
                    Text(toast.text)
                        .font(.swarm(18)).foregroundStyle(.white)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(GameColors.backdrop.opacity(0.96), in: PixelRect(cornerRadius: 7))
                .frame(maxWidth: 294, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
    }
}

private struct FighterStatus: View {
    let session: PlayHardSession

    var body: some View {
        let maximum = max(1, Int(session.maxHP.rounded()))
        let health = session.hp > 0 ? min(maximum, max(1, Int(session.hp.rounded()))) : 0
        let fraction = session.hp / max(1, session.maxHP)
        let danger = fraction < 0.3
        HStack(spacing: 8) {
            Image(uiImage: PlayHardArt.face(session.form) ?? UIImage())
                .resizable().interpolation(.none)
                .frame(width: 42, height: 42)
                .background(session.fighter.primaryType.swiftUIColor.opacity(0.3))
                .clipShape(PixelRect(cornerRadius: 7))
                .accessibilityHidden(true)
            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Text(session.form.name).font(HomeV3Font.jersey(20)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.78)
                    Spacer(minLength: 0)
                    Text("\(health)/\(maximum)").font(HomeV3Font.jersey(18))
                        .foregroundStyle(danger ? GameColors.warning : GameColors.hp)
                        .fixedSize()
                }
                MeterBar(fraction: fraction, color: danger ? GameColors.warning : GameColors.hp).frame(height: 7)
                HStack(spacing: 5) {
                    Text("LV \(session.level)").font(HomeV3Font.jersey(16)).foregroundStyle(GameColors.xp)
                        .fixedSize()
                    MeterBar(fraction: session.xpFraction, color: GameColors.xp).frame(height: 5)
                    if session.formIndex + 1 < session.fighter.unlockedCount {
                        let next = session.fighter.evolutionLevel(forFormIndex: session.formIndex + 1)
                        Text("EVO \(next)").font(HomeV3Font.jersey(16)).foregroundStyle(GameColors.accent)
                            .fixedSize()
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(session.form.name), \(health) of \(maximum) HP, level \(session.level), \(Int(session.xpFraction * 100)) percent experience")
            VStack(spacing: 0) {
                Text(session.clock).font(HomeV3Font.jersey(27)).monospacedDigit()
                Text("\(session.kills) KO").font(HomeV3Font.jersey(17)).foregroundStyle(GameColors.dim)
            }
            .lineLimit(1).minimumScaleFactor(0.82).foregroundStyle(.white)
            .frame(width: 68)
        }
        .allowsHitTesting(false)
    }
}

private struct MeterBar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.2))
                Rectangle().fill(color).frame(width: proxy.size.width * max(0, min(1, fraction)))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct CombatControls: View {
    let run: PlayHardRun
    private var session: PlayHardSession { run.session }

    var body: some View {
        let style = session.fighter.style
        HStack(alignment: .bottom) {
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                control("Dash", symbol: "hare.fill", progress: session.dashReady, tint: .white, size: 60) {
                    run.scene.triggerDash()
                }
                .accessibilityHint(style == .rush ? style.tactic : "Dash in the direction you are steering")
                control(style.special, symbol: style.symbol, progress: session.specialReady, tint: GameColors.accent, size: 76) {
                    run.scene.triggerSpecial()
                }
                .accessibilityHint(style.hint)
            }
        }
    }

    private func control(_ title: String, symbol: String, progress: Double, tint: Color, size: CGFloat,
                         action: @escaping () -> Void) -> some View {
        let ready = progress >= 1
        let amount = max(0, min(1, progress))
        return Button(action: action) {
            ZStack {
                Circle().fill(GameColors.backdrop.opacity(0.97))
                Circle().strokeBorder(.white.opacity(0.25), lineWidth: 2)
                Circle().trim(from: 0, to: amount)
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .butt))
                    .rotationEffect(.degrees(-90)).padding(3)
                if ready {
                    Circle().fill(LinearGradient(colors: [.white, tint, tint], startPoint: .top, endPoint: .bottom)).padding(6)
                }
                VStack(spacing: 0) {
                    if ready {
                        SwarmGlyph(symbol: symbol, color: GameColors.gold, size: size < 70 ? 23 : 30)
                    } else {
                        Text("\(Int(amount * 100))%").font(HomeV3Font.jersey(size * 0.31))
                    }
                    Text(title.uppercased()).font(HomeV3Font.jersey(size * 0.23))
                }
                .foregroundStyle(ready ? Color.black : .white)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .accessibilityLabel(title)
        .accessibilityValue(ready ? "Ready" : "\(Int(amount * 100)) percent recharged")
    }
}

/// The little radar in the corner: you in the middle, foes as red dots,
/// bosses big, chests yellow.
private struct PlayHardMinimap: View {
    let session: PlayHardSession

    var body: some View {
        Canvas { context, size in
            let half = size.width / 2
            func point(_ dot: PlayHardSession.RadarDot) -> CGPoint {
                CGPoint(x: half + dot.x * (half - 3), y: half - dot.y * (half - 3))
            }
            for dot in session.radar {
                let p = point(dot)
                switch dot.kind {
                case .foe:
                    context.fill(Path(CGRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2)),
                                 with: .color(Color(red: 1, green: 0.35, blue: 0.35)))
                case .boss:
                    context.fill(Path(CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)),
                                 with: .color(Color(red: 1, green: 0.15, blue: 0.2)))
                case .prize:
                    context.fill(Path(CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)), with: .color(.yellow))
                }
            }
            context.fill(Path(CGRect(x: half - 2, y: half - 2, width: 4, height: 4)), with: .color(.white))
        }
        .frame(width: 54, height: 54)
        .background(PixelRect(cornerRadius: 6).fill(GameColors.backdrop.opacity(0.76)))
        .overlay(PixelRect(cornerRadius: 6).stroke(.white.opacity(0.7), lineWidth: 1.5))
        .overlay(alignment: .top) {
            Text("N").font(HomeV3Font.jersey(14)).foregroundStyle(.white).offset(y: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SlotIcon: View {
    let symbol: String
    let color: Color
    let size: CGFloat

    var body: some View {
        SwarmGlyph(symbol: symbol, color: color,
                   size: size >= 38 ? size - 6 : size - 2)
            .frame(width: size, height: size)
            .background {
                let shape = PixelRect(cornerRadius: size * 0.20)
                shape.fill(GameColors.ink)
                shape.fill(LinearGradient(colors: [color.opacity(0.44), color.opacity(0.12)],
                                          startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(color.opacity(0.63), lineWidth: size >= 38 ? 1.5 : 1)
            }
            .accessibilityHidden(true)
    }
}

private struct LoadoutRow: View {
    let slots: [PlayHardSession.Slot]
    let size: CGFloat
    var body: some View {
        HStack(spacing: 5) {
            ForEach(slots) { slot in
                SlotIcon(symbol: slot.symbol, color: slot.color, size: size)
                    .overlay(alignment: .bottomTrailing) {
                        Text(slot.evolved ? "★" : "\(slot.level)")
                            .font(HomeV3Font.jersey(14))
                            .foregroundStyle(slot.level >= slot.maxLevel ? GameColors.accent : .white)
                            .padding(.horizontal, 2)
                            .background(GameColors.backdrop, in: PixelRect(cornerRadius: 2))
                            .offset(x: 3, y: 3)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(slot.spokenName)
            }
        }
    }
}

private extension PlayHardSession.Slot {
    var spokenName: String {
        if let move = PlayHardMove.byID[id] {
            let name = evolved ? move.evolvedName : move.name
            return [name, path, "Level \(level)"].compactMap { $0 }.joined(separator: ", ")
        }
        return "\(PlayHardItemKind(rawValue: id)?.name ?? id), level \(level)"
    }
}

/// Center short dialogs. Let the content scroll at larger text sizes and on short phones.
private struct SwarmPanel<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 11) { content() }
                    .padding(12)
                    .frame(maxWidth: 460)
                    .background(GameColors.night)
                    .clipShape(PixelRect(cornerRadius: 16))
                    .overlay {
                        PixelRect(cornerRadius: 16).strokeBorder(
                            LinearGradient(colors: [GameColors.light, GameColors.line, GameColors.line],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
                    }
                    .background(PixelRect(cornerRadius: 16).fill(GameColors.ink).offset(y: 5))
                    .shadow(color: .black.opacity(0.40), radius: 15, y: 10)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(GameColors.ink.opacity(0.70).ignoresSafeArea())
        }
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - Level up

private struct LevelUpPanel: View {
    let offer: PlayHardSession.Offer
    let session: PlayHardSession
    let onChoose: (PlayHardSession.Choice) -> Void
    let onReroll: () -> Void

    private var opening: Bool {
        guard !offer.allowsReroll, let first = offer.choices.first else { return false }
        if case .path = first.kind { return false }
        return true
    }

    private var branch: String? {
        guard let first = offer.choices.first, case let .path(id, _) = first.kind else { return nil }
        return PlayHardMove.byID[id]?.name
    }

    @ViewBuilder private var heading: some View {
        if opening {
            BattleBanner(stage: session.form, title: "CHOOSE A MOVE", subtitle: session.form.name + "  ·  " + session.fighter.style.special)
        } else if let branch {
            BattleBanner(stage: session.form, title: "PICK A PATH", subtitle: branch, color: GameColors.rare)
        } else if let level = offer.awardedLevel {
            BattleBanner(stage: session.form, title: offer.isShiny ? "SHINY LEVEL!" : "LEVEL UP!",
                         subtitle: "\(session.form.name)  ·  Lv \(level)",
                         color: offer.isShiny ? GameColors.rare : GameColors.gold)
        } else {
            BattleBanner(stage: session.form, title: "BONUS PICK", subtitle: offer.title, color: GameColors.rare)
        }
    }

    var body: some View {
        SwarmPanel {
            heading
            if offer.isShiny && branch == nil {
                Text("Choose two upgrades, one at a time.").font(.swarm(19))
                    .foregroundStyle(GameColors.rare).multilineTextAlignment(.center)
            }
            if opening, let move = PlayHardMove.byID[session.fighter.startingMoveID] {
                HStack(spacing: 7) {
                    SwarmGlyph(symbol: move.symbol, color: move.type.swiftUIColor, size: 24)
                    Text("Starting move · \(move.name)").font(.swarm(19))
                        .foregroundStyle(GameColors.light)
                }
            }
            ForEach(offer.choices) { choice in
                Button { onChoose(choice) } label: {
                    UpgradeCard(choice: choice, opening: opening)
                }
                .buttonStyle(PressableCard())
                .accessibilityIdentifier("swarm.upgrade.\(choice.title)")
            }
            if opening {
                VStack(spacing: 4) {
                    Text(session.fighter.style.tactic).foregroundStyle(GameColors.gold)
                    Text("Drag to move. Collect gems to level up.").foregroundStyle(GameColors.light)
                }
                .font(.swarm(19)).multilineTextAlignment(.center).padding(.top, 2)
            } else {
                if offer.allowsReroll {
                    let available = session.rerolls > 0
                    Button(action: onReroll) {
                        HStack(spacing: 8) {
                            SwarmGlyph(symbol: "arrow.clockwise", color: GameColors.gold, size: 26)
                            Text(available ? "Reroll" : "No rerolls left").font(.swarm(22))
                            if available {
                                Text("\(session.rerolls) left").font(.swarm(19)).foregroundStyle(GameColors.light)
                            }
                        }
                        .foregroundStyle(GameColors.gold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(BattlePlate(tint: GameColors.line))
                    }
                    .buttonStyle(PressableCard())
                    .disabled(!available).opacity(available ? 1 : 0.7)
                    .accessibilityIdentifier("swarm.reroll")
                }
                BattleKit(session: session)
            }
        }
        // Chained offers and rerolls begin at their heading, including at accessibility sizes.
        .id(offer.choices.first?.id)
    }
}

private struct BattleKit: View {
    let session: PlayHardSession

    var body: some View {
        VStack(spacing: 7) {
            if !session.moves.isEmpty { row("MOVES", session.moves) }
            if !session.items.isEmpty { row("ITEMS", session.items) }
        }
        .padding(.vertical, 3)
    }

    private func row(_ title: String, _ slots: [PlayHardSession.Slot]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text(title).font(.swarm(17)).foregroundStyle(GameColors.light)
                Spacer(minLength: 0)
                LoadoutRow(slots: slots, size: 31)
            }
            VStack(spacing: 4) {
                Text(title).font(.swarm(17)).foregroundStyle(GameColors.light)
                LoadoutRow(slots: slots, size: 27)
            }
        }
        .padding(.horizontal, 5)
    }
}

private struct UpgradeCard: View {
    let choice: PlayHardSession.Choice
    let opening: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var tag: String {
        switch choice.kind {
        case .bonus: return "Boost \(choice.level - 1) → \(choice.level)"
        case .heal: return "Heal"
        case .evolve: return "Evolve"
        case .path(_, let index): return "Path \(index)"
        case .move(let id) where opening:
            guard let move = PlayHardMove.byID[id] else { return "" }
            switch move.archetype {
            case .aura: return "Stay close"
            case .bolt, .strike: return "Range"
            case .orbit: return "Circle"
            case .boomerang: return "Return"
            case .nova: return "Push back"
            case .slash: return "Face foes"
            case .trail: return "Keep moving"
            }
        case .move, .item:
            if choice.isNew { return choice.tag == "Signature" || choice.tag == "Recipe" ? choice.tag ?? "New" : "New" }
            return choice.isRare ? "Rare · Lv \(choice.level)" : "Lv \(choice.level)"
        }
    }

    private var note: String? {
        if case .item = choice.kind, choice.tag == "Recipe" {
            return choice.detail.components(separatedBy: " · ").dropFirst().joined(separator: " · ")
        }
        guard case let .move(id) = choice.kind, let move = PlayHardMove.byID[id] else { return nil }
        if choice.tag == "2 Paths" {
            let start = choice.level - (choice.isRare ? 1 : 0)
            return (start...choice.level).map { move.upgradeText(toLevel: $0) }.joined(separator: " · ")
        }
        if choice.isNew {
            return "Lv \(PlayHardMove.maxLevel) + \(move.evolveItem.name) → \(move.evolvedName)"
        }
        return nil
    }

    private var description: String {
        if case let .item(kind) = choice.kind, choice.tag == "Recipe" { return kind.perLevel }
        return choice.detail
    }

    private var highlight: Color {
        switch choice.kind {
        case .evolve: GameColors.gold
        case .bonus: GameColors.light
        default: choice.isRare ? GameColors.rare : GameColors.accent
        }
    }

    var body: some View {
        let heading = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
        HStack(spacing: 11) {
            if !typeSize.isAccessibilitySize {
                SlotIcon(symbol: choice.kind == .heal ? "berry" : choice.symbol, color: choice.color, size: 52)
            }
            VStack(alignment: .leading, spacing: 3) {
                heading {
                    Text(choice.title).font(.swarm(24)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(tag).font(.swarm(18)).foregroundStyle(highlight)
                        .layoutPriority(1)
                }
                Text(description).font(.swarm(20)).foregroundStyle(Color(hex: "#E1E8F7"))
                if let note, !note.isEmpty {
                    Text(note).font(.swarm(17)).foregroundStyle(GameColors.light)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .background(BattlePlate(tint: choice.isRare || choice.tag == "Evolve" ? highlight : GameColors.line))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct PressableCard: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.09 : 0)
            .offset(y: configuration.isPressed ? 2 : 0)
    }
}

// MARK: - Pause and results

private struct PausePanel: View {
    let session: PlayHardSession
    let onResume: () -> Void
    let onQuit: () -> Void
    @AppStorage("playHardMuted") private var muted = false

    var body: some View {
        SwarmPanel {
            BattleBanner(stage: session.form, title: "PAUSED", subtitle: session.form.name)
            SwarmStats(seconds: session.seconds, kills: session.kills, level: session.level)
            BattleKit(session: session)
            HStack(spacing: 9) {
                SwarmGlyph(symbol: session.fighter.style.symbol, color: GameColors.gold, size: 36)
                Text(session.fighter.style.hint).font(.swarm(20)).foregroundStyle(GameColors.light)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 3)
            panelButton("Resume", primary: true) {
                PlayHardSounds.shared.play(.tap)
                onResume()
            }
            panelButton(muted ? "Sound effects off" : "Sound effects on") {
                PlayHardSounds.shared.setMuted(!muted)
            }
            panelButton("Quit Swarm Mode", text: GameColors.warning, action: onQuit)
                .accessibilityHint("Ends this run and returns to the app")
                .accessibilityIdentifier("swarm.quit")
        }
    }
}

private func panelButton(_ title: String, primary: Bool = false, text: Color = .white,
                         action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title)
            .font(.swarm(24)).foregroundStyle(primary ? GameColors.ink : text)
            .multilineTextAlignment(.center).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(BattlePlate(primary: primary))
    }
    .buttonStyle(PressableCard())
}

private struct SwarmStats: View {
    let seconds: Double
    let kills: Int
    let level: Int
    var previous: PlayHardRecords.Best?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            tile("Time", String(format: "%02d:%02d", Int(seconds) / 60, Int(seconds) % 60),
                 best: previous.map { Int(seconds) > Int($0.seconds) } ?? false)
            tile("KO", "\(kills)", best: previous.map { kills > $0.kills } ?? false)
            tile("Level", "\(level)", best: previous.map { level > $0.level } ?? false)
        }
    }

    private func tile(_ title: String, _ value: String, best: Bool) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.swarm(26)).foregroundStyle(.white)
            Text(best ? "Best \(title)" : title).font(.swarm(18))
                .foregroundStyle(best ? GameColors.accent : GameColors.dim)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(GameColors.ink, in: PixelRect(cornerRadius: 9))
        .accessibilityElement(children: .combine)
    }
}

private struct ResultsPanel: View {
    let result: PlayHardResult
    let session: PlayHardSession
    let previous: PlayHardRecords.Best?
    let onReplay: (PlayHardFighter) -> Void
    let onChooseFighter: () -> Void
    let onExit: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppStore.self) private var store
    private var fighter: PlayHardFighter { session.fighter }

    private var walkingGoal: String? {
        if let locked = fighter.forms.dropFirst(fighter.unlockedCount).first,
           fighter.stepsToUnlock[locked.id] != nil {
            return walkText(locked)
        }
        let family = store.currentFamily
        let next = family.stages.filter { !$0.isEgg && $0.stage > store.currentStage.stage }
            .min { $0.stage < $1.stage }
        if let next, !store.isDiscovered(next), !PlayHardArt.isBossOnly(family) {
            let remaining = max(0, store.currentTarget - store.hatchProgressSteps)
            if remaining > 0 {
                let verb = store.currentStage.isEgg ? "hatch" : "unlock"
                return "Walk \(remaining.formatted()) more steps to \(verb) \(next.name)."
            }
        }
        return fighter.forms.dropFirst(fighter.unlockedCount).first.map(walkText)
    }

    // Cycle through the walking roster, skipping families with the same special.
    private var challenger: PlayHardFighter? {
        let available = PlayHardRoster.fighters(store: store).playable
        guard let index = available.firstIndex(where: { $0.id == fighter.id }) else { return nil }
        let others = available.dropFirst(index + 1) + available.prefix(index)
        return others.first { $0.style != fighter.style } ?? others.first
    }

    var body: some View {
        SwarmPanel {
            BattleBanner(stage: session.form, title: result.cleared ? "RUN CLEARED!" : session.hp > 0 ? "RUN ENDED" : "FAINTED",
                         subtitle: result.finalFormName, color: result.cleared ? GameColors.gold : .white)
            if !result.cleared, session.hp <= 0, let hit = session.lastHit {
                Text("Last hit · \(hit)").font(.swarm(20)).foregroundStyle(GameColors.warning)
                    .multilineTextAlignment(.center)
            }
            if let move = session.moves.max(by: { $0.level < $1.level }) {
                HStack(spacing: 6) {
                    SwarmGlyph(symbol: move.symbol, color: move.color, size: 24)
                    Text(move.spokenName).font(.swarm(19)).foregroundStyle(GameColors.light)
                }
            }
            SwarmStats(seconds: result.seconds, kills: result.kills, level: result.level, previous: previous)
            if let goal = walkingGoal {
                HStack(spacing: 10) {
                    SwarmGlyph(symbol: "shoeprints.fill", color: GameColors.accent, size: 30)
                    Text(goal).font(.swarm(19)).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            panelButton("Retry as \(fighter.forms[0].name)", primary: true) {
                onReplay(fighter)
            }
            .accessibilityIdentifier("swarm.retry")
            if let next = challenger {
                Button { onReplay(next) } label: {
                    HStack(spacing: 10) {
                        creatureImage(next.forms[0], locked: false).frame(width: 54, height: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Try \(next.forms[0].name)").font(.swarm(23)).foregroundStyle(GameColors.accent)
                            Text(next.style.tactic).font(.swarm(19)).foregroundStyle(.white)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(GameColors.accent)
                    }
                    .padding(10)
                    .background(BattlePlate())
                }
                .buttonStyle(PressableCard())
                .accessibilityHint("Start a run with \(next.forms[0].name)")
                .accessibilityIdentifier("swarm.tryAnother")
            }
            let actions = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            actions {
                panelButton("Choose fighter", action: onChooseFighter)
                    .accessibilityIdentifier("swarm.chooseFighter")
                panelButton("Exit", action: onExit)
                    .accessibilityLabel("Exit Swarm Mode")
                    .accessibilityIdentifier("swarm.exit")
            }
        }
    }

    private func walkText(_ locked: CreatureStage) -> String {
        if let steps = fighter.stepsToUnlock[locked.id] {
            return "Walk \(steps.formatted()) more steps to unlock \(locked.name)."
        }
        return "Keep walking to unlock \(locked.name)."
    }
}
