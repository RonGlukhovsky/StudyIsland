import Foundation

/// What you already handed in, so the deadlines radar can drop it.
///
/// Two sources:
///  1. Your own tasks file (optional, read-only): a YAML list like
///       - id: hw-2
///         course: "01040012"          Moodle course number
///         title: "גיליון ממוחשב 2"
///         due: "2026-12-14T23:59"
///         status: done                todo | doing | done | deferred | cancelled
///     Set its path in ~/.study-island/config.json → "tasksFile". The island never writes to it.
///  2. The "הגשתי ✓" button on a radar row → ~/.study-island/submitted.json (only here).
///
/// Done items stay on the radar crossed out until the end of that day, then disappear.
@Observable
final class SubmittedTasks {
    static let shared = SubmittedTasks()

    struct ExternalTask {
        let id: String
        let course: String
        let title: String
        let due: Date?
        let status: String
    }

    private(set) var tasks: [ExternalTask] = []
    /// When the tasks file last changed (for the "עודכן לפני…" hint).
    private(set) var fileDate: Date?

    /// deadline id → when you pressed "הגשתי ✓".
    @ObservationIgnored private var manual: [String: Date] = [:]
    /// task id → when we first saw it done (so it shows crossed out for the rest of that day).
    @ObservationIgnored private var seenDone: [String: Double] = [:]

    private static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".study-island")
    private static let manualURL = folder.appendingPathComponent("submitted.json")

    init() {
        if let data = try? Data(contentsOf: Self.manualURL),
           let saved = try? JSONDecoder().decode([String: Date].self, from: data) {
            manual = saved
        }
        seenDone = UserDefaults.standard.dictionary(forKey: "externalDoneSeen") as? [String: Double] ?? [:]
        reloadIfChanged()
    }

    // MARK: - Tasks file

    var fileURL: URL? {
        guard let path = UserConfig.shared.tasksFile, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }

    /// Cheap: only re-reads when the file's date changed. Called on every calendar refresh (30 s).
    func reloadIfChanged() {
        guard let url = fileURL,
              let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        else { tasks = []; fileDate = nil; return }
        guard date != fileDate, let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        fileDate = date
        tasks = Self.parse(text)

        // First time ever: what's already done is old news (hidden, not crossed out today).
        let firstLoad = UserDefaults.standard.object(forKey: "externalDoneSeen") == nil
        for task in tasks where Self.isDone(task.status) && seenDone[task.id] == nil {
            seenDone[task.id] = firstLoad ? 0 : Date().timeIntervalSince1970
        }
        UserDefaults.standard.set(seenDone, forKey: "externalDoneSeen")
    }

    /// A tiny reader for the simple YAML list above (no YAML library needed).
    static func parse(_ text: String) -> [ExternalTask] {
        var result: [ExternalTask] = []
        var fields: [String: String] = [:]
        func flush() {
            if let id = fields["id"], let course = fields["course"], course != "null", let title = fields["title"] {
                result.append(ExternalTask(id: id, course: course, title: title,
                                           due: fields["due"].flatMap(parseDate), status: fields["status"] ?? "todo"))
            }
            fields = [:]
        }
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("#") { continue }
            var body = Substring(line)
            if body.hasPrefix("- ") { flush(); body = body.dropFirst(2) }
            else if body.hasPrefix("  ") { body = body.dropFirst(2) }
            else { continue }
            guard let colon = body.firstIndex(of: ":"), !body.hasPrefix(" ") else { continue }
            let key = String(body[..<colon])
            fields[key] = value(String(body[body.index(after: colon)...]))
        }
        flush()
        return result
    }

    /// `"text"  # comment` → text, `done   # comment` → done
    private static func value(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if let quote = s.first, quote == "\"" || quote == "'" {
            var out = "", escaped = false
            for ch in s.dropFirst() {
                if escaped { out.append(ch); escaped = false }
                else if ch == "\\" && quote == "\"" { escaped = true }
                else if ch == quote { break }
                else { out.append(ch) }
            }
            return out
        }
        let noComment = s.range(of: " #").map { String(s[..<$0.lowerBound]) } ?? s
        return noComment.trimmingCharacters(in: .whitespaces)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Jerusalem")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f
    }()
    private static func parseDate(_ s: String) -> Date? { dateFormatter.date(from: s) }

    static func isDone(_ status: String) -> Bool { status == "done" || status == "cancelled" }

    // MARK: - Matching a radar item to a task

    /// "גיליון ממוחשב 1 מכפלה פנימית - חלק א" → ("computer", 1); "HW4" → ("other", 4)
    static func key(_ title: String) -> (kind: String, number: Int?) {
        let kind = title.contains("ממוחשב") ? "computer" : (title.contains("פתוח") ? "open" : "other")
        // First 1–2 digit number that isn't part of a date like 2.12.26
        let number = title.range(of: #"(?<![\d.])\d{1,2}(?![\d.])"#, options: .regularExpression)
            .flatMap { Int(title[$0]) }
        return (kind, number)
    }

    /// Same course + same number; if several, the same kind; then the closest due date.
    /// Not sure → nil (the item just shows as usual).
    func match(_ deadline: Deadline) -> ExternalTask? {
        guard let course = deadline.courseNumber else { return nil }
        let k = Self.key(deadline.title)
        guard let number = k.number else { return nil }
        func close(_ t: ExternalTask) -> Bool {
            guard let due = t.due else { return true }
            return abs(due.timeIntervalSince(deadline.date)) < 30 * 24 * 3600
        }
        var candidates = tasks.filter { $0.course == course && Self.key($0.title).number == number && close($0) }
        if candidates.count > 1 { candidates = candidates.filter { Self.key($0.title).kind == k.kind } }
        if candidates.count > 1 {
            candidates.sort { abs(($0.due ?? .distantFuture).timeIntervalSince(deadline.date))
                            < abs(($1.due ?? .distantFuture).timeIntervalSince(deadline.date)) }
        }
        return candidates.first
    }

    // MARK: - Radar

    /// → what still needs doing (with "נדחה" tags), and what was done today (crossed out).
    func split(_ all: [Deadline]) -> (open: [Deadline], doneToday: [Deadline]) {
        var open: [Deadline] = [], done: [Deadline] = []
        let cal = Calendar.current
        for var d in all {
            if let when = manual[d.id] {
                if cal.isDateInToday(when) { d.mark = .done(manual: true); done.append(d) }
                continue
            }
            if let task = match(d) {
                if Self.isDone(task.status) {
                    let seen = Date(timeIntervalSince1970: seenDone[task.id] ?? 0)
                    if cal.isDateInToday(seen) { d.mark = .done(manual: false); done.append(d) }
                    continue
                }
                if task.status == "deferred" { d.mark = .deferred }
            }
            open.append(d)
        }
        hiddenCount = all.count - open.count - done.count
        return (open, done)
    }

    /// How many radar items the last split hid (for /calendars).
    @ObservationIgnored private(set) var hiddenCount = 0

    func markSubmitted(_ id: String) { manual[id] = Date(); saveManual() }
    func undo(_ id: String) { manual[id] = nil; saveManual() }

    private func saveManual() {
        // Forget marks older than a month.
        manual = manual.filter { $0.value > Date().addingTimeInterval(-30 * 24 * 3600) }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(manual) { try? data.write(to: Self.manualURL, options: .atomic) }
    }

    /// For the ⛱ menu: "My tasks: עודכן לפני 12 דק׳"
    var menuLine: String? {
        guard fileURL != nil else { return nil }
        let name = UserConfig.shared.tasksName
        guard let fileDate else { return "\(name): הקובץ לא נמצא" }
        let minutes = Int(Date().timeIntervalSince(fileDate) / 60)
        let ago = minutes < 1 ? "עכשיו" : minutes < 60 ? "לפני \(minutes) דק׳"
            : minutes < 48 * 60 ? "לפני \(minutes / 60) ש׳" : "לפני \(minutes / 1440) ימים"
        return "\(name): עודכן \(ago)"
    }
}
