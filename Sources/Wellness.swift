import AppKit

/// Water and eyes, counted like Noodle's stand-up timer (active use; a 5-minute break resets it).
///  - Eyes (20-20-20): every 20 minutes, a tiny silent peek "👀 תסתכל רחוק" with a 20-second ring.
///  - Water: every 60 minutes, a smaller Noodle with a glass: "שתיתי" / "אחר כך".
/// Paused in class and during a focus block. Noodle's "השתק" (menu ⛱) mutes these too.
final class WellnessController {
    private let settings: NoodleSettings
    private var eyesSince = Date()
    private var waterSince = Date()
    private var timer: Timer?

    /// Set by AppDelegate.
    var isBusy: () -> Bool = { false }          // in class or in a focus block
    var showEyes: () -> Void = {}
    var showWater: () -> Void = {}

    static var eyesEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "eyesEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "eyesEnabled") }
    }
    static var waterEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "waterEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "waterEnabled") }
    }

    init(settings: NoodleSettings) {
        self.settings = settings
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.tick() }
    }

    private var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private func tick() {
        let now = Date()
        // Away for a while (a real break) or busy: start both counts over.
        if idleSeconds >= Config.breakResetMinutes * 60 || isBusy() || settings.isMuted {
            eyesSince = now
            waterSince = now
            return
        }
        if Self.eyesEnabled, now.timeIntervalSince(eyesSince) >= Config.eyesEveryMinutes * 60 {
            eyesSince = now
            showEyes()
        }
        if Self.waterEnabled, now.timeIntervalSince(waterSince) >= Config.waterEveryMinutes * 60 {
            waterSince = now
            showWater()
        }
    }
}
