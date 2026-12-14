import AppKit
import SwiftUI

/// One focus block: "עבודה על תרגיל" in a course for 25/50 minutes.
struct FocusBlock: Equatable {
    let course: String
    let minutes: Int
    var start: Date
    /// Seconds already worked before a pause (a class started in the middle).
    var workedBeforePause: TimeInterval = 0
    /// Set while paused (class mode); the clock doesn't run.
    var pausedAt: Date?

    var worked: TimeInterval {
        workedBeforePause + (pausedAt == nil ? Date().timeIntervalSince(start) : 0)
    }
    var remaining: TimeInterval { max(0, Double(minutes) * 60 - worked) }
    var progress: Double { min(1, worked / (Double(minutes) * 60)) }
    var color: Color { FocusTimer.color(for: course) }
}

/// The focus timer. Logs every block to ~/.study-island/focus-log.jsonl
/// (course, start, planned minutes, minutes worked, completed or abandoned).
@Observable
final class FocusTimer {
    private(set) var current: FocusBlock?

    /// AppDelegate hooks: Noodle pause, the "done" peek.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onFinish: ((FocusBlock) -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let persist: Bool

    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".study-island/focus-log.jsonl")

    /// The one timer the app uses (views read it directly).
    static let shared = FocusTimer()

    init(persist: Bool = true) { self.persist = persist }

    var isRunning: Bool { current != nil && current?.pausedAt == nil }

    func start(course: String, minutes: Int) {
        if let current { log(current, completed: false) }    // starting a new one replaces the old
        current = FocusBlock(course: course, minutes: minutes, start: Date())
        startTicking()
        onChange?()
    }

    /// "סיים": stop early (logged as not completed).
    func stop() {
        guard let current else { return }
        log(current, completed: false)
        self.current = nil
        timer?.invalidate()
        onChange?()
    }

    /// A class started: freeze the clock. `resume()` continues when it ends.
    func pause() {
        guard var block = current, block.pausedAt == nil else { return }
        block.workedBeforePause = block.worked
        block.pausedAt = Date()
        current = block
        onChange?()
    }

    func resume() {
        guard var block = current, block.pausedAt != nil else { return }
        block.pausedAt = nil
        block.start = Date()
        current = block
        onChange?()
    }

    private func startTicking() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        guard let block = current, block.pausedAt == nil, block.remaining <= 0 else { return }
        log(block, completed: true)
        current = nil
        timer?.invalidate()
        onChange?()
        onFinish?(block)
    }

    // MARK: - Log

    private func log(_ block: FocusBlock, completed: Bool) {
        guard persist else { return }
        let worked = Int((block.worked / 60).rounded())
        guard worked >= 1 else { return }       // started and stopped by mistake: skip
        let entry: [String: Any] = [
            "course": block.course,
            "start": ISO8601DateFormatter().string(from: block.start),
            "day": Self.dayString(Date()),
            "planned": block.minutes,
            "minutes": worked,
            "completed": completed,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.withoutEscapingSlashes]) else { return }
        try? FileManager.default.createDirectory(at: Self.logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: Self.logURL) {
            handle.seekToEndOfFile()
            handle.write(data + Data("\n".utf8))
            try? handle.close()
        } else {
            try? (data + Data("\n".utf8)).write(to: Self.logURL)
        }
    }

    /// Minutes worked per course on a given day (for the evening recap).
    static func minutesByCourse(on day: Date = Date()) -> [(course: String, minutes: Int)] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        let today = dayString(day)
        var total: [String: Int] = [:]
        for line in text.split(separator: "\n") {
            guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  json["day"] as? String == today,
                  let course = json["course"] as? String,
                  let minutes = json["minutes"] as? Int else { continue }
            total[course, default: 0] += minutes
        }
        return total.map { ($0.key, $0.value) }.sorted { $0.minutes > $1.minutes }
    }

    /// Focus minutes of blocks that started between two times (Noodle's week).
    static func minutes(from start: Date, to end: Date) -> Int {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return 0 }
        let iso = ISO8601DateFormatter()
        var total = 0
        for line in text.split(separator: "\n") {
            guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let started = (json["start"] as? String).flatMap(iso.date(from:)),
                  started >= start, started < end,
                  let minutes = json["minutes"] as? Int else { continue }
            total += minutes
        }
        return total
    }

    static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// Each course gets its own stable color.
    /// The first course gets the first color, the next one the next color… (remembered,
    /// so a course keeps its color and two courses don't share one until there are > 8).
    static func color(for course: String) -> Color {
        let palette: [Color] = [.cyan, .pink, .orange, .mint, .purple, .yellow, .teal, .indigo]
        if colorIndex.isEmpty, persistColors {
            colorIndex = UserDefaults.standard.dictionary(forKey: "courseColors") as? [String: Int] ?? [:]
        }
        if colorIndex[course] == nil {
            colorIndex[course] = colorIndex.count % palette.count
            if persistColors { UserDefaults.standard.set(colorIndex, forKey: "courseColors") }
        }
        return palette[colorIndex[course]! % palette.count]
    }
    private static var colorIndex: [String: Int] = [:]
    /// Snapshots turn this off so demo names don't take real colors.
    static var persistColors = true

    // MARK: - Snapshots

    func setDemo(_ block: FocusBlock?) { current = block }
}

/// Small ring that fills up as the block goes on, used in the island's right ear.
struct FocusRing: View {
    let block: FocusBlock
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            Circle().stroke(block.color.opacity(0.25), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: block.progress)
                .stroke(block.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// The "עבודה על תרגיל" menu: pick a course, then 25/50 minutes.
/// Used in the ⛱ menu and by the button in the open island.
final class FocusMenu: NSObject {
    static let shared = FocusMenu()
    var focus: FocusTimer?
    var calendar: CalendarStore?
    /// Also open the course folder when a block starts (remembered).
    static var openFolderOnStart: Bool {
        get { UserDefaults.standard.bool(forKey: "focusOpenFolder") }
        set { UserDefaults.standard.set(newValue, forKey: "focusOpenFolder") }
    }

    /// Courses from the class calendar; if none, the course folders.
    var courses: [String] {
        let fromCalendar = calendar?.upcomingCourses ?? []
        if !fromCalendar.isEmpty { return fromCalendar }
        return CourseFolders.candidateFolders().map(\.lastPathComponent).sorted()
    }

    func build() -> NSMenu {
        let menu = NSMenu()
        if let current = focus?.current {
            let left = Int(ceil(current.remaining / 60))
            let status = NSMenuItem(title: "עובד על \(current.course) · נשארו \(left) דק׳", action: nil, keyEquivalent: "")
            status.isEnabled = false
            menu.addItem(status)
            menu.addItem(item("סיים עכשיו", #selector(stop)))
            menu.addItem(.separator())
        }
        if calendar?.classMode != nil {
            let busy = NSMenuItem(title: "אי אפשר בזמן שיעור 📚", action: nil, keyEquivalent: "")
            busy.isEnabled = false
            menu.addItem(busy)
            return menu
        }
        for course in courses {
            let parent = NSMenuItem(title: course, action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for minutes in Config.focusPresets {
                let line = item("\(minutes) דקות", #selector(start(_:)))
                line.representedObject = [course, String(minutes)]
                sub.addItem(line)
            }
            parent.submenu = sub
            menu.addItem(parent)
        }
        menu.addItem(.separator())
        let open = item("פתח גם את תיקיית הקורס", #selector(toggleOpenFolder))
        open.state = Self.openFolderOnStart ? .on : .off
        menu.addItem(open)
        return menu
    }

    /// For the island button: show the menu right under the mouse.
    func popUp() {
        NSApp.activate(ignoringOtherApps: true)
        build().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func start(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], let minutes = Int(pair[1]) else { return }
        focus?.start(course: pair[0], minutes: minutes)
        if Self.openFolderOnStart, let url = CourseFolders.folder(for: pair[0]) { NSWorkspace.shared.open(url) }
    }
    @objc private func stop() { focus?.stop() }
    @objc private func toggleOpenFolder() { Self.openFolderOnStart.toggle() }
}
