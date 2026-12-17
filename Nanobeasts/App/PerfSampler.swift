#if DEBUG
import Darwin
import Foundation
import QuartzCore

/// Development-only sampling profiler for the benchmark's `profile` mode:
/// records the main thread's call stack every 2 ms, then reports which
/// functions were on the stack while each benchmark step ran.
final class PerfMainThreadSampler: @unchecked Sendable {
    static let shared = PerfMainThreadSampler()

    private let maxDepth = 96
    private let capacity = 40_000
    private let frames: UnsafeMutablePointer<UInt>
    private let depths: UnsafeMutablePointer<Int32>
    private let times: UnsafeMutablePointer<CFTimeInterval>
    private var count = 0
    private var running = false
    private var mainThread: thread_act_t = 0
    private var stackLow: UInt = 0
    private var stackHigh: UInt = 0

    private init() {
        frames = .allocate(capacity: maxDepth * capacity)
        depths = .allocate(capacity: capacity)
        times = .allocate(capacity: capacity)
    }

    /// Call on the main thread.
    func start() {
        guard !running else { return }
        mainThread = mach_thread_self()
        let main = pthread_self()
        stackHigh = UInt(bitPattern: pthread_get_stackaddr_np(main))
        stackLow = stackHigh - UInt(pthread_get_stacksize_np(main))
        running = true
        let thread = Thread { [self] in
            while running && count < capacity {
                sample()
                usleep(2_000)
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() { running = false }

    private func sample() {
#if arch(arm64)
        var state = arm_thread_state64_t()
        var stateCount = mach_msg_type_number_t(
            MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        guard thread_suspend(mainThread) == KERN_SUCCESS else { return }
        let result = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(stateCount)) {
                thread_get_state(mainThread, ARM_THREAD_STATE64, $0, &stateCount)
            }
        }
        var depth = 0
        if result == KERN_SUCCESS {
            let base = frames + count * maxDepth
            base[depth] = Self.strip(UInt(state.__pc)); depth += 1
            base[depth] = Self.strip(UInt(state.__lr)); depth += 1
            var fp = UInt(state.__fp)
            while depth < maxDepth, fp >= stackLow, fp + 16 <= stackHigh, fp & 7 == 0 {
                let pointer = UnsafePointer<UInt>(bitPattern: fp)!
                let next = pointer[0]
                let ret = Self.strip(pointer[1])
                if ret == 0 { break }
                base[depth] = ret; depth += 1
                if next <= fp { break }
                fp = next
            }
        }
        thread_resume(mainThread)
        guard depth > 0 else { return }
        depths[count] = Int32(depth)
        times[count] = CACurrentMediaTime()
        count += 1
#endif
    }

    private static func strip(_ address: UInt) -> UInt { address & 0x0000_000F_FFFF_FFFF }

    private var symbolCache: [UInt: String] = [:]

    private func symbol(_ address: UInt) -> String {
        if let cached = symbolCache[address] { return cached }
        var info = Dl_info()
        var name = "?"
        if address > 1, dladdr(UnsafeRawPointer(bitPattern: address - 1), &info) != 0 {
            let image = info.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "" } ?? "?"
            let sym = info.dli_sname.map { String(cString: $0) } ?? "?"
            name = "\(image)`\(sym)"
        }
        symbolCache[address] = name
        return name
    }

    /// Busy main-thread samples in a window, by function. Idle run-loop samples
    /// are skipped, so the counts are main-thread milliseconds / 2.
    func report(_ label: String, from start: CFTimeInterval, to end: CFTimeInterval) {
        var inclusive: [String: Int] = [:]
        var leaf: [String: Int] = [:]
        var appLeaf: [String: Int] = [:]
        var ipc: [String: Int] = [:]
        var chains: [String: Int] = [:]
        var busy = 0
        var total = 0
        for index in 0..<count where times[index] >= start && times[index] <= end {
            total += 1
            let depth = Int(depths[index])
            let base = frames + index * maxDepth
            let names = (0..<depth).map { symbol(base[$0]) }
            // The main run loop waiting for events: mach_msg called by CoreFoundation
            // straight from GSEventRunModal (system symbols are redacted on device).
            let leafImages = names.prefix(12).map { $0.split(separator: "`").first.map(String.init) ?? "" }
            if names[0].contains("mach_msg"),
               let cf = leafImages.firstIndex(of: "CoreFoundation"),
               leafImages[..<cf].allSatisfy({ $0 == "libsystem_kernel.dylib" }),
               let gs = leafImages.firstIndex(of: "GraphicsServices"),
               leafImages[cf..<gs].allSatisfy({ $0 == "CoreFoundation" }) { continue }
            busy += 1
            leaf[names[0], default: 0] += 1
            for name in Set(names) { inclusive[name, default: 0] += 1 }
            let innermostApp = names.first { $0.hasPrefix("Nanobeasts") && !$0.contains("Perf") } ?? "(system)"
            appLeaf[innermostApp, default: 0] += 1
            if names.prefix(3).contains(where: { $0.contains("mach_msg") }) { ipc[innermostApp, default: 0] += 1 }
            // Which frameworks the time is in, leaf first, up to the app's own code.
            var images: [String] = []
            for name in names {
                let image = String(name.split(separator: "`").first ?? "?")
                if image.hasPrefix("Nanobeasts") { images.append(innermostApp.split(separator: "`").last.map(String.init) ?? "app"); break }
                if images.last != image { images.append(image) }
            }
            let chain = images.count > 6 ? images.prefix(3) + ["…"] + images.suffix(3) : images[...]
            chains[chain.joined(separator: " < "), default: 0] += 1
        }
        let topInclusive = inclusive
            .filter { $0.key.hasPrefix("Nanobeasts") || $0.key.hasPrefix("SDWebImage") || $0.key.contains("libwebp") }
            .sorted { $0.value > $1.value }.prefix(45)
            .map { "\($0.value)\t\($0.key)" }
        let topLeaf = leaf.sorted { $0.value > $1.value }.prefix(20).map { "\($0.value)\t\($0.key)" }
        let topAppLeaf = appLeaf.sorted { $0.value > $1.value }.prefix(25).map { "\($0.value)\t\($0.key)" }
        let topChains = chains.sorted { $0.value > $1.value }.prefix(25).map { "\($0.value)\t\($0.key)" }
        let topIPC = ipc.sorted { $0.value > $1.value }.prefix(12).map { "\($0.value)\t\($0.key)" }
        PerfLog.shared.write([
            "event": "profile", "name": label, "samples": total, "busy": busy,
            "app": topInclusive, "leaf": topLeaf, "appLeaf": topAppLeaf, "ipc": topIPC, "chains": topChains,
        ])
    }
}
#endif
