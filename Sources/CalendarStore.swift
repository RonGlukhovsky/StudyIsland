import EventKit
import Observation
import SwiftUI

/// The next class, as shown in the island.
struct ClassInfo: Equatable {
    let id: String            // event id + start time (unique per occurrence)
    let course: String        // event title without the "הרצאה/תרגול" part
    let kind: String?         // "הרצאה", "תרגול", "מעבדה"… if the title says so
    var group: String? = nil  // extra word after the course name, e.g. the TA "דנה"
    /// "תרגול · דנה"
    var kindText: String? {
        let parts = [kind, group].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    let location: String?     // building + room (the event's location)
    let start: Date
    var end: Date = .distantFuture

    var minutesUntil: Int { Int(ceil(start.timeIntervalSinceNow / 60)) }
}

/// An upcoming deadline / exam for the radar.
struct Deadline: Identifiable, Equatable {
    let id: String
    let title: String
    let date: Date
    /// Short course name (the course folder's name), when we could tell. Shown as "מבוא למדמ״ח · HW4".
    var course: String? = nil
    /// Moodle course number ("01040012"), to match it to your tasks file.
    var courseNumber: String? = nil
    /// Still to do, postponed ("נדחה"), or handed in today (crossed out). See Submitted.swift.
    enum Mark: Equatable { case open, deferred, done(manual: Bool) }
    var mark: Mark = .open

    var displayTitle: String {
        guard let course else { return title }
        // Don't repeat it if the title already says the course ("תרגיל 5 – מד״ח").
        let t = CourseFolders.words(title), c = CourseFolders.words(course)
        return c.allSatisfy(t.contains) ? title : "\(course) · \(title)"
    }

    var hoursLeft: Double { date.timeIntervalSinceNow / 3600 }

    /// green > 7 days, yellow 2–7 days, red < 48 hours
    var color: Color {
        hoursLeft < 48 ? .red : (hoursLeft <= 7 * 24 ? .yellow : .green)
    }
    var emoji: String { hoursLeft < 48 ? "🔴" : (hoursLeft <= 7 * 24 ? "🟡" : "🟢") }

    /// "בעוד 5 ימים", "מחר", "בעוד 3 שע׳"
    var whenText: String {
        let hours = Int(hoursLeft)
        if hours < 1 { return "עוד פחות משעה" }
        if hours < 24 { return "בעוד \(hours) שע׳" }
        let days = Calendar.current.dateComponents([.day],
                                                   from: Calendar.current.startOfDay(for: Date()),
                                                   to: Calendar.current.startOfDay(for: date)).day ?? 0
        return days <= 1 ? "מחר" : "בעוד \(days) ימים"
    }
}

/// Reads the macOS Calendar (which includes your synced Google calendars) via EventKit.
/// Works out the next class and the deadlines, refreshing every minute and whenever the calendar changes.
@Observable
final class CalendarStore {
    private(set) var hasAccess = false
    private(set) var nextClass: ClassInfo?
    /// A class event from the class calendars that is happening right now.
    private(set) var currentClass: ClassInfo?
    /// Fake "class now" for testing (POST /class-test). Never written to your calendar.
    var simulatedClass: ClassInfo? { didSet { checkClassModeTransition() } }
    /// Course names in the class calendars over the next 2 weeks (for the folder menu).
    private(set) var upcomingCourses: [String] = []

    // MARK: Class mode

    /// "מצב שיעור אוטומטי" (menu ⛱). On by default.
    var classModeAuto: Bool = UserDefaults.standard.object(forKey: "classModeAuto") as? Bool ?? true {
        didSet { UserDefaults.standard.set(classModeAuto, forKey: "classModeAuto"); checkClassModeTransition() }
    }
    /// "כבה מצב שיעור עכשיו": ignore this one class (e.g. a cancelled lecture).
    var dismissedClassID: String? { didSet { checkClassModeTransition() } }

    /// The class you're in right now, if class mode applies.
    var classMode: ClassInfo? {
        guard classModeAuto, let c = simulatedClass ?? currentClass,
              c.id != dismissedClassID, c.end > Date() else { return nil }
        return c
    }

    /// Called when class mode starts / ends (AppDelegate silences things and shows a peek).
    @ObservationIgnored var onClassModeStart: ((ClassInfo) -> Void)?
    @ObservationIgnored var onClassModeEnd: ((ClassInfo) -> Void)?
    @ObservationIgnored private var lastClassMode: ClassInfo?
    @ObservationIgnored private var endCheck: DispatchWorkItem?

    private func checkClassModeTransition() {
        let now = classMode
        guard now?.id != lastClassMode?.id else { return }
        if let old = lastClassMode { onClassModeEnd?(old) }
        lastClassMode = now
        if let now {
            onClassModeStart?(now)
            // Re-check right when the class ends (don't wait for the 30s refresh).
            let check = DispatchWorkItem { [weak self] in self?.checkClassModeTransition() }
            endCheck?.cancel()
            endCheck = check
            DispatchQueue.main.asyncAfter(deadline: .now() + max(1, now.end.timeIntervalSinceNow + 1), execute: check)
        }
    }
    /// What's still to do (everything else uses this: briefing, menu, "next deadline").
    private(set) var deadlines: [Deadline] = []
    /// Handed in today: shown crossed out at the end of the radar until midnight.
    private(set) var doneToday: [Deadline] = []
    @ObservationIgnored private var allDeadlines: [Deadline] = []
    /// All calendars macOS knows about, for the menu bar pickers.
    private(set) var calendars: [EKCalendar] = []

    /// Which calendars count as "classes" / "deadlines" (saved, by calendar id).
    var classCalendarIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(classCalendarIDs), forKey: "classCalendars"); refresh() }
    }
    var deadlineCalendarIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(deadlineCalendarIDs), forKey: "deadlineCalendars"); refresh() }
    }

    /// Called when a class is `Config.classAlertMinutes` away (course, minutes).
    @ObservationIgnored var onClassAlert: ((ClassInfo, Int) -> Void)?

    @ObservationIgnored private let eventStore = EKEventStore()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var alertsFired: Set<String> = []

    init(connect: Bool = true) {
        classCalendarIDs = Set(UserDefaults.standard.stringArray(forKey: "classCalendars") ?? [])
        deadlineCalendarIDs = Set(UserDefaults.standard.stringArray(forKey: "deadlineCalendars") ?? [])
        guard connect else { return }
        requestAccess()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: eventStore,
                                               queue: .main) { [weak self] _ in self?.refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
    }

    /// Shows macOS's "allow calendar access" prompt the first time.
    func requestAccess() {
        eventStore.requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.hasAccess = granted
                self?.refresh()
            }
        }
    }

    // MARK: - Refresh

    func refresh() {
        guard hasAccess else { return }
        calendars = eventStore.calendars(for: .event).sorted { $0.title < $1.title }
        upcomingCourses = findUpcomingCourses()      // first: it also learns which names are the same course
        nextClass = findNextClass()
        currentClass = findCurrentClass()
        setDeadlines(findDeadlines())
        // Moodle export links (subscribed deadline calendars whose title is the link): read the courses.
        let links = calendars.filter { effectiveDeadlineCalendarIDs.contains($0.calendarIdentifier) && ($0.title.hasPrefix("http") || $0.title.hasPrefix("webcal")) }
            .map(\.title)
        MoodleCourses.refreshIfNeeded(links: links) { [weak self] in
            guard let self else { return }
            self.setDeadlines(self.findDeadlines())
        }
        checkClassAlerts()
        checkClassModeTransition()
    }

    private func setDeadlines(_ all: [Deadline]) {
        allDeadlines = all
        SubmittedTasks.shared.reloadIfChanged()
        (deadlines, doneToday) = SubmittedTasks.shared.split(all)
    }

    /// "הגשתי ✓" on a radar row (kept only in ~/.study-island/submitted.json).
    func markSubmitted(_ deadline: Deadline) {
        SubmittedTasks.shared.markSubmitted(deadline.id)
        setDeadlines(allDeadlines)
    }
    func undoSubmitted(_ deadline: Deadline) {
        SubmittedTasks.shared.undo(deadline.id)
        setDeadlines(allDeadlines)
    }

    /// If you haven't picked class calendars yet, guess by name (e.g. "Courses", "CheeseFork").
    var effectiveClassCalendars: [EKCalendar] {
        if !classCalendarIDs.isEmpty {
            return calendars.filter { classCalendarIDs.contains($0.calendarIdentifier) }
        }
        return calendars.filter { cal in Config.classCalendarGuesses.contains { cal.title.localizedCaseInsensitiveContains($0) } }
    }

    /// Same for deadlines: guess calendars named like "moodle" until you pick one.
    var effectiveDeadlineCalendarIDs: Set<String> {
        if !deadlineCalendarIDs.isEmpty { return deadlineCalendarIDs }
        return Set(calendars.filter { cal in Config.deadlineCalendarGuesses.contains { cal.title.localizedCaseInsensitiveContains($0) } }
            .map(\.calendarIdentifier))
    }

    private func findNextClass() -> ClassInfo? {
        let cals = effectiveClassCalendars
        guard !cals.isEmpty else { return nil }
        let now = Date()
        let predicate = eventStore.predicateForEvents(withStart: now, end: now.addingTimeInterval(7 * 24 * 3600),
                                                      calendars: cals)
        let event = eventStore.events(matching: predicate)
            .filter { !$0.isAllDay && $0.startDate > now }
            .min { $0.startDate < $1.startDate }
        return event.map(Self.info)
    }

    /// The class happening right now (started, not ended yet).
    private func findCurrentClass() -> ClassInfo? {
        let cals = effectiveClassCalendars
        guard !cals.isEmpty else { return nil }
        let now = Date()
        let predicate = eventStore.predicateForEvents(withStart: now.addingTimeInterval(-6 * 3600), end: now.addingTimeInterval(60),
                                                      calendars: cals)
        return eventStore.events(matching: predicate)
            .filter { !$0.isAllDay && $0.startDate <= now && $0.endDate > now }
            .min { $0.startDate < $1.startDate }
            .map(Self.info)
    }

    private func findUpcomingCourses() -> [String] {
        let cals = effectiveClassCalendars
        guard !cals.isEmpty else { return [] }
        let now = Date()
        let predicate = eventStore.predicateForEvents(withStart: now, end: now.addingTimeInterval(14 * 24 * 3600), calendars: cals)
        let events = eventStore.events(matching: predicate).filter { !$0.isAllDay }
        CourseNames.learn(titles: events.map { Self.rawCourse($0).name }, numbers: events.map { Self.rawCourse($0).number })
        return Array(Set(events.map { Self.info($0).course })).sorted()
    }

    /// Title → (course number if the title starts with one, name without the number/kind).
    private static func rawCourse(_ event: EKEvent) -> (number: String?, name: String) {
        var (course, _) = splitTitle(event.title ?? "")
        var number: String?
        // "01140071 - פיזיקה 1" (course number) or "30 - חדו״א 2" (group number)
        if let r = course.range(of: #"^\s*\d+\s*[-–]\s*"#, options: .regularExpression), r.upperBound < course.endIndex {
            let digits = course[r].filter(\.isNumber)
            if digits.count >= 6 { number = String(digits) }
            course.removeSubrange(r)
        }
        return (number, course.trimmingCharacters(in: .whitespaces))
    }

    /// Today's classes from the class calendars (for the briefing and the recap).
    func classes(on day: Date) -> [ClassInfo] {
        if let demoDay = demoDayClasses { return demoDay }
        let cals = effectiveClassCalendars
        guard hasAccess, !cals.isEmpty else { return [] }
        let start = Calendar.current.startOfDay(for: day)
        let end = start.addingTimeInterval(24 * 3600)
        return eventStore.events(matching: eventStore.predicateForEvents(withStart: start, end: end, calendars: cals))
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
            .map(Self.info)
    }

    private static func info(_ event: EKEvent) -> ClassInfo {
        let (_, kind) = splitTitle(event.title ?? "")
        // "30 - פיזיקה 1 דנה" → course "פיזיקה 1", group "דנה" (see CourseNames)
        let (course, group) = CourseNames.canonical(rawCourse(event).name)
        let location = event.location?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ClassInfo(id: "\(event.eventIdentifier ?? "")@\(event.startDate.timeIntervalSince1970)",
                         course: course, kind: kind, group: group,
                         location: (location?.isEmpty ?? true) ? nil : location,
                         start: event.startDate, end: event.endDate)
    }

    /// Testing: pretend a class started now and lasts `minutes`.
    func simulateClass(minutes: Double, course: String? = nil) {
        let name = course ?? nextClass?.course ?? "שיעור לדוגמה"
        simulatedClass = ClassInfo(id: "sim-\(Date().timeIntervalSince1970)", course: name, kind: nextClass?.kind,
                                   location: nextClass?.location, start: Date(),
                                   end: Date().addingTimeInterval(minutes * 60))
    }

    /// "אלגברה 1 - תרגול" → ("אלגברה 1", "תרגול")
    static func splitTitle(_ title: String) -> (String, String?) {
        let kinds: [(String, [String])] = [
            ("הרצאה", ["הרצאה", "lecture"]),
            ("תרגול", ["תרגול", "tutorial", "recitation"]),
            ("מעבדה", ["מעבדה", "lab"]),
            ("סדנה", ["סדנה", "workshop"]),
        ]
        for (label, words) in kinds {
            for word in words where title.localizedCaseInsensitiveContains(word) {
                let course = title.replacingOccurrences(of: word, with: "", options: .caseInsensitive)
                    .trimmingCharacters(in: CharacterSet(charactersIn: " -–:|()[]"))
                return (course.isEmpty ? title : course, label)
            }
        }
        return (title, nil)
    }

    /// Next 14 days: everything in the "הגשות" calendars + any event whose title looks like a deadline.
    private func findDeadlines() -> [Deadline] {
        let now = Date()
        let predicate = eventStore.predicateForEvents(withStart: now,
                                                      end: now.addingTimeInterval(Config.radarDays * 24 * 3600),
                                                      calendars: nil)   // nil = all calendars
        let deadlineCalendars = effectiveDeadlineCalendarIDs
        return eventStore.events(matching: predicate)
            .filter { event in
                deadlineCalendars.contains(event.calendar.calendarIdentifier)
                    || Config.deadlineKeywords.contains { (event.title ?? "").localizedCaseInsensitiveContains($0) }
            }
            .map { event in
                // Moodle "due" events often have start = end = due time; all-day ones count until the end of that day.
                let date: Date = event.isAllDay ? event.endDate : event.startDate
                let raw = event.title ?? ""
                // Course: look for a known course in the title, place, notes or link of the event.
                let moodle = MoodleCourses.course(forTitle: raw)
                let number = moodle.map { String($0.prefix { $0.isNumber }) }
                let context = [raw, event.location ?? "", event.notes ?? "", event.url?.absoluteString ?? ""].joined(separator: " ")
                return Deadline(id: "\(event.eventIdentifier ?? "")@\(event.startDate.timeIntervalSince1970)",
                                title: Self.cleanDeadlineTitle(raw), date: date,
                                course: Self.courseFolderName(moodle: moodle)
                                    ?? CourseFolders.course(mentionedIn: context, knownCourses: upcomingCourses),
                                courseNumber: (number?.count ?? 0) >= 6 ? number : nil)
            }
            .filter { $0.date > now }
            .sorted { $0.date < $1.date }
    }

    /// Moodle's course name ("מבוא למדעי המחשב", maybe with a number) → the short folder name.
    static func courseFolderName(moodle: String?) -> String? {
        guard let moodle else { return nil }
        // "01040012.200" → course number "01040012" → folder (your choice, else Config's table)
        let number = String(moodle.prefix { $0.isNumber })
        if number.count >= 6 {
            return CourseFolders.moodleFolder(forNumber: number)
        }
        var name = moodle
        if let r = name.range(of: #"^\s*\d+\s*[-–:]?\s*"#, options: .regularExpression), r.upperBound < name.endIndex {
            name.removeSubrange(r)
        }
        return CourseFolders.bestMatch(for: name)?.lastPathComponent
            ?? CourseFolders.course(mentionedIn: name, knownCourses: [])
    }

    /// Moodle titles are long: "תאריך הגשה גיליון 3", "יש להגיש את 'HW4 Submission'".
    /// Keep just the name: "גיליון 3", "HW4".
    static func cleanDeadlineTitle(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespaces)
        // Text inside quotes is the assignment's name: 'גיליון 3' / "HW4" / ״…״
        if let r = t.range(of: #"['"״“”‘’]([^'"״“”‘’]{2,})['"״“”‘’]"#, options: .regularExpression) {
            t = String(t[r].dropFirst().dropLast())
        }
        let boilerplate = ["תאריך הגשה", "מועד הגשה", "מועד אחרון להגשה", "יש להגיש את", "הגשת", "הגשה:", "להגשה:",
                           "is due", "Submission", "submission", "due"]
        for word in boilerplate {
            t = t.replacingOccurrences(of: word, with: " ")
        }
        // Moodle extras: "- הגדרות־מותאמות" (custom settings), "- להגשה עד ה-17.11 בשעה 23:59" (the date is shown anyway)
        t = t.replacingOccurrences(of: #"[-–]?\s*הגדרות[־-]מותאמות"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s*[-–]?\s*להגשה עד\s*(ה)?[-–]?\s*[\d./]+(\s*בשעה\s*[\d:]+)?"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–:·"))
        return t.isEmpty ? raw : t
    }

    // MARK: - Alerts (60 and 15 minutes before)

    private func checkClassAlerts() {
        guard let next = nextClass else { return }
        let minutes = next.minutesUntil
        for alertAt in Config.classAlertMinutes where minutes <= alertAt && minutes > alertAt - 2 {
            let key = "\(next.id)#\(alertAt)"
            guard !alertsFired.contains(key) else { continue }
            alertsFired.insert(key)
            onClassAlert?(next, minutes)
        }
    }

    // MARK: - For snapshots only

    /// Snapshots only: today's classes.
    var demoDayClasses: [ClassInfo]?

    func setDemo(next: ClassInfo?, deadlines: [Deadline], current: ClassInfo? = nil, done: [Deadline] = []) {
        nextClass = next
        currentClass = current
        self.deadlines = deadlines
        doneToday = done
        hasAccess = true
    }
}
