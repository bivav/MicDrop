import DictationCore
import Foundation

/// Which build this is.
enum Build {
    /// "MicDrop 0.2.0 (59a1c81)", or without the commit when it wasn't known.
    static let name: String = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard let commit, !commit.isEmpty else { return Strings.Settings.bottom(version: version) }
        return Strings.Settings.bottomBuilt(version: version, commit: commit)
    }()

    /// Written while the app is built, by tools/release/commit.sh.
    private static let commit = Bundle.main.url(forResource: "commit", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
}
