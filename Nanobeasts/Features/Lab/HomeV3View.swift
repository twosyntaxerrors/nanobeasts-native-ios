import AVFoundation
import SDWebImage
import SwiftUI
import UIKit

// MARK: - Home v3

/// Home as drawn in the Gemini mockup: the creature standing in its animated
/// habitat, the header, week, EXP and today's panels on top. The mockup is a
/// 390 × 844 frame; every position here is the mockup's, scaled to the
/// screen's width so the layout stays identical on every iPhone.
struct HomeV3Screen: View {
    @Environment(\.habitatPresentation) private var presentation
    let placement: HomeV3.Placement
    let stage: CreatureStage
    let greeting: String
    let playerName: String
    let streak: Int
    let friendsReadout: FriendsReadout?
    let records: [DailyStepRecord]
    let dailyGoal: Int
    let progress: Double
    let stepsRemaining: Int
    let nextMilestone: ProgressMilestone
    let isSyncingSteps: Bool
    let isEvolutionLocked: Bool
    let uncountedSteps: Int
    let showStepsRemaining: Bool
    let animationEnergy: Double
    let steps: Double
    let distanceKilometers: Double
    let distanceUnit: DistanceUnitPreference
    let calories: Int
    let activeMinutes: Int
    let animates: Bool
    let onStreakTap: () -> Void
    let onFriendsTap: () -> Void
    var onNameTap: (() -> Void)? = nil
    let onWeekTap: () -> Void
    let onCreatureTap: () -> Void
    let onEXPBadgeTap: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let s = proxy.size.width / 390
            let p = placement.palette
            ZStack(alignment: .topLeading) {
                HomeV3Backdrop(placement: placement, scale: s, animates: animates)
                    .frame(width: proxy.size.width, height: max(proxy.size.height, 844 * s), alignment: .top)

                creature(s).opacity(presentation.hidingSprite ? 0 : 1)
                header(s, p)
                week(s, p)
                // Keep the three panels together, preserving clearance for low-standing sprites.
                let lift = max(0, min(12, 15 - (placement.creature.offsetY ?? 0))) * s
                Group {
                    nameAndEXP(s, p)
                    todayPanel(s, p).habitatPiece(-70, 470, -26)
                    metricCards(s, p)
                }
                .offset(y: -lift)
            }
            .frame(width: proxy.size.width, height: max(proxy.size.height, 844 * s), alignment: .topLeading)
            .foregroundStyle(p.cream)
        }
    }

    // MARK: Creature

    private func creature(_ s: CGFloat) -> some View {
        let c = placement.creature
        let size = c.size * s
        let feet = (414 + (c.offsetY ?? 0)) * s
        let left = 195 * s - size * c.centerX
        let top = feet - size * c.footFraction
        return HomeV3CreatureSprite(url: placement.idleURL, isPlaying: animates)
            .frame(width: size, height: size)
            // A short swell when steps come in, anchored at the feet.
            .scaleEffect(1 + 0.03 * animationEnergy, anchor: UnitPoint(x: c.centerX, y: c.footFraction))
            .contentShape(Rectangle())
            .onTapGesture(perform: onCreatureTap)
            .appTourTarget(.ring)
            .id(AppTourTarget.ring)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Open \(stage.name) specimen profile")
            .offset(x: left, y: top)
    }

    // MARK: Header

    private func header(_ s: CGFloat, _ p: HomeV3Palette) -> some View {
        ZStack(alignment: .topLeading) {
            line(greeting + ",", HomeV3Font.jersey(21 * s), size: 21 * s)
                .foregroundStyle(p.cream.opacity(0.86))
                .offset(x: 23 * s, y: 39 * s)
                .habitatPiece(-220, -350, -34)

            Group {
                if let onNameTap {
                    Button(action: onNameTap) { playerTitle(s) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Adds 100 simulated steps")
                } else {
                    playerTitle(s)
                }
            }
            .offset(x: 22 * s, y: 58 * s)
                .habitatPiece(-220, -350, -34)

            Rectangle()
                .fill(p.lime)
                .frame(width: 49 * s, height: 4 * s)
                .offset(x: 23 * s, y: 89 * s)
                .habitatPiece(-220, -350, -34)

            HStack(spacing: 0) {
                if let friendsReadout {
                    Button(action: onFriendsTap) {
                        HStack(spacing: 5 * s) {
                            PixelIcon.friends(p).frame(width: 24 * s, height: 16 * s)
                            if case let .rank(rank) = friendsReadout {
                                Text("#\(rank)").font(HomeV3Font.jersey(26 * s))
                            }
                        }
                        .frame(minHeight: 44, alignment: .center)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(friendsReadout.accessibilityLabel)

                    Rectangle()
                        .fill(p.divider)
                        .frame(width: 1.5 * s, height: 26 * s)
                        .padding(.leading, 11 * s)
                        .padding(.trailing, 13 * s)
                        .accessibilityHidden(true)
                }

                Button(action: onStreakTap) {
                    HStack(spacing: 0) {
                        PixelIcon.flame.frame(width: 22 * s, height: 27 * s)
                        Text(streak.formatted())
                            .font(HomeV3Font.jersey(36 * s))
                            .monospacedDigit()
                            .padding(.leading, 3 * s)
                        VStack(alignment: .leading, spacing: 3 * s) {
                            Text(streak == 1 ? String(localized: "DAY") : String(localized: "DAYS"))
                            Text("STREAK")
                        }
                        .font(HomeV3Font.tiny(10 * s))
                        .tracking(0.8 * s)
                        .padding(.leading, 6 * s)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .appTourTarget(.streak)
                .accessibilityLabel("\(streak) days streak. Show weekly streak details.")
            }
            .frame(height: 26 * s)
            .frame(width: 390 * s - 23 * s, alignment: .trailing)
            .offset(y: 60 * s)
                .habitatPiece(230, -330, 38)
        }
        .id(AppTourTarget.streak)
    }

    private func playerTitle(_ s: CGFloat) -> some View {
        Text(playerName.isEmpty ? String(localized: "RESEARCHER") : playerName.localizedForDisplay.uppercased())
            .font(HomeV3Font.jersey(36 * s))
            .tracking(1.5 * s)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: 172 * s, alignment: .leading)
            .frame(height: 36 * s)
            .contentShape(Rectangle())
    }

    // MARK: Week

    private struct Day: Identifiable {
        let date: Date
        let steps: Int
        var id: Date { date }
    }

    private var weekDays: [Day] {
        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
        let stepsByDay = Dictionary(records.map { (calendar.startOfDay(for: $0.day), $0.steps) },
                                    uniquingKeysWith: { _, latest in latest })
        return (0..<7).compactMap { index in
            calendar.date(byAdding: .day, value: index, to: start).map { Day(date: $0, steps: stepsByDay[$0] ?? 0) }
        }
    }

    private func week(_ s: CGFloat, _ p: HomeV3Palette) -> some View {
        let xs: [CGFloat] = [59.5, 104.7, 149.8, 195, 240.2, 285.3, 330.5]
        let days = weekDays
        return Button(action: onWeekTap) {
            ZStack(alignment: .topLeading) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    let isToday = Calendar.autoupdatingCurrent.isDateInToday(day.date)
                    let spread = CGFloat(index - 3)
                    let metGoal = dailyGoal > 0 && day.steps >= dailyGoal
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .font(HomeV3Font.tiny(13 * s))
                        .foregroundStyle(isToday ? p.todayLabel : p.cream)
                        .frame(width: 30 * s, height: 13 * s)
                        .offset(x: (xs[index] - 15) * s, y: 8 * s)
                        .habitatPiece(spread * 84, -365 + abs(spread) * 32, Double(spread) * 18)

                    ZStack {
                        RoundedRectangle(cornerRadius: 5 * s)
                            .fill(metGoal ? p.lime : isToday ? p.today : p.future)
                        if !metGoal && !isToday {
                            RoundedRectangle(cornerRadius: 5 * s)
                                .strokeBorder(p.futureEdge, lineWidth: 1.5 * s)
                        }
                        if metGoal {
                            PixelIcon.check(p).frame(width: 13 * s, height: 11 * s)
                        }
                    }
                    .frame(width: 23 * s, height: 23 * s)
                    .background {
                        if isToday {
                            // The mockup's double ring: ink, then the bright ring.
                            RoundedRectangle(cornerRadius: 9 * s).fill(p.todayRing).padding(-4 * s)
                            RoundedRectangle(cornerRadius: 7 * s).fill(p.ink).padding(-2 * s)
                        }
                    }
                    .offset(x: (xs[index] - 11.5) * s, y: 26 * s)
                        .habitatPiece(spread * 84, -365 + abs(spread) * 32, Double(spread) * 18)
                }
            }
            .frame(width: 390 * s, height: 56 * s, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .appTourTarget(.week)
        .offset(y: 100 * s)
        .accessibilityLabel("This week's steps. Show weekly streak details.")
    }

    // MARK: Name, stage and EXP

    private var expLabel: String {
        if isSyncingSteps { return String(localized: "SYNCING") }
        if isEvolutionLocked { return String(localized: "UPGRADE") }
        if showStepsRemaining {
            return "\(stepsRemaining.formatted()) TO \(nextMilestone.rawValue.localizedForDisplay)"
        }
        return "\(Int(progress * 100))% EXP"
    }

    private func nameAndEXP(_ s: CGFloat, _ p: HomeV3Palette) -> some View {
        let filled = progress > 0 ? max(1, Int((min(progress, 1) * 8).rounded())) : 0
        return ZStack(alignment: .topLeading) {
            Text(stage.name.uppercased())
                .font(HomeV3Font.jersey(37 * s))
                .tracking(3 * s)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 390 * s, height: 37 * s)
                .offset(y: 439 * s)
                .habitatPiece(-155, 320, -24)
                .onTapGesture(perform: onCreatureTap)

            Text("STAGE \(stage.stage)")
                .font(HomeV3Font.tiny(12 * s))
                .tracking(3.5 * s)
                .foregroundStyle(p.muted)
                .frame(width: 390 * s, height: 12 * s)
                .offset(y: 475 * s)
                .habitatPiece(105, 380, 30)

            HomeV3SegmentBar(count: 8, filled: filled,
                             fill: isEvolutionLocked ? NanoTheme.orange : p.expFill,
                             empty: p.empty, gap: p.gap, outline: p.outline, scale: s)
                .frame(width: 213 * s, height: 18 * s)
                .offset(x: 46 * s, y: 500 * s)
                .habitatPiece(-195, 360, -22)

            Button(action: onEXPBadgeTap) {
                HStack(spacing: 5 * s) {
                    if isSyncingSteps {
                        ProgressView().controlSize(.mini).tint(p.pillInk)
                    } else if isEvolutionLocked {
                        Image(systemName: "lock.fill").font(.system(size: 10 * s, weight: .black))
                    }
                    Text(expLabel)
                        .font(HomeV3Font.jersey(21 * s))
                        .tracking(0.6 * s)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .contentTransition(.numericText())
                }
                .foregroundStyle(p.pillInk)
                .padding(.horizontal, 6 * s)
                .frame(minWidth: 75 * s, maxWidth: 106 * s)
                .frame(height: 24 * s)
                .background(RoundedRectangle(cornerRadius: 5 * s).fill(isEvolutionLocked ? NanoTheme.orange : p.pill))
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .habitatPiece(265, 225, 48)
            .appTourTarget(.expBadge)
            .id(AppTourTarget.expBadge)
            .accessibilityLabel(isEvolutionLocked
                                ? "Evolution is locked. Upgrade to Pro to evolve \(stage.name)."
                                : "\(stepsRemaining) steps to \(nextMilestone.accessibilityName)")
            .offset(x: 268 * s, y: (497 - 10) * s)

            if isEvolutionLocked {
                Text(uncountedSteps > 0
                     ? "\(uncountedSteps.formatted()) steps aren’t counting toward evolution."
                     : "Upgrade so your steps count toward evolution.")
                    .font(HomeV3Font.jersey(16 * s))
                    .foregroundStyle(NanoTheme.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 390 * s, height: 14 * s)
                    .offset(y: 524 * s)
            }
        }
    }

    // MARK: Today's steps

    private func todayPanel(_ s: CGFloat, _ p: HomeV3Palette) -> some View {
        return ZStack(alignment: .topLeading) {
            HomeV3MetricPanel(line: p.panelLine, fill: p.panelFill, scale: s)
                .frame(width: 357 * s, height: 108 * s)
                .appTourTarget(.todaySteps)
                .offset(x: 16 * s, y: 543 * s)

            Text("TODAY'S STEPS")
                .font(HomeV3Font.tiny(15 * s))
                .tracking(2.2 * s)
                .frame(height: 15 * s)
                .offset(x: 37 * s, y: 551 * s)

            // The goal sits as a label opposite TODAY'S STEPS, so the count stands alone.
            Text("GOAL \(dailyGoal.formatted())")
                .font(HomeV3Font.tiny(12 * s))
                .tracking(1.4 * s)
                .foregroundStyle(p.soft)
                .lineLimit(1)
                .frame(width: 318 * s, height: 15 * s, alignment: .trailing)
                .offset(x: 37 * s, y: 551 * s)

            RetroStepCount(value: steps)
                .font(HomeV3Font.jersey(66 * s))
                .tracking(2 * s)
                .shadow(color: p.stepFill.opacity(0.6 * animationEnergy), radius: 10)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: 330 * s, height: 66 * s)
                .offset(x: 30 * s, y: 572 * s)

        }
        .id(AppTourTarget.todaySteps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today's steps: \(Int(steps)) of \(dailyGoal)")
    }

    // MARK: Metric cards

    private func metricCards(_ s: CGFloat, _ p: HomeV3Palette) -> some View {
        let distance = distanceUnit.value(fromKilometers: distanceKilometers)
            .formatted(.number.precision(.fractionLength(1)))
        return ZStack(alignment: .topLeading) {
            card(x: 16, width: 112, s, p, icon: AnyView(PixelIcon.distance(p).frame(width: 24 * s, height: 24 * s)),
                 value: distance, unit: distanceUnit.abbreviation.uppercased(), title: String(localized: "DISTANCE"))
            card(x: 139, width: 112, s, p, icon: AnyView(PixelIcon.flame.frame(width: 19 * s, height: 24 * s)),
                 value: calories.formatted(), unit: String(localized: "KCAL"), title: String(localized: "CALORIES"))
            card(x: 262, width: 111, s, p, icon: AnyView(PixelIcon.stopwatch(p).frame(width: 22 * s, height: 24 * s)),
                 value: activeMinutes.formatted(), unit: "MIN", title: String(localized: "ACTIVE TIME"))
        }
        .overlay(alignment: .topLeading) {
            Group {
                // The three offset cards have a shared unshifted layout origin.
                Color.clear.frame(width: 357 * s, height: 74 * s)
                    .appTourTarget(.metrics)
                    .offset(x: 16 * s, y: 666 * s)
                    .allowsHitTesting(false)
            }
        }
    }

    private func card(x: CGFloat, width: CGFloat, _ s: CGFloat, _ p: HomeV3Palette, icon: AnyView,
                      value: String, unit: String, title: String) -> some View {
        ZStack(alignment: .top) {
            HomeV3MetricPanel(line: p.panelLine, fill: p.panelFill, scale: s)
            VStack(spacing: 3 * s) {
                icon.frame(height: 24 * s)
                HStack(alignment: .lastTextBaseline, spacing: 4 * s) {
                    Text(value)
                        .font(HomeV3Font.jersey(30 * s))
                        .contentTransition(.numericText())
                        .animation(.smooth(duration: 0.62), value: value)
                    Text(unit).font(HomeV3Font.jersey(18 * s)).foregroundStyle(p.soft)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(height: 30 * s)
                Text(title)
                    .font(HomeV3Font.tiny(9.5 * s))
                    .tracking(0.8 * s)
                    .foregroundStyle(p.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: 9.5 * s)
            }
            .padding(.horizontal, 4 * s)
            .padding(.top, 6 * s)
        }
        .frame(width: width * s, height: 80 * s)
        .offset(x: x * s, y: 662 * s)
        .habitatPiece((x - 139) * 1.94, x == 139 ? 455 : 365, x == 139 ? 18 : x < 139 ? -42 : 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value) \(unit)")
    }

    /// One line of text whose 1em box (CSS line-height: 1) starts at the offset.
    private func line(_ text: String, _ font: Font, size: CGFloat) -> some View {
        Text(text).font(font).lineLimit(1).fixedSize().frame(height: size, alignment: .leading)
    }
}

// MARK: - Backdrop

/// The habitat's looping video, its ground line on the mockup's ground line,
/// with the poster showing until the first frame is ready.
struct HomeV3Backdrop: View {
    let placement: HomeV3.Placement
    let scale: CGFloat
    let animates: Bool

    @State private var poster: UIImage?
    @State private var isVisible = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let s = scale
        let h = placement.habitat
        let ink = placement.palette.ink
        ZStack(alignment: .topLeading) {
            ink
            ZStack {
                if let poster {
                    Image(uiImage: poster)
                        .resizable()
                        .interpolation(.none)
                }
                HomeV3HabitatVideo(url: placement.videoURL,
                                   isPlaying: animates && isVisible && scenePhase == .active)
            }
            .frame(width: 390 * s, height: 845 * s)
            .offset(y: (414 - h.ground * 845) * s)

            if h.tall {
                LinearGradient(stops: [
                    .init(color: ink.opacity(0.55), location: 0),
                    .init(color: ink.opacity(0), location: 190 / 844),
                    .init(color: ink.opacity(0), location: 430 / 844),
                    .init(color: ink.opacity(0.9), location: 500 / 844),
                    .init(color: ink, location: 560 / 844),
                ], startPoint: .top, endPoint: .bottom)
                .frame(width: 390 * s, height: 844 * s)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task(id: placement.posterURL) {
            if let cached = HomeV3PosterCache.images[placement.posterURL] {
                poster = cached
                return
            }
            poster = nil
            guard let data = try? await R2ArtworkCache.shared.data(for: placement.posterURL),
                  let image = UIImage(data: data) else { return }
            HomeV3PosterCache.images[placement.posterURL] = image
            poster = image
        }
    }
}

@MainActor
private enum HomeV3PosterCache {
    static var images: [URL: UIImage] = [:]
}

/// A muted, endlessly looping HEVC clip. The file is downloaded once to the
/// transition-video cache, so later launches play from disk.
struct HomeV3HabitatVideo: UIViewRepresentable {
    let url: URL
    let isPlaying: Bool

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    @MainActor
    final class Coordinator {
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
        var url: URL?
        var load: Task<Void, Never>?
        var readyObservation: NSKeyValueObservation?

        init() {
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.automaticallyWaitsToMinimizeStalling = false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resize
        view.playerLayer.magnificationFilter = .nearest
        view.playerLayer.player = context.coordinator.player
        view.playerLayer.opacity = 0
        context.coordinator.readyObservation = view.playerLayer.observe(\.isReadyForDisplay, options: [.new]) { layer, _ in
            DispatchQueue.main.async { layer.opacity = layer.isReadyForDisplay ? 1 : 0 }
        }
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.url != url {
            coordinator.url = url
            coordinator.load?.cancel()
            coordinator.player.removeAllItems()
            coordinator.looper = nil
            view.playerLayer.opacity = 0
            let player = coordinator.player
            let shouldPlay = isPlaying
            coordinator.load = Task { @MainActor in
                guard let local = try? await R2TransitionVideoCache.shared.localURL(for: url),
                      !Task.isCancelled, coordinator.url == url else { return }
                let item = AVPlayerItem(url: local)
                coordinator.looper = AVPlayerLooper(player: player, templateItem: item)
                if shouldPlay { player.play() }
            }
        }
        if isPlaying {
            if coordinator.looper != nil, coordinator.player.rate == 0 { coordinator.player.play() }
        } else {
            coordinator.player.pause()
        }
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: Coordinator) {
        coordinator.load?.cancel()
        coordinator.player.pause()
        coordinator.readyObservation = nil
    }
}

// MARK: - Creature sprite

/// The idle loop with hard pixel edges. Nothing shows until it's decoded, so
/// the sprite never jumps from a differently framed still.
struct HomeV3CreatureSprite: View {
    let url: URL
    let isPlaying: Bool
    @State private var loaded = false

    var body: some View {
        // Home plays the idle 1.5× faster than the clip's own timing.
        RemoteAnimatedWebPView(url: url, isPlaying: isPlaying, pixelated: true, playbackRate: 1.5) { loaded = $0 }
            .opacity(loaded ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: loaded)
            .onChange(of: url) { loaded = false }
    }
}

// MARK: - Pieces

private struct HomeV3MetricPanel: View {
    let line: Color
    let fill: Color
    let scale: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
        shape.fill(fill).overlay(shape.strokeBorder(line, lineWidth: 1.5 * scale))
    }
}

/// The mockup's segmented bar: dark fill, 2 pt inner outline, 4 pt padding,
/// 2 pt gaps between segments.
struct HomeV3SegmentBar: View {
    let count: Int
    let filled: Int
    let fill: Color
    let empty: Color
    let gap: Color
    let outline: Color
    let scale: CGFloat

    var body: some View {
        HStack(spacing: 2 * scale) {
            ForEach(0..<count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1 * scale)
                    .fill(index < filled ? fill : empty)
            }
        }
        .padding(4 * scale)
        .background(RoundedRectangle(cornerRadius: 5 * scale).fill(gap))
        .overlay(RoundedRectangle(cornerRadius: 5 * scale).strokeBorder(outline, lineWidth: 2 * scale))
        .accessibilityHidden(true)
    }
}

/// An SVG path made of whole pixels ("M5 0h1v2…"), filled even-odd.
struct PixelGlyph: Shape {
    let d: String
    let viewBox: CGSize

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x: CGFloat = 0, y: CGFloat = 0
        var command: Character = "M"
        var numbers: [CGFloat] = []
        func flush() {
            switch command {
            case "M":
                guard numbers.count >= 2 else { return }
                x = numbers[0]; y = numbers[1]
                path.move(to: CGPoint(x: x, y: y))
            case "h":
                guard let n = numbers.first else { return }
                x += n; path.addLine(to: CGPoint(x: x, y: y))
            case "v":
                guard let n = numbers.first else { return }
                y += n; path.addLine(to: CGPoint(x: x, y: y))
            case "z", "Z":
                path.closeSubpath()
            default: break
            }
            numbers = []
        }
        var token = ""
        for ch in d + " " {
            if ch.isLetter {
                if !token.isEmpty { numbers.append(CGFloat(Double(token) ?? 0)); token = "" }
                flush(); command = ch
                if ch == "z" || ch == "Z" { flush() }
            } else if ch == "-" {
                if !token.isEmpty { numbers.append(CGFloat(Double(token) ?? 0)) }
                token = "-"
            } else if ch == " " || ch == "," {
                if !token.isEmpty { numbers.append(CGFloat(Double(token) ?? 0)); token = "" }
            } else {
                token.append(ch)
            }
        }
        flush()
        return path.applying(CGAffineTransform(scaleX: rect.width / viewBox.width, y: rect.height / viewBox.height)
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }
}

/// The mockup's pixel icons.
enum PixelIcon {
    private static func glyph(_ d: String, _ w: CGFloat, _ h: CGFloat, _ color: Color) -> some View {
        PixelGlyph(d: d, viewBox: CGSize(width: w, height: h)).fill(color, style: FillStyle(eoFill: true))
    }

    static func friends(_ p: HomeV3Palette) -> some View {
        glyph("M2 0h3v1h1v2h-1v1h-3v-1h-1v-2h1zM7 0h3v1h1v2h-1v1h-3v-1h-1v-2h1zM1 5h5v1h1v2h-7v-2h1zM7 5h4v1h1v2h-5z",
              12, 8, p.limeSoft)
    }

    static var flame: some View {
        ZStack {
            glyph("M5 0h1v2h1v2h1v1h1v-1h1v3h1v4h-1v2h-1v1h-7v-1h-1v-2h-1v-4h1v-2h1v-1h1v-2h1v-1h1z", 11, 14,
                  Color(hex: "#e8481e"))
            glyph("M5 4h1v1h1v2h1v-1h1v4h-1v2h-5v-2h-1v-3h1v-1h1v-1h1z", 11, 14, Color(hex: "#ff9a1f"))
            glyph("M5 8h1v1h1v2h-3v-2h1z", 11, 14, Color(hex: "#ffd84a"))
        }
    }

    static func check(_ p: HomeV3Palette) -> some View {
        glyph("M10 1h2v2h-1v1h-1v1h-1v1h-1v1h-1v1h-1v1h-2v-1h-1v-1h-1v-1h-1v-2h2v1h1v1h1v-1h1v-1h1v-1h1v-1h1z",
              13, 11, p.checkInk)
    }

    static func distance(_ p: HomeV3Palette) -> some View {
        ZStack {
            glyph("M10 0h3v1h1v3h-1v2h-1v1h-1v-1h-1v-2h-1v-3h1zM11 2v1h1v-1z", 16, 16, p.limeSoft)
            glyph("M10 9h1v1h-1zM8 10h1v1h-1zM6 10h1v1h-1zM4 10h1v1h-1zM2 11h1v1h-1zM1 13h1v1h-1zM3 15h1v1h-1zM5 15h1v1h-1z",
                  16, 16, p.cream)
        }
    }

    static func stopwatch(_ p: HomeV3Palette) -> some View {
        glyph("M4 0h3v1h-1v1h2v1h1v1h1v1h1v4h-1v1h-1v1h-1v1h-5v-1h-1v-1h-1v-1h-1v-4h1v-1h1v-1h1v-1h2v-1h-1zM3 4v1h-1v4h1v1h5v-1h1v-4h-1v-1zM5 5h1v2h1v1h-2z",
              11, 12, p.limeSoft)
    }

    static func home(_ color: Color) -> some View {
        glyph("M5 0h1v1h1v1h1v1h1v1h1v1h1v1h-1v4h-8v-4h-1v-1h1v-1h1v-1h1v-1h1v-1h1zM4 6v3h3v-3z", 11, 10, color)
    }

    static func stats(_ color: Color) -> some View {
        glyph("M0 6h2v4h-2zM3 4h2v6h-2zM6 2h2v8h-2zM9 0h2v10h-2z", 11, 10, color)
    }

    static func start(_ color: Color) -> some View {
        glyph("M1 0h2v1h2v1h2v1h2v1h2v3h-2v1h-2v1h-2v1h-2v1h-2z", 11, 11, color)
    }

    static func walk(_ color: Color) -> some View {
        glyph("M5 0h2v2h-2zM3 3h4v1h1v1h1v1h-2v-1h-1v2h1v1h1v3h-2v-2h-1v-1h-1v1h-1v2h-2v-1h1v-2h1v-3h-1v1h-1v-2h1v-1h1z",
              10, 12, color)
    }

    /// Four squares, two over two, with pixel-rounded corners.
    static func dex(_ color: Color) -> some View {
        glyph("M1 0h2v1h1v2h-1v1h-2v-1h-1v-2h1zM7 0h2v1h1v2h-1v1h-2v-1h-1v-2h1zM1 6h2v1h1v2h-1v1h-2v-1h-1v-2h1zM7 6h2v1h1v2h-1v1h-2v-1h-1v-2h1z", 10, 10, color)
    }

    static func settings(_ color: Color) -> some View {
        glyph("M4 0h3v2h1v-1h2v2h-1v1h2v3h-2v1h1v2h-2v-1h-1v2h-3v-2h-1v1h-2v-2h1v-1h-2v-3h2v-1h-1v-2h2v1h1zM4 4v3h3v-3z",
              11, 11, color)
    }
}

#if DEBUG
// Export the actual SwiftUI panels on a phone, using fictional activity only.
// Transparent layers let the onboarding film separate the HUD at the reveal.
extension HomeV3Screen {
    @MainActor static func captureDemoLayers() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: "lab-footage")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save<V: View>(_ view: V, _ name: String, height: CGFloat) {
            let renderer = ImageRenderer(content: view.frame(width: 390, height: height, alignment: .topLeading)
                .environment(\.colorScheme, .dark).environment(\.locale, Locale(identifier: "en_US")))
            renderer.scale = 2
            try? renderer.uiImage?.pngData()?.write(to: folder.appending(path: name + ".png"))
        }
        let records = (0...30).map { n in
            DailyStepRecord(day: Calendar.current.date(byAdding: .day, value: -n, to: Date())!,
                            steps: n == 0 ? 5000 : 3700 + (n * 1357) % 4400)
        }
        save(ActivityCalendarCard(monthOffset: .constant(0), records: records, dailyGoal: 5000,
            discoveryEvents: [], historyDefaults: .standard, importedHistoryRange: nil,
            distanceUnit: .miles, currentStreak: 3).padding(.horizontal, 16), "calendar", height: 620)
        for name in ["Glitchlet Egg", "Glitchlet", "Ampaw Egg", "Ampaw"] {
            let egg = name.hasSuffix(" Egg")
            let stage = CreatureStage(familyID: "demo", name: name, imageKey: name, stage: egg ? 0 : 1,
                                      types: [], description: "")
            guard let placement = HomeV3.placement(for: stage) else { continue }
            let p = placement.palette
            for index in 0...30 {
                let fraction = Double(index) / 30
                let steps = (egg ? 2200 : 4200) + Int(800 * fraction)
                let home = HomeV3Screen(placement: placement, stage: stage, greeting: "Good morning",
                    playerName: "Kai", streak: 3, friendsReadout: nil, records: records, dailyGoal: 5000,
                    progress: 0.52 + 0.48 * fraction, stepsRemaining: 800 - Int(800 * fraction),
                    nextMilestone: egg ? .hatch : .evolve, isSyncingSteps: false, isEvolutionLocked: false,
                    uncountedSteps: 0, showStepsRemaining: false, animationEnergy: 0, steps: Double(steps),
                    distanceKilometers: Double(steps) * 0.00076, distanceUnit: .miles,
                    calories: steps / 25, activeMinutes: steps / 105, animates: false,
                    onStreakTap: {}, onFriendsTap: {}, onWeekTap: {}, onCreatureTap: {}, onEXPBadgeTap: {})
                let key = HomeV3.key(name)
                if index == 0 {
                    save(ZStack(alignment: .topLeading) {
                        home.header(1, p)
                        home.week(1, p)
                    }.foregroundStyle(p.cream), key + "-top", height: 162)
                }
                save(ZStack(alignment: .topLeading) {
                    home.nameAndEXP(1, p)
                    home.todayPanel(1, p)
                    home.metricCards(1, p)
                }.offset(y: -430).foregroundStyle(p.cream), key + "-\(index)", height: 320)
                await Task.yield()
            }
        }
    }
}
#endif

// MARK: - Habitat milestones

/// A committed milestone and the exact staging of its transparent animation.
struct HabitatMilestone: Identifiable {
    var id: UUID { event.id }
    let event: CreatureDiscoveryEvent
    let before: CreatureStage
    let after: CreatureStage
    let placement: HomeV3.Placement
    let clip: HomeV3Manifest.Clip
    let url: URL

    init?(_ event: CreatureDiscoveryEvent, catalog: CreatureCatalog) {
        let target = event.creatureStage
        guard event.kind == .hatch || event.kind == .evolution,
              let family = catalog.family(id: event.familyID),
              let source = family.stages.first(where: { $0.stage == target.stage - 1 }),
              let placement = HomeV3.placement(for: target),
              HomeV3.placement(for: source) != nil, let manifest = HomeV3.manifest else { return nil }
        let key = event.kind == .hatch ? HomeV3.key(target.name) + "-hatch"
            : HomeV3.key(source.name) + "-" + HomeV3.key(target.name) + "-evo"
        guard let clip = manifest.transitions[key] else { return nil }
        self.event = event
        before = source
        after = target
        self.placement = placement
        self.clip = clip
        url = manifest.baseURL.appending(path: clip.clip)
    }
}

extension AppStore {
    /// The creature Home shows: a playing reveal's, else the one before a
    /// pending hatch or evolution, else the current companion. The tab bar
    /// takes its colours from the same creature, so the two always match.
    func homeDisplayStage(_ presentation: HabitatPresentation) -> CreatureStage {
        if let stage = presentation.stage { return stage }
        guard let event = pendingLifecycleEvents.first,
              event.kind == .hatch || event.kind == .evolution,
              let family = catalog.families.first(where: { $0.id == event.familyID }),
              let previous = family.stages.filter({ $0.stage < event.stage }).max(by: { $0.stage < $1.stage })
        else { return currentStage }
        return previous
    }
}

struct HabitatPresentation: Equatable {
    var stage: CreatureStage?
    var charging = false
    var hidingSprite = false
    var scattered = false
    /// Debug footage only: steps and EXP shown in place of the real ones.
    var demoSteps: Double? = nil
    var demoProgress: Double? = nil
}

private struct HabitatPresentationKey: EnvironmentKey {
    static let defaultValue = HabitatPresentation()
}

extension EnvironmentValues {
    var habitatPresentation: HabitatPresentation {
        get { self[HabitatPresentationKey.self] }
        set { self[HabitatPresentationKey.self] = newValue }
    }
}

private struct HabitatPiece: ViewModifier {
    @Environment(\.habitatPresentation) private var presentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let x: CGFloat
    let y: CGFloat
    let angle: Double

    func body(content: Content) -> some View {
        let away = presentation.scattered
        let moving = away && !reduceMotion
        content
            .scaleEffect(moving ? 1.22 : 1)
            .rotationEffect(.degrees(moving ? angle : 0))
            .offset(x: moving ? x : 0, y: moving ? y : 0)
            .opacity(away ? 0 : 1)
            .animation(reduceMotion ? nil : away
                ? .timingCurve(0.08, 0.9, 0.22, 1, duration: 0.58)
                : .timingCurve(0.16, 1, 0.3, 1, duration: 0.58), value: away)
    }
}

extension View {
    func habitatPiece(_ x: CGFloat, _ y: CGFloat, _ angle: Double) -> some View {
        modifier(HabitatPiece(x: x, y: y, angle: angle))
    }
}

/// Home keeps its real habitat and controls mounted. A replay supplies only
/// the specimen's own habitat, without borrowing the active companion's HUD.
struct HabitatReveal: View {
    enum Origin { case home, dex, workout }
    let milestone: HabitatMilestone
    let origin: Origin
    var updateHome: (HabitatPresentation) -> Void = { _ in }
    let finish: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var systemStill
    @Environment(\.scenePhase) private var phase
    @State private var playing = false
    @State private var struck = false
    @State private var settled = false
    @State private var returning = false
    @State private var entry = false
    @State private var idleReady = false
    @State private var flash = false
    @State private var punch = false
    @State private var headline = false
    @State private var card = false
    @State private var details = false
    @State private var buttons = false

    private var still: Bool { systemStill || store.reduceMotion }
    private var palette: HomeV3Palette { milestone.placement.palette }
    private var target: CreatureStage { milestone.after }
    private var returnLabel: String {
        switch origin {
        case .home: String(localized: "Return Home")
        case .dex: String(localized: "Back to entry")
        case .workout: String(localized: "Back to workout")
        }
    }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                stage(size: proxy.size)
            }.ignoresSafeArea()
            if settled && !returning {
                celebration
            }
            if !settled && origin != .home {
                VStack {
                    HStack {
                        Spacer()
                        Button(action: close) {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                                .background(palette.ink.opacity(0.84), in: Circle())
                        }.foregroundStyle(palette.cream).accessibilityLabel("Close")
                    }
                    Spacer()
                }.padding(.horizontal)
            }
        }
        .accessibilityAddTraits(.isModal)
        .interactiveDismissDisabled()
        .fullScreenCover(isPresented: $entry, onDismiss: close) {
            CreatureDetailView(stage: target, isLocked: false, revealAfterScan: true)
                .environment(store)
        }
        .onChange(of: still, initial: true) { _, reduced in if reduced { settle() } }
        .task(id: phase) {
            guard phase == .active else { return }
            // Never strand a celebration behind missing or corrupt artwork.
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled, !settled, !returning else { return }
            settle()
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: PerfBenchmark.habitatCommand)) { note in
            guard PerfProbe.mode == "habitat", settled else { return }
            if note.object as? String == "close" { close() }
            if note.object as? String == "entry" { entry = true }
        }
        #endif
        .task(id: returning) {
            guard returning else { return }
            if origin == .home && !still { try? await Task.sleep(for: .milliseconds(600)) }
            if !Task.isCancelled { finish() }
        }
    }

    // MARK: Celebration

    private var isHatch: Bool { milestone.event.kind == .hatch }

    /// A headline over the habitat; under the creature, the path it took, its
    /// name on a banner, its types and dex line, then the way onward.
    private var celebration: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text(isHatch ? String(localized: "IT HATCHED!") : String(localized: "EVOLUTION!"))
                    .font(HomeV3Font.jersey(58)).tracking(2)
                    .foregroundStyle(palette.lime)
                    .shadow(color: palette.ink, radius: 0, x: 0, y: 4)
                    .shadow(color: palette.lime.opacity(0.45), radius: 18)
                    .scaleEffect(headline || still ? 1 : 1.6)
                    .opacity(headline || still ? 1 : 0)
                Text(isHatch ? String(localized: "A new Nanobeast joined your team")
                             : String(localized: "\(milestone.before.name) evolved into \(target.name)"))
                    .font(HomeV3Font.jersey(22))
                    .foregroundStyle(palette.cream)
                    .shadow(color: palette.ink.opacity(0.9), radius: 0, x: 0, y: 2)
                    .multilineTextAlignment(.center)
                    .opacity(headline || still ? 1 : 0)
            }
            .padding(.top, 18).padding(.horizontal, 24)

            Spacer(minLength: 0)

            VStack(spacing: 12) {
                // Where it came from: before ›› after.
                HStack(spacing: 10) {
                    CreatureArtworkView(stage: milestone.before).frame(width: 34, height: 34)
                    Text("››").font(HomeV3Font.jersey(26)).foregroundStyle(palette.lime)
                    CreatureArtworkView(stage: target).frame(width: 34, height: 34)
                }
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(palette.ink.opacity(0.7), in: Capsule())
                .overlay(Capsule().strokeBorder(palette.outline.opacity(0.6), lineWidth: 1))
                .opacity(card || still ? 1 : 0)

                ZStack {
                    PixelRibbon().fill(palette.expFill)
                        .frame(height: 50).padding(.horizontal, -26).offset(y: 9)
                    PixelRect(cornerRadius: 6).fill(palette.lime)
                    PixelRect(cornerRadius: 6).strokeBorder(palette.ink.opacity(0.35), lineWidth: 2)
                    Text(target.name.uppercased())
                        .font(HomeV3Font.jersey(46)).tracking(2).foregroundStyle(palette.pillInk)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 22)
                }
                .frame(height: 62).fixedSize(horizontal: true, vertical: false)
                .scaleEffect(card || still ? 1 : 0.4)
                .opacity(card || still ? 1 : 0)

                HStack(spacing: 8) {
                    ForEach(target.types, id: \.self) { type in
                        Text(type.uppercased()).font(HomeV3Font.tiny(12)).tracking(1)
                            .foregroundStyle(palette.cream)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(palette.ink.opacity(0.75), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.outline, lineWidth: 1))
                    }
                    Text(String(localized: "STAGE \(target.stage)")).font(HomeV3Font.tiny(12)).tracking(1)
                        .foregroundStyle(palette.label).padding(.leading, 4)
                }
                .opacity(details || still ? 1 : 0).offset(y: details || still ? 0 : 10)

                if !target.description.isEmpty {
                    Text(target.description)
                        .font(HomeV3Font.jersey(20)).foregroundStyle(palette.soft)
                        .multilineTextAlignment(.center).lineLimit(2)
                        .padding(.horizontal, 12)
                        .opacity(details || still ? 1 : 0).offset(y: details || still ? 0 : 10)
                }

                VStack(spacing: 4) {
                    if origin != .dex {
                        Button { entry = true } label: {
                            Text("View in Dex").font(HomeV3Font.jersey(26))
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .foregroundStyle(palette.pillInk)
                                .background(palette.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .background(palette.expFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous).offset(y: 5))
                                .contentShape(Rectangle())
                        }
                    }
                    Button(action: close) {
                        Text(returnLabel).font(HomeV3Font.jersey(22))
                            .foregroundStyle(palette.cream.opacity(0.85))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .contentShape(Rectangle())
                    }
                }
                .padding(.top, 8)
                .opacity(buttons || still ? 1 : 0)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 22).padding(.bottom, 4)
        }
        .task {
            guard !still else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.62)) { headline = true }
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { card = true }
            try? await Task.sleep(for: .milliseconds(180))
            withAnimation(.easeOut(duration: 0.3)) { details = true }
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.easeOut(duration: 0.3)) { buttons = true }
        }
        .transition(.opacity)
    }

    // MARK: Stage

    /// Everything stands where Home draws the creature: the same feet line,
    /// so the clip and the new idle land on the habitat's platform.
    private func stage(size: CGSize) -> some View {
        let s = size.width / 390
        let c = milestone.placement.creature
        let feet = (414 + (c.offsetY ?? 0)) * s
        let side = (milestone.clip.size ?? 365) * s
        let ff = milestone.clip.ff ?? 0.84
        let center = feet - side * (ff - 0.5)
        let idle = c.size * s
        let idleCenter = CGPoint(x: 195 * s - idle * c.centerX + idle / 2,
                                 y: feet - idle * c.footFraction + idle / 2)
        return ZStack {
            if origin != .home {
                HomeV3Backdrop(placement: milestone.placement, scale: s, animates: !still)
                    .frame(width: size.width, height: max(size.height, 844 * s))
                    .position(x: size.width / 2, y: max(size.height, 844 * s) / 2)
                if !playing && !settled, let before = HomeV3.placement(for: milestone.before) {
                    let b = before.creature
                    let bSize = b.size * s
                    CreatureArtworkView(stage: milestone.before).frame(width: bSize, height: bSize)
                        .position(x: 195 * s - bSize * b.centerX + bSize / 2,
                                  y: (414 + (b.offsetY ?? 0)) * s - bSize * b.footFraction + bSize / 2)
                }
            }
            // Only the lower screen darkens, behind the card; the platform stays lit.
            LinearGradient(stops: [.init(color: .clear, location: 0.55),
                                   .init(color: palette.ink.opacity(0.92), location: 0.8),
                                   .init(color: palette.ink, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .opacity(settled && !returning ? 1 : 0)
                .animation(.easeOut(duration: 0.35), value: settled)
            if !settled && !still && !returning {
                HabitatReel(milestone: milestone, active: phase == .active,
                            started: start, impact: impact, ended: settle)
                    .frame(width: side, height: side)
                    // Matches Home's size before the blast and the new form's after it.
                    .scaleEffect((struck ? milestone.clip.endScale ?? 1 : milestone.clip.startScale ?? 1)
                                 * (punch ? 1.06 : 1), anchor: UnitPoint(x: 0.5, y: ff))
                    .position(x: size.width / 2, y: center)
            }
            if settled && !returning {
                ZStack {
                    CreatureArtworkView(stage: target).opacity(idleReady || still ? 0 : 1)
                    if !still {
                        RemoteAnimatedWebPView(url: milestone.placement.idleURL, isPlaying: phase == .active,
                                               pixelated: true, playbackRate: 1.5) { idleReady = $0 }
                    } else {
                        CreatureArtworkView(stage: target)
                    }
                }
                .frame(width: idle, height: idle)
                .position(idleCenter)
            }
            Color.white.opacity(flash ? 0.55 : 0)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .allowsHitTesting(false)
    }

    private func start() {
        guard !settled, !returning else { return }
        PerfProbe.mark("habitat.started")
        playing = true
        updateHome(.init(stage: milestone.before, charging: true, hidingSprite: true))
    }

    private func impact() {
        guard !struck, !returning else { return }
        PerfProbe.mark("habitat.impact")
        if still { struck = true; return }
        if store.hapticsEnabled { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
        flash = true
        withAnimation(.easeOut(duration: 0.32)) { flash = false }
        struck = true
        withAnimation(.spring(response: 0.18, dampingFraction: 0.4)) { punch = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { punch = false }
        }
        updateHome(.init(stage: milestone.before, charging: true, hidingSprite: true, scattered: true))
    }

    private func settle() {
        guard !settled, !returning else { return }
        PerfProbe.mark("habitat.settled")
        impact()
        updateHome(.init(stage: target, hidingSprite: true, scattered: !still))
        withAnimation(still ? nil : .easeOut(duration: 0.24)) { settled = true }
    }

    private func close() {
        guard !returning else { return }
        updateHome(.init(stage: target))
        withAnimation(still ? nil : .easeOut(duration: 0.2)) { returning = true }
    }
}

extension Notification.Name {
    /// Opens Stats scrolled to the badges.
    static let nanoShowBadges = Notification.Name("nanobeasts.show-badges")
    static let nanoScrollToBadges = Notification.Name("nanobeasts.scroll-to-badges")
}

/// A banner's tails: a bar with a V notch cut into each end.
struct PixelRibbon: Shape {
    func path(in r: CGRect) -> Path {
        let n: CGFloat = 14
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - n, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + n, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// Synchronize the impact to the decoded frame, including slow devices and
/// app interruptions. The decoder retains a bounded window of frames.
private struct HabitatReel: UIViewRepresentable {
    let milestone: HabitatMilestone
    let active: Bool
    let started: () -> Void
    let impact: () -> Void
    let ended: () -> Void

    final class Coordinator {
        var load: Task<Void, Never>?
        var player: SDAnimatedImagePlayer?
        var active = false
        var finished = false
        var didImpact = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.layer.magnificationFilter = .nearest
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        let owner = context.coordinator
        owner.active = active
        owner.load = Task { @MainActor [weak view] in
            let data = try? await R2ArtworkCache.shared.data(for: milestone.url)
            guard !Task.isCancelled, let view else { return }
            guard let data, let image = SDAnimatedImage(data: data),
                  let player = SDAnimatedImagePlayer(provider: image) else { ended(); return }
            let trigger = milestone.clip.blastAt ?? milestone.clip.seconds * 0.53
            var elapsed = 0.0
            var hit = 0
            for i in 0..<player.totalFrameCount {
                elapsed += image.animatedImageDuration(at: i)
                hit = Int(i)
                if elapsed >= trigger { break }
            }
            owner.player = player
            player.maxBufferSize = 20 * 1024 * 1024
            player.totalLoopCount = 1
            player.animationFrameHandler = { [weak view, weak owner] index, frame in
                guard let owner, !owner.finished else { return }
                view?.image = frame
                if Int(index) >= hit && !owner.didImpact { owner.didImpact = true; impact() }
            }
            player.animationLoopHandler = { [weak owner] _ in
                guard let owner, !owner.finished else { return }
                owner.finished = true
                ended()
            }
            view.image = image
            started()
            if owner.active { player.startPlaying() }
        }
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        let owner = context.coordinator
        guard active != owner.active, !owner.finished else { return }
        owner.active = active
        if active { owner.player?.startPlaying() } else { owner.player?.pausePlaying() }
    }

    static func dismantleUIView(_ view: UIImageView, coordinator: Coordinator) {
        coordinator.finished = true
        coordinator.load?.cancel()
        coordinator.player?.stopPlaying()
        coordinator.player = nil
    }
}
