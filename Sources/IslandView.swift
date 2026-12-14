import SwiftUI

/// The black island itself. Collapsed it hugs the notch; expanded it is a ~500pt panel.
struct IslandView: View {
    let store: AgentStore
    let todo: TodoStore
    let noodle: NoodleSettings
    let calendar: CalendarStore
    let approvals: ApprovalCenter
    let workspaces: WorkspaceManager
    let ui: IslandUIState

    static let expandedWidth: CGFloat = 500
    static let earWidth: CGFloat = 34          // the small parts left/right of the notch
    /// Wider ears while "peeking" an alert (class peeks carry longer course names).
    static func peekEarWidth(_ alert: IslandAlert) -> CGFloat {
        switch alert.kind {
        case .done, .waiting: 150
        case .classSoon, .classStart, .classEnd, .focusDone, .levelUp: 200
        case .eyes: 160
        }
    }
    static let classEarWidth: CGFloat = 58     // room for "📚 42′" while in class

    /// Opens fully only on hover, or when an approval needs your click.
    /// Agent/class alerts only "peek" (see below), they don't open the whole panel.
    private var expanded: Bool { ui.isHovering || approvals.pending != nil || ui.dropTargeted }
    /// Peek: the collapsed island widens sideways for a few seconds with a tiny label.
    private var peek: IslandAlert? { expanded ? nil : store.alert }
    private var hasSessions: Bool { !store.visibleSessions.isEmpty }

    /// Minutes until the next class, only when it is within the countdown window.
    private func countdown(at now: Date) -> Int? {
        guard let next = calendar.nextClass else { return nil }
        let minutes = Int(ceil(next.start.timeIntervalSince(now) / 60))
        return (1...Config.countdownFromMinutes).contains(minutes) ? minutes : nil
    }
    private var focus: FocusTimer { FocusTimer.shared }
    private var hasEars: Bool {
        hasSessions || countdown(at: Date()) != nil || calendar.classMode != nil || focus.current != nil
    }
    private var collapsedEarWidth: CGFloat {
        calendar.classMode != nil || focus.current != nil ? Self.classEarWidth : Self.earWidth
    }

    private var width: CGFloat {
        if expanded { return Self.expandedWidth }
        if let peek { return ui.notch.width + Self.peekEarWidth(peek) * 2 }
        // Collapsed: exactly the notch, plus two small "ears" when there is something to show.
        return ui.notch.width + (hasEars ? collapsedEarWidth * 2 : 0)
    }

    private var cornerRadius: CGFloat {
        expanded ? 26 : (ui.notch.hasNotch ? 10 : ui.notch.height / 2)
    }

    /// Bouncy when growing, no bounce when shrinking (a bounce would show the real notch's edges).
    private var growing: Bool { expanded || peek != nil }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if expanded {
                ExpandedContent(store: store, todo: todo, noodle: noodle, calendar: calendar,
                                approvals: approvals, workspaces: workspaces, dropTargeted: ui.dropTargeted)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .frame(width: width)
        .background(.black)
        // Square top (it touches the screen edge), rounded bottom like the real notch.
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: cornerRadius,
                                          bottomTrailingRadius: cornerRadius))
        .shadow(color: .black.opacity(expanded ? 0.45 : 0), radius: 14, y: 6)
        // Drop files anywhere on the island → they go on the shelf.
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { ui.dropTargeted }, set: { ui.dropTargeted = $0 })) { providers in
            ShelfStore.urls(from: providers) { ShelfStore.shared.add($0) }
            return true
        }
        // Report our size so IslandController knows where the mouse counts as "on" the island.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { ui.islandSize = $0 }
        .animation(growing ? .spring(response: 0.42, dampingFraction: 0.72)
                           : .spring(response: 0.34, dampingFraction: 1.0), value: width)
        .animation(growing ? .spring(response: 0.42, dampingFraction: 0.72)
                           : .spring(response: 0.34, dampingFraction: 1.0), value: expanded)
        // Opening the island = you've seen the finished agents.
        .onChange(of: ui.isHovering) { _, hovering in if hovering { store.markAllSeen() } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    /// The strip at notch height. The middle is hidden behind the physical notch,
    /// so we only draw in the two ears.
    private var topBar: some View {
        let earWidth = peek.map(Self.peekEarWidth) ?? collapsedEarWidth
        return HStack(spacing: 0) {
            // Left ear: the peek's icon + ring badge with the number of agents.
            HStack(spacing: 6) {
                if let peek {
                    PeekIcon(alert: peek)
                }
                if let ring = store.ring {
                    RingBadge(ring: ring, count: store.visibleSessions.count)
                }
            }
            // While peeking, hug the outer edge (like the iPhone's Dynamic Island).
            .frame(width: earWidth, alignment: peek != nil ? .leading : .center)
            .padding(.leading, peek != nil ? 10 : 0)

            Spacer(minLength: 0)

            // Right ear: the peek's label, else the class countdown, else a matching status dot.
            Group {
                if let peek {
                    Text(peek.peekText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PeekIcon.color(for: peek.kind))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.trailing, 12)
                        .frame(width: earWidth, alignment: .trailing)
                        .transition(.opacity)
                } else {
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        if let current = calendar.classMode {
                            // In class: minutes left.
                            let left = max(0, Int(ceil(current.end.timeIntervalSince(context.date) / 60)))
                            Text("📚 \(left)′")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.cyan)
                        } else if let block = focus.current {
                            // Focus block: a ring filling up + minutes left, in the course's color.
                            HStack(spacing: 4) {
                                FocusRing(block: block, size: 14)
                                Text("\(Int(ceil(block.remaining / 60)))′")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(block.color)
                            }
                        } else if let minutes = countdown(at: context.date) {
                            Text("\(minutes)′")   // ′ (prime), not ׳: a Hebrew mark would flip the order
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.cyan)
                        } else if let ring = store.ring {
                            Circle().fill(ring.color).frame(width: 8, height: 8)
                        }
                    }
                }
            }
            .frame(width: earWidth)
        }
        .padding(.horizontal, expanded ? 10 : 0)
        .frame(height: ui.notch.height)
    }
}

/// Small circle with the number of agents. The ring's color tells you what's going on.
struct RingBadge: View {
    let ring: AgentStore.Ring
    let count: Int

    var body: some View {
        ZStack {
            Circle().stroke(ring.color.opacity(ring == .running ? 0.3 : 1), lineWidth: 2)
            if ring == .running {
                // Yellow arc slowly going around (only while running, to save CPU).
                RotatingArc(color: ring.color)
            }
            Text("\(count)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: 18, height: 18)
        .modifier(PulseIf(active: ring == .waiting))
    }
}

private struct RotatingArc: View {
    let color: Color
    var body: some View {
        Circle()
            .trim(from: 0, to: 0.3)
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .phaseAnimator([0.0, 360.0]) { arc, angle in
                arc.rotationEffect(.degrees(angle))
            } animation: { angle in angle == 360 ? .linear(duration: 1.6) : .linear(duration: 0) }
    }
}

/// Gentle breathing (orange "waiting for you").
private struct PulseIf: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([1.0, 0.45]) { view, opacity in view.opacity(opacity) }
                animation: { _ in .easeInOut(duration: 0.8) }
        } else {
            content
        }
    }
}

/// ✓ / ⏳ / 🎓 for the peek.
/// 👀 with a ring that empties over 20 seconds.
private struct EyesCountdown: View {
    let start: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, 1 - context.date.timeIntervalSince(start) / Config.eyesSeconds)
            ZStack {
                Circle().stroke(Color.teal.opacity(0.25), lineWidth: 2.5)
                Circle().trim(from: 0, to: left)
                    .stroke(Color.teal, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: left)
                Text("👀").font(.system(size: 9))
            }
            .frame(width: 18, height: 18)
        }
    }
}

/// Level-up: a little burst of colored dots.
private struct Confetti: View {
    private let colors: [Color] = [.yellow, .pink, .cyan, .mint, .orange, .purple]
    var body: some View {
        ZStack {
            Image(systemName: "party.popper.fill").font(.system(size: 13)).foregroundStyle(.yellow)
            ForEach(0..<8, id: \.self) { i in
                Circle().fill(colors[i % colors.count]).frame(width: 4, height: 4)
                    .phaseAnimator([0.0, 1.0]) { dot, t in
                        dot.offset(x: cos(Double(i) * .pi / 4) * 13 * t, y: sin(Double(i) * .pi / 4) * 13 * t)
                            .opacity(1 - t * 0.7)
                    } animation: { t in t == 1 ? .easeOut(duration: 0.9) : .linear(duration: 0) }
            }
        }
        .frame(width: 22, height: 22)
    }
}

private struct PeekIcon: View {
    let alert: IslandAlert
    var body: some View {
        if alert.kind == .eyes {
            EyesCountdown(start: alert.created)
        } else if alert.kind == .levelUp {
            ZStack {           // Noodle's new stage, with confetti
                Confetti()
                NoodleArt(stage: PetStore.shared.stage).frame(width: 20, height: 22)
            }
        } else {
            Image(systemName: Self.symbol(for: alert.kind))
                .font(.system(size: 14))
                .foregroundStyle(Self.color(for: alert.kind))
        }
    }
    static func symbol(for kind: IslandAlert.Kind) -> String {
        switch kind {
        case .done: "checkmark.circle.fill"
        case .waiting: "hourglass.circle.fill"
        case .classSoon: "graduationcap.fill"
        case .classStart: "book.fill"
        case .classEnd: "bell.fill"
        case .focusDone, .levelUp: "party.popper.fill"
        case .eyes: "eye.fill"
        }
    }
    static func color(for kind: IslandAlert.Kind) -> Color {
        switch kind {
        case .done: .green
        case .waiting: .orange
        case .classSoon, .classStart: .cyan
        case .classEnd: .mint
        case .focusDone, .levelUp: .yellow
        case .eyes: .teal
        }
    }
}

extension AgentStore.Ring {
    var color: Color {
        switch self {
        case .waiting: .orange
        case .doneUnseen: .green
        case .running: .yellow
        case .idle: .gray
        }
    }
}

/// What you see when the island is open: optional alert + one row per session.
private struct ExpandedContent: View {
    let store: AgentStore
    let todo: TodoStore
    let noodle: NoodleSettings
    let calendar: CalendarStore
    let approvals: ApprovalCenter
    let workspaces: WorkspaceManager
    var dropTargeted = false
    static let maxRows = 6
    /// Projects whose separate sessions are shown (clicked "×3").
    @State private var openGroups: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let request = approvals.pending {
                ApprovalBanner(request: request, approvals: approvals)
            }

            if let alert = store.alert {
                AlertBanner(alert: alert)
            }

            if let block = FocusTimer.shared.current {
                FocusRow(block: block)
            }

            // In class right now → class mode row; otherwise the next class.
            if let current = calendar.classMode {
                ClassModeRow(info: current, calendar: calendar)
            } else if let next = calendar.nextClass {
                ClassRow(info: next)
            }

            // Deadlines radar
            if !(calendar.deadlines.isEmpty && calendar.doneToday.isEmpty) {
                DeadlinesSection(deadlines: calendar.deadlines + calendar.doneToday, calendar: calendar)
                Divider().overlay(.white.opacity(0.1))
            }

            if store.visibleSessions.isEmpty {
                Text("אין סוכנים פעילים כרגע")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            } else {
                // One row per project; "×3" opens its separate sessions.
                let groups = store.groupedSessions
                ForEach(groups.prefix(Self.maxRows)) { group in
                    let open = openGroups.contains(group.project)
                    SessionRow(session: group.main, workspaces: workspaces, count: group.sessions.count, isOpen: open) {
                        if open { openGroups.remove(group.project) } else { openGroups.insert(group.project) }
                    }
                    if open {
                        ForEach(group.sessions.dropFirst()) {
                            SessionRow(session: $0, workspaces: workspaces, isChild: true)
                        }
                    }
                }
                if groups.count > Self.maxRows {
                    Text("ועוד \(groups.count - Self.maxRows)…")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            // Hidden scheduled runs: just a tiny gray line.
            if !store.showAutomated, !store.automatedToday.isEmpty {
                Text(store.automatedToday.sorted { $0.key < $1.key }
                        .map { "\($0.key) · \($0.value) אוטומטיות היום" }.joined(separator: "   "))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.35))
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Files you keep handy (drag in / out)
            if !ShelfStore.shared.items.isEmpty || dropTargeted {
                Divider().overlay(.white.opacity(0.1))
                ShelfRow(shelf: ShelfStore.shared, dropTargeted: dropTargeted)
            }

            // Today in Claude Code (measured) + how far Noodle cooked this week
            UsageLine(usage: UsageStats.shared)
                .frame(maxWidth: .infinity, alignment: .leading)
            PetBadge(pet: PetStore.shared)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Bottom bar: today's checklist progress + Noodle on/off button.
            Divider().overlay(.white.opacity(0.1))
            HStack(spacing: 6) {
                if todo.total > 0 {
                    Image(systemName: todo.doneCount == todo.total ? "checkmark.seal.fill" : "checklist")
                        .foregroundStyle(todo.doneCount == todo.total ? .green : .white.opacity(0.6))
                    Text("\(todo.doneCount)/\(todo.total) משימות הושלמו היום")
                } else {
                    Text("רשימת היום: \u{2066}\(Config.todoHotKeyLabel)\u{2069}")   // isolate so RTL doesn't reverse ⌃⌥T
                        .foregroundStyle(.white.opacity(0.45))
                }
                Spacer()
                if FocusTimer.shared.current == nil && calendar.classMode == nil {
                    SmallPill(title: "▶︎ עבודה על תרגיל") { FocusMenu.shared.popUp() }
                }
                NoodleToggleButton(settings: noodle)
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.7))
        }
        // Fixed inner width: long text truncates inside the island instead of running past its edges.
        .frame(width: IslandView.expandedWidth - 40, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 18)
        .environment(\.layoutDirection, .rightToLeft)   // Hebrew: right-to-left
    }
}

/// Small pill: yellow dot = Noodle on, gray = off/muted. Click to flip.
/// Focus block in the open island: course, minutes left, "פתח תיקייה" and "סיים".
private struct FocusRow: View {
    let block: FocusBlock

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            HStack(spacing: 10) {
                FocusRing(block: block, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("עבודה על תרגיל · \(block.course)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(block.pausedAt != nil ? "מושהה בזמן השיעור" : "נשארו \(Int(ceil(block.remaining / 60))) דק׳ מתוך \(block.minutes)")
                        .font(.system(size: 11))
                        .foregroundStyle(block.color.opacity(0.9))
                }
                Spacer(minLength: 8)
                if CourseFolders.folder(for: block.course) != nil {
                    SmallPill(title: "פתח תיקייה") { CourseFolders.open(course: block.course) }
                }
                SmallPill(title: "סיים") { FocusTimer.shared.stop() }
            }
            .padding(10)
            .background(block.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

private struct SmallPill: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(hovering ? 0.16 : 0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct NoodleToggleButton: View {
    let settings: NoodleSettings
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { settings.toggle() }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(settings.isActive ? Color(red: 1, green: 0.84, blue: 0.25) : .gray)
                    .frame(width: 8, height: 8)
                Text(settings.statusText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.white.opacity(hovering ? 0.16 : 0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("הפעל / כבה את נודל")
    }
}

/// "השיעור הבא": course, type, place, time.
/// "📚 בשיעור": course, room, end time + "פתח חומרי קורס" and "כבה מצב שיעור".
private struct ClassModeRow: View {
    let info: ClassInfo
    let calendar: CalendarStore

    var body: some View {
        let folder = CourseFolders.folder(for: info.course)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "book.fill").foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text("בשיעור · \(info.course)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text([info.kindText, info.location].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(info.end, format: .dateTime.hour().minute())
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("עד")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            HStack(spacing: 8) {
                Button(folder == nil ? "בחר תיקייה" : "פתח חומרי קורס") { CourseFolders.open(course: info.course) }
                    .buttonStyle(IslandButton(color: .cyan))
                Button("כבה מצב שיעור") { calendar.dismissedClassID = info.id }
                    .buttonStyle(IslandButton(color: .gray))
                Spacer(minLength: 0)
                Text("נודל וההתראות מושתקים")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .padding(10)
        .background(.cyan.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ClassRow: View {
    let info: ClassInfo

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "graduationcap.fill")
                .foregroundStyle(.cyan)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(info.course)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let kind = info.kindText {
                        Text(kind)
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.cyan.opacity(0.18), in: Capsule())
                            .foregroundStyle(.cyan)
                    }
                }
                if let location = info.location {
                    Text(location)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(info.start, format: .dateTime.hour().minute())
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                Text(Self.dayText(info.start))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(10)
        .background(.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    /// "היום", "מחר", or the weekday name.
    static func dayText(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "השיעור הבא · היום" }
        if Calendar.current.isDateInTomorrow(date) { return "השיעור הבא · מחר" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "EEEE"
        return "השיעור הבא · \(f.string(from: date))"
    }
}

/// Deadlines radar: only the next deadline, plus a small "עוד N ▾" button.
/// Open, it shows the next ones in a short list you can scroll (with the trackpad/wheel).
private struct DeadlinesSection: View {
    /// Still to do first, then what you handed in today (crossed out).
    let deadlines: [Deadline]
    let calendar: CalendarStore
    @State private var open = false          // closes again every time the island closes
    static let visibleRows = 5
    static let rowHeight: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                DeadlineRow(deadline: deadlines[0], calendar: calendar)
                if deadlines.count > 1 {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { open.toggle() }
                    } label: {
                        HStack(spacing: 3) {
                            Text(open ? "פחות" : "עוד \(deadlines.count - 1)")
                            Image(systemName: "chevron.down")
                                .rotationEffect(.degrees(open ? 180 : 0))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if open {
                let rest = Array(deadlines.dropFirst())
                ScrollView(.vertical, showsIndicators: rest.count > Self.visibleRows) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(rest) { DeadlineRow(deadline: $0, calendar: calendar) }
                    }
                }
                .frame(height: CGFloat(min(rest.count, Self.visibleRows)) * Self.rowHeight)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// One line of the radar: colored dot, title, "בעוד 3 ימים".
/// Hover → "הגשתי ✓". Done today → crossed out (yours can be undone with ↺).
private struct DeadlineRow: View {
    let deadline: Deadline
    let calendar: CalendarStore
    @State private var hovering = false

    private var isDone: Bool { if case .done = deadline.mark { true } else { false } }

    var body: some View {
        HStack(spacing: 8) {
            if isDone {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.green)
                    .frame(width: 8)
            } else {
                Circle().fill(deadline.color).frame(width: 8, height: 8)
            }
            Text(deadline.displayTitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(isDone ? 0.4 : 0.9))
                .strikethrough(isDone, color: .white.opacity(0.4))
                .lineLimit(1)
            if deadline.mark == .deferred {
                Text("נדחה")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(.orange.opacity(0.15), in: Capsule())
            }
            Spacer(minLength: 8)
            if deadline.mark == .done(manual: true) {
                Button { calendar.undoSubmitted(deadline) } label: {
                    Label("בטל", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
            } else if isDone {
                Text("הוגש").font(.system(size: 11)).foregroundStyle(.green.opacity(0.7))
            } else if hovering {
                Button { withAnimation { calendar.markSubmitted(deadline) } } label: {
                    Text("הגשתי ✓")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.green)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.green.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
            } else {
                Text(deadline.whenText)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(deadline.color.opacity(0.9))
                    .fixedSize()
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

private struct AlertBanner: View {
    let alert: IslandAlert

    private var color: Color {
        switch alert.kind {
        case .done: .green
        case .waiting: .orange
        case .classSoon, .classStart: .cyan
        case .classEnd: .mint
        case .focusDone, .levelUp: .yellow
        case .eyes: .teal
        }
    }
    private var icon: String {
        switch alert.kind {
        case .done: "checkmark.circle.fill"
        case .waiting: "hand.raised.fill"
        case .classSoon: "graduationcap.fill"
        case .classStart: "book.fill"
        case .classEnd: "bell.fill"
        case .focusDone, .levelUp: "party.popper.fill"
        case .eyes: "eye.fill"
        }
    }
    private var text: String {
        switch alert.kind {
        case .done: "סיים!"
        case .waiting: "מחכה לך"
        case .classSoon: alert.detail ?? "שיעור בקרוב"
        case .classStart: "מצב שיעור"
        case .classEnd: alert.detail.map { "סיימו בינתיים: \($0)" } ?? "השיעור נגמר"
        case .focusDone: "כל הכבוד! הפסקה \(Config.breakAfterFocusMinutes)′"
        case .levelUp: alert.detail ?? "התבשלתי!"
        case .eyes: NoodleLines.eyes.randomElement()!
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(color)
            Text(alert.project)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(text)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(color)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// "Claude wants to run X" with אשר / דחה. Only for this one request.
private struct ApprovalBanner: View {
    let request: PendingApproval
    let approvals: ApprovalCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                Text(request.project).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                Text("מבקש אישור").font(.system(size: 13)).foregroundStyle(.orange)
                Spacer(minLength: 0)
                Text(request.tool)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.white.opacity(0.1), in: Capsule())
                    .foregroundStyle(.white.opacity(0.8))
            }
            Text(request.summary)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                .environment(\.layoutDirection, .leftToRight)   // commands read left-to-right
            HStack(spacing: 8) {
                Button("אשר") { approvals.approve() }
                    .buttonStyle(IslandButton(color: .green))
                Button("דחה") { approvals.deny() }
                    .buttonStyle(IslandButton(color: .red))
                Spacer()
                Text("רק לבקשה הזאת · \(Int(Config.approvalTimeoutSeconds)) שנ׳")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct IslandButton: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .background(color.opacity(configuration.isPressed ? 0.55 : 0.8), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
    }
}

/// One agent row. Click = bring this project's windows back. Hover shows "שמור חלונות".
private struct SessionRow: View {
    let session: AgentSession
    let workspaces: WorkspaceManager
    /// Sessions of this project (the row shows the most important one).
    var count = 1
    var isOpen = false
    var isChild = false
    var onToggle: () -> Void = {}
    @State private var hovering = false
    @State private var savedFeedback: String?

    var body: some View {
        Button {
            workspaces.restore(project: session.project, folderNames: session.windowTitleHints,
                               fromDesktopApp: session.fromDesktopApp)
        } label: {
            rowContent
                .padding(.horizontal, 6)
                .background(hovering ? Color.white.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("לחץ כדי להחזיר את החלונות של הפרויקט")
    }

    private var rowContent: some View {
        HStack(spacing: 10) {
            StatusDot(status: session.status)
                .opacity(session.status == .done && !session.unseen ? 0.45 : 1)   // bright green = new
            Text(isChild ? "↳" : session.project)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(isChild ? 0.4 : 1))
                .lineLimit(1).truncationMode(.tail)
            if count > 1 {
                Button(action: onToggle) {
                    Text("×\(count) \(isOpen ? "▴" : "▾")")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
                .help(isOpen ? "הסתר את הסשנים" : "\(count) סשנים בפרויקט: לחץ כדי לראות כל אחד")
            }
            Text(session.status.label)
                .font(.system(size: 12))
                .foregroundStyle(session.status.color)
                .lineLimit(1)
                .fixedSize()
            if session.automated {
                // Scheduled / headless run: shown, but it never beeps or opens the island.
                Label("אוטומטי", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
            }
            Spacer(minLength: 8)
            if hovering || savedFeedback != nil {
                Button {
                    let count = workspaces.saveVisibleWindows(for: session.project)
                    savedFeedback = workspaces.hasAccessibility ? "נשמרו \(count)" : "צריך הרשאה"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { savedFeedback = nil }
                } label: {
                    Label(savedFeedback ?? "שמור חלונות", systemImage: "rectangle.stack.badge.plus")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(.white.opacity(0.85))
                }
                .buttonStyle(.plain)
            }
            // Redraw once a second so the clocks keep counting.
            // Status time ("עובד… 3 דק׳" = this run) + the whole session's age.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 6) {
                    Text(Self.elapsed(from: session.lastChange, to: context.date))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize()
                    if let started = session.started, context.date.timeIntervalSince(started) >= 60 {
                        Label(Self.elapsed(from: started, to: context.date), systemImage: "clock")
                            .font(.system(size: 10).monospacedDigit())
                            .fixedSize()
                            .foregroundStyle(.white.opacity(0.35))
                            .help("הסשן פתוח כבר")
                    }
                }
            }
        }
        .padding(.vertical, 3)
        .padding(.leading, isChild ? 18 : 0)
    }

    static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        if seconds < 60 { return "\(seconds) שנ׳" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) דק׳" }
        return "\(minutes / 60) ש׳ \(minutes % 60) דק׳"
    }
}

/// Colored dot. Yellow and pulsing while running.
struct StatusDot: View {
    let status: AgentStatus

    var body: some View {
        Circle()
            .fill(status.color)
            .frame(width: 9, height: 9)
            .overlay {
                // Only running dots get the endless animation (animations cost CPU even when invisible).
                if status == .running { PulseRing(color: status.color) }
            }
    }
}

/// A ring that grows and fades out, repeated forever.
private struct PulseRing: View {
    let color: Color
    var body: some View {
        Circle()
            .stroke(color, lineWidth: 1.5)
            .phaseAnimator([0.0, 1.0]) { ring, phase in
                ring.scaleEffect(1 + phase * 1.4).opacity(1 - phase)
            } animation: { phase in
                phase == 1 ? .easeOut(duration: 1.1) : .linear(duration: 0.01)
            }
    }
}

extension AgentStatus {
    var color: Color {
        switch self {
        case .idle: .gray
        case .running: .yellow
        case .done: .green
        case .waiting: .orange
        }
    }
}
