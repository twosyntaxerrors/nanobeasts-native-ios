import Darwin
import QuartzCore
import SwiftUI
import SDWebImage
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
            if PerfProbe.mode == "full" || PerfProbe.mode == "profile" { await runFullTour() }
            if PerfProbe.mode == "snap" { await captureScreens() }
            if PerfProbe.mode == "anim" { await runAnimationPlayback() }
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
