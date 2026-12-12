import Foundation

/// Turns a session's working folder into a friendly project name:
///   1. ~/.study-island/names.json can rename a folder:  { "/path/to/folder": "השם שאני רוצה" }
///      (a rename for a folder also covers everything inside it)
///   2. otherwise, if the folder is inside a git repo, the repo's folder name
///   3. otherwise, the folder's own name
enum ProjectNames {
    static let namesURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".study-island/names.json")

    static func name(forCwd cwd: String) -> String {
        guard !cwd.isEmpty else { return "Claude" }
        let path = (cwd as NSString).standardizingPath

        // 1. Renames (the longest matching folder wins). Read every time: the file is tiny,
        //    and this way edits apply immediately without restarting the app.
        let renames = loadRenames()
        if let match = renames.keys
            .filter({ path == $0 || path.hasPrefix($0 + "/") })
            .max(by: { $0.count < $1.count }) {
            return renames[match]!
        }

        // 2. Git repo root.
        if let repo = repoRootName(forCwd: path) { return repo }

        // 3. Plain folder name.
        return URL(fileURLWithPath: path).lastPathComponent
    }

    /// Name of the git repo folder that contains `cwd` (walk up until a ".git" exists), if any.
    static func repoRootName(forCwd cwd: String) -> String? {
        guard !cwd.isEmpty else { return nil }
        var dir = URL(fileURLWithPath: cwd)
        while dir.path != "/" {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".git").path) {
                return dir.lastPathComponent
            }
            dir.deleteLastPathComponent()
        }
        return nil
    }

    private static func loadRenames() -> [String: String] {
        guard let data = try? Data(contentsOf: namesURL),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else { return [:] }
        // Allow "~/..." in the file.
        var result: [String: String] = [:]
        for (key, value) in raw {
            result[((key as NSString).expandingTildeInPath as NSString).standardizingPath] = value
        }
        return result
    }
}
