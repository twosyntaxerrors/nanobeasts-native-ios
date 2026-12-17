import Darwin
import MapKit
import QuartzCore
import SwiftUI
import SDWebImage
import SpriteKit
import UIKit

/// Development-only performance probes. Every call is a no-op unless a Debug
/// build is launched with NANOBEASTS_PERF set, for example:
///
///     xcrun devicectl device process launch --console --terminate-existing \
///         -e '{"NANOBEASTS_PERF":"full"}' --device <id> com.twosyntaxerrors.nanobeasts.native
///
/// `launch` records the launch milestones and exits; `full` also opens each
/// tab, scrolls every screen at a fixed speed, opens the workout log, and exits.
/// Results print as `[PERF] {json}` lines.
enum PerfProbe {
#if DEBUG
    static let mode = ProcessInfo.processInfo.environment["NANOBEASTS_PERF"]
    static let updateReel = mode == "habitat" && ProcessInfo.processInfo.environment["NANOBEASTS_UPDATE_REEL"] == "1"
    static let streetTake = updateReel && ProcessInfo.processInfo.environment["NANOBEASTS_EMPTY_MAP"] == "1"
        && ProcessInfo.processInfo.environment["NANOBEASTS_STEADY_MAP"] == "1"
    static let menuReel = updateReel && ProcessInfo.processInfo.environment["NANOBEASTS_MENU_REEL"] == "1"
    @MainActor static var reelForm: Int?
    @MainActor static var reelFighter: String?
#endif

    static var isEnabled: Bool {
#if DEBUG
        mode != nil
#else
        false
#endif
    }

    @inline(__always)
    static func mark(_ name: @autoclosure () -> String) {
#if DEBUG
        guard isEnabled else { return }
        if mode == "profile", Thread.isMainThread { PerfMainThreadSampler.shared.start() }
        PerfLog.shared.write(["event": "mark", "name": name(), "ms": PerfLog.msSinceProcessStart()])
#endif
    }

    /// A content load finishing: how long it took and where it came from.
    @inline(__always)
    static func load(_ kind: String, ms: Double, source: @autoclosure () -> String) {
#if DEBUG
        guard isEnabled else { return }
        PerfLog.shared.write(["event": "load", "name": kind, "dur": PerfLog.round(ms),
                              "source": source(), "ms": PerfLog.msSinceProcessStart()])
#endif
    }

    /// Times work on the calling thread.
    @inline(__always)
    static func measure<T>(_ name: @autoclosure () -> String, _ body: () throws -> T) rethrows -> T {
#if DEBUG
        guard isEnabled else { return try body() }
        let start = CACurrentMediaTime()
        defer {
            PerfLog.shared.write(["event": "span", "name": name(),
                                  "dur": PerfLog.round((CACurrentMediaTime() - start) * 1000),
                                  "main": Thread.isMainThread])
        }
#endif
        return try body()
    }
}

#if DEBUG
final class PerfLog: @unchecked Sendable {
    static let shared = PerfLog()
    private let lock = NSLock()

    /// Wall-clock time the kernel started this process.
    static let processStart: TimeInterval = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else {
            return Date().timeIntervalSince1970
        }
        let start = info.kp_proc.p_un.__p_starttime
        return TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000
    }()

    static func msSinceProcessStart() -> Double {
        round((Date().timeIntervalSince1970 - processStart) * 1000)
    }

    static func round(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    func write(_ fields: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else { return }
        lock.lock()
        print("[PERF] \(line)")
        fflush(stdout)
        lock.unlock()
    }
}

/// Every display refresh while the benchmark runs. A late callback means the
/// main thread missed that frame.
@MainActor
final class PerfFrameClock: NSObject {
    private var link: CADisplayLink?
    private(set) var ticks: [CFTimeInterval] = []
    private var waiters: [CheckedContinuation<CFTimeInterval, Never>] = []
    var onTick: ((CFTimeInterval) -> Void)?

    var frameBudget: CFTimeInterval {
        1.0 / Double(max(UIScreen.main.maximumFramesPerSecond, 60))
    }

    func start() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        ticks.append(now)
        onTick?(now)
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: now) }
    }

    func nextFrame() async -> CFTimeInterval {
        await withCheckedContinuation { waiters.append($0) }
    }

    func sleep(_ seconds: Double) async {
        try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
    }

    /// Frame pacing between two moments: missed frames and their cost.
    func stats(from start: CFTimeInterval, to end: CFTimeInterval) -> [String: Any] {
        let window = ticks.filter { $0 >= start && $0 <= end }
        let intervals = zip(window.dropFirst(), window).map { $0 - $1 }
        let budget = frameBudget
        let late = intervals.filter { $0 > budget * 1.5 }
        let hitchTime = late.reduce(0) { $0 + ($1 - budget) }
        let duration = max(end - start, 0.001)
        return [
            "frames": intervals.count,
            "hitches": late.count,
            "hitchMs": PerfLog.round(hitchTime * 1000),
            "hitchMsPerSec": PerfLog.round(hitchTime * 1000 / duration),
            "worstMs": PerfLog.round((intervals.max() ?? 0) * 1000),
            "seconds": PerfLog.round(duration),
        ]
    }
}

@MainActor
final class PerfBenchmark {
    static let shared = PerfBenchmark()
    static let habitatCommand = Notification.Name("nanobeasts.perf.habitat")
    static let hubSectionRequest = Notification.Name("nanobeasts.perf.hub-section")

    private let clock = PerfFrameClock()
    private var host: PerfHost?
    private var started = false
    private var tourStarted = false
    private var firstFrameLogged = false
    private var launchFirstFrame: CFTimeInterval?
    private var windows: [(label: String, start: CFTimeInterval, end: CFTimeInterval)] = []

    func rootAppeared(host: PerfHost) {
        self.host = host
        guard PerfProbe.isEnabled, !started else { return }
        started = true
        PerfProbe.mark("root.appear")
        clock.onTick = { [weak self] now in
            guard let self, !self.firstFrameLogged else { return }
            self.firstFrameLogged = true
            self.launchFirstFrame = now
            PerfProbe.mark("first.frame")
        }
        clock.start()
    }

    /// Home is on screen and usable: subscription resolved and splash gone.
    func interactive() {
        guard PerfProbe.isEnabled, started, !tourStarted else { return }
        tourStarted = true
        PerfProbe.mark("interactive")
        Task { @MainActor in
            let readyAt = CACurrentMediaTime()
            let launchFirstFrame = launchFirstFrame ?? readyAt
            await clock.sleep(4)
            log("launch.frames", clock.stats(from: launchFirstFrame, to: readyAt))
            log("launch.settle", clock.stats(from: readyAt, to: CACurrentMediaTime()))
            // Throttling or Low Power Mode slows every step; record them so
            // runs on a hot or power-saving phone are not mistaken for regressions.
            log("device", ["thermal": ProcessInfo.processInfo.thermalState.rawValue,
                           "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled,
                           "refreshHz": UIScreen.main.maximumFramesPerSecond])
            windows.append(("launch", 0, readyAt))
            windows.append(("launch.settle", readyAt, CACurrentMediaTime()))
            if PerfProbe.mode == "habitat" {
                if PerfProbe.updateReel, ProcessInfo.processInfo.environment["NANOBEASTS_EMPTY_MAP"] == "1", let host {
                    if await ScreenReel.shared.start(PerfProbe.streetTake ? "street-steady" : "street-empty") {
                        host.showWorkouts(true)
                        await clock.sleep(PerfProbe.streetTake ? 32 : 25)
                        await ScreenReel.shared.stop()
                        host.showWorkouts(false)
                    }
                } else if let reel = ProcessInfo.processInfo.environment["NANOBEASTS_REEL"] {
                    await recordHabitatReel(reel.split(separator: ",").map(String.init))
                } else {
                    await captureScreens()
                }
            }
            if PerfProbe.mode == "footage" { await HomeV3Screen.captureDemoLayers() }
            if PerfProbe.mode == "scroll", let host {
                for tab in [AppTab.stats, .dex] {
                    await switchTab(tab, label: "tab.first.\(tab)", host: host)
                    await scroll("scroll.\(tab)")
                    await scroll("repeat.\(tab)", speed: 4_200)
                }
                await captureScreens()
            }
            if PerfProbe.mode == "full" || PerfProbe.mode == "profile" { await runFullTour() }
            if PerfProbe.mode == "snap" || PerfProbe.mode == "modes" || PerfProbe.mode == "tourreel" || PerfProbe.mode == "labpreview" { await captureScreens() }
            if PerfProbe.mode == "anim" { await runAnimationPlayback() }
            if PerfProbe.mode == "recaptest" {
                host?.selectTab(.stats)
                await clock.sleep(60)
            }
            if PerfProbe.mode == "walkclip" { await previewWalkMap() }
            if PerfProbe.mode == "playhard" { await runPlayHard() }
            PerfProbe.mark("done")
            if PerfProbe.mode == "profile" {
                PerfMainThreadSampler.shared.stop()
                for window in windows {
                    PerfMainThreadSampler.shared.report(window.label, from: window.start, to: window.end)
                }
            }
            try? await Task.sleep(for: .milliseconds(300))
            exit(0)
        }
    }

    private func runFullTour() async {
        guard let host else { return }
        await scroll("scroll.home")

        for tab in [AppTab.stats, .dex, .settings, .lab] {
            await switchTab(tab, label: "tab.first.\(tab)", host: host)
            await scroll("scroll.\(tab)")
        }
        for tab in [AppTab.stats, .dex, .settings, .lab] {
            await switchTab(tab, label: "tab.again.\(tab)", host: host)
        }

        await measureTransition("workouts.open", settle: 1.5) { host.showWorkouts(true) }
        await measureTransition("workouts.history", settle: 1.5) {
            NotificationCenter.default.post(name: Self.hubSectionRequest, object: WorkoutHubSection.history)
        }
        await scroll("scroll.workoutHistory", speed: 3_000)
        await measureTransition("workouts.close", settle: 1.0) { host.showWorkouts(false) }
        await measureTransition("workouts.reopen", settle: 1.5) { host.showWorkouts(true) }
        await measureTransition("workouts.close2", settle: 1.0) { host.showWorkouts(false) }
    }

    /// Saves the screens these changes touch to tmp/perf-snaps, for before/after review.
    static let previewBadge = Notification.Name("PerfPreviewBadge")

    private func previewWalkMap() async {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        let map = MKMapView(frame: CGRect(x: 12, y: 135, width: 366, height: 246))
        let config = MKStandardMapConfiguration(elevationStyle: .flat)
        config.emphasisStyle = .muted
        map.preferredConfiguration = config
        map.overrideUserInterfaceStyle = .dark
        map.showsCompass = false
        map.pointOfInterestFilter = .excludingAll
        map.showsUserLocation = false
        let delegate = WorkoutTerritoryMap.Coordinator()
        map.delegate = delegate
        window.addSubview(map)
        let focus = CLLocationCoordinate2D(latitude: 40.7539, longitude: -73.9837)
        let home = WorkoutHexGrid.key(focus).district
        let overlay = WorkoutTerritoryOverlay()
        let accent = UIColor(red: 0.19, green: 0.98, blue: 0.77, alpha: 1)
        overlay.showsFog = true
        overlay.setAppearance(isDark: true, accent: accent, district: home)
        let center = MKMapPoint(focus)
        let units = MKMapPointsPerMeterAtLatitude(focus.latitude)
        func street(_ avenue: Double, _ block: Double) -> CLLocationCoordinate2D {
            let east = avenue * 273, north = block * 80
            return MKMapPoint(x: center.x + (east * 0.874 + north * 0.486) * units,
                              y: center.y + (east * 0.486 - north * 0.874) * units).coordinate
        }
        var paths: [[CLLocationCoordinate2D]] = []
        for i in -3...3 {
            let x = Double(i)+0.5
            paths.append([street(x,-7+Double(abs(i))),street(x,8-Double(abs(i)))])
        }
        for j in [-5,-4,-2,2,3,5,7] {
            paths.append([street(-2.5,Double(j)),street(2.5,Double(j))])
        }
        overlay.exploredRoutes = paths
        overlay.route = [street(-2.5,-3),street(-0.5,-3),street(-0.5,-1),street(0.5,-1),street(0.5,1),street(-0.5,1),street(-0.5,4),street(1.5,4)]
        map.addOverlay(overlay, level: .aboveRoads)
        func frame(_ phase: Double) {
            let t = (1 - cos(phase * .pi)) * 0.5
            let camera = MKMapCamera(lookingAtCenter: focus, fromDistance: 2950 - 2040*t, pitch: 8 + t * 49, heading: 4 + t * 32)
            map.setCamera(camera, animated: false)
        }
        frame(0)
        await clock.sleep(4)
        frame(1)
        await clock.sleep(3)
        frame(0)
        await clock.sleep(1.5)
        let folder = FileManager.default.temporaryDirectory.appending(path: "walk-clip")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let render = UIGraphicsImageRenderer(bounds: map.bounds, format: format)
        for i in 0...132 {
            frame(Double(i)/132)
            await clock.sleep(0.065)
            autoreleasepool {
                let capture = render.image { _ in map.drawHierarchy(in: map.bounds, afterScreenUpdates: true) }
                try? capture.jpegData(compressionQuality: 0.96)?.write(to: folder.appending(path: String(format: "%03d.jpg", i)))
            }
        }
        withExtendedLifetime(delegate) { map.delegate = nil; map.removeFromSuperview() }
    }

    private func captureScreens() async {
        guard let host else { return }
        func snap(_ name: String) async {
            await clock.sleep(1.2)
            guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let folder = FileManager.default.temporaryDirectory.appending(path: "perf-snaps")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? image.pngData()?.write(to: folder.appending(path: name + ".png"))
            PerfProbe.mark("snap.\(name)")
        }
        func scrollBy(_ points: CGFloat) {
            guard let scrollView = Self.mainScrollView() else { return }
            scrollView.contentOffset.y = min(scrollView.contentOffset.y + points,
                                             scrollView.contentSize.height - scrollView.bounds.height)
        }
        if PerfProbe.mode == "habitat" {
            func send(_ command: String) {
                NotificationCenter.default.post(name: Self.habitatCommand, object: command)
            }
            if ProcessInfo.processInfo.environment["NANOBEASTS_SNAP_BADGE"] == "1" {
                send("badge")
                for frame in 1...4 { await snap("badge-\(frame)") }
                return
            }
            for name in ["Ampaw", "Ampunch"] {
                send(name)
                for frame in 1...5 { await snap("habitat-\(name)-\(frame)") }
                await clock.sleep(1)
                send(name == "Ampaw" ? "close" : "entry")
                await snap("habitat-\(name)-after")
                await snap("habitat-\(name)-final")
            }
            return
        }
        if PerfProbe.mode == "scroll" {
            await snap("dex")
            host.selectTab(.stats)
            await snap("stats")
            scrollBy(560)
            await snap("trends")
            host.selectTab(.lab)
            await snap("home")
            host.showPlayHard(true)
            await snap("roster")
            scrollBy(340)
            await snap("team")
            return
        }
        if PerfProbe.mode == "labpreview" {
            await snap("journey-home")
            host.selectTab(.settings)
            await clock.sleep(1)
            if ProcessInfo.processInfo.environment["NANOBEASTS_REELS"] == "1" {
                await snap("reel-opening")
                await clock.sleep(2)
                for page in [1, 2, 8] {
                    NotificationCenter.default.post(name: RetroLabPreview.capturePage, object: page)
                    await snap("reel-\(page)")
                    if page == 1 || page == 8 {
                        await clock.sleep(2.6)
                        await snap("reel-end-\(page)")
                    }
                }
                return
            }
            for page in Array(0...13) + Array(16...27) {
                NotificationCenter.default.post(name: RetroLabPreview.capturePage, object: page)
                if page == 11 || page == 12 { await clock.sleep(3.4) }
                await snap("journey-\(page)")
                if page == 6 || page == 7 {
                    await clock.sleep(3)
                    await snap("journey-result-\(page)")
                }
            }
            return
        }
        if PerfProbe.mode == "tourreel" {
            guard await ScreenReel.shared.start("tour") else { return }
            await recordTour(host)
            await ScreenReel.shared.stop()
            return
        }
        if PerfProbe.mode == "modes" {
            host.showModeChooser(true)
            await snap("start-modes")
            await clock.sleep(0.65)
            host.showModeChooser(false)
            await clock.sleep(0.7)
            host.selectTab(.stats)
            await snap("start-calendar")
            scrollBy(10000)
            await snap("start-badges")
            NotificationCenter.default.post(name: Self.previewBadge, object: nil)
            await snap("start-spin")
            await snap("start-detail")
            return
        }
        // Home v3 streams its idle, poster and habitat video on first launch.
        await clock.sleep(8)
        await snap("home")
        host.selectTab(.dex); await snap("dex-top")
        scrollBy(1_400); await snap("dex-scrolled")
        host.selectTab(.stats); await snap("stats")
        host.selectTab(.lab)
        host.showWorkouts(true); await snap("workouts")
        NotificationCenter.default.post(name: Self.hubSectionRequest, object: WorkoutHubSection.history)
        await snap("history-top")
        scrollBy(700); await snap("history-month")
        scrollBy(6_000); await snap("history-older")
        host.showWorkouts(false)
        await clock.sleep(0.8)
    }

    /// Opens Swarm Mode; the run plays itself (see PlayHardScene's demo mode).
    /// Saves the screen and the scene every few seconds to tmp/playhard-snaps
    /// and logs frame pacing for each stretch. NANOBEASTS_PH_SPEED speeds the
    /// game clock up so a long run fits; NANOBEASTS_PH_SECONDS sets how long.
    private func recordTour(_ host: PerfHost) async {
        // Stats, Dex, the mode picker and the Swarm Mode roster, recorded as one take.
        func glide(_ points: CGFloat) async {
            guard let scrollView = Self.mainScrollView() else { return }
            let y = min(scrollView.contentOffset.y + points,
                        max(0, scrollView.contentSize.height - scrollView.bounds.height))
            UIView.animate(withDuration: 1.1, delay: 0, options: [.curveEaseInOut]) {
                scrollView.contentOffset.y = y
            }
            await clock.sleep(1.6)
        }
        await clock.sleep(1.5)
        await clock.sleep(1.0)
        NotificationCenter.default.post(name: .nanoShowBadges, object: nil)
        await clock.sleep(3.4)
        Self.mainScrollView()?.setContentOffset(.zero, animated: true)
        await clock.sleep(2.0)
        await glide(520)
        PerfProbe.mark("reel.dex")
        host.selectTab(.dex); await clock.sleep(1.4)
        if PerfProbe.updateReel {
            NotificationCenter.default.post(name: Self.habitatCommand, object: "dex-found")
            await clock.sleep(0.7)
            await glide(370)
            for command in ["dex-first", "dex-second"] {
                NotificationCenter.default.post(name: Self.habitatCommand, object: command)
                await clock.sleep(4.5)
                NotificationCenter.default.post(name: Self.habitatCommand, object: "dex-close")
                await clock.sleep(1)
            }
        } else {
            await glide(600); await glide(600)
        }
        host.selectTab(.lab); await clock.sleep(1.8)
        PerfProbe.mark("reel.modes")
        host.showModeChooser(true); await clock.sleep(4.5)
        host.showModeChooser(false); await clock.sleep(0.8)
        if PerfProbe.menuReel { return }
        if PerfProbe.updateReel {
            PerfProbe.mark("reel.walk")
            host.showWorkouts(true)
            await clock.sleep(16)
            host.showWorkouts(false)
            await clock.sleep(1.5)
        }
        PerfProbe.mark("reel.roster")
        host.showPlayHard(true); await clock.sleep(4)
    }

    private func runPlayHard() async {
        guard let host else { return }
        host.showPlayHard(true)
        await clock.sleep(3)
        if let seconds = ProcessInfo.processInfo.environment["NANOBEASTS_PH_REEL"].flatMap(Double.init) {
            guard await ScreenReel.shared.start("swarm") else { return }
            try? await Task.sleep(for: .seconds(seconds))
            await ScreenReel.shared.stop()
            return
        }
        if let warmup = ProcessInfo.processInfo.environment["NANOBEASTS_PH_CAPTURE"].flatMap(Double.init) {
            await clock.sleep(warmup)
            let target = FileManager.default.temporaryDirectory.appending(path: "swarm-frames")
            try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            var views = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).map { $0 as UIView }
            while let view = views.popLast() {
                if let scene = (view as? SKView)?.scene as? PlayHardScene {
                    scene.beginRecording()
                    for _ in 0..<600 where scene.recordingPreview { await clock.sleep(0.1) }
                    PerfProbe.mark("captured.\(scene.captureIndex)")
                    return
                }
                views.append(contentsOf: view.subviews)
            }
            return
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "playhard-snaps")
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let total = Double(ProcessInfo.processInfo.environment["NANOBEASTS_PH_SECONDS"] ?? "") ?? 60
        let every = Double(ProcessInfo.processInfo.environment["NANOBEASTS_PH_EVERY"] ?? "") ?? 6
        var elapsed = 0.0
        var index = 0
        while elapsed < total {
            let start = CACurrentMediaTime()
            await clock.sleep(every)
            elapsed += every
            log("playhard.\(index)", clock.stats(from: start, to: CACurrentMediaTime()))
            guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows).first(where: \.isKeyWindow) else { continue }
            let name = String(format: "%02d", index)
            let screen = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            try? screen.pngData()?.write(to: folder.appending(path: "\(name)-screen.png"))
            var stack: [UIView] = [window]
            while let view = stack.popLast() {
                if let skView = view as? SKView, let scene = skView.scene,
                   let texture = skView.texture(from: scene) {
                    try? UIImage(cgImage: texture.cgImage()).pngData()?.write(to: folder.appending(path: "\(name)-scene.png"))
                    break
                }
                stack.append(contentsOf: view.subviews)
            }
            index += 1
        }
    }

    private func switchTab(_ tab: AppTab, label: String, host: PerfHost) async {
        await measureTransition(label, settle: 1.5) { host.selectTab(tab) }
    }

    /// Time until the main thread renders the change, plus frame pacing while
    /// the destination finishes loading.
    private func measureTransition(_ label: String, settle: Double, _ change: () -> Void) async {
        _ = await clock.nextFrame()
        let start = CACurrentMediaTime()
        change()
        let firstFrame = await clock.nextFrame()
        await clock.sleep(settle)
        let end = CACurrentMediaTime()
        var fields = clock.stats(from: start, to: end)
        fields["latencyMs"] = PerfLog.round((firstFrame - start) * 1000)
        log(label, fields)
        windows.append((label, start, end))
    }

    /// Scrolls the screen's main scroll view to the end and back at a fixed speed.
    private func scroll(_ label: String, speed: CGFloat = 2_400) async {
        guard let scrollView = Self.mainScrollView() else {
            log(label, ["error": "no scroll view"])
            return
        }
        let top = -scrollView.adjustedContentInset.top
        func bottom() -> CGFloat {
            max(scrollView.contentSize.height + scrollView.adjustedContentInset.bottom
                    - scrollView.bounds.height, top)
        }
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: top), animated: false)
        await clock.sleep(0.3)

        var previous = await clock.nextFrame()
        let start = previous
        var y = top
        var distance: CGFloat = 0
        for direction in [CGFloat(1), -1] {
            while true {
                let now = await clock.nextFrame()
                let step = speed * CGFloat(now - previous)
                previous = now
                let target = direction > 0 ? bottom() : top
                y = direction > 0 ? min(y + step, target) : max(y - step, target)
                distance += step
                scrollView.contentOffset.y = y
                if y == target || now - start > 30 { break }
            }
        }
        var fields = clock.stats(from: start, to: previous)
        windows.append((label, start, previous))
        fields["points"] = Int(distance)
        fields["contentHeight"] = Int(scrollView.contentSize.height)
        log(label, fields)
        await clock.sleep(0.4)
    }

    /// Creature playback: how often each animation actually shows its next
    /// frame on time while Home runs underneath. A hold longer than the frame's
    /// own duration plus one refresh is a visible stutter.
    private func runAnimationPlayback() async {
        // Remote files as shipped, plus any candidates copied into tmp/anim-test
        // with `devicectl device copy to` (played from disk, same decoder path).
        let base = "https://assets.nanobeasts.app/images/"
        var cases: [(String, URL)] = [
            ("flarva.wan", URL(string: base + "idle-animations-optimized/flarva-idle-animation.webp")!),
            ("dremir.v1", URL(string: base + "expanded-roster-v1/dremir-idle.webp")!),
            ("dremir.v2", URL(string: base + "expanded-roster-v1/idle-v2/dremir-idle.webp")!),
        ]
        let folder = FileManager.default.temporaryDirectory.appending(path: "anim-test")
        let local = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "webp" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        cases += local.map { ("file." + $0.deletingPathExtension().lastPathComponent, $0) }
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        // Leave Home so its own creature stops and does not share a decoder
        // with the cases below.
        host?.selectTab(.settings)
        await clock.sleep(1.5)
        // "single": one view. "pair": a second view of the same creature that
        // started 1.3 s later, as when a creature is on screen twice. Both share
        // one SDAnimatedImage decoder and frame pool.
        for (name, url) in cases {
            for mode in ["single", "pair"] {
                await measurePlayback("anim.\(name).\(mode)", url: url, paired: mode == "pair", in: window)
            }
        }
    }

    private func measurePlayback(_ label: String, url: URL, paired: Bool, in window: UIWindow) async {
        func makeView(x: CGFloat) -> SDAnimatedImageView {
            let view = SDAnimatedImageView(frame: CGRect(x: x, y: 120, width: 180, height: 180))
            view.backgroundColor = UIColor.black.withAlphaComponent(0.6)
            view.contentMode = .scaleAspectFit
            view.shouldIncrementalLoad = false
            window.addSubview(view)
            return view
        }
        func load(_ view: SDAnimatedImageView) async -> Bool {
            await withCheckedContinuation { done in
                view.sd_setImage(with: url, placeholderImage: nil, options: [.retryFailed, .highPriority]) { image, error, _, _ in
                    done.resume(returning: image != nil && error == nil)
                }
            }
        }
        let view = makeView(x: window.bounds.midX - 190)
        let loadStart = CACurrentMediaTime()
        guard await load(view), let image = view.image as? SDAnimatedImage else {
            log(label, ["error": "load failed"]); view.removeFromSuperview(); return
        }
        let loadMs = (CACurrentMediaTime() - loadStart) * 1000
        view.startAnimating()
        var second: SDAnimatedImageView?
        if paired {
            await clock.sleep(1.3)
            let other = makeView(x: window.bounds.midX + 10)
            if await load(other) { other.startAnimating() }
            second = other
        }
        await clock.sleep(5) // first loop decodes; measure steady playback after it
        var lastIndex = view.currentFrameIndex
        var lastChange = CACurrentMediaTime()
        var holds: [Double] = [], late = 0, skipped = 0, changes = 0
        let refresh = clock.frameBudget
        let start = CACurrentMediaTime()
        clock.onTick = { now in
            let index = view.currentFrameIndex
            guard index != lastIndex else { return }
            let expected = image.animatedImageDuration(at: lastIndex)
            let held = now - lastChange
            holds.append(held)
            if held > expected + refresh * 1.5 { late += 1 }
            let count = image.animatedImageFrameCount
            let step = (Int(index) - Int(lastIndex) + Int(count)) % Int(count)
            if step > 1 { skipped += step - 1 }
            changes += 1
            lastIndex = index; lastChange = now
        }
        await clock.sleep(10)
        clock.onTick = nil
        let seconds = CACurrentMediaTime() - start
        let frames = Int(image.animatedImageFrameCount)
        var total = 0.0
        for i in 0..<frames { total += image.animatedImageDuration(at: UInt(i)) }
        let sorted = holds.sorted()
        log(label, [
            "sourceFps": PerfLog.round(Double(frames) / max(total, 0.001)),
            "shownFps": PerfLog.round(Double(changes) / seconds),
            "lateFrames": late, "skippedFrames": skipped, "changes": changes,
            "lateShare": PerfLog.round(Double(late) / Double(max(changes, 1)) * 100),
            "worstHoldMs": PerfLog.round((sorted.last ?? 0) * 1000),
            "p95HoldMs": PerfLog.round((sorted.isEmpty ? 0 : sorted[Int(Double(sorted.count - 1) * 0.95)]) * 1000),
            "loadMs": PerfLog.round(loadMs),
            "bytes": url.isFileURL ? ((try? Data(contentsOf: url, options: .mappedIfSafe).count) ?? 0) : 0,
        ])
        view.stopAnimating(); second?.stopAnimating()
        view.removeFromSuperview(); second?.removeFromSuperview()
        SDImageCache.shared.clearMemory()
        await clock.sleep(1)
    }

    private func log(_ name: String, _ fields: [String: Any]) {
        var fields = fields
        fields["event"] = "result"
        fields["name"] = name
        PerfLog.shared.write(fields)
    }

    /// The largest visible vertical scroll view on the front-most screen.
    private static func mainScrollView() -> UIScrollView? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        guard var controller = window?.rootViewController else { return nil }
        while let presented = controller.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        guard let root = controller.view, let window else { return nil }
        var best: (view: UIScrollView, area: CGFloat)?
        var stack: [UIView] = [root]
        while let view = stack.popLast() {
            if view.isHidden || view.alpha < 0.01 { continue }
            if let scrollView = view as? UIScrollView, scrollView.isScrollEnabled,
               scrollView.contentSize.height > scrollView.bounds.height + 1 {
                let frame = scrollView.convert(scrollView.bounds, to: window).intersection(window.bounds)
                let area = frame.isNull ? 0 : frame.width * frame.height
                if area > (best?.area ?? 0) { best = (scrollView, area) }
            }
            stack.append(contentsOf: view.subviews)
        }
        return best?.view
    }
}
#endif

/// What the benchmark may drive in the app.
struct PerfHost {
    var selectTab: (AppTab) -> Void
    var showWorkouts: (Bool) -> Void
    var showPlayHard: (Bool) -> Void = { _ in }
    var showModeChooser: (Bool) -> Void = { _ in }
}

extension View {
    /// Development-only: lets the performance benchmark drive the app.
    func perfBenchmarkHost(isInteractive: Bool, host: PerfHost) -> some View {
#if DEBUG
        modifier(PerfBenchmarkHostModifier(isInteractive: isInteractive, host: host))
#else
        self
#endif
    }

    /// Development-only: lets the performance benchmark switch the workout hub.
    func perfBenchmarkHubSection(_ section: Binding<WorkoutHubSection>) -> some View {
#if DEBUG
        onReceive(NotificationCenter.default.publisher(for: PerfBenchmark.hubSectionRequest)) { note in
            if let requested = note.object as? WorkoutHubSection { section.wrappedValue = requested }
        }
#else
        self
#endif
    }
}

#if DEBUG
private struct PerfBenchmarkHostModifier: ViewModifier {
    let isInteractive: Bool
    let host: PerfHost

    func body(content: Content) -> some View {
        content
            .onAppear { PerfBenchmark.shared.rootAppeared(host: host) }
            .onChange(of: isInteractive, initial: true) {
                if isInteractive { PerfBenchmark.shared.interactive() }
            }
    }
}
#endif

// MARK: - Screen reels (Debug footage)
#if DEBUG

import ReplayKit
import AVFoundation

/// Records the app's own screen with ReplayKit into tmp/reels/<name>.mp4, so
/// trailer footage is the real app (habitat videos included). iOS asks the
/// person once to allow it; nothing records without that.
final class ScreenReel: @unchecked Sendable {
    static let shared = ScreenReel()
    private let lock = NSLock()
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?

    @MainActor
    func start(_ name: String) async -> Bool {
        let folder = FileManager.default.temporaryDirectory.appending(path: "reels")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name + ".mp4")
        try? FileManager.default.removeItem(at: url)
        let size = UIScreen.main.nativeBounds.size
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 24_000_000],
        ])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
        lock.withLock { self.writer = writer; self.input = input }
        do {
            try await RPScreenRecorder.shared().startCapture { [weak self] buffer, type, error in
                guard let self, type == .video, error == nil else { return }
                self.lock.withLock {
                    guard let writer = self.writer, let input = self.input else { return }
                    if writer.status == .unknown {
                        writer.startWriting()
                        writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(buffer))
                    }
                    if writer.status == .writing, input.isReadyForMoreMediaData { input.append(buffer) }
                }
            }
            PerfProbe.mark("reel.recording.\(name)")
            return true
        } catch {
            PerfProbe.mark("reel.denied.\(error.localizedDescription)")
            return false
        }
    }

    @MainActor
    func stop() async {
        try? await RPScreenRecorder.shared().stopCapture()
        let (writer, input) = lock.withLock { (self.writer, self.input) }
        input?.markAsFinished()
        await writer?.finishWriting()
        lock.withLock { self.writer = nil; self.input = nil }
        PerfProbe.mark("reel.saved")
    }
}

extension PerfBenchmark {
    /// NANOBEASTS_PERF=habitat with NANOBEASTS_REEL=Devicore,Drakling,… plays
    /// each hatch or evolution on Home back to back while recording the screen.
    @MainActor
    func recordHabitatReel(_ names: [String]) async {
        guard let manifest = HomeV3.manifest else { return }
        func key(_ name: String) -> String? {
            manifest.transitions.keys.first { $0.hasSuffix("-" + HomeV3.key(name) + "-evo") }
                ?? manifest.transitions.keys.first { $0 == HomeV3.key(name) + "-hatch" }
        }
        // Warm every clip first, so each reveal starts the moment it's asked for.
        for name in names {
            if let k = key(name), let clip = manifest.transitions[k] {
                _ = try? await R2ArtworkCache.shared.data(for: manifest.baseURL.appending(path: clip.clip))
            }
        }
        let screen = UIApplication.shared
        let idle = screen.isIdleTimerDisabled
        screen.isIdleTimerDisabled = true
        defer { screen.isIdleTimerDisabled = idle }
        if PerfProbe.updateReel, let host,
           let names = ProcessInfo.processInfo.environment["NANOBEASTS_MOVE_REEL"] {
            guard await ScreenReel.shared.start("moves") else { return }
            // Capture overlapping pages of the actual Found grid. The video editor
            // moves the camera continuously without recording lazy layout stalls.
            host.selectTab(.dex)
            await clock.sleep(1.6)
            NotificationCenter.default.post(name: Self.habitatCommand, object: "dex-found")
            await clock.sleep(1.2)
            if let scroll = Self.mainScrollView() {
                let top = -scroll.adjustedContentInset.top
                var offset: CGFloat = 0
                for index in 0..<18 {
                    scroll.setContentOffset(CGPoint(x: 0, y: top + offset), animated: false)
                    await clock.sleep(0.8)
                    let position = Int(((scroll.contentOffset.y - top) * UIScreen.main.scale).rounded())
                    PerfProbe.mark("grid.\(index).\(position)")
                    await clock.sleep(0.4)
                    let end = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom - top
                    if offset >= end - 0.5 { break }
                    offset = min(end, offset + 420)
                }
                scroll.setContentOffset(CGPoint(x: 0, y: top), animated: false)
            }
            host.selectTab(.lab)
            await clock.sleep(1.2)
            PerfProbe.reelForm = 0
            for name in names.split(separator: ",") {
                PerfProbe.reelFighter = String(name)
                PerfProbe.mark("moves.\(name)")
                host.showPlayHard(true)
                await clock.sleep(11)
                host.showPlayHard(false)
                await clock.sleep(1.2)
            }
            PerfProbe.reelFighter = nil
            PerfProbe.reelForm = nil
            await ScreenReel.shared.stop()
            return
        }
        guard await ScreenReel.shared.start(PerfProbe.updateReel ? "update" : "home") else { return }
        try? await Task.sleep(for: .seconds(1.5))
        for name in names {
            guard let k = key(name), let clip = manifest.transitions[k] else { continue }
            if ProcessInfo.processInfo.environment["NANOBEASTS_REEL_RAMP"] == "1" {
                NotificationCenter.default.post(name: Self.habitatCommand, object: "ramp:" + name)
                try? await Task.sleep(for: .seconds(3.3))
            }
            NotificationCenter.default.post(name: Self.habitatCommand, object: name)
            try? await Task.sleep(for: .seconds(clip.seconds + 4.2))
            NotificationCenter.default.post(name: Self.habitatCommand, object: "close")
            try? await Task.sleep(for: .seconds(1.6))
        }
        if let mature = ProcessInfo.processInfo.environment["NANOBEASTS_REEL_MATURE"] {
            PerfProbe.mark("reel.mature")
            NotificationCenter.default.post(name: Self.habitatCommand, object: "mature:" + mature)
            try? await Task.sleep(for: .seconds(7))
            NotificationCenter.default.post(name: Self.habitatCommand, object: "mature-close")
            try? await Task.sleep(for: .seconds(1.5))
        }
        if ProcessInfo.processInfo.environment["NANOBEASTS_REEL_BADGE"] == "1" {
            // A badge award, as a player sees it on earning one.
            for i in 0..<(PerfProbe.updateReel ? 5 : 1) {
                PerfProbe.mark("reel.badge.\(i)")
                NotificationCenter.default.post(name: Self.habitatCommand, object: "badge:\(i)")
                try? await Task.sleep(for: .seconds(3.8))
                NotificationCenter.default.post(name: Self.habitatCommand, object: "badge-close")
                try? await Task.sleep(for: .seconds(0.7))
            }
            PerfProbe.mark("reel.badge.done")
        }
        #if DEBUG
        // Keep the capture running across scenes so ReplayKit asks only once.
        if PerfProbe.updateReel, let host {
            PerfProbe.mark("reel.tour")
            await recordTour(host)
            if PerfProbe.menuReel {
                await ScreenReel.shared.stop()
                return
            }
            host.showPlayHard(false)
            await clock.sleep(1.5)
            for form in [0, 2] {
                PerfProbe.reelForm = form
                PerfProbe.mark("reel.swarm.\(form)")
                host.showPlayHard(true)
                await clock.sleep(form == 0 ? 32 : 16)
                host.showPlayHard(false)
                await clock.sleep(1.5)
            }
            PerfProbe.reelForm = nil
        }
        #endif
        await ScreenReel.shared.stop()
    }
}

#endif
