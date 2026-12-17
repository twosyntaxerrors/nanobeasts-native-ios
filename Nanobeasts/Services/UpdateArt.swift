import SwiftUI
import CryptoKit

/// Immutable data packs. Keep downloads separate from the user's save and backups.
enum UpdateArt {
    static let base = R2AssetManifest.baseURL.appending(path: "updates/1-1")
    static let folder = URL.cachesDirectory.appending(path: "Art-1-1")
    private static let hashes = [
        "Retro":"f96ed31fe7349da444c0188423955e5451be7984ade27121617094608879b5a3",
        "PlayHard":"be2a15c551a8d1415395530d651954e01a9e9ee40eec5796348e72f69913482a",
        "LaunchGlitchletStride":"a7367edf33794a9ddfab3d42d27bce5fd106141e29b54e94758ef348c9b2fd6d",
        "LabReels":"ed117e99a99ecfffe511815e014e3ed86394f1ff391754bcd0330287f7e1ae9c"
    ]
    static func file(_ name: String) -> URL { folder.appending(path: name) }
    static func data(_ name: String) -> Data? { try? Data(contentsOf: file(name), options: .mappedIfSafe) }
    static func image(_ name: String) -> UIImage? {
        if let image = cache.object(forKey: name as NSString) { return image }
        guard let bytes = data(name), let image = UIImage(data: bytes) else { return UIImage(named: name) }
        cache.setObject(image, forKey: name as NSString, cost: Int(image.size.width * image.size.height * 4))
        return image
    }
    static func view(_ name: String) -> Image {
        image(name).map { Image(uiImage: $0) } ?? Image(systemName: "sparkles")
    }
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    static func ready(_ pack: String) -> Bool {
        FileManager.default.fileExists(atPath: file(hashes[pack]!).path)
    }
    static func load(_ pack: String) async -> Bool {
        guard !ready(pack) else { return true }
        do {
            let request = URLRequest(url: base.appending(path: pack + ".plist"), timeoutInterval: 25)
            let (bytes, _) = try await URLSession.shared.data(for: request)
            let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            guard hash == hashes[pack] else { return false }
            let items = try PropertyListDecoder().decode([String:Data].self, from: bytes)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, data) in items { try data.write(to: file(name), options: .atomic) }
            try Data().write(to: file(hash), options: .atomic)
            return true
        } catch { return false }
    }
    static func fonts() {
        for name in ["Tiny5-Regular","Jersey20-Regular","Nunito-Bold","Nunito-ExtraBold","Nunito-Black"] {
            CTFontManagerRegisterFontsForURL(file(name + ".ttf") as CFURL, .process, nil)
        }
    }
}

struct SwarmDownload: View {
    @Environment(\.dismiss) private var dismiss
    @State private var ready = UpdateArt.ready("PlayHard")
    @State private var failed = false
    @State private var attempt = 0
    var body: some View {
        if ready { PlayHardRootView() }
        else {
            VStack(spacing: 20) {
                if failed {
                    Text("Connect to download Swarm Mode.")
                    Button("Try again") { attempt += 1 }
                } else { ProgressView("Loading Swarm Mode…") }
                Button("Back") { dismiss() }
            }.task(id: attempt) {
                failed = false
                ready = await UpdateArt.load("PlayHard")
                failed = !ready
            }
        }
    }
}
