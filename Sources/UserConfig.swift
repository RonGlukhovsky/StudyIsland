import Foundation

/// Your personal settings, kept OUT of the code (so the code can be shared):
/// ~/.study-island/config.json
///   {
///     "coursesFolder": "~/Documents/Courses",          one sub-folder per course
///     "moodleCourseNumbers": { "01040012": "חדו״א 1" } Moodle course number → course folder name
///   }
/// Created by the first-run window (Onboarding). Edit it by hand any time and restart the app.
struct UserConfig: Codable {
    var coursesFolder = "~/Documents"
    var moodleCourseNumbers: [String: String] = [:]

    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".study-island/config.json")
    static var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    static var shared: UserConfig = load()

    static func load() -> UserConfig {
        guard let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(Partial.self, from: data) else { return UserConfig() }
        var config = UserConfig()
        if let folder = saved.coursesFolder { config.coursesFolder = folder }
        if let numbers = saved.moodleCourseNumbers { config.moodleCourseNumbers = numbers }
        return config
    }

    static func save(_ config: UserConfig) {
        shared = config
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(config) { try? data.write(to: url, options: .atomic) }
    }

    /// Missing keys are fine (older or hand-written files).
    private struct Partial: Decodable {
        var coursesFolder: String?
        var moodleCourseNumbers: [String: String]?
    }
}
