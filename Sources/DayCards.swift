import AppKit
import SwiftUI

// "יום עבודה": the morning briefing and the evening recap ("מה עשיתי היום").
// Both are cards that drop down under the island. All text is templates: no AI calls.

// MARK: - Data

struct BriefingData {
    var classes: [ClassInfo]
    var deadlines: [Deadline]
    var openTodos: [String]
    var overnight: [(project: String, count: Int)]

    var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return NoodleLines.morning
        case 12..<17: return "צהריים טובים! 🌤️"
        case 17..<21: return "ערב טוב! 🌆"
        default: return "לילה טוב! 🌙"
        }
    }
}

struct RecapData {
    var doneTasks: [String]
    var focus: [(course: String, minutes: Int)]
    var agents: [(project: String, count: Int)]
    var classes: [ClassInfo]
    var line: String

    var focusMinutes: Int { focus.reduce(0) { $0 + $1.minutes } }

    static let encouragements = [
        "יום טוב של עבודה. מגיע לך לנוח 🌙",
        "כל צעד קטן מצטבר. מחר ממשיכים! 💪",
        "עשית היום יותר ממה שנדמה לך ✨",
        "נודל גאה בך! 🟡",
        "סוף יום. תשאיר את הלימודים לאי ולך תנוח 🏝️",
        "התקדמות, לא שלמות. כל הכבוד! 🌱",
    ]
}

// MARK: - Controller: when to show, and the panel

/// Decides when the cards appear, and shows them in a small panel under the island.
final class DayCardsController {
    private let panel: NSPanel
    private let host: FirstMouseHostingView<AnyView>
    private var hideWork: DispatchWorkItem?
    private var timer: Timer?

    private let calendar: CalendarStore
    private let todo: TodoStore
    private let focus: FocusTimer

    static let size = CGSize(width: 400, height: 520)
    static let daysURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".study-island/days.jsonl")

    // Settings (menu ⛱)
    static var briefingEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "briefingEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "briefingEnabled") }
    }
    static var recapEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "recapEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "recapEnabled") }
    }

    init(calendar: CalendarStore, todo: TodoStore, focus: FocusTimer) {
        self.calendar = calendar
        self.todo = todo
        self.focus = focus
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        host = FirstMouseHostingView(rootView: AnyView(EmptyView()))
        panel.contentView = host

        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.check() }
        // First check shortly after launch (calendar access needs a moment).
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.check() }
    }

    /// Seconds since the last mouse/keyboard input (no permission needed).
    private var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private func check() {
        guard idleSeconds < 60, calendar.classMode == nil else { return }   // you're here, not in class
        let now = Date()
        let hour = Calendar.current.component(.hour, from: now)
        let today = FocusTimer.dayString(now)
        let defaults = UserDefaults.standard
        if Self.recapEnabled, hour >= Config.recapHour, defaults.string(forKey: "lastRecapDay") != today {
            defaults.set(today, forKey: "lastRecapDay")
            showRecap()
        } else if Self.briefingEnabled, hour >= Config.briefingFromHour, hour < Config.recapHour,
                  defaults.string(forKey: "lastBriefingDay") != today {
            defaults.set(today, forKey: "lastBriefingDay")
            showBriefing()
        }
    }

    // MARK: Show

    func showBriefing() {
        show(AnyView(BriefingCard(data: briefingData(), onClose: { [weak self] in self?.hide() })),
             seconds: Config.briefingSeconds)
    }

    func showRecap() {
        let data = recapData()
        saveDay(data)
        show(AnyView(RecapCard(data: data, onClose: { [weak self] in self?.hide() })), seconds: 90)
    }

    private func show(_ view: AnyView, seconds: Double) {
        host.rootView = view
        if let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main {
            let top = screen.frame.maxY - max(screen.safeAreaInsets.top, 32) - 10
            panel.setFrameOrigin(NSPoint(x: screen.frame.midX - Self.size.width / 2, y: top - Self.size.height))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 1 }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 }) { [weak self] in
            self?.panel.orderOut(nil)
        }
    }

    // MARK: Gather data (read only: calendar, todo list, logs)

    func briefingData() -> BriefingData {
        let now = Date()
        let soon = now.addingTimeInterval(Config.briefingDeadlineDays * 24 * 3600)
        // "Overnight" = since last night's recap time.
        let lastNight = Calendar.current.date(bySettingHour: Config.recapHour, minute: 0, second: 0,
                                              of: now.addingTimeInterval(-24 * 3600)) ?? now
        return BriefingData(
            classes: calendar.classes(on: now).filter { $0.end > now },
            deadlines: calendar.deadlines.filter { $0.date <= soon },
            openTodos: todo.items.filter { !$0.done }.map(\.title),
            overnight: AgentStore.finishedProjects(from: lastNight, to: now))
    }

    func recapData() -> RecapData {
        let now = Date()
        let startOfDay = Calendar.current.startOfDay(for: now)
        return RecapData(
            doneTasks: todo.items.filter { $0.done && ($0.doneAt ?? .distantPast) >= startOfDay }.map(\.title),
            focus: FocusTimer.minutesByCourse(on: now),
            agents: AgentStore.finishedProjects(from: startOfDay, to: now),
            classes: calendar.classes(on: now).filter { $0.start <= now },
            line: RecapData.encouragements.randomElement()!)
    }

    /// One line per day in ~/.study-island/days.jsonl (today's line is replaced if shown again).
    private func saveDay(_ data: RecapData) {
        let today = FocusTimer.dayString(Date())
        let entry: [String: Any] = [
            "day": today,
            "tasksDone": data.doneTasks.count,
            "focusMinutes": data.focusMinutes,
            "focusByCourse": Dictionary(uniqueKeysWithValues: data.focus.map { ($0.course, $0.minutes) }),
            "agentsFinished": data.agents.reduce(0) { $0 + $1.count },
            "classes": data.classes.count,
        ]
        guard let json = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]),
              let line = String(data: json, encoding: .utf8) else { return }
        let old = (try? String(contentsOf: Self.daysURL, encoding: .utf8)) ?? ""
        var lines = old.split(separator: "\n").map(String.init).filter { !$0.contains("\"day\":\"\(today)\"") }
        lines.append(line)
        try? (lines.joined(separator: "\n") + "\n").write(to: Self.daysURL, atomically: true, encoding: .utf8)
    }
}

// MARK: - Views

/// Shared card look: white rounded card, right-to-left.
private struct Card<Content: View>: View {
    let onClose: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18)
            .frame(width: DayCardsController.size.width - 24, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 22))
            .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
            .contentShape(Rectangle())
            .onTapGesture(perform: onClose)          // click anywhere to close
            .frame(width: DayCardsController.size.width, height: DayCardsController.size.height, alignment: .top)
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.colorScheme, .light)
    }
}

private struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .bold)).foregroundStyle(.black.opacity(0.45))
    }
}

struct BriefingCard: View {
    let data: BriefingData
    var onClose: () -> Void = {}

    var body: some View {
        Card(onClose: onClose) {
            Text(data.greeting).font(.system(size: 20, weight: .bold)).foregroundStyle(.black.opacity(0.85))

            SectionTitle(text: "השיעורים היום")
            if data.classes.isEmpty {
                Text("אין שיעורים היום 🎉").font(.system(size: 13)).foregroundStyle(.black.opacity(0.6))
            }
            ForEach(Array(data.classes.prefix(5).enumerated()), id: \.offset) { _, c in
                HStack(spacing: 8) {
                    Text(c.start, format: .dateTime.hour().minute())
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.black.opacity(0.8))
                    Text(c.course).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(.black.opacity(0.85))
                    if let kind = c.kindText {
                        Text(kind).font(.system(size: 11)).foregroundStyle(.blue)
                    }
                    Spacer(minLength: 4)
                    if let room = c.location {
                        Text(room).font(.system(size: 11)).foregroundStyle(.black.opacity(0.5)).lineLimit(1)
                    }
                }
            }

            if !data.deadlines.isEmpty {
                SectionTitle(text: "הגשות ב-\(Int(Config.briefingDeadlineDays)) הימים הקרובים")
                ForEach(data.deadlines.prefix(3)) { d in
                    HStack(spacing: 8) {
                        Circle().fill(d.color).frame(width: 8, height: 8)
                        Text(d.displayTitle).font(.system(size: 13)).lineLimit(1).foregroundStyle(.black.opacity(0.85))
                        Spacer(minLength: 4)
                        Text(d.whenText).font(.system(size: 11).monospacedDigit()).foregroundStyle(d.color)
                    }
                }
                if data.deadlines.count > 3 {
                    Text("ועוד \(data.deadlines.count - 3)…").font(.system(size: 11)).foregroundStyle(.black.opacity(0.45))
                }
            }

            if !data.openTodos.isEmpty {
                SectionTitle(text: "ברשימה שלך")
                ForEach(Array(data.openTodos.prefix(4).enumerated()), id: \.offset) { _, title in
                    HStack(spacing: 8) {
                        Image(systemName: "circle").font(.system(size: 11)).foregroundStyle(.black.opacity(0.35))
                        Text(title).font(.system(size: 13)).lineLimit(1).foregroundStyle(.black.opacity(0.8))
                    }
                }
                if data.openTodos.count > 4 {
                    Text("ועוד \(data.openTodos.count - 4)…").font(.system(size: 11)).foregroundStyle(.black.opacity(0.45))
                }
            }

            if !data.overnight.isEmpty {
                SectionTitle(text: "סוכנים שסיימו בלילה")
                Text(data.overnight.map { "✓ \($0.project)" }.joined(separator: "   "))
                    .font(.system(size: 13)).foregroundStyle(.green)
            }

            CardButton(title: NoodleLines.morningButton, action: onClose)
        }
    }
}

struct RecapCard: View {
    let data: RecapData
    var onClose: () -> Void = {}

    var body: some View {
        Card(onClose: onClose) {
            HStack(alignment: .center, spacing: 10) {
                NoodleCharacter(bounces: 0, stage: PetStore.shared.stage)
                    .frame(width: 70, height: 76)
                    .scaleEffect(0.62)
                    .frame(width: 70, height: 76)
                VStack(alignment: .leading, spacing: 3) {
                    Text("מה עשיתי היום").font(.system(size: 20, weight: .bold)).foregroundStyle(.black.opacity(0.85))
                    Text(data.line).font(.system(size: 13)).foregroundStyle(.black.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Stat(number: data.doneTasks.count, label: "משימות", color: .green)
                Stat(number: data.focusMinutes, label: "דק׳ ריכוז", color: .orange)
                Stat(number: data.agents.reduce(0) { $0 + $1.count }, label: "סוכנים סיימו", color: .blue)
                Stat(number: data.classes.count, label: "שיעורים", color: .purple)
            }
            PetBadge(pet: PetStore.shared, dark: false)
            if !PetStore.shared.shelf.isEmpty {
                SectionTitle(text: "המדף שלי")
                ShelfOfBowls(bowls: PetStore.shared.shelf)
            }

            if !data.focus.isEmpty {
                SectionTitle(text: "דקות ריכוז לפי קורס")
                let maxMinutes = max(1, data.focus.map(\.minutes).max() ?? 1)
                ForEach(Array(data.focus.prefix(5).enumerated()), id: \.offset) { _, f in
                    HStack(spacing: 8) {
                        Text(f.course).font(.system(size: 12)).lineLimit(1)
                            .foregroundStyle(.black.opacity(0.8))
                            .frame(width: 120, alignment: .leading)
                        Capsule().fill(FocusTimer.color(for: f.course))
                            .frame(width: max(6, 170 * CGFloat(f.minutes) / CGFloat(maxMinutes)), height: 10)
                        Text("\(f.minutes)′").font(.system(size: 11).monospacedDigit()).foregroundStyle(.black.opacity(0.55))
                        Spacer(minLength: 0)
                    }
                }
            }

            if !data.doneTasks.isEmpty {
                SectionTitle(text: "סימנת היום")
                ForEach(Array(data.doneTasks.prefix(4).enumerated()), id: \.offset) { _, title in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(.green)
                        Text(title).font(.system(size: 13)).lineLimit(1).foregroundStyle(.black.opacity(0.8))
                    }
                }
            }

            if !data.agents.isEmpty {
                SectionTitle(text: "סוכנים שסיימו")
                Text(data.agents.prefix(5).map { $0.count > 1 ? "\($0.project) ×\($0.count)" : $0.project }
                    .joined(separator: " · "))
                    .font(.system(size: 13)).foregroundStyle(.black.opacity(0.75)).lineLimit(2)
            }

            Text(NoodleLines.night).font(.system(size: 13)).foregroundStyle(.black.opacity(0.6))
            CardButton(title: NoodleLines.nightButton, note: "נשמר ביומן הימים", action: onClose)
        }
    }
}

/// The card's answer button (a click anywhere on the card also closes it).
private struct CardButton: View {
    let title: String
    var note: String? = nil
    let action: () -> Void
    var body: some View {
        HStack {
            if let note { Text(note).font(.system(size: 10)).foregroundStyle(.black.opacity(0.35)) }
            Spacer()
            Button(action: action) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.black.opacity(0.8))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(Color(red: 1, green: 0.78, blue: 0.2), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct Stat: View {
    let number: Int
    let label: String
    let color: Color
    var body: some View {
        VStack(spacing: 2) {
            Text("\(number)").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(color)
            Text(label).font(.system(size: 10)).foregroundStyle(.black.opacity(0.55)).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}
