import AppKit
import SceneKit

/// Snapshot mode: `DaphtZings --arcade-shots <outputDir> [--arcade-seed N]` opens straight into the arcade,
/// waits for textures and art, renders a fixed set of camera placements offscreen at 1600x1000 and quits.
enum ArcadeSnapshot {
    static let outputDirectory: URL? = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--arcade-shots"), i + 1 < a.count else { return nil }
        return URL(fileURLWithPath: (a[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
    }()

    static var isActive: Bool { outputDirectory != nil }
    static let size = CGSize(width: 1600, height: 1000)
}

@MainActor
enum ArcadeSnapshotRunner {
    /// `stream` must run the arcade's level-of-detail streaming around a ground position with a generous budget.
    static func run(arcade: ArcadeScene, player: PlayerController, view: ArcadeSCNView?,
                    stream: @escaping (CGFloat, CGFloat) -> Void, to dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Let the textures generate, the world flatten and the first art load.
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        var waited = 0
        while arcade.cabinets.isEmpty && waited < 40 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            waited += 1
        }
        // Plans are made while the patrons are still walking, then everything holds still for the shots.
        let plans = arcade.shotPlans()
        view?.isPlaying = false
        view?.rendersContinuously = false

        if CommandLine.arguments.contains("--arcade-debug-slots") {
            print("arcade-shots: slot colours = 0 dark:black 1 marquee:pink 2 screen:white 3 trim:gray 4 panel:blue 5 kick:brown 6 side:green 7 tmold:orange 8 frame:purple 9 coin:red 10 backlight:teal 11 paint:yellow 12 sideR:indigo")
        }
        for plan in plans {
            player.teleport(x: plan.eye.x, z: plan.eye.z, yaw: 0)
            arcade.patrons.update(dt: 0.0001, player: plan.ground)
            for _ in 0..<5 {
                stream(plan.eye.x, plan.eye.z)
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
            if CommandLine.arguments.contains("--arcade-debug-slots") {
                for cab in arcade.cabinets { cab.debugColorSlots() }
            }
            guard let cg = arcade.renderShot(plan, size: ArcadeSnapshot.size) else {
                print("arcade-shots: render failed for \(plan.name)")
                continue
            }
            let rep = NSBitmapImageRep(cgImage: cg)
            if let data = rep.representation(using: .png, properties: [:]) {
                let url = dir.appendingPathComponent(plan.name + ".png")
                do {
                    try data.write(to: url)
                    print("arcade-shots: wrote \(url.path)")
                    if plan.name.hasPrefix("03-") {
                        for cab in arcade.cabinets where cab.detail == .near { print(cab.debugReport()) }
                    }
                } catch {
                    print("arcade-shots: could not write \(url.path): \(error)")
                }
            }
        }
        NSApp.terminate(nil)
    }
}
