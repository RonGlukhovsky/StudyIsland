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

    /// How far Noodle has cooked this week (1 dry … 5 full ramen). Set by AppDelegate.
    var stageProvider: () -> Int = { 1 }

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
    /// `first`: always the first line (for the /water-test?first=1 route).
    func showWater(first: Bool = false) {
        guard !state.visible else { return }
        show(mode: .water)
        state.prompt = first ? NoodleLines.water[0] : NoodleLines.water.randomElement()!
    }

    private func show(mode: NoodleState.Mode) {
        guard !state.visible else { return }
        state.mode = mode
        state.stage = stageProvider()
        // Bottom-left corner of the screen you are on.
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.minX + 16, y: f.minY + 12))
        }
        state.prompt = NoodleLines.move.randomElement()!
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
        state.prompt = NoodleLines.breakTime.randomElement()!
    }

    private func hide() {
        autoHide?.cancel()
        withAnimation(.easeIn(duration: 0.35)) { state.visible = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.state.visible else { return }
            self.panel.orderOut(nil)
        }
    }

    /// The "yes" answer: a happy bounce, bye.
    private func primaryTapped() {
        switch state.prompt.kind {
        case .water:
            state.bounces += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in self?.hide() }
        case .move, .breakTime:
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
    var stage = 1
    var visible = false
    var bounces = 0
    var prompt = NoodleLines.move[0]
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
                    NoodleCharacter(bounces: state.bounces, stage: state.stage, holdingGlass: state.mode == .water)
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

/// Noodle: this week's ramen noodle (see NoodleArt), breathing gently, bouncing when you answer "yes".
struct NoodleCharacter: View {
    var bounces: Int
    /// 1 dry · 2 cooked · 3 in the bowl · 4 with toppings · 5 full ramen
    var stage = 1
    var holdingGlass = false

    var body: some View {
        ZStack(alignment: .bottom) {
            NoodleArt(stage: stage)
            if holdingGlass { WaterGlass().offset(x: stage >= 3 ? -50 : -24, y: stage >= 3 ? -34 : -14) }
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
