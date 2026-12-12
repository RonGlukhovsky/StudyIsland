import AppKit
import Observation
import SwiftUI

// MARK: - Timer logic

/// Watches how long you have been using the Mac without a break and sends Noodle in.
///
/// "Using" = the system saw mouse/keyboard input recently. If there was no input for
/// `Config.breakResetMinutes`, that was a break, so the counter starts over.
final class NoodleController {
    private let state = NoodleState()
    private let settings: NoodleSettings
    private let panel: KeyablePanel
    private var activeSince = Date()
    private var snoozeUntil = Date.distantPast
    private var checkTimer: Timer?
    private var autoHide: DispatchWorkItem?

    static let panelSize = CGSize(width: 420, height: 240)

    /// The pet's level (what Noodle wears) and where his XP goes. Set by AppDelegate.
    var levelProvider: () -> Int = { 1 }
    var onReward: (PetStore.Reward) -> Void = { _ in }

    init(settings: NoodleSettings) {
        self.settings = settings
        panel = KeyablePanel(contentRect: NSRect(origin: .zero, size: Self.panelSize),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.contentView = FirstMouseHostingView(rootView: NoodleView(
            state: state,
            onStoodUp: { [weak self] in self?.primaryTapped() },
            onSnooze: { [weak self] in self?.secondaryTapped() }
        ))

        // Turned off or muted (menu bar / island button): hide right away and restart the count.
        settings.onChange = { [weak self] in
            guard let self, !self.settings.isActive else { return }
            self.activeSince = Date()
            if self.state.visible { self.hide() }
        }

        checkTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    /// Seconds since the last mouse move / key press anywhere on the system.
    private var secondsSinceInput: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                eventType: CGEventType(rawValue: ~0)!)   // ~0 = any input
    }

    /// In class (class mode): Noodle doesn't count and doesn't pop up.
    var paused = false {
        didSet {
            activeSince = Date()
            if paused && state.visible { hide() }
        }
    }

    private func tick() {
        if !settings.isActive || paused {
            activeSince = Date()          // off or muted: don't count, so it won't pop up the moment you turn it back on
            return
        }
        if secondsSinceInput >= Config.breakResetMinutes * 60 {
            activeSince = Date()          // you took a break: start counting again
            return
        }
        let usedFor = Date().timeIntervalSince(activeSince)
        if !state.visible, Date() >= snoozeUntil, usedFor >= Config.noodleAfterMinutes * 60 {
            show()
        }
    }

    // MARK: Show / hide

    func show() { show(mode: .standUp) }

    /// Water reminder: a smaller Noodle holding a glass. "שתיתי" / "אחר כך".
    func showWater() {
        guard !state.visible else { return }
        show(mode: .water)
        state.prompt = .water
    }

    private func show(mode: NoodleState.Mode) {
        guard !state.visible else { return }
        state.mode = mode
        state.level = levelProvider()
        // Bottom-left corner of the screen you are on.
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.minX + 16, y: f.minY + 12))
        }
        state.prompt = NoodlePrompt.moveLines.randomElement()!
        panel.orderFrontRegardless()
        // The view slides itself in with a spring when `visible` becomes true.
        withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { state.visible = true }

        autoHide?.cancel()
        let work = DispatchWorkItem { [weak self] in   // ignored → come back later
            guard let self else { return }
            self.state.prompt.kind == .move ? self.snooze() : self.hide()
        }
        autoHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.noodleAutoHideSeconds, execute: work)
    }

    /// After a focus block: "כל הכבוד! הפסקה". Respects Noodle off/muted.
    func showBreak() {
        guard settings.isActive, !paused else { return }
        show()
        state.prompt = .breakTime
    }

    private func hide() {
        autoHide?.cancel()
        withAnimation(.easeIn(duration: 0.35)) { state.visible = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.state.visible else { return }
            self.panel.orderOut(nil)
        }
    }

    /// The "yes" answer: XP for that action, a happy bounce, bye.
    private func primaryTapped() {
        switch state.prompt.kind {
        case .water:
            onReward(.water)
            state.bounces += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in self?.hide() }
        case .move, .breakTime:
            onReward(.stoodUp)
            stoodUp()
        }
    }

    /// The "no / later" answer.
    private func secondaryTapped() {
        switch state.prompt.kind {
        case .move: snooze()                   // come back in 10 minutes
        case .water, .breakTime: hide()        // no nagging
        }
    }

    private func stoodUp() {
        state.bounces += 1                 // triggers the happy bounce
        activeSince = Date()
        snoozeUntil = .distantPast
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in self?.hide() }
    }

    private func snooze() {
        snoozeUntil = Date().addingTimeInterval(Config.snoozeMinutes * 60)
        hide()
    }
}

@Observable
final class NoodleState {
    enum Mode { case standUp, water }
    var mode = Mode.standUp
    var level = 1
    var visible = false
    var bounces = 0
    var prompt = NoodlePrompt.moveLines[0]
}

/// What Noodle says, and the two answers that fit it.
struct NoodlePrompt {
    enum Kind {
        case move       // stand up / stretch / walk: "yes" restarts the 50 minutes, "no" = come back in 10
        case water      // "yes" = drank, "no" = later (no snooze)
        case breakTime  // after a focus block: "yes" = taking the break, "no" = keep working
    }
    let text: String
    let yes: String
    let no: String
    var kind = Kind.move

    static let later = "עוד \(Int(Config.snoozeMinutes)) דק׳"
    /// The stand-up reminders (one is picked at random).
    static let moveLines = [
        NoodlePrompt(text: "ישבת כבר \(Int(Config.noodleAfterMinutes)) דקות! קום למתוח רגליים 🦵", yes: "קמתי!", no: later),
        NoodlePrompt(text: "הפסקה קטנה? כוס מים ומתיחה 💧", yes: "הלכתי לשתות", no: later),
        NoodlePrompt(text: "תן לעיניים לנוח: תסתכל רחוק 20 שניות 👀", yes: "הסתכלתי", no: later),
        NoodlePrompt(text: "קום, תתמתח, ותחזור כמו חדש 💪", yes: "נמתחתי", no: later),
        NoodlePrompt(text: "זמן לסיבוב קטן בחדר! 🚶", yes: "הלכתי", no: later),
    ]
    static let water = NoodlePrompt(text: "כוס מים? 💧", yes: "שתיתי", no: "אחר כך", kind: .water)
    static let breakTime = NoodlePrompt(
        text: "כל הכבוד! 🎉 עכשיו \(Config.breakAfterFocusMinutes) דקות הפסקה: קום ותתמתח 🙆",
        yes: "יוצא להפסקה", no: "ממשיך לעבוד", kind: .breakTime)
}

// MARK: - The view

struct NoodleView: View {
    let state: NoodleState
    var onStoodUp: () -> Void = {}
    var onSnooze: () -> Void = {}

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // Only exists while visible, so its endless animations don't use CPU the rest of the time.
            if state.visible {
                HStack(alignment: .bottom, spacing: 6) {
                    NoodleCharacter(bounces: state.bounces, level: state.level, holdingGlass: state.mode == .water)
                        .frame(width: 110, height: 120)
                        .scaleEffect(state.mode == .water ? 0.8 : 1, anchor: .bottom)   // water: a smaller visit
                    SpeechBubble(prompt: state.prompt, onStoodUp: onStoodUp, onSnooze: onSnooze)
                        .padding(.bottom, 56)
                }
                // Slide in from below the screen edge (and back down when hidden).
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: NoodleController.panelSize.width, height: NoodleController.panelSize.height,
               alignment: .bottomLeading)
    }
}

private struct SpeechBubble: View {
    let prompt: NoodlePrompt
    let onStoodUp: () -> Void
    let onSnooze: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(prompt.text)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.black.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(prompt.yes, action: onStoodUp)
                    .buttonStyle(PillButton(color: prompt.kind == .water ? Color(red: 0.55, green: 0.8, blue: 1) : Color(red: 1, green: 0.78, blue: 0.2)))
                Button(prompt.no, action: onSnooze)
                    .buttonStyle(PillButton(color: Color(white: 0.9)))
            }
        }
        .padding(14)
        .frame(width: 250, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

private struct PillButton: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.black.opacity(0.8))
            .lineLimit(1)
            .fixedSize()                     // never wrap an answer onto two lines
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(color, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Noodle: a round yellow blob with eyes, blush and a waving arm. Drawn only with SwiftUI shapes.
struct NoodleCharacter: View {
    var bounces: Int
    /// Pet level: 2 sprout, 3 scarf, 4 sunglasses, 5 crown (each level keeps the earlier items).
    var level = 1
    var holdingGlass = false

    private let yellow = Color(red: 1.0, green: 0.84, blue: 0.25)
    private let yellowDark = Color(red: 0.95, green: 0.70, blue: 0.12)

    var body: some View {
        ZStack {
            // Waving arm (behind the body, on the right shoulder)
            VStack(spacing: -4) {
                Circle().fill(yellow).frame(width: 18, height: 18)          // hand
                Capsule().fill(yellowDark).frame(width: 13, height: 34)     // arm
            }
            .phaseAnimator([-10.0, 35.0]) { arm, angle in
                arm.rotationEffect(.degrees(angle), anchor: .bottom)    // wave from the shoulder
            } animation: { _ in .easeInOut(duration: 0.35) }
            .offset(x: 48, y: -38)

            // Feet
            HStack(spacing: 22) {
                Ellipse().fill(yellowDark).frame(width: 22, height: 12)
                Ellipse().fill(yellowDark).frame(width: 22, height: 12)
            }
            .offset(y: 46)

            // Body
            Ellipse()
                .fill(LinearGradient(colors: [yellow, yellowDark], startPoint: .top, endPoint: .bottom))
                .frame(width: 96, height: 90)
                .overlay(Ellipse().fill(.white.opacity(0.35)).frame(width: 30, height: 16).offset(x: -20, y: -28))

            // Face
            Group {
                if level >= 4 {
                    Sunglasses().offset(y: -6)
                } else {
                    HStack(spacing: 24) { Eye(); Eye() }.offset(y: -6)
                }
                HStack(spacing: 44) {
                    Ellipse().fill(Color.pink.opacity(0.55)).frame(width: 15, height: 9)
                    Ellipse().fill(Color.pink.opacity(0.55)).frame(width: 15, height: 9)
                }
                .offset(y: 10)
                Smile()
                    .stroke(.black.opacity(0.8), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 18, height: 7)
                    .offset(y: 12)
            }

            // What Noodle has earned (see PetStore)
            if level >= 3 { Scarf().offset(y: 30) }
            if level >= 5 {
                Crown().offset(y: -58)
            } else if level >= 2 {
                Sprout().offset(y: -54)
            }
            if holdingGlass { WaterGlass().offset(x: -52, y: 14) }
        }
        // Gentle "breathing" all the time
        .phaseAnimator([1.0, 1.04]) { body, scale in
            body.scaleEffect(x: 2 - scale, y: scale, anchor: .bottom)
        } animation: { _ in .easeInOut(duration: 1.2) }
        // Happy double bounce when you press "קמתי!"
        .keyframeAnimator(initialValue: 0.0, trigger: bounces) { body, y in
            body.offset(y: y)
        } keyframes: { _ in
            KeyframeTrack {
                SpringKeyframe(-38, duration: 0.25)
                SpringKeyframe(0, duration: 0.25)
                SpringKeyframe(-16, duration: 0.2)
                SpringKeyframe(0, duration: 0.25)
            }
        }
    }
}

private struct Eye: View {
    var body: some View {
        Circle()
            .fill(.black.opacity(0.85))
            .frame(width: 12, height: 12)
            .overlay(Circle().fill(.white).frame(width: 4, height: 4).offset(x: -2, y: -2))
    }
}

private struct Smile: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: rect.midX, y: rect.maxY * 2))
        return path
    }
}

// MARK: - Things Noodle earns (all plain shapes)

/// Level 2: a little sprout on his head.
private struct Sprout: View {
    var body: some View {
        ZStack {
            Capsule().fill(Color(red: 0.3, green: 0.6, blue: 0.25)).frame(width: 3, height: 14).offset(y: 4)
            Ellipse().fill(Color(red: 0.4, green: 0.78, blue: 0.3)).frame(width: 14, height: 8)
                .rotationEffect(.degrees(-30)).offset(x: -7, y: -3)
            Ellipse().fill(Color(red: 0.4, green: 0.78, blue: 0.3)).frame(width: 14, height: 8)
                .rotationEffect(.degrees(30)).offset(x: 7, y: -3)
        }
    }
}

/// Level 3: a red scarf.
private struct Scarf: View {
    var body: some View {
        ZStack {
            Capsule().fill(Color(red: 0.88, green: 0.25, blue: 0.3)).frame(width: 78, height: 12)
            RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.78, green: 0.18, blue: 0.25))
                .frame(width: 11, height: 22).rotationEffect(.degrees(12)).offset(x: 22, y: 12)
        }
    }
}

/// Level 4: sunglasses (instead of the eyes).
private struct Sunglasses: View {
    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 5).fill(.black.opacity(0.88)).frame(width: 22, height: 13)
            Capsule().fill(.black.opacity(0.88)).frame(width: 8, height: 3)
            RoundedRectangle(cornerRadius: 5).fill(.black.opacity(0.88)).frame(width: 22, height: 13)
        }
        .overlay(Capsule().fill(.white.opacity(0.5)).frame(width: 7, height: 2).offset(x: -16, y: -3))
    }
}

/// Level 5: a golden crown.
private struct Crown: View {
    var body: some View {
        CrownShape()
            .fill(LinearGradient(colors: [Color(red: 1, green: 0.85, blue: 0.3), Color(red: 0.95, green: 0.65, blue: 0.1)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: 40, height: 22)
            .overlay(Circle().fill(Color(red: 0.9, green: 0.2, blue: 0.35)).frame(width: 6, height: 6).offset(y: 4))
    }
}

private struct CrownShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.3))
        p.addLine(to: CGPoint(x: r.width * 0.25, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.width * 0.75, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.3))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Water reminder: a glass in his hand.
private struct WaterGlass: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.85)).frame(width: 20, height: 28)
            RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.45, green: 0.75, blue: 1)).frame(width: 16, height: 17)
                .padding(.bottom, 2)
        }
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(.black.opacity(0.25), lineWidth: 1))
    }
}
