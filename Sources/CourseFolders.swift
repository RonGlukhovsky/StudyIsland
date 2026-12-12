import AppKit

/// Finds the folder of a course ("פתח חומרי קורס").
///
/// 1. Your own choice in ~/.study-island/courses.json  { "שם הקורס ביומן": "/path/to/folder" }
/// 2. Otherwise a careful match against the folders in Config.coursesFolder:
///    same name, one name inside the other, same words (א/ב = 1/2), or an acronym (מד״ח).
///    If nothing matches well (or two folders match equally), we return nil → "בחר תיקייה".
enum CourseFolders {
    static let overridesURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".study-island/courses.json")

    static var baseFolder: URL {
        URL(fileURLWithPath: (Config.coursesFolder as NSString).expandingTildeInPath)
    }

    static func folder(for course: String) -> URL? {
        if let path = overrides()[course] { return URL(fileURLWithPath: path) }
        return bestMatch(for: course)
    }

    /// Remember your choice for this course.
    static func setFolder(_ url: URL, for course: String) {
        setValue(url.path, forKey: course)
    }

    /// courses.json holds folder choices ("course": "/path") and merges ("merge:name": "course").
    static func setValue(_ value: String?, forKey key: String) {
        var all = overrides()
        all[key] = value
        if let data = try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
            try? FileManager.default.createDirectory(at: overridesURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: overridesURL, options: .atomic)
        }
    }

    static func value(forKey key: String) -> String? { overrides()[key] }

    /// Moodle course number → folder name: your menu choice ("moodle:<number>"), else Config's table.
    static func moodleFolder(forNumber number: String) -> String? {
        overrides()["moodle:" + number] ?? Config.moodleCourseNumbers[number]
    }

    /// Opens a folder picker (starting in the courses folder) and saves the choice.
    static func chooseFolder(for course: String) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = baseFolder
        panel.message = "בחר את התיקייה של \(course)"
        if panel.runModal() == .OK, let url = panel.url {
            setFolder(url, for: course)
        }
    }

    static func open(course: String) {
        if let url = folder(for: course) {
            NSWorkspace.shared.open(url)
        } else {
            chooseFolder(for: course)
            if let url = folder(for: course) { NSWorkspace.shared.open(url) }
        }
    }

    /// Which course a piece of text (e.g. a Moodle event) is about, as the course folder's short name.
    /// A folder counts if all its words appear (allowing one typo), or a calendar course name does.
    /// Two different courses mentioned → nil (don't guess).
    static func course(mentionedIn text: String, knownCourses: [String]) -> String? {
        let textWords = words(text)
        var found = Set<String>()
        for folder in candidateFolders() {
            let f = words(folder.lastPathComponent)
            guard !f.isEmpty, f.joined().count >= 3 else { continue }   // "מדח" alone is too short to trust in free text
            if f.allSatisfy({ fw in textWords.contains { $0 == fw || (fw.count >= 4 && $0.count >= 4 && oneEditApart($0, fw)) } }) {
                found.insert(folder.lastPathComponent)
            }
        }
        for course in knownCourses {
            let c = words(course).filter { $0.count >= 2 && Int($0) == nil }
            if c.count >= 2, c.allSatisfy(textWords.contains), let folder = self.folder(for: course) {
                found.insert(folder.lastPathComponent)
            }
        }
        return found.count == 1 ? found.first : nil
    }

    // MARK: - Matching

    private static func overrides() -> [String: String] {
        guard let data = try? Data(contentsOf: overridesURL),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return dict
    }

    /// Course folders = sub-folders of the base folder, except ones starting with "_".
    static func candidateFolders() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: baseFolder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && !$0.lastPathComponent.hasPrefix("_")
        }
    }

    static func bestMatch(for course: String) -> URL? {
        let scored = candidateFolders()
            .map { ($0, score(course: course, folder: $0.lastPathComponent)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
        guard let best = scored.first else { return nil }
        if scored.count > 1, scored[1].1 == best.1 { return nil }   // tie: don't guess
        return best.0
    }

    /// 0 = no match. Higher = more sure.
    static func score(course: String, folder: String) -> Int {
        let c = words(course), f = words(folder)
        let cJoined = c.joined(), fJoined = f.joined()
        guard !cJoined.isEmpty, !fJoined.isEmpty else { return 0 }
        if cJoined == fJoined { return 100 }
        if Set(f).isSubset(of: Set(c)) || Set(c).isSubset(of: Set(f)) { return 80 }   // "פונקציות מרוכבות" ⊂ "פונקציות מרוכבות 1"
        if fJoined.count >= 3, cJoined.contains(fJoined) { return 60 }
        if cJoined.count >= 3, fJoined.contains(cJoined) { return 60 }
        // Every folder word appears in the course name, allowing one typo in long words
        // ("פיזיקה" ≈ "פיסיקה"). Short words and numbers must be exact ("2" ≠ "1").
        if f.allSatisfy({ fw in c.contains { cw in cw == fw || (fw.count >= 4 && cw.count >= 4 && oneEditApart(cw, fw)) } }) {
            return 70
        }
        // Acronym: "משוואות דיפרנציאליות חלקיות" → "מדח" = "מד״ח"
        let initials = String(c.filter { $0.count >= 2 && Int($0) == nil }.compactMap(\.first))
        if fJoined.count >= 2, initials == fJoined { return 50 }
        return 0
    }

    /// True if a and b differ by one letter changed, added or removed.
    static func oneEditApart(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 1 { return false }
        var i = 0, j = 0, edits = 0
        while i < x.count && j < y.count {
            if x[i] == y[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if x.count > y.count { i += 1 } else if y.count > x.count { j += 1 } else { i += 1; j += 1 }
        }
        return edits + (x.count - i) + (y.count - j) <= 1
    }

    /// "30 - אלגברה ב'" → ["אלגברה", "2"]   ("מד״ח" → ["מדח"])
    static func words(_ text: String) -> [String] {
        var t = text
        // Leading course number: "30 - ", "104031 – "
        if let r = t.range(of: #"^\s*\d+\s*[-–:]\s*"#, options: .regularExpression) { t.removeSubrange(r) }
        // Gershayim / geresh / quotes don't matter: ״ " ׳ ' ` ”
        t = t.components(separatedBy: CharacterSet(charactersIn: "״\"׳'`”“’")).joined()
        // Split letters from digits: "2ממ" → "2 ממ"
        t = t.replacingOccurrences(of: #"(\d)(\p{L})"#, with: "$1 $2", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(\p{L})(\d)"#, with: "$1 $2", options: .regularExpression)
        let hebrewNumbers: [String: String] = ["א": "1", "ב": "2", "ג": "3", "ד": "4", "ה": "5", "ו": "6", "ז": "7", "ח": "8", "ט": "9"]
        return t.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { hebrewNumbers[$0] ?? $0 }   // a lone "ב" after a name means part 2
    }
}

/// One course can appear under several names in the calendar:
/// "פיזיקה 1" and "פיזיקה 1 דנה" (lecture vs. a TA's tutorial). We merge them:
/// 1. your own merges (⛱ → תיקיות קורסים → מזג קורסים), saved in courses.json as "merge:<name>": "<into>";
/// 2. the same course number at the start of the title;
/// 3. a name that is another course's name + one extra word (the extra word = group, e.g. "דנה").
enum CourseNames {
    private static var auto: [String: String] = [:]     // full name → course name

    static func learn(titles: [String], numbers: [String?]) {
        var map: [String: String] = [:]
        // Same course number → the shortest name wins.
        var byNumber: [String: [String]] = [:]
        for (t, n) in zip(titles, numbers) { if let n { byNumber[n, default: []].append(t) } }
        for names in byNumber.values {
            guard let shortest = names.min(by: { $0.count < $1.count }) else { continue }
            for n in names where n != shortest { map[n] = shortest }
        }
        // "X Y" where "X" is also a course → same course, Y is the group.
        let unique = Set(titles)
        for name in unique where map[name] == nil {
            let w = name.split(separator: " ")
            guard w.count >= 2 else { continue }
            let base = w.dropLast().joined(separator: " ")
            if unique.contains(base) { map[name] = base }
        }
        auto = map
    }

    /// (course, group). The group is the leftover words, if any.
    static func canonical(_ name: String) -> (String, String?) {
        let target = merges()[name] ?? auto[name] ?? name
        guard target != name else { return (name, nil) }
        let extra = name.hasPrefix(target) ? String(name.dropFirst(target.count)).trimmingCharacters(in: .whitespaces) : ""
        return (target, extra.isEmpty ? nil : extra)
    }

    static func merges() -> [String: String] {
        guard let data = try? Data(contentsOf: CourseFolders.overridesURL),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        var result: [String: String] = [:]
        for (k, v) in dict where k.hasPrefix("merge:") { result[String(k.dropFirst("merge:".count))] = v }
        return result
    }

    static func merge(_ name: String, into target: String) {
        CourseFolders.setValue(target, forKey: "merge:" + name)
    }
    static func unmerge(_ name: String) {
        CourseFolders.setValue(nil, forKey: "merge:" + name)
    }
    /// Names that were merged automatically (for the menu).
    static var autoMerged: [String: String] { auto }
}
