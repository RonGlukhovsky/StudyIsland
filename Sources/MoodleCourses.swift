import Foundation

/// Moodle's calendar export knows each deadline's course (the CATEGORIES line),
/// but macOS Calendar doesn't show it to apps. So we download the same export
/// that your subscribed calendar uses (its title is the export link) and read:
///     SUMMARY: "יש להגיש את 'HW4'"   CATEGORIES: "מבוא למבני נתונים"
/// The result (title → course) is cached in ~/.study-island/moodle-courses.json.
/// The link contains a private token: it is never logged, printed or saved by us.
enum MoodleCourses {
    static let cacheURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".study-island/moodle-courses.json")
    /// Download again at most every 30 minutes.
    static let refreshSeconds: TimeInterval = 1800

    private static var cache: [String: String] = load()
    private static var lastFetch: Date = .distantPast

    /// Course from Moodle for an event title, if known.
    static func course(forTitle title: String) -> String? { cache[title] }

    /// Course numbers seen in the export ("01040012"), for the menu.
    static var allNumbers: [String] { Array(Set(cache.values.map { String($0.prefix { $0.isNumber }) })).filter { $0.count >= 6 }.sorted() }

    /// All course names seen in the export (for the report).
    static var allCourses: [String] { Array(Set(cache.values)).sorted() }

    /// `links` = titles of subscribed calendars that are Moodle export links.
    static func refreshIfNeeded(links: [String], completion: @escaping () -> Void) {
        guard Date().timeIntervalSince(lastFetch) > refreshSeconds, !links.isEmpty else { return }
        lastFetch = Date()
        let group = DispatchGroup()
        var found: [String: String] = [:]
        let lock = NSLock()
        for link in links {
            guard let url = URL(string: link.replacingOccurrences(of: "webcal://", with: "https://")),
                  url.scheme == "https" else { continue }
            // Only the host is kept (e.g. "moodle.example.ac.il"), for course links. Never the full link.
            if let host = url.host { UserDefaults.standard.set(host, forKey: "moodleHost") }
            group.enter()
            URLSession.shared.dataTask(with: url) { data, _, _ in
                defer { group.leave() }
                guard let data, let text = String(data: data, encoding: .utf8) else { return }
                let pairs = parse(text)
                lock.lock(); found.merge(pairs) { a, _ in a }; lock.unlock()
            }.resume()
        }
        group.notify(queue: .main) {
            guard !found.isEmpty else { return }
            cache = found
            if let data = try? JSONSerialization.data(withJSONObject: found, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: cacheURL, options: .atomic)
            }
            completion()
        }
    }

    /// Minimal iCalendar reading: SUMMARY and CATEGORIES of each VEVENT.
    static func parse(_ ics: String) -> [String: String] {
        // Long lines are folded: a line starting with a space continues the previous one.
        let unfolded = ics.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
        var result: [String: String] = [:]
        var summary: String?, category: String?
        for line in unfolded.split(separator: "\n") {
            if line.hasPrefix("BEGIN:VEVENT") { summary = nil; category = nil }
            else if line.hasPrefix("SUMMARY") { summary = value(line) }
            else if line.hasPrefix("CATEGORIES") { category = value(line) }
            else if line.hasPrefix("END:VEVENT"), let summary, let category, !category.isEmpty {
                result[summary] = category
            }
        }
        return result
    }

    /// "SUMMARY;LANGUAGE=he:text" → "text", with iCal escapes undone.
    private static func value(_ line: Substring) -> String {
        guard let colon = line.firstIndex(of: ":") else { return "" }
        return String(line[line.index(after: colon)...])
            .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\n", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func load() -> [String: String] {
        guard let data = try? Data(contentsOf: cacheURL),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return dict
    }
}
