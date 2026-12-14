import AppKit
import Observation

/// What a Claude Code session is doing right now.
enum AgentStatus: String, Codable {
    case idle      // session opened, no prompt yet
    case running   // working on your prompt
    case done      // finished (Stop)
    case waiting   // needs you: approval or input (Notification)

    var label: String {
        switch self {
        case .idle: "פתוח"
        case .running: "עובד…"
        case .done: "סיים"
        case .waiting: "מחכה לך"
        }
    }

    /// Used to sort rows: the things that need you come first.
    var priority: Int {
        switch self {
        case .waiting: 0
        case .running: 1
        case .done: 2
        case .idle: 3
        }
    }
}

struct AgentSession: Identifiable, Codable {
    let id: String          // Claude Code's session_id
    var project: String     // display name (see ProjectNames)
    var automated: Bool     // scheduled / headless run: shown quietly, never alerts
    var cwd: String = ""    // working folder (used to find the project's windows)
    var fromDesktopApp = false // runs inside the Claude desktop app (not a terminal)
    var unseen = false      // finished, and you haven't opened the island since
    var started: Date? = nil // when we first heard of this session (the session clock)
    var seenAt: Date? = nil  // when you opened the island after it finished (cleaned up 10 min later)

    /// Words to look for in window titles: the display name, the folder, and the repo folder.
    var windowTitleHints: [String] {
        var hints = [project, URL(fileURLWithPath: cwd).lastPathComponent]
        if let repo = ProjectNames.repoRootName(forCwd: cwd) { hints.append(repo) }
        return Array(Set(hints.filter { !$0.isEmpty }))
    }
    var status: AgentStatus
    var lastChange: Date    // when the status last changed (shown in the row)
    var lastSeen: Date      // when we last heard anything (used for the 2h cleanup)
}

/// The short "agent done!" pop-up shown when the island auto-expands.
struct IslandAlert: Equatable {
    enum Kind { case done, waiting, classSoon, classStart, classEnd, focusDone, eyes, levelUp }
    let id = UUID()
    let created = Date()
    let kind: Kind
    let project: String       // project name, or course name for classSoon
    var detail: String? = nil // e.g. "בעוד 15 דק׳ · בניין 1 · 12"
    var minutes: Int? = nil   // classSoon: minutes until class

    /// Short text for the "peek" (the island widens a little and shows this).
    var peekText: String {
        switch kind {
        case .classSoon: if let minutes { return "\(minutes)′ · \(project)" }
        case .classStart: return project
        case .focusDone, .levelUp: return detail ?? project
        case .eyes: return "תסתכל רחוק · 20 שנ׳"
        case .classEnd: return detail.map { "נגמר · ✓ \($0)" } ?? "השיעור נגמר"
        default: break
        }
        return project
    }
}

/// All the app's state. Views read it; `handle(event:body:)` changes it.
/// `@Observable` makes SwiftUI redraw automatically when a property changes.
@Observable
final class AgentStore {
    /// Saved to ~/.study-island/sessions.json, so restarting the app doesn't lose running sessions.
    var sessions: [String: AgentSession] = [:] {
        didSet { scheduleSave() }
    }
    var alert: IslandAlert?

    /// Set while you're in class (class mode): agents are still tracked and the ring
    /// still turns green/orange, but there is no sound and no peek.
    var inClass = false
    /// Set during a focus block: peeks still show, but without sound.
    var focusing = false
    /// Projects that finished while you were in class (shown when the class ends).
    private(set) var finishedDuringClass: [String] = []

    /// Projects that never play a sound / auto-open the island (still listed).
    var mutedProjects: Set<String> {
        didSet { if persist { UserDefaults.standard.set(Array(mutedProjects), forKey: "mutedProjects") } }
    }
    /// Projects that are not shown in the island at all.
    var hiddenProjects: Set<String> {
        didSet { if persist { UserDefaults.standard.set(Array(hiddenProjects), forKey: "hiddenProjects") } }
    }

    static let alertDuration: TimeInterval = 3
    static let idleTimeout: TimeInterval = 2 * 60 * 60

    // Details of the event being handled right now (used by update()).
    @ObservationIgnored private var currentCwd = ""
    @ObservationIgnored private var currentFromDesktop = false
    @ObservationIgnored private var alertDismiss: DispatchWorkItem?
    @ObservationIgnored private var cleanupTimer: Timer?

    /// `persist: false` = demo store for snapshots: never reads or writes your real files/settings.
    @ObservationIgnored private let persist: Bool

    init(persist: Bool = true) {
        self.persist = persist
        mutedProjects = persist ? Set(UserDefaults.standard.stringArray(forKey: "mutedProjects") ?? []) : []
        hiddenProjects = persist ? Set(UserDefaults.standard.stringArray(forKey: "hiddenProjects") ?? []) : []
        showAutomated = persist ? UserDefaults.standard.bool(forKey: "showAutomated") : false
        if persist { loadSessions(); loadAutomatedToday() }
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.removeIdleSessions()
        }
    }

    /// Sessions that are not in a hidden project.
    var visibleSessions: [AgentSession] {
        sessions.values.filter { !hiddenProjects.contains($0.project) && (showAutomated || !$0.automated) }
    }

    /// Scheduled / headless runs are hidden unless you turn this on (⛱ "הצג הרצות אוטומטיות").
    var showAutomated: Bool {
        didSet { if persist { UserDefaults.standard.set(showAutomated, forKey: "showAutomated") } }
    }

    /// One row per project: its sessions, the most important first.
    struct ProjectGroup: Identifiable {
        let project: String
        let sessions: [AgentSession]
        var id: String { project }
        var main: AgentSession { sessions[0] }
    }
    /// waiting > running > done (new) > done > open
    static func rank(_ s: AgentSession) -> Int {
        switch s.status {
        case .waiting: 0
        case .running: 1
        case .done: s.unseen ? 2 : 3
        case .idle: 4
        }
    }
    var groupedSessions: [ProjectGroup] {
        let byProject = Dictionary(grouping: visibleSessions, by: \.project)
        return byProject.map { project, list in
            ProjectGroup(project: project, sessions: list.sorted {
                Self.rank($0) != Self.rank($1) ? Self.rank($0) < Self.rank($1) : $0.lastChange > $1.lastChange
            })
        }
        .sorted {
            if $0.main.automated != $1.main.automated { return !$0.main.automated }
            return Self.rank($0.main) != Self.rank($1.main) ? Self.rank($0.main) < Self.rank($1.main)
                : $0.main.lastChange > $1.main.lastChange
        }
    }

    /// Automated runs today, per project (for the small gray "notes-bot · 3 אוטומטיות היום" line).
    private(set) var automatedToday: [String: Int] = [:]
    @ObservationIgnored private var automatedIDs: Set<String> = []
    @ObservationIgnored private var automatedDay = ""
    private func countAutomated(_ id: String, _ project: String) {
        let day = FocusTimer.dayString(Date())
        if day != automatedDay { automatedDay = day; automatedIDs = []; automatedToday = [:] }
        guard automatedIDs.insert(id).inserted else { return }
        automatedToday[project, default: 0] += 1
        if persist {
            UserDefaults.standard.set(["day": day, "ids": Array(automatedIDs), "counts": automatedToday] as [String: Any],
                                      forKey: "automatedToday")
        }
    }
    private func loadAutomatedToday() {
        guard let saved = UserDefaults.standard.dictionary(forKey: "automatedToday"),
              saved["day"] as? String == FocusTimer.dayString(Date()) else { return }
        automatedDay = saved["day"] as? String ?? ""
        automatedIDs = Set(saved["ids"] as? [String] ?? [])
        automatedToday = saved["counts"] as? [String: Int] ?? [:]
    }

    /// Rows in display order: your own sessions before automated ones,
    /// then "needs you" first, then most recent.
    var sortedSessions: [AgentSession] {
        visibleSessions.sorted {
            if $0.automated != $1.automated { return !$0.automated }
            return $0.status.priority != $1.status.priority
                ? $0.status.priority < $1.status.priority
                : $0.lastChange > $1.lastChange
        }
    }

    /// Every project name we know about (for the menu bar mute/hide lists).
    var knownProjects: [String] {
        Set(sessions.values.map(\.project)).union(mutedProjects).union(hiddenProjects).sorted()
    }

    /// What the ring badge on the collapsed island shows (highest priority wins).
    /// Automated runs never make it orange or green.
    enum Ring { case waiting, doneUnseen, running, idle }
    var ring: Ring? {
        let visible = visibleSessions
        guard !visible.isEmpty else { return nil }
        let mine = visible.filter { !$0.automated }
        if mine.contains(where: { $0.status == .waiting }) { return .waiting }
        if mine.contains(where: { $0.unseen }) { return .doneUnseen }
        if visible.contains(where: { $0.status == .running }) { return .running }
        return .idle
    }

    /// Opening the island counts as "looking": finished agents are no longer new.
    func markAllSeen() {
        let now = Date()
        for id in sessions.keys {
            if sessions[id]?.unseen == true { sessions[id]?.unseen = false }
            if sessions[id]?.status == .done, sessions[id]?.seenAt == nil { sessions[id]?.seenAt = now }
        }
    }

    // MARK: - Events from Claude Code hooks

    /// `event` is the hook name (from the URL), `body` is the JSON Claude Code sent the hook.
    /// `automated` = scheduled task / headless run (hook.sh adds ?auto=1).
    func handle(event: String, body: Data, automated: Bool = false, fromDesktopApp: Bool = false) {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        guard let id = json["session_id"] as? String else { return }
        let cwd = json["cwd"] as? String ?? ""
        let project = ProjectNames.name(forCwd: cwd)
        currentCwd = cwd
        currentFromDesktop = fromDesktopApp
        // Quiet = no sound and no auto-open: automated runs, muted or hidden projects.
        let quiet = automated || mutedProjects.contains(project) || hiddenProjects.contains(project)

        switch event {
        case "SessionStart":
            update(id, project, .idle, automated)
        case "UserPromptSubmit", "PostToolUse":
            // PostToolUse = a tool just ran, so it is working again (e.g. after you approved something).
            update(id, project, .running, automated)
        case "Stop":
            update(id, project, .done, automated)
            if !quiet {
                sessions[id]?.unseen = true
                logFinished(project)
                if inClass {
                    if !finishedDuringClass.contains(project) { finishedDuringClass.append(project) }
                } else {
                    showAlert(.done, project: project)
                }
            }
        case "Notification":
            // Claude also sends a Notification when it has simply been idle for a while
            // after finishing. That is not "needs you now", so ignore it.
            let type = json["notification_type"] as? String ?? ""
            let message = json["message"] as? String ?? ""
            if type == "idle_prompt" || message.localizedCaseInsensitiveContains("waiting for your input") {
                sessions[id]?.lastSeen = Date()
                return
            }
            update(id, project, .waiting, automated)
            if !quiet && !inClass { showAlert(.waiting, project: project) }
        case "SessionEnd":
            sessions[id] = nil
        default:
            break
        }
    }

    private func update(_ id: String, _ project: String, _ status: AgentStatus, _ automated: Bool) {
        let now = Date()
        if automated { countAutomated(id, project) }
        if var session = sessions[id] {
            if session.status != status {
                session.seenAt = nil
                session.status = status
                session.unseen = false
                session.lastChange = now
            }
            session.project = project
            session.automated = automated
            session.cwd = currentCwd
            session.fromDesktopApp = currentFromDesktop
            session.lastSeen = now
            sessions[id] = session
        } else {
            sessions[id] = AgentSession(id: id, project: project, automated: automated,
                                        cwd: currentCwd, fromDesktopApp: currentFromDesktop,
                                        started: now, status: status, lastChange: now, lastSeen: now)
        }
    }

    // MARK: - Alert

    private func showAlert(_ kind: IslandAlert.Kind, project: String) {
        // Built-in macOS sounds live in /System/Library/Sounds. Focusing: peek without sound.
        show(IslandAlert(kind: kind, project: project), sound: focusing ? nil : (kind == .done ? "Glass" : "Ping"),
             seconds: Self.alertDuration)
    }

    /// "Class soon" alert (called by CalendarStore 60 and 15 minutes before class).
    func showClassAlert(_ info: ClassInfo, minutes: Int) {
        let detail = ["בעוד \(minutes) דק׳", info.location].compactMap { $0 }.joined(separator: " · ")
        show(IslandAlert(kind: .classSoon, project: info.course, detail: detail, minutes: minutes),
             sound: "Purr", seconds: Config.classAlertSeconds)
    }

    // MARK: - Focus

    func focusFinished(_ block: FocusBlock) {
        show(IslandAlert(kind: .focusDone, project: block.course,
                         detail: "סיימת \(block.minutes) דק׳ · \(block.course)"),
             sound: "Hero", seconds: Config.classPeekSeconds)
    }

    // MARK: - Noodle's reminders and level-ups

    /// Eyes 20-20-20: a silent peek with a 20-second ring. `onDone` = the 20 seconds passed.
    func showEyes(onDone: @escaping () -> Void) {
        guard alert == nil else { return }          // don't cover an agent alert
        show(IslandAlert(kind: .eyes, project: ""), sound: nil, seconds: Config.eyesSeconds)
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.eyesSeconds, execute: onDone)
    }

    /// Noodle reached a new stage this week ("נכנסתי לקערה!"), or a new week's bowl started.
    func showStageUp(_ text: String) {
        show(IslandAlert(kind: .levelUp, project: "", detail: text),
             sound: "Hero", seconds: Config.classPeekSeconds)
    }

    // MARK: - Agent log (for the morning briefing and the evening recap)

    static let agentLogURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".study-island/agent-log.jsonl")

    /// One line per finished (non-automated) agent turn: {"project":…, "time":…}
    private func logFinished(_ project: String) {
        guard persist else { return }
        let line = ["project": project, "time": ISO8601DateFormatter().string(from: Date())]
        guard let data = try? JSONSerialization.data(withJSONObject: line) else { return }
        if let handle = try? FileHandle(forWritingTo: Self.agentLogURL) {
            handle.seekToEndOfFile()
            handle.write(data + Data("\n".utf8))
            try? handle.close()
        } else {
            try? (data + Data("\n".utf8)).write(to: Self.agentLogURL)
        }
    }

    /// Projects that finished between two times, with how many times each.
    static func finishedProjects(from: Date, to: Date = Date()) -> [(project: String, count: Int)] {
        guard let text = try? String(contentsOf: agentLogURL, encoding: .utf8) else { return [] }
        let iso = ISO8601DateFormatter()
        var counts: [String: Int] = [:]
        for line in text.split(separator: "\n") {
            guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: String],
                  let project = json["project"], let time = json["time"].flatMap(iso.date(from:)),
                  time >= from, time <= to else { continue }
            counts[project, default: 0] += 1
        }
        return counts.map { ($0.key, $0.value) }.sorted { $0.count > $1.count }
    }

    // MARK: - Class mode

    func classStarted(_ info: ClassInfo) {
        inClass = true
        finishedDuringClass = []
        show(IslandAlert(kind: .classStart, project: info.course), sound: nil, seconds: Config.classPeekSeconds)
    }

    /// One gentle peek: "השיעור נגמר", plus who finished meanwhile.
    func classEnded() {
        inClass = false
        let finished = finishedDuringClass.isEmpty ? nil : finishedDuringClass.joined(separator: ", ")
        finishedDuringClass = []
        show(IslandAlert(kind: .classEnd, project: "", detail: finished), sound: "Tink", seconds: Config.classPeekSeconds)
    }

    private func show(_ newAlert: IslandAlert, sound: String?, seconds: TimeInterval) {
        if let sound { NSSound(named: sound)?.play() }
        alert = newAlert

        // Hide it again after a few seconds (cancel the previous timer if alerts overlap).
        alertDismiss?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.alert = nil }
        alertDismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    // MARK: - Remember sessions across restarts

    static let sessionsURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".study-island/sessions.json")
    @ObservationIgnored private var saveWork: DispatchWorkItem?

    private func loadSessions() {
        guard let data = try? Data(contentsOf: Self.sessionsURL),
              let saved = try? JSONDecoder().decode([String: AgentSession].self, from: data) else { return }
        let cutoff = Date().addingTimeInterval(-Self.idleTimeout)
        sessions = saved.filter { $0.value.lastSeen > cutoff }
        removeIdleSessions()
    }

    /// Save at most once a second (PostToolUse can fire often).
    private func scheduleSave() {
        guard persist, saveWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.saveWork = nil
            if let data = try? JSONEncoder().encode(self.sessions) {
                try? data.write(to: Self.sessionsURL, options: .atomic)
            }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    // MARK: - Cleanup

    /// Keeps the list short:
    ///  - finished: gone 10 minutes after you saw it (opened the island); automated: 10 min after finishing
    ///  - "פתוח" with nothing happening for 30 minutes: gone
    ///  - anything silent for 2 hours: gone (SessionEnd removes right away)
    private func removeIdleSessions() {
        let now = Date()
        let kept = sessions.filter { _, s in
            if now.timeIntervalSince(s.lastSeen) > Self.idleTimeout { return false }
            if s.status == .done, let seen = s.seenAt, now.timeIntervalSince(seen) > 10 * 60 { return false }
            if s.status == .done, s.automated, now.timeIntervalSince(s.lastChange) > 10 * 60 { return false }
            if s.status == .idle, now.timeIntervalSince(s.lastSeen) > 30 * 60 { return false }
            return true
        }
        if kept.count != sessions.count { sessions = kept }
    }
}
