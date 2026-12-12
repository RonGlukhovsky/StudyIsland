import Foundation
import Observation

/// On/off and mute state for Noodle. Saved in UserDefaults so it survives app restarts.
/// Used by the menu bar icon, the button in the island, and NoodleController.
@Observable
final class NoodleSettings {
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "noodleEnabled"); onChange?() }
    }
    var mutedUntil: Date? {
        didSet { UserDefaults.standard.set(mutedUntil, forKey: "noodleMutedUntil"); onChange?() }
    }
    /// NoodleController sets this so it can hide Noodle right away when you turn it off.
    @ObservationIgnored var onChange: (() -> Void)?

    init() {
        enabled = UserDefaults.standard.object(forKey: "noodleEnabled") as? Bool ?? true
        mutedUntil = UserDefaults.standard.object(forKey: "noodleMutedUntil") as? Date
    }

    var isMuted: Bool { (mutedUntil ?? .distantPast) > Date() }
    /// Should Noodle be allowed to show up right now?
    var isActive: Bool { enabled && !isMuted }

    func muteForOneHour() { mutedUntil = Date().addingTimeInterval(60 * 60) }

    /// Muted until tomorrow morning (Config.tomorrowStartsAtHour, e.g. 06:00).
    func muteUntilTomorrow() {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date())!
        mutedUntil = calendar.date(bySettingHour: Config.tomorrowStartsAtHour, minute: 0, second: 0, of: tomorrow)
    }

    func unmute() { mutedUntil = nil }

    /// The island button: if muted → unmute, otherwise flip on/off.
    func toggle() {
        if isMuted { unmute() } else { enabled.toggle() }
    }

    /// Short Hebrew status, e.g. "נודל מושתק עד 15:30".
    var statusText: String {
        if !enabled { return "נודל כבוי" }
        if isMuted, let until = mutedUntil {
            let f = DateFormatter()
            f.dateFormat = Calendar.current.isDateInToday(until) ? "HH:mm" : "מחר HH:mm"
            return "נודל מושתק עד \(f.string(from: until))"
        }
        return "נודל פעיל"
    }
}
