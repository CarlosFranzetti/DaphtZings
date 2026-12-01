import SwiftUI
import AppKit
import AVFoundation
import ImageIO
import DaphtZingsCore

// MARK: - GameAssets shim (compiles whether or not the newer fields exist yet)

extension GameAssets {
    private func bbValue(_ name: String) -> Any? {
        for child in Mirror(reflecting: self).children where child.label == name {
            return child.value
        }
        return nil
    }

    private func bbURL(_ name: String) -> URL? {
        bbValue(name) as? URL
    }

    var bbBackground: URL? { bbURL("background") }
    var bbBox3D: URL? { bbURL("box3D") }
    var bbBanner: URL? { bbURL("banner") }
    var bbFlyerBack: URL? { bbURL("flyerBack") }
    var bbCircuitBoard: URL? { bbURL("circuitBoard") }
    var bbControlsInfo: URL? { bbURL("controlsInfo") }
    var bbGallery: [URL] { (bbValue("gallery") as? [URL]) ?? [] }
}

/// Everything Big Box needs from `GameAssets`, resolved once per game.
struct BBArt: Sendable {
    let backdrop: URL?
    let logo: URL?
    let snap: URL?
    let box: URL?
    let video: URL?
    let marquee: URL?
    let cabinet: URL?
    let bezel: URL?
    let flyer: URL?

    init(_ a: GameAssets) {
        let gallery = a.bbGallery
        backdrop = a.bbBackground ?? a.fanart ?? a.snap ?? a.title ?? gallery.first
        logo = a.logo
        snap = a.snap ?? a.title ?? gallery.first
        box = a.bbBox3D ?? a.boxart
        video = a.previewVideo
        marquee = a.marquee
        cabinet = a.cabinet
        bezel = a.bezel
        flyer = a.bbFlyerBack
    }
}

/// Max pixel sizes used for ImageIO downsampling.
enum BBSize {
    static let backdrop = 1920
    static let logo = 600
    static let snap = 960
    static let box = 700
    static let thumb = 700
}

// MARK: - Image cache (ImageIO downsampling, NSCache, off-main decoding)

struct BBImageBox: @unchecked Sendable {
    let image: NSImage
}

final class BBImageCache: @unchecked Sendable {
    static let shared = BBImageCache()

    private let cache = NSCache<NSString, NSImage>()
    private let lock = NSLock()
    private var inflight = Set<String>()

    private init() {
        cache.countLimit = 160
        cache.totalCostLimit = 512 * 1024 * 1024
    }

    private static func key(_ url: URL, _ maxPixel: Int) -> String {
        "\(maxPixel)|\(url.path)"
    }

    func cached(_ url: URL, maxPixel: Int) -> NSImage? {
        cache.object(forKey: Self.key(url, maxPixel) as NSString)
    }

    /// Fire-and-forget background decode.
    func prefetch(_ url: URL, maxPixel: Int) {
        let key = Self.key(url, maxPixel)
        if cache.object(forKey: key as NSString) != nil { return }
        let inserted = lock.withLock { inflight.insert(key).inserted }
        guard inserted else { return }
        Task.detached(priority: .utility) { [self] in
            if let box = Self.decode(url: url, maxPixel: maxPixel) {
                self.store(box.image, key: key)
            }
            self.finish(key)
        }
    }

    func load(_ url: URL, maxPixel: Int) async -> NSImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        let key = Self.key(url, maxPixel)
        let box = await Task.detached(priority: .userInitiated) {
            Self.decode(url: url, maxPixel: maxPixel)
        }.value
        guard let box else { return nil }
        store(box.image, key: key)
        return box.image
    }

    private func store(_ image: NSImage, key: String) {
        let rep = image.representations.first
        let w = rep?.pixelsWide ?? Int(image.size.width)
        let h = rep?.pixelsHigh ?? Int(image.size.height)
        cache.setObject(image, forKey: key as NSString, cost: max(1, w * h * 4))
    }

    private func finish(_ key: String) {
        lock.withLock { _ = inflight.remove(key) }
    }

    private static func decode(url: URL, maxPixel: Int) -> BBImageBox? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        return BBImageBox(image: image)
    }
}

/// Async, cache-backed image. Resolves synchronously when the image is already cached.
struct BBAsyncImage<Placeholder: View>: View {
    let url: URL?
    let maxPixel: Int
    let contentMode: ContentMode
    let placeholder: () -> Placeholder
    @State private var image: NSImage?

    init(url: URL?, maxPixel: Int, contentMode: ContentMode = .fit,
         @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.maxPixel = maxPixel
        self.contentMode = contentMode
        self.placeholder = placeholder
        _image = State(initialValue: url.flatMap { BBImageCache.shared.cached($0, maxPixel: maxPixel) })
    }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .animation(.easeOut(duration: 0.25), value: image != nil)
        .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else { image = nil; return }
        if let hit = BBImageCache.shared.cached(url, maxPixel: maxPixel) { image = hit; return }
        let loaded = await BBImageCache.shared.load(url, maxPixel: maxPixel)
        if !Task.isCancelled { image = loaded }
    }
}

/// PlaceholderArt-rendered stand-in for missing artwork.
struct BBPlaceholder: View {
    let game: Game
    let pixelSize: CGSize
    var mode: ContentMode = .fit

    var body: some View {
        Image(nsImage: PlaceholderArt.render(title: game.title, category: game.category, size: pixelSize))
            .resizable()
            .aspectRatio(contentMode: mode)
    }
}

// MARK: - Single shared video player

@MainActor
final class BBVideoController: ObservableObject {
    let player = AVQueuePlayer()
    @Published private(set) var isShowing = false
    private var looper: AVPlayerLooper?
    private var loadTask: Task<Void, Never>?

    init() {
        player.isMuted = true
        player.volume = 0
    }

    /// Debounced: fast scrolling never starts a decode.
    func request(_ url: URL?, delay: Duration) {
        loadTask?.cancel()
        isShowing = false
        guard let url else {
            unload()
            return
        }
        loadTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.load(url)
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self.isShowing = true
        }
    }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        isShowing = false
        unload()
    }

    private func load(_ url: URL) {
        unload()
        let item = AVPlayerItem(url: url)
        looper = AVPlayerLooper(player: player, templateItem: item)
        player.play()
    }

    private func unload() {
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
    }
}

final class BBPlayerNSView: NSView {
    let playerLayer = AVPlayerLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

struct BBVideoLayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> BBPlayerNSView {
        let view = BBPlayerNSView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ nsView: BBPlayerNSView, context: Context) {
        if nsView.playerLayer.player !== player { nsView.playerLayer.player = player }
    }

    static func dismantleNSView(_ nsView: BBPlayerNSView, coordinator: ()) {
        nsView.playerLayer.player = nil
    }
}
