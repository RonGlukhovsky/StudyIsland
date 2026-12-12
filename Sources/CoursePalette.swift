import AppKit
import SwiftUI

/// "פתח קורס" (⌃⌥C): a small Spotlight-like window.
/// Type a few letters of a course (Hebrew, acronyms like מדח, small typos are fine) → arrows → Enter,
/// then pick what to do: open the folder, the Moodle page, the latest file, or start a work block.
final class CoursePaletteController {
    static let size = CGSize(width: 460, height: 360)
    private let panel: KeyablePanel
    private let model: CoursePaletteModel

    init(calendar: CalendarStore, focus: FocusTimer) {
        model = CoursePaletteModel(calendar: calendar, focus: focus)
        panel = KeyablePanel(contentRect: NSRect(origin: .zero, size: Self.size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.contentView = FirstMouseHostingView(rootView: CoursePaletteView(model: model))
        model.close = { [weak self] in self?.hide() }

        // Clicked somewhere else → close, like Spotlight.
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel,
                                               queue: .main) { [weak self] _ in self?.hide() }
    }

    func toggle() { panel.isVisible ? hide() : show() }

    func show() {
        model.reset()
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - Self.size.width / 2, y: f.maxY - Self.size.height - f.height * 0.18))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() { panel.orderOut(nil) }
}

/// One thing you can do with a course.
struct CourseAction: Identifiable {
    let id = UUID()
    let title: String
    var detail: String? = nil
    let icon: String
    let run: () -> Void
}

@Observable
final class CoursePaletteModel {
    var query = "" { didSet { selection = 0 } }
    var selection = 0
    /// nil = choosing a course; set = choosing an action for it.
    var course: String?
    var actions: [CourseAction] = []
    /// A short message instead of the list ("העתק קישור קודם…").
    var note: String?

    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored private let calendar: CalendarStore?
    @ObservationIgnored private let focus: FocusTimer?
    /// For snapshots: a fixed course list.
    @ObservationIgnored var demoCourses: [String]?

    init(calendar: CalendarStore?, focus: FocusTimer?) {
        self.calendar = calendar
        self.focus = focus
    }

    static var lastCourse: String? {
        get { UserDefaults.standard.string(forKey: "lastPaletteCourse") }
        set { UserDefaults.standard.set(newValue, forKey: "lastPaletteCourse") }
    }

    func reset() { query = ""; course = nil; note = nil; selection = 0 }

    /// Your courses (from the class calendar), the last one you used first, filtered by what you typed.
    var courses: [String] {
        var all = demoCourses ?? calendar?.upcomingCourses ?? []
        if let last = Self.lastCourse, let i = all.firstIndex(of: last) { all.insert(all.remove(at: i), at: 0) }
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return all }
        return all.map { ($0, FuzzyMatch.score(query: query, in: $0)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    var rowCount: Int { course == nil ? courses.count : actions.count }

    func move(_ delta: Int) {
        guard rowCount > 0 else { return }
        selection = (selection + delta + rowCount) % rowCount
    }

    func enter() {
        if course == nil {
            guard courses.indices.contains(selection) else { return }
            choose(courses[selection])
        } else if actions.indices.contains(selection) {
            actions[selection].run()
        }
    }

    func back() {
        if course != nil { course = nil; note = nil; selection = 0 } else { close() }
    }

    func choose(_ name: String) {
        course = name
        Self.lastCourse = name
        selection = 0
        note = nil
        actions = makeActions(for: name)
    }

    private func makeActions(for course: String) -> [CourseAction] {
        var list: [CourseAction] = []
        let folder = CourseFolders.folder(for: course)
        list.append(CourseAction(title: folder == nil ? "בחר תיקייה לקורס" : "פתח את תיקיית הקורס",
                                 detail: folder?.lastPathComponent, icon: "folder") { [weak self] in
            self?.close()
            CourseFolders.open(course: course)
        })
        if let link = CourseLinks.moodlePage(for: course) {
            list.append(CourseAction(title: "פתח במודל", detail: link.custom ? "הקישור ששמרת" : "חיפוש הקורס במודל",
                                     icon: "graduationcap") { [weak self] in
                self?.close()
                NSWorkspace.shared.open(link.url)
            })
        }
        list.append(CourseAction(title: "שמור קישור מודל מהלוח", detail: "העתק את כתובת דף הקורס ובחר כאן",
                                 icon: "link.badge.plus") { [weak self] in
            self?.savePastedLink(for: course)
        })
        if let folder, let latest = CourseLinks.latestFile(in: folder) {
            list.append(CourseAction(title: "פתח את הקובץ האחרון", detail: latest.lastPathComponent,
                                     icon: "doc.text") { [weak self] in
                self?.close()
                NSWorkspace.shared.open(latest)
            })
        }
        let inClass = calendar?.classMode != nil
        for minutes in Config.focusPresets where !inClass {
            list.append(CourseAction(title: "התחל \(minutes) דק׳ עבודה", detail: course, icon: "timer") { [weak self] in
                self?.close()
                self?.focus?.start(course: course, minutes: minutes)
            })
        }
        return list
    }

    private func savePastedLink(for course: String) {
        let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let url = URL(string: text), url.scheme?.hasPrefix("http") == true else {
            note = "בלוח אין קישור. העתק את כתובת דף הקורס במודל ונסה שוב."
            return
        }
        CourseFolders.setValue(url.absoluteString, forKey: "moodleURL:" + course)
        actions = makeActions(for: course)
        note = "נשמר ✓ מעכשיו \"פתח במודל\" פותח את הדף הזה."
    }
}

/// Course → Moodle page and latest file.
enum CourseLinks {
    /// Your saved link for the course, or a Moodle search for the course number
    /// (host from the subscribed Moodle calendar, number from Moodle's own export).
    static func moodlePage(for course: String) -> (url: URL, custom: Bool)? {
        if let saved = CourseFolders.value(forKey: "moodleURL:" + course), let url = URL(string: saved) {
            return (url, true)
        }
        guard let host = UserDefaults.standard.string(forKey: "moodleHost"),
              let number = moodleNumber(for: course),
              let url = URL(string: "https://\(host)/course/search.php?search=\(number)") else { return nil }
        return (url, false)
    }

    /// The Moodle course number whose folder is this course's folder.
    static func moodleNumber(for course: String) -> String? {
        guard let folder = CourseFolders.folder(for: course)?.lastPathComponent else { return nil }
        let numbers = Set(Config.moodleCourseNumbers.keys).union(MoodleCourses.allNumbers)
        return numbers.sorted().first { CourseFolders.moodleFolder(forNumber: $0) == folder }
    }

    /// The most recently changed file in a folder (looks inside subfolders, skips hidden files).
    static func latestFile(in folder: URL) -> URL? {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        var best: (URL, Date)?
        var seen = 0
        for case let url as URL in walker {
            seen += 1
            if seen > 5000 { break }                       // a huge folder: good enough
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
                  let date = v.contentModificationDate else { continue }
            if best == nil || date > best!.1 { best = (url, date) }
        }
        return best?.0
    }
}

/// Forgiving search for Hebrew course names: "מדח" finds מד״ח, "הסת" finds הסתברות,
/// "מבו מדע" finds מבוא למדעי המחשב, final letters (ם/מ) and quotes don't matter.
enum FuzzyMatch {
    static func normalize(_ text: String) -> String {
        let finals: [Character: Character] = ["ך": "כ", "ם": "מ", "ן": "נ", "ף": "פ", "ץ": "צ"]
        return String(text.lowercased().compactMap { c -> Character? in
            if "״\"'׳`-_.".contains(c) { return nil }
            return finals[c] ?? c
        })
    }

    /// 0 = no match. Higher = better.
    static func score(query: String, in name: String) -> Int {
        let q = normalize(query).replacingOccurrences(of: " ", with: "")
        let n = normalize(name)
        let compact = n.replacingOccurrences(of: " ", with: "")
        guard !q.isEmpty else { return 1 }
        if compact.hasPrefix(q) { return 100 }
        if compact.contains(q) { return 80 }
        // Every typed word starts a word of the name ("מבנ נתו").
        let typedWords = normalize(query).split(separator: " ")
        let nameWords = n.split(separator: " ")
        if typedWords.count > 1, typedWords.allSatisfy({ t in nameWords.contains { $0.hasPrefix(t) } }) { return 70 }
        // Acronym: first letters of the words ("אל" → אלגברה לינארית).
        let initials = String(nameWords.compactMap(\.first))
        if initials.hasPrefix(q) { return 60 }
        // Letters in order, with gaps ("פנקצ").
        var rest = Substring(compact)
        for c in q {
            guard let i = rest.firstIndex(of: c) else { return 0 }
            rest = rest[rest.index(after: i)...]
        }
        return 30
    }
}

struct CoursePaletteView: View {
    @Bindable var model: CoursePaletteModel
    @FocusState private var focused: Bool
    var forSnapshot = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Search field (or the chosen course)
            HStack(spacing: 8) {
                Image(systemName: model.course == nil ? "magnifyingglass" : "book.closed.fill")
                    .foregroundStyle(.secondary)
                if let course = model.course {
                    Text(course).font(.system(size: 18, weight: .semibold))
                    Spacer()
                    Text("Esc חזרה").font(.system(size: 11)).foregroundStyle(.tertiary)
                } else if forSnapshot {
                    Text(model.query.isEmpty ? "איזה קורס?" : model.query)
                        .font(.system(size: 18))
                        .foregroundStyle(model.query.isEmpty ? .secondary : .primary)
                    Spacer()
                } else {
                    TextField("איזה קורס?", text: $model.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 18))
                        .focused($focused)
                }
            }
            .padding(.horizontal, 4)

            Divider()

            if let note = model.note {
                Text(note).font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 4)
            }

            VStack(spacing: 2) {
                if model.course == nil {
                    ForEach(Array(model.courses.enumerated()), id: \.element) { i, name in
                        row(icon: "book.closed", title: name, detail: i == 0 && name == CoursePaletteModel.lastCourse && model.query.isEmpty ? "אחרון" : nil,
                            selected: i == model.selection) { model.choose(name) }
                    }
                    if model.courses.isEmpty {
                        Text("אין קורס כזה").foregroundStyle(.secondary).padding(8)
                    }
                } else {
                    ForEach(Array(model.actions.enumerated()), id: \.element.id) { i, action in
                        row(icon: action.icon, title: action.title, detail: action.detail,
                            selected: i == model.selection, run: action.run)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: CoursePaletteController.size.width, height: CoursePaletteController.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { focused = true }
        .onKeyPress(.downArrow) { model.move(1); return .handled }
        .onKeyPress(.upArrow) { model.move(-1); return .handled }
        .onKeyPress(.return) { model.enter(); return .handled }
        .onKeyPress(.escape) { model.back(); return .handled }
    }

    private func row(icon: String, title: String, detail: String?, selected: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(selected ? .white : .secondary)
                Text(title).font(.system(size: 14, weight: .medium))
                if let detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(selected ? .white.opacity(0.75) : .secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
            }
            .foregroundStyle(selected ? .white : .primary)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
