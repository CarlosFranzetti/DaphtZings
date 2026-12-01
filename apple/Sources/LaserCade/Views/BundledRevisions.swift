import Foundation
import LaserCadeCore

/// The ROM and disc revision tables shipped with the app (`Resources/data/revisions.json`, built by
/// `tools/build_revisions.py`). Empty when the file is absent, in which case the revision check stays off.
enum BundledRevisions {
    static let database: RevisionDatabase = {
        guard let url = Bundle.module.url(forResource: "revisions", withExtension: "json", subdirectory: "data"),
              let loaded = RevisionDatabase.load(contentsOf: url) else {
            return RevisionDatabase()
        }
        return loaded
    }()
}
