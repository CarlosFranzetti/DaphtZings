import Testing
import Foundation
@testable import DaphtZingsCore

private let sampleID = "dQw4w9WgXcQ"

private func makeVideoTempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("video-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - YouTubeLink

@Suite struct YouTubeLinkTests {
    @Test func idValidation() {
        #expect(YouTubeLink.isValidID(sampleID))
        #expect(YouTubeLink.isValidID("abc_DEF-123"))
        #expect(!YouTubeLink.isValidID("short"))
        #expect(!YouTubeLink.isValidID("dQw4w9WgXcQx"))
        #expect(!YouTubeLink.isValidID("dQw4w9WgXc!"))
        #expect(!YouTubeLink.isValidID("dQw4w9WgXc "))
        #expect(!YouTubeLink.isValidID(""))
        #expect(YouTubeLink(id: "nope") == nil)
    }

    @Test func watchURLs() {
        let urls = [
            "https://www.youtube.com/watch?v=\(sampleID)",
            "http://youtube.com/watch?v=\(sampleID)",
            "youtube.com/watch?v=\(sampleID)",
            "www.youtube.com/watch?v=\(sampleID)",
            "https://m.youtube.com/watch?v=\(sampleID)",
            "https://music.youtube.com/watch?v=\(sampleID)&si=abc",
            "https://www.youtube.com/watch?feature=share&v=\(sampleID)",
            "https://www.youtube.com/watch?v=\(sampleID)&list=PLxyz&index=3&pp=abc",
            "  https://www.youtube.com/watch?v=\(sampleID)  \n",
            "<https://www.youtube.com/watch?v=\(sampleID)>"
        ]
        for url in urls {
            let link = YouTubeLink.parse(url)
            #expect(link?.id == sampleID, "failed: \(url)")
            #expect(link?.startSeconds == nil, "unexpected start: \(url)")
        }
    }

    @Test func otherShapes() {
        let urls = [
            "https://youtu.be/\(sampleID)",
            "https://youtu.be/\(sampleID)?si=tracking",
            "youtu.be/\(sampleID)",
            "https://www.youtube.com/shorts/\(sampleID)",
            "https://www.youtube.com/shorts/\(sampleID)?feature=share",
            "https://www.youtube.com/embed/\(sampleID)",
            "https://www.youtube-nocookie.com/embed/\(sampleID)?rel=0",
            "https://www.youtube.com/live/\(sampleID)",
            "https://www.youtube.com/live/\(sampleID)?feature=share",
            "https://www.youtube.com/v/\(sampleID)",
            sampleID
        ]
        for url in urls {
            #expect(YouTubeLink.parse(url)?.id == sampleID, "failed: \(url)")
        }
    }

    @Test func startTimes() {
        func start(_ s: String) -> Int? { YouTubeLink.parse(s)?.startSeconds }
        #expect(start("https://youtu.be/\(sampleID)?t=90") == 90)
        #expect(start("https://youtu.be/\(sampleID)?t=90s") == 90)
        #expect(start("https://www.youtube.com/watch?v=\(sampleID)&t=1m30s") == 90)
        #expect(start("https://www.youtube.com/watch?v=\(sampleID)&t=1h2m3s") == 3723)
        #expect(start("https://www.youtube.com/watch?v=\(sampleID)&start=45") == 45)
        #expect(start("https://www.youtube.com/embed/\(sampleID)?start=12") == 12)
        #expect(start("https://www.youtube.com/watch?v=\(sampleID)&time_continue=7") == 7)
        #expect(start("https://www.youtube.com/watch?v=\(sampleID)#t=2m") == 120)
        #expect(start("https://www.youtube.com/watch?v=\(sampleID)&t=0") == nil)
        #expect(start("https://www.youtube.com/watch?v=\(sampleID)&t=abc") == nil)
        #expect(start("https://www.youtube.com/watch?v=\(sampleID)&list=x&t=75&si=y") == 75)
        // The link still parses when the time is junk.
        #expect(YouTubeLink.parse("https://youtu.be/\(sampleID)?t=banana")?.id == sampleID)
    }

    @Test func timestampParsing() {
        #expect(YouTubeLink.parseTimestamp("90") == 90)
        #expect(YouTubeLink.parseTimestamp("1m30") == 90)
        #expect(YouTubeLink.parseTimestamp("2h") == 7200)
        #expect(YouTubeLink.parseTimestamp("1:30") == 90)
        #expect(YouTubeLink.parseTimestamp("1:02:03") == 3723)
        #expect(YouTubeLink.parseTimestamp("") == nil)
        #expect(YouTubeLink.parseTimestamp("-5") == nil)
        #expect(YouTubeLink.parseTimestamp("1x") == nil)
        #expect(YouTubeLink.parseTimestamp("99999999999999999999") == nil)
    }

    @Test func rejectsNonYouTube() {
        #expect(YouTubeLink.parse("") == nil)
        #expect(YouTubeLink.parse("   ") == nil)
        #expect(YouTubeLink.parse("hello world") == nil)
        #expect(YouTubeLink.parse("https://vimeo.com/123456789") == nil)
        #expect(YouTubeLink.parse("https://evilyoutube.com/watch?v=\(sampleID)") == nil)
        #expect(YouTubeLink.parse("https://youtube.com.evil.example/watch?v=\(sampleID)") == nil)
        #expect(YouTubeLink.parse("https://www.youtube.com/watch?v=tooshort") == nil)
        #expect(YouTubeLink.parse("https://www.youtube.com/playlist?list=PLabcdefghijk") == nil)
        #expect(YouTubeLink.parse("https://www.youtube.com/") == nil)
        #expect(YouTubeLink.parse("https://www.youtube.com/@somechannel") == nil)
        #expect(YouTubeLink.parse("ftp://youtu.be/\(sampleID)") == nil)
        #expect(YouTubeLink.parse("javascript://youtu.be/\(sampleID)") == nil)
    }

    @Test func urls() {
        let plain = YouTubeLink(id: sampleID)!
        #expect(plain.embedURL.absoluteString == "https://www.youtube-nocookie.com/embed/\(sampleID)")
        #expect(plain.watchURL.absoluteString == "https://www.youtube.com/watch?v=\(sampleID)")
        let timed = YouTubeLink(id: sampleID, startSeconds: 90)!
        #expect(timed.embedURL.absoluteString == "https://www.youtube-nocookie.com/embed/\(sampleID)?start=90")
        #expect(timed.watchURL.absoluteString == "https://www.youtube.com/watch?v=\(sampleID)&t=90s")
        #expect(YouTubeLink.watchURL(id: "bad") == nil)
    }
}

// MARK: - Embed page

@Suite struct YouTubeEmbedTests {
    @Test func iframeSourceHasRequiredParams() throws {
        let src = try #require(YouTubeEmbed.iframeSource(videoID: sampleID, startSeconds: 30))
        #expect(src.hasPrefix("https://www.youtube-nocookie.com/embed/\(sampleID)?"))
        for needle in ["playsinline=1", "rel=0", "modestbranding=1", "enablejsapi=1",
                       "origin=https://daphtzings.vercel.app", "start=30", "autoplay=1"] {
            #expect(src.contains(needle), "missing \(needle)")
        }
        #expect(YouTubeEmbed.iframeSource(videoID: sampleID, showsControls: false)?.contains("controls=0") == true)
        #expect(YouTubeEmbed.iframeSource(videoID: "bad") == nil)
        #expect(YouTubeEmbed.playerHTML(videoID: "<script>") == nil)
    }

    @Test func htmlContainsIframeAndApi() throws {
        let html = try #require(YouTubeEmbed.playerHTML(videoID: sampleID))
        #expect(html.contains("<iframe id=\"yt\""))
        #expect(html.contains("youtube-nocookie.com/embed/\(sampleID)"))
        #expect(html.contains("&amp;enablejsapi=1"))
        #expect(html.contains("https://www.youtube.com/iframe_api"))
        #expect(html.contains("onError"))
        #expect(html.contains("referrerpolicy=\"strict-origin-when-cross-origin\""))
    }

    @Test func errorCodes() {
        #expect(YouTubeEmbed.isEmbeddingBlocked(errorCode: 101))
        #expect(YouTubeEmbed.isEmbeddingBlocked(errorCode: 150))
        #expect(YouTubeEmbed.isEmbeddingBlocked(errorCode: 153))
        #expect(!YouTubeEmbed.isEmbeddingBlocked(errorCode: 100))
        #expect(!YouTubeEmbed.errorMessage(code: 101).isEmpty)
        #expect(!YouTubeEmbed.errorMessage(code: 999).isEmpty)
    }
}

// MARK: - Curated catalog

@Suite struct VideoCatalogTests {
    private let json = """
    {"version":1,"generated":"2026-12-01","note":"test","works":{
      "dragons-lair":[
        {"youtubeId":"dQw4w9WgXcQ","title":"Full run","channel":"Arcade Archive","durationSec":1234,
         "kind":"longplay","complete":true,"version":"arcade","verified":true,"source":"manual"},
        {"youtubeId":"dQw4w9WgXcQ","title":"Duplicate"},
        {"youtubeId":"bad","title":"Invalid id"},
        {"youtubeId":"abc_DEF-123","title":"Sparse entry","durationSec":null,"kind":"somethingnew","version":"laserdisc","embeddable":false,"condition":"cropped"}
      ],
      "empty-work":[]
    }}
    """

    @Test func decodesAndFilters() throws {
        let catalog = try VideoCatalog.decode(Data(json.utf8))
        let list = catalog.videos(for: "dragons-lair")
        #expect(list.count == 2)
        #expect(list[0].youtubeId == sampleID)
        #expect(list[0].title == "Full run")
        #expect(list[0].durationSec == 1234)
        #expect(list[0].complete && list[0].verified)
        #expect(list[0].kindLabel == "Longplay")
        #expect(list[0].versionLabel == "Arcade")
        #expect(list[1].durationSec == nil)
        #expect(list[1].complete == false)
        #expect(list[1].embeddable == false)
        #expect(list[1].condition == "cropped")
        #expect(list[0].embeddable == nil && list[0].condition == nil)
        #expect(list[1].kindLabel == "Somethingnew")
        #expect(list[1].versionLabel == "Laserdisc")
        #expect(catalog.videos(for: "empty-work").isEmpty)
        #expect(catalog.videos(for: "unknown").isEmpty)
        #expect(!catalog.isEmpty)
    }

    @Test func missingOrBrokenFileIsEmpty() throws {
        let dir = try makeVideoTempDir()
        #expect(VideoCatalog.load(from: nil).isEmpty)
        #expect(VideoCatalog.load(from: dir.appendingPathComponent("nope.json")).isEmpty)
        let bad = dir.appendingPathComponent("bad.json")
        try Data("{ not json".utf8).write(to: bad)
        #expect(VideoCatalog.load(from: bad).isEmpty)
        let good = dir.appendingPathComponent("videos.json")
        try Data(json.utf8).write(to: good)
        #expect(VideoCatalog.load(from: good).videos(for: "dragons-lair").count == 2)
    }

    @Test func durationFormatting() {
        #expect(VideoFormat.duration(83) == "1:23")
        #expect(VideoFormat.duration(3725) == "1:02:05")
        #expect(VideoFormat.duration(59) == "0:59")
        #expect(VideoFormat.duration(nil) == nil)
        #expect(VideoFormat.duration(0) == nil)
    }
}

// MARK: - User video store

@Suite struct UserVideoStoreTests {
    private func link(_ id: String, start: Int? = nil) -> YouTubeLink { YouTubeLink(id: id, startSeconds: start)! }

    @Test func addPersistsAndReloads() throws {
        let dir = try makeVideoTempDir()
        let file = dir.appendingPathComponent("sub/videos.json")
        let store = UserVideoStore(fileURL: file)
        #expect(store.videos(for: "g1").isEmpty)

        try store.add(link("aaaaaaaaaaa", start: 30), title: "First", to: "g1")
        try store.add(link("bbbbbbbbbbb"), to: "g1")
        try store.add(link("ccccccccccc"), to: "g2")
        #expect(FileManager.default.fileExists(atPath: file.path))

        let reloaded = UserVideoStore(fileURL: file)
        let g1 = reloaded.videos(for: "g1")
        #expect(g1.map(\.youtubeId) == ["aaaaaaaaaaa", "bbbbbbbbbbb"])
        #expect(g1[0].startSeconds == 30)
        #expect(g1[0].title == "First")
        #expect(g1[1].title == nil)
        #expect(reloaded.videos(for: "g2").map(\.youtubeId) == ["ccccccccccc"])
    }

    @Test func duplicateUpdatesInPlace() throws {
        let dir = try makeVideoTempDir()
        let store = UserVideoStore(fileURL: dir.appendingPathComponent("videos.json"))
        try store.add(link("aaaaaaaaaaa"), to: "g")
        try store.add(link("bbbbbbbbbbb"), to: "g")
        try store.add(link("aaaaaaaaaaa", start: 10), title: "Updated", to: "g")
        let list = store.videos(for: "g")
        #expect(list.map(\.youtubeId) == ["aaaaaaaaaaa", "bbbbbbbbbbb"])
        #expect(list[0].startSeconds == 10)
        #expect(list[0].title == "Updated")
    }

    @Test func removeAndSetTitle() throws {
        let dir = try makeVideoTempDir()
        let file = dir.appendingPathComponent("videos.json")
        let store = UserVideoStore(fileURL: file)
        try store.add(link("aaaaaaaaaaa"), to: "g")
        try store.add(link("bbbbbbbbbbb"), to: "g")
        try store.setTitle("Hello", youtubeId: "bbbbbbbbbbb", for: "g")
        try store.remove(youtubeId: "aaaaaaaaaaa", from: "g")
        try store.remove(youtubeId: "zzzzzzzzzzz", from: "g")   // unknown: no-op
        let reloaded = UserVideoStore(fileURL: file)
        #expect(reloaded.videos(for: "g").map(\.youtubeId) == ["bbbbbbbbbbb"])
        #expect(reloaded.videos(for: "g").first?.title == "Hello")
        try reloaded.remove(youtubeId: "bbbbbbbbbbb", from: "g")
        #expect(UserVideoStore(fileURL: file).videos(for: "g").isEmpty)
    }

    @Test func reorder() throws {
        let dir = try makeVideoTempDir()
        let file = dir.appendingPathComponent("videos.json")
        let store = UserVideoStore(fileURL: file)
        for id in ["aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc", "ddddddddddd"] {
            try store.add(link(id), to: "g")
        }
        try store.move(from: 0, to: 2, in: "g")
        #expect(store.videos(for: "g").map(\.youtubeId) == ["bbbbbbbbbbb", "ccccccccccc", "aaaaaaaaaaa", "ddddddddddd"])
        try store.move(from: 3, to: 0, in: "g")
        #expect(store.videos(for: "g").map(\.youtubeId) == ["ddddddddddd", "bbbbbbbbbbb", "ccccccccccc", "aaaaaaaaaaa"])
        try store.move(from: 9, to: 0, in: "g")   // out of range: no-op
        try store.reorder(["aaaaaaaaaaa", "ccccccccccc"], in: "g")
        #expect(store.videos(for: "g").map(\.youtubeId) == ["aaaaaaaaaaa", "ccccccccccc", "ddddddddddd", "bbbbbbbbbbb"])
        #expect(UserVideoStore(fileURL: file).videos(for: "g").map(\.youtubeId)
                == ["aaaaaaaaaaa", "ccccccccccc", "ddddddddddd", "bbbbbbbbbbb"])
    }

    @Test func corruptFileIsBackedUpNotLost() throws {
        let dir = try makeVideoTempDir()
        let file = dir.appendingPathComponent("videos.json")
        try Data("{ definitely not json".utf8).write(to: file)
        let store = UserVideoStore(fileURL: file)
        #expect(store.videos(for: "g").isEmpty)
        try store.add(link("aaaaaaaaaaa"), to: "g")
        let backup = dir.appendingPathComponent("videos.json.bak")
        #expect(FileManager.default.fileExists(atPath: backup.path))
        #expect(UserVideoStore(fileURL: file).videos(for: "g").count == 1)
    }

    @Test func locatedUnderLibraryRoot() {
        let paths = LibraryPaths(root: URL(fileURLWithPath: "/tmp/dz-root", isDirectory: true))
        #expect(UserVideoStore.fileURL(for: paths).path == "/tmp/dz-root/videos.json")
    }
}
