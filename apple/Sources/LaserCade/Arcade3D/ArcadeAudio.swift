import Foundation
import SceneKit

/// Optional ambient hum. Plays only if the app bundle already contains a matching audio file;
/// otherwise every call is a no-op. No audio assets are shipped with the code.
@MainActor
final class ArcadeAudio {
    private let source: SCNAudioSource?

    var isAvailable: Bool { source != nil }

    init() {
        source = Self.makeSource()
    }

    private static func makeSource() -> SCNAudioSource? {
        let names = ["arcade-ambient", "arcade_ambient", "arcade-hum", "arcade_hum", "ambient-hum"]
        let exts = ["m4a", "wav", "caf", "mp3", "aiff"]
        for name in names {
            for ext in exts {
                if let url = Bundle.main.url(forResource: name, withExtension: ext)
                    ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Audio") {
                    guard let s = SCNAudioSource(url: url) else { continue }
                    s.loops = true
                    s.isPositional = false
                    s.volume = 0.3
                    s.shouldStream = false
                    s.load()
                    return s
                }
            }
        }
        return nil
    }

    private weak var attachedNode: SCNNode?

    func attach(to node: SCNNode) {
        attachedNode = node
        guard let source else { return }
        node.removeAllAudioPlayers()
        node.addAudioPlayer(SCNAudioPlayer(source: source))
    }

    /// Mutes (removes) or restores the ambient loop, e.g. while a video plays on a cabinet screen.
    func setDucked(_ ducked: Bool) {
        guard let node = attachedNode, let source else { return }
        node.removeAllAudioPlayers()
        if !ducked { node.addAudioPlayer(SCNAudioPlayer(source: source)) }
    }

    func detach(from node: SCNNode) {
        node.removeAllAudioPlayers()
    }
}
