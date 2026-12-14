import AppKit
import SwiftUI

/// Dev helper: renders a part of the UI with demo data into a PNG
/// (no Screen Recording permission needed).
///     StudyIsland --snapshot island  island.png
///     StudyIsland --snapshot noodle  noodle.png
///     StudyIsland --snapshot todo    todo.png
enum Snapshot {
    @MainActor
    static func render(_ what: String, to path: String) {
        FocusTimer.persistColors = false
        // Sample data only (not saved): 7.5 focus hours this week, 4 past weeks on the shelf.
        let week: TimeInterval = 7 * 24 * 3600
        PetStore.shared.setDemo(minutes: 450, streak: 4, shelf: [
            .init(weekStart: Date().addingTimeInterval(-4 * week), stage: 2, minutes: 190),
            .init(weekStart: Date().addingTimeInterval(-3 * week), stage: 3, minutes: 480),
            .init(weekStart: Date().addingTimeInterval(-2 * week), stage: 5, minutes: 1260),
            .init(weekStart: Date().addingTimeInterval(-1 * week), stage: 4, minutes: 800),
        ])
        let todo = TodoStore(load: false)
        todo.setDemoItems([
            TodoItem(title: "לסיים תרגיל 4 בפיזיקה", done: true, doneAt: Date()),
            TodoItem(title: "לקרוא סיכום הרצאה 7"),
            TodoItem(title: "להגיש מטלה באלגברה", done: true, doneAt: Date()),
            TodoItem(title: "לשלוח מייל למתרגל"),
        ])

        let view: AnyView
        switch what {
        case "noodle":
            let state = NoodleState()
            state.visible = true
            view = AnyView(NoodleView(state: state).background(Color(white: 0.85)))
        case "todo":
            view = AnyView(TodoView(store: todo, forSnapshot: true).padding(20).background(Color(white: 0.85)))
        case "collapsed":
            view = AnyView(collapsedStates().background(Color(white: 0.85)))
        case "focus":
            FocusTimer.shared.setDemo(FocusBlock(course: "חדו״א 2", minutes: 50,
                                                 start: Date().addingTimeInterval(-32 * 60)))
            view = AnyView(VStack(spacing: 6) {
                make([("UserPromptSubmit", "StudyIsland", false)])
                islandView(todo: todo).frame(height: 360, alignment: .top).clipped()
            }.padding(.vertical, 6).background(Color(white: 0.85)))
        case "focusdone":
            view = AnyView(make([("Stop", "thesis-notes", false)],
                                peek: IslandAlert(kind: .focusDone, project: "פיזיקה 1", detail: "סיימת 50 דק׳ · פיזיקה 1"))
                .padding(.vertical, 6).background(Color(white: 0.85)))
        case "briefing":
            let now = Date()
            let at = { (h: Int, m: Int) in Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: now)! }
            let data = BriefingData(
                classes: [ClassInfo(id: "1", course: "חדו״א 2", kind: "הרצאה", location: "בניין 3 · 101", start: at(10, 30), end: at(12, 30)),
                          ClassInfo(id: "2", course: "מבוא למדעי המחשב", kind: "תרגול", location: "בניין 1 · 12", start: at(14, 30), end: at(15, 30))],
                deadlines: [Deadline(id: "1", title: "הגשת תרגיל 5 – פיזיקה 1", date: now.addingTimeInterval(20 * 3600)),
                            Deadline(id: "2", title: "בוחן – אלגברה לינארית", date: now.addingTimeInterval(60 * 3600))],
                openTodos: ["לקרוא סיכום הרצאה 7", "לשלוח מייל למתרגל", "לחזור על טורי טיילור"],
                overnight: [("thesis-notes", 2), ("hw-helper", 1)])
            view = AnyView(BriefingCard(data: data).background(Color(white: 0.85)))
        case "recap":
            let data = RecapData(
                doneTasks: ["לסיים תרגיל 4 בפיזיקה", "להגיש מטלה באלגברה", "לסדר את תיקיית הסתברות"],
                focus: [("פיזיקה 1", 75), ("חדו״א 2", 50), ("אלגברה לינארית", 25)],
                agents: [("StudyIsland", 6), ("thesis-notes", 2), ("hw-helper", 1)],
                classes: [ClassInfo(id: "1", course: "חדו״א 2", kind: "הרצאה", location: nil, start: Date())],
                line: RecapData.encouragements[1])
            view = AnyView(RecapCard(data: data).background(Color(white: 0.85)))
        case "pet":
            view = AnyView(HStack(alignment: .bottom, spacing: 14) {
                ForEach(1...5, id: \.self) { stage in
                    VStack(spacing: 6) {
                        NoodleCharacter(bounces: 0, stage: stage).frame(width: 110, height: 130)
                        Text("\(NoodleLines.stageNames[stage]) · \(Int(Config.cookStageHours[stage - 1])) ש׳").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.black.opacity(0.75))
                    }
                }
            }.padding(20).background(Color(white: 0.85)))
        case "water":
            let state = NoodleState()
            state.visible = true
            state.mode = .water
            state.stage = 3
            state.prompt = NoodleLines.water[0]
            view = AnyView(NoodleView(state: state).background(Color(white: 0.85)))
        case "palette":
            let model = CoursePaletteModel(calendar: nil, focus: nil)
            model.demoCourses = ["חדו״א 2", "מבוא למדמ״ח", "הסתברות", "פיזיקה 1", "אלגברה לינארית", "מערכות ספרתיות"]
            let typed = CoursePaletteModel(calendar: nil, focus: nil)
            typed.demoCourses = model.demoCourses
            typed.query = "אל"
            let actions = CoursePaletteModel(calendar: nil, focus: nil)
            actions.course = "פיזיקה 1"
            actions.actions = [
                CourseAction(title: "פתח את תיקיית הקורס", detail: "פיזיקה 1", icon: "folder") {},
                CourseAction(title: "פתח במודל", detail: "חיפוש הקורס במודל", icon: "graduationcap") {},
                CourseAction(title: "שמור קישור מודל מהלוח", detail: "העתק את כתובת דף הקורס ובחר כאן", icon: "link.badge.plus") {},
                CourseAction(title: "פתח את הקובץ האחרון", detail: "תרגיל 5 - פתרון.pdf", icon: "doc.text") {},
                CourseAction(title: "התחל 25 דק׳ עבודה", detail: "פיזיקה 1", icon: "timer") {},
                CourseAction(title: "התחל 50 דק׳ עבודה", detail: "פיזיקה 1", icon: "timer") {},
            ]
            actions.selection = 1
            view = AnyView(HStack(spacing: 16) {
                CoursePaletteView(model: model, forSnapshot: true)
                CoursePaletteView(model: typed, forSnapshot: true)
                CoursePaletteView(model: actions, forSnapshot: true)
            }.padding(20).background(Color(white: 0.7)))
        case "noodlelines":
            // Each kind of Noodle message with its own answers.
            let prompts = [NoodleLines.move[0], NoodleLines.move[3], NoodleLines.move[4],
                           NoodleLines.water[0], NoodleLines.breakTime[0]]
            view = AnyView(VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(prompts.enumerated()), id: \.offset) { _, prompt in
                    let state = NoodleState()
                    let _ = { state.visible = true; state.prompt = prompt; state.mode = prompt.kind == .water ? .water : .standUp }()
                    NoodleView(state: state).frame(height: 170, alignment: .bottom).clipped()
                }
            }.background(Color(white: 0.85)))
        case "eyes":
            view = AnyView(VStack(spacing: 6) {
                make([("UserPromptSubmit", "StudyIsland", false)], peek: IslandAlert(kind: .eyes, project: ""))
                make([("UserPromptSubmit", "StudyIsland", false)],
                     peek: IslandAlert(kind: .levelUp, project: "", detail: NoodleLines.stageUp[3]))
            }.padding(.vertical, 6).background(Color(white: 0.85)))
        case "classopen":
            view = AnyView(islandView(todo: todo, inClass: true))
        case "classmode":
            view = AnyView(classModeStates(todo: todo).background(Color(white: 0.85)))
        case "approval":
            view = AnyView(islandView(todo: todo, withApproval: true))
        default:
            view = AnyView(islandView(todo: todo))
        }

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    @MainActor
    static func make(_ events: [(String, String, Bool)], peek: IslandAlert? = nil, classIn: Double? = nil,
              current: ClassInfo? = nil) -> some View {
        let store = AgentStore(persist: false)
        for (i, (event, project, auto)) in events.enumerated() {
            let body = try! JSONSerialization.data(withJSONObject: ["session_id": "s\(i)", "cwd": "/tmp/\(project)"])
            store.handle(event: event, body: body, automated: auto)
        }
        store.alert = peek
        let calendar = CalendarStore(connect: false)
        calendar.setDemo(next: classIn.map { ClassInfo(id: "c", course: "חדו״א 2", kind: "הרצאה",
                                                      location: "בניין 3 · 101", start: Date().addingTimeInterval($0 * 60)) },
                         deadlines: [], current: current)
        let ui = IslandUIState()
        ui.notch = NotchGeometry(screen: NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main)
        return IslandView(store: store, todo: TodoStore(load: false), noodle: NoodleSettings(), calendar: calendar,
                          approvals: ApprovalCenter(), workspaces: WorkspaceManager(), ui: ui)
            .frame(width: 640, height: 44)
    }
    /// The collapsed island in each badge state, plus two "peeks".
    @MainActor
    private static func collapsedStates() -> some View {
        return VStack(spacing: 6) {
            make([("Notification", "hw-helper", false), ("UserPromptSubmit", "StudyIsland", false)])     // orange: waiting
            make([("Stop", "thesis-notes", false), ("UserPromptSubmit", "StudyIsland", false)])            // green: done, unseen
            make([("UserPromptSubmit", "StudyIsland", false), ("Stop", "notes-bot", true)], classIn: 35)     // yellow + class countdown
            make([("SessionStart", "StudyIsland", false)])                                           // gray: idle
            make([("Stop", "thesis-notes", false)], peek: IslandAlert(kind: .done, project: "thesis-notes"))     // peek: done
            make([("UserPromptSubmit", "StudyIsland", false)],
                 peek: IslandAlert(kind: .classSoon, project: "חדו״א 2", minutes: 35))    // peek: class
        }
        .padding(.vertical, 6)
    }

    static let demoClass = ClassInfo(id: "now", course: "חדו״א 2", kind: "הרצאה", location: "בניין 3 · 101",
                                     start: Date().addingTimeInterval(-20 * 60), end: Date().addingTimeInterval(42 * 60 + 30))

    /// Class mode: collapsed (📚 minutes left), the two peeks, and the open island.
    @MainActor
    private static func classModeStates(todo: TodoStore) -> some View {
        VStack(spacing: 6) {
            make([("UserPromptSubmit", "StudyIsland", false)], current: demoClass)
            make([("UserPromptSubmit", "StudyIsland", false)],
                 peek: IslandAlert(kind: .classStart, project: demoClass.course), current: demoClass)
            make([("Stop", "thesis-notes", false)],
                 peek: IslandAlert(kind: .classEnd, project: "", detail: "thesis-notes, hw-helper"))
        }
        .padding(.vertical, 6)
    }

    @MainActor
    private static func islandView(todo: TodoStore, withApproval: Bool = false, inClass: Bool = false) -> some View {
        let store = AgentStore(persist: false)
        store.inClass = inClass     // in class: "done" is tracked silently, no banner
        let demo: [(String, String, String)] = [
            ("1", "StudyIsland", "UserPromptSubmit"),
            ("2", "hw3-algorithms-and-data-structures-final-project", "Notification"),
            ("3", "notes-bot", "Stop"),
            ("5", "notes-bot", "UserPromptSubmit"),
        ]
        for (id, project, event) in demo {
            let body = try! JSONSerialization.data(withJSONObject: ["session_id": id, "cwd": "/tmp/\(project)"])
            store.handle(event: event, body: body)
        }
        // An automated (scheduled) run: listed quietly with an "אוטומטי" tag.
        for id in ["4", "6", "7"] {      // scheduled runs: hidden, counted in a tiny gray line
            let auto = try! JSONSerialization.data(withJSONObject: ["session_id": id, "cwd": "/tmp/notes-bot"])
            store.handle(event: "Stop", body: auto, automated: true)
        }
        UsageStats.shared.setDemo(.init(activeSeconds: 2 * 3600 + 14 * 60, automatedSeconds: 12 * 60,
                                        inputTokens: 1_240_000, outputTokens: 85_000),
                                  limits: .init(fiveHour: 23, weekly: 41, updated: Date().addingTimeInterval(-180)))
        ShelfStore.shared.setDemo(["/System/Applications/Calculator.app", "/etc/hosts", "/System/Library/Sounds/Glass.aiff"]
            .map { URL(fileURLWithPath: $0) })
        let ui = IslandUIState()
        ui.notch = NotchGeometry(screen: NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main)
        ui.isHovering = true
        let calendar = CalendarStore(connect: false)
        let day: Double = 24 * 3600
        calendar.setDemo(
            next: ClassInfo(id: "demo", course: "מבוא להסתברות", kind: "תרגול",
                            location: "בניין 2 · 204", start: Date().addingTimeInterval(35 * 60)),
            deadlines: [
                Deadline(id: "1", title: "הגשת תרגיל 5 – פיזיקה 1", date: Date().addingTimeInterval(20 * 3600)),
                Deadline(id: "2", title: "בוחן אמצע – אלגברה", date: Date().addingTimeInterval(4 * day)),
                Deadline(id: "3", title: "HW3 – אלגוריתמים", date: Date().addingTimeInterval(10 * day)),
            ],
            current: inClass ? demoClass : nil)
        let approvals = ApprovalCenter()
        if withApproval {
            approvals.setDemo(PendingApproval(sessionID: "1", project: "StudyIsland", tool: "Bash",
                                              summary: "xcodebuild -project StudyIsland.xcodeproj -scheme StudyIsland build"))
        }
        return IslandView(store: store, todo: todo, noodle: NoodleSettings(), calendar: calendar,
                          approvals: approvals, workspaces: WorkspaceManager(), ui: ui)
            .frame(width: 560, height: 640)
            .background(Color(white: 0.85))     // stand-in for the desktop behind it
    }
}
