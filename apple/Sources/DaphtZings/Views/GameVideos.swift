import Foundation
import DaphtZingsCore

/// One playable/openable video for a game, curated or pasted by the user.
struct GameVideo: Identifiable, Hashable {
    let id: String               // YouTube video ID
    let title: String
    let channel: String?
    let startSeconds: Int?
    let embeddable: Bool?        // nil = unknown
    let isUserLink: Bool

    // Extra display metadata (curated entries only). Not part of the minimal cross-module contract.
    var kindLabel: String? = nil
    var versionLabel: String? = nil
    var isArcadeVersion = false
    var complete = false
    var verified = false
    var durationSec: Int? = nil
    var condition: String? = nil

    var watchURL: URL? { YouTubeLink.watchURL(id: id, startSeconds: startSeconds) }
}

/// Bridges `data/videos.json` (bundled) and the user's pasted links (`~/DaphtZings/videos.json`).
@MainActor
final class GameVideos {
    /// Curated catalog from the app bundle (`Resources/data/videos.json`); empty when absent.
    static let catalog: VideoCatalog = {
        let url = Bundle.module.url(forResource: "videos", withExtension: "json", subdirectory: "data")
        return VideoCatalog.load(from: url)
    }()

    private static var configuredStore: UserVideoStore?

    /// Points the shared user-link store at the library root in use. Safe to call repeatedly.
    static func configure(paths: LibraryPaths) {
        let url = UserVideoStore.fileURL(for: paths)
        if configuredStore?.fileURL != url {
            configuredStore = UserVideoStore(fileURL: url)
        }
    }

    /// Shared store for pasted links (defaults to `~/DaphtZings/videos.json` until `configure` is called).
    static var userStore: UserVideoStore {
        if let store = configuredStore { return store }
        let store = UserVideoStore(paths: .default)
        configuredStore = store
        return store
    }

    static func curated(for game: Game) -> [GameVideo] {
        return catalog.videos(for: game.workId).map { video in
            var item = GameVideo(id: video.youtubeId,
                                 title: video.title.isEmpty ? "YouTube video" : video.title,
                                 channel: video.channel.isEmpty ? nil : video.channel,
                                 startSeconds: nil,
                                 embeddable: video.embeddable,
                                 isUserLink: false)
            item.kindLabel = video.kindLabel
            item.versionLabel = video.versionLabel
            item.isArcadeVersion = video.version == "arcade"
            item.complete = video.complete
            item.verified = video.verified
            item.durationSec = video.durationSec
            item.condition = video.condition
            return item
        }
    }

    static func userLinks(for game: Game) -> [GameVideo] {
        return userStore.videos(for: game.id).map { video in
            GameVideo(id: video.youtubeId,
                      title: (video.title?.isEmpty == false) ? video.title! : "YouTube video \(video.youtubeId)",
                      channel: nil,
                      startSeconds: video.startSeconds,
                      embeddable: nil,
                      isUserLink: true)
        }
    }

    /// Curated videos (by `workId`) first, then the user's pasted links. Duplicate IDs are shown once.
    static func videos(for game: Game) -> [GameVideo] {
        var seen = Set<String>()
        var result: [GameVideo] = []
        for video in curated(for: game) + userLinks(for: game) where seen.insert(video.id).inserted {
            result.append(video)
        }
        return result
    }
}
