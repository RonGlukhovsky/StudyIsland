import SwiftUI

/// Entry point. The app has no normal windows: everything lives in floating panels
/// (the island over the notch, Noodle in the corner, the checklist).
@main
struct StudyIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // SwiftUI needs at least one scene; an empty Settings scene shows nothing.
        Settings { EmptyView() }
    }
}

/// Wires the parts together:
///   HookServer (receives events)  ->  AgentStore (keeps state)  ->  IslandController (draws it)
///   HotKey ⌃⌥T  ->  TodoPanelController (checklist, saved by TodoStore)
///   NoodleController (stand-up buddy, runs on its own timer; on/off in NoodleSettings)
///   CalendarStore (next class + deadlines from macOS Calendar) -> island + menu
///   MenuBarController (menu bar icon: Noodle on/off/mute, checklist, quit)
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = AgentStore()
    private var todo: TodoStore?
    private var island: IslandController?
    private var server: HookServer?
    private var noodle: NoodleController?
    private var todoPanel: TodoPanelController?
    private var hotKey: HotKey?
    private var courseHotKey: HotKey?
    private var palette: CoursePaletteController?
    private var onboarding: OnboardingController?
    private let usage = UsageStats.shared       // starts measuring "today" in Claude Code
    private let shelf = ShelfStore.shared
    private var menuBar: MenuBarController?
    private let noodleSettings = NoodleSettings()
    private var calendar: CalendarStore?
    private let focus = FocusTimer.shared
    private var dayCards: DayCardsController?
    private let pet = PetStore.shared
    private var wellness: WellnessController?
    private var rewardedTasks = Set<UUID>()      // a task gives XP once, even if you uncheck and check it again

    /// Noodle doesn't count in class or during a focus block (the block is the work).
    private func updateNoodlePause() {
        let paused = store.inClass || focus.current != nil
        store.focusing = focus.current != nil
        if noodle?.paused != paused { noodle?.paused = paused }
    }
    let approvals = ApprovalCenter()
    let workspaces = WorkspaceManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dev helper: `StudyIsland --snapshot island|noodle|todo out.png` draws a PNG and quits.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 2 < args.count {
            Snapshot.render(args[i + 1], to: args[i + 2])
            NSApp.terminate(nil)
            return
        }
        // Dev helper: `open -n StudyIsland.app --args --calendar-report out.txt` writes /calendars text and quits
        // (opened via `open` so it uses the app's own calendar permission).
        if let i = args.firstIndex(of: "--calendar-report"), i + 1 < args.count {
            let cal = CalendarStore()
            self.calendar = cal
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                try? (self.calendarSummary()).write(toFile: args[i + 1], atomically: true, encoding: .utf8)
                NSApp.terminate(nil)
            }
            return
        }

        let todo = TodoStore()
        self.todo = todo
        let calendar = CalendarStore()     // asks for calendar access the first time
        self.calendar = calendar
        calendar.onClassAlert = { [weak self] info, minutes in
            // Already in a class? Don't announce the next one in the middle of it.
            guard self?.calendar?.classMode == nil else { return }
            self?.store.showClassAlert(info, minutes: minutes)
        }
        island = IslandController(store: store, todo: todo, noodle: noodleSettings, calendar: calendar,
                                  approvals: approvals, workspaces: workspaces)
        noodle = NoodleController(settings: noodleSettings)
        todoPanel = TodoPanelController(store: todo)

        // Work day: focus timer + morning briefing + evening recap.
        focus.onChange = { [weak self] in self?.updateNoodlePause() }
        focus.onFinish = { [weak self] block in
            self?.store.focusFinished(block)
            self?.noodle?.showBreak()
            self?.pet.countFocusBlock()
        }
        FocusMenu.shared.focus = focus
        FocusMenu.shared.calendar = calendar
        dayCards = DayCardsController(calendar: calendar, todo: todo, focus: focus)

        // Noodle cooks with this week's focus hours + water and eyes reminders.
        pet.onStageUp = { [weak self] stage in self?.store.showStageUp(NoodleLines.stageUp[stage]) }
        pet.onNewWeek = { [weak self] in self?.store.showStageUp(NoodleLines.newWeek) }
        todo.onChecked = { [weak self] id in
            guard let self, self.rewardedTasks.insert(id).inserted else { return }
            self.pet.countTask()
        }
        noodle?.stageProvider = { PetStore.shared.stage }
        let wellness = WellnessController(settings: noodleSettings)
        wellness.isBusy = { [weak self] in
            guard let self else { return true }
            return self.store.inClass || self.focus.current != nil
        }
        wellness.showEyes = { [weak self] in self?.store.showEyes {} }
        wellness.showWater = { [weak self] in self?.noodle?.showWater() }
        self.wellness = wellness

        // Class mode: in class → Noodle paused, agent alerts silent; resume when it ends.
        calendar.onClassModeStart = { [weak self] info in
            self?.store.classStarted(info)
            self?.focus.pause()                 // a focus block waits for the class to end
            self?.updateNoodlePause()
            FocusShortcuts.classStarted()
        }
        calendar.onClassModeEnd = { [weak self] _ in
            self?.store.classEnded()
            self?.focus.resume()
            self?.updateNoodlePause()
            FocusShortcuts.classEnded()
        }
        hotKey = HotKey(keyCode: Config.todoHotKeyCode, modifiers: Config.todoHotKeyModifiers) { [weak self] in
            self?.todoPanel?.toggle()
        }
        // ⌃⌥C: "פתח קורס"
        palette = CoursePaletteController(calendar: calendar, focus: focus)
        courseHotKey = HotKey(keyCode: Config.courseHotKeyCode, modifiers: Config.courseHotKeyModifiers) { [weak self] in
            self?.palette?.toggle()
        }

        menuBar = MenuBarController(noodle: noodleSettings, calendar: calendar, agents: store, workspaces: workspaces) { [weak self] in self?.todoPanel?.show() }
        menuBar?.dayCards = dayCards
        menuBar?.openPalette = { [weak self] in self?.palette?.show() }

        // First run (no ~/.study-island/config.json): the welcome window. Otherwise: start at login (once, default on).
        if !UserConfig.exists {
            let onboarding = OnboardingController()
            self.onboarding = onboarding
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { onboarding.show(calendar: calendar) }
        } else {
            LoginItem.setDefaultOnce()
        }

        server = HookServer(port: Config.serverPort) { [weak self] fullPath, body in
            // Split "/event/Stop?auto=1" into the path and the query part.
            let parts = fullPath.split(separator: "?", maxSplits: 1).map(String.init)
            let path = parts.first ?? fullPath
            let automated = parts.count > 1 && parts[1].contains("auto=1")
            // This runs on a background queue; UI state must change on the main thread.
            let fromDesktop = parts.count > 1 && parts[1].contains("src=desktop")
            if path.hasPrefix("/event/") {
                let event = String(path.dropFirst("/event/".count))
                DispatchQueue.main.async {
                    // Any activity in a session means a waiting approval there is no longer current.
                    if let id = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["session_id"] as? String,
                       event != "Notification" {
                        self?.approvals.sessionMovedOn(id)
                    }
                    self?.store.handle(event: event, body: body, automated: automated, fromDesktopApp: fromDesktop)
                }
                return "ok"
            }
            if path == "/noodle" {            // test: curl -X POST http://127.0.0.1:47823/noodle
                DispatchQueue.main.async { self?.noodle?.show() }
                return "ok"
            }
            if path == "/todo" {              // test: curl -X POST http://127.0.0.1:47823/todo
                DispatchQueue.main.async { self?.todoPanel?.toggle() }
                return "ok"
            }
            // test: curl -X POST 'http://127.0.0.1:47823/class-test?minutes=2'  (end: ?end=1)
            // A fake "class now" in memory only. Nothing is written to your calendar.
            if path == "/class-test" {
                let query = parts.count > 1 ? parts[1] : ""
                let minutes = query.split(separator: "&").first { $0.hasPrefix("minutes=") }
                    .flatMap { Double($0.dropFirst("minutes=".count)) } ?? 2
                DispatchQueue.main.async {
                    if query.contains("end=1") { self?.calendar?.simulatedClass = nil }
                    else { self?.calendar?.simulateClass(minutes: minutes) }
                }
                return "ok"
            }
            // test: curl -X POST 'http://127.0.0.1:47823/focus-test?minutes=1&course=מד״ח'  (stop: ?stop=1)
            if path == "/focus-test" {
                let query = (parts.count > 1 ? parts[1] : "").removingPercentEncoding ?? ""
                let value = { (key: String) in query.split(separator: "&").first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) } }
                DispatchQueue.main.async {
                    guard let self else { return }
                    if query.contains("stop=1") { self.focus.stop(); return }
                    guard self.calendar?.classMode == nil else { return }
                    self.focus.start(course: value("course") ?? "בדיקה", minutes: Int(value("minutes") ?? "") ?? 1)
                }
                return "ok"
            }
            // tests: /eyes-test, /water-test, /pet-test?minutes=120 (test focus time this week), ?week=next (new week), ?reset=1
            // tests: /palette (open it), /shelf-test?path=/file, /usage (today's numbers)
            // test: /submit-test marks the last radar item "הגשתי ✓", /submit-test?undo=1 takes it back
            if path == "/submit-test" {
                let undo = parts.count > 1 && parts[1] == "undo=1"
                return DispatchQueue.main.sync {
                    guard let cal = self?.calendar else { return "no calendar" }
                    if undo, let d = cal.doneToday.first(where: { $0.mark == .done(manual: true) }) {
                        cal.undoSubmitted(d)
                    } else if !undo, let d = cal.deadlines.last {
                        cal.markSubmitted(d)
                    }
                    return "open=\(cal.deadlines.count) doneToday=\(cal.doneToday.count)"
                }
            }
            if path == "/palette" {
                DispatchQueue.main.async { self?.palette?.show() }
                return "ok"
            }
            if path == "/shelf-test" {
                let query = parts.count > 1 ? parts[1] : ""
                let file = query.hasPrefix("path=") ? String(query.dropFirst(5)).removingPercentEncoding ?? "" : ""
                return DispatchQueue.main.sync {
                    if !file.isEmpty { ShelfStore.shared.add([URL(fileURLWithPath: file)]) }
                    return ShelfStore.shared.items.map(\.lastPathComponent).joined(separator: ", ")
                }
            }
            if path == "/usage" {
                let day = UsageStats.compute(for: Date())
                return "active=\(Int(day.activeSeconds / 60))m automated=\(Int(day.automatedSeconds / 60))m in=\(day.inputTokens) out=\(day.outputTokens) limits=\(UsageStats.readLimits().map { "\($0)" } ?? "none")"
            }
            if path == "/eyes-test" {
                DispatchQueue.main.async { self?.wellness?.showEyes() }
                return "ok"
            }
            if path == "/water-test" {         // ?first=1: always the first water line
                let first = parts.count > 1 && parts[1] == "first=1"
                DispatchQueue.main.async { self?.noodle?.showWater(first: first) }
                return "ok"
            }
            if path == "/pet-test" {
                let query = parts.count > 1 ? parts[1] : ""
                let number = Int(query.split(separator: "=").last ?? "") ?? 0
                return DispatchQueue.main.sync { () -> String in
                    guard let self else { return "" }
                    if query.hasPrefix("minutes=") { self.pet.debugAdd(minutes: number) }
                    if query == "week=next" { self.pet.debugNewWeek() }
                    if query.hasPrefix("reset=") { self.pet.debugReset() }
                    if query.hasPrefix("dropshelf=") { self.pet.debugDropShelf(last: number) }
                    let p = self.pet
                    return "stage=\(p.stage) \(p.stageName) minutes=\(p.weekMinutes) shelf=\(p.shelf.map { "\($0.stage):\($0.minutes)" }.joined(separator: ",")) streak=\(p.streak)"
                }
            }
            if path == "/briefing" {          // test: curl -X POST http://127.0.0.1:47823/briefing
                DispatchQueue.main.async { self?.dayCards?.showBriefing() }
                return "ok"
            }
            if path == "/recap" {             // test: curl -X POST http://127.0.0.1:47823/recap
                DispatchQueue.main.async { self?.dayCards?.showRecap() }
                return "ok"
            }
            if path == "/state" {             // test: curl -s -X POST http://127.0.0.1:47823/state
                return DispatchQueue.main.sync { () -> String in
                    guard let self else { return "" }
                    let mode = self.calendar?.classMode
                    return """
                    classMode=\(mode.map { "\($0.course) until \($0.end.formatted(date: .omitted, time: .shortened))" } ?? "off")
                    inClass=\(self.store.inClass) noodlePaused=\(self.noodle?.paused ?? false)
                    alert=\(self.store.alert.map { "\($0.kind) \($0.peekText)" } ?? "none")
                    ring=\(self.store.ring.map { "\($0)" } ?? "none")
                    focus=\(self.focus.current.map { "\($0.course) \(Int($0.remaining))s left\($0.pausedAt != nil ? " (paused)" : "")" } ?? "none")
                    calendarAccess=\(self.calendar?.hasAccess ?? false) accessibility=\(AXIsProcessTrusted()) loginItem=\(LoginItem.isOn)
                    app=\(Bundle.main.bundlePath)
                    """
                }
            }
            if path == "/calendars" {         // test: curl -X POST http://127.0.0.1:47823/calendars
                return DispatchQueue.main.sync { self?.calendarSummary() } ?? ""
            }
            return nil
        }
        // /approve: approve.sh waits here until you click "אשר"/"דחה" (or the timeout).
        server?.deferredHandler = { [weak self] path, body, respond in
            guard path == "/approve", let self else { return false }
            DispatchQueue.main.async {
                let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
                let project = ProjectNames.name(forCwd: json["cwd"] as? String ?? "")
                // Hidden projects never use the island for approvals.
                if self.store.hiddenProjects.contains(project) { respond(""); return }
                // In class: don't pop the island open; Claude shows its normal question.
                if self.store.inClass { respond(""); return }
                self.approvals.request(json: json, project: project, respond: respond)
            }
            return true
        }
        server?.start()

        // Window restore needs Accessibility. Ask once (macOS shows its own prompt).
        if !workspaces.hasAccessibility { workspaces.requestAccessibility() }
    }

    /// Short text for testing: calendar names + what was found (no event details beyond the next class).
    private func calendarSummary() -> String {
        guard let calendar else { return "no calendar store" }
        guard calendar.hasAccess else { return "no calendar access yet" }
        var lines = calendar.calendars.map { cal -> String in
            var tags: [String] = []
            if calendar.effectiveClassCalendars.contains(cal) { tags.append("classes") }
            if calendar.effectiveDeadlineCalendarIDs.contains(cal.calendarIdentifier) { tags.append("deadlines") }
            // Subscribed URLs can contain a private token: show only the host.
            let title = cal.title.hasPrefix("http") ? (URL(string: cal.title)?.host ?? "url") + " (export)" : cal.title
            return "- \(title) [\(cal.source.title)] \(tags.joined(separator: ","))"
        }
        // Deadline titles as shown (cleaned + course), to check the cleanup.
        for d in calendar.deadlines { lines.append("deadline: \(d.displayTitle) | \(d.whenText)\(d.mark == .deferred ? " | deferred" : "") | match: \(SubmittedTasks.shared.match(d)?.id ?? "-")") }
        for d in calendar.doneToday { lines.append("done today: \(d.displayTitle) | \(d.mark == .done(manual: true) ? "manual" : "tasks file")") }
        lines.append("hidden as handed in: \(SubmittedTasks.shared.hiddenCount)")
        lines.append(SubmittedTasks.shared.menuLine ?? "tasks file: not set")
        lines.append("courses: " + calendar.upcomingCourses.joined(separator: " | "))
        lines.append("moodle courses: " + MoodleCourses.allCourses.joined(separator: " | "))
        for (name, into) in CourseNames.autoMerged { lines.append("merged: \(name) → \(into)") }
        if let next = calendar.nextClass {
            lines.append("next class: \(next.course) | \(next.kind ?? "-") | \(next.location ?? "-") | \(next.start)")
        } else {
            lines.append("next class: none found")
        }
        lines.append("deadlines (\(Int(Config.radarDays)) days): \(calendar.deadlines.count)")
        for d in calendar.deadlines.prefix(3) { lines.append("  \(d.emoji) \(d.title) — \(d.whenText)") }
        return lines.joined(separator: "\n") + "\n"
    }
}
