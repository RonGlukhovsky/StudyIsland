import Foundation
import SwiftUI

/// Noodle grows: XP from good habits, levels 1–5 with something new to wear each level,
/// and a streak of good days. Never punishes: a missed day only pauses the streak.
/// Saved in ~/.study-island/pet.json.
@Observable
final class PetStore {
    private(set) var xp = 0
    /// Good days so far (a day counts with ≥1 finished focus block or ≥3 checked tasks).
    private(set) var streak = 0
    /// Last day that counted ("2026-12-11").
    private(set) var lastGoodDay: String?
    // Today's progress toward a good day.
    private(set) var today = ""
    private(set) var todayTasks = 0
    private(set) var todayFocusBlocks = 0

    /// Called after a level-up (the island shows a celebration peek).
    @ObservationIgnored var onLevelUp: ((Int) -> Void)?
    @ObservationIgnored private let persist: Bool

    /// XP for each good habit.
    enum Reward: Int {
        case task = 5, focusBlock = 20, stoodUp = 6, water = 3, eyes = 2
    }
    /// XP needed for each level (level 1 = 0). Tuned so ~2 weeks of normal use reaches level 5
    /// (a typical day: 2 focus blocks + 5 tasks + 3 stand-ups + water + eyes ≈ 110 XP).
    static let levelXP = [0, 150, 400, 800, 1500]
    static let levelNames = ["", "נודל", "נודל עם נבט", "נודל עם צעיף", "נודל המגניב", "המלך נודל"]

    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".study-island/pet.json")

    /// The one the app uses (views read it directly).
    static let shared = PetStore()

    init(persist: Bool = true) {
        self.persist = persist
        if persist { load() }
    }

    var level: Int { (Self.levelXP.lastIndex { xp >= $0 } ?? 0) + 1 }
    /// 0…1 progress to the next level (1 at max level).
    var progress: Double {
        guard level < Self.levelXP.count else { return 1 }
        let from = Self.levelXP[level - 1], to = Self.levelXP[level]
        return Double(xp - from) / Double(to - from)
    }
    var xpToNext: Int? { level < Self.levelXP.count ? Self.levelXP[level] - xp : nil }
    /// Streak is "on" if today or yesterday was a good day; otherwise it is paused (not lost).
    var streakActive: Bool {
        guard let lastGoodDay else { return false }
        let yesterday = FocusTimer.dayString(Date().addingTimeInterval(-24 * 3600))
        return lastGoodDay == FocusTimer.dayString(Date()) || lastGoodDay == yesterday
    }

    // MARK: Events

    func award(_ reward: Reward) {
        rollDay()
        switch reward {
        case .task: todayTasks += 1
        case .focusBlock: todayFocusBlocks += 1
        default: break
        }
        add(reward.rawValue)
        // A good day: count it once.
        let day = FocusTimer.dayString(Date())
        if lastGoodDay != day, todayFocusBlocks >= 1 || todayTasks >= 3 {
            streak += 1
            lastGoodDay = day
        }
        save()
    }

    private func add(_ amount: Int) {
        let before = level
        xp += amount
        if level > before { onLevelUp?(level) }
    }

    private func rollDay() {
        let day = FocusTimer.dayString(Date())
        if today != day { today = day; todayTasks = 0; todayFocusBlocks = 0 }
    }

    // MARK: Testing / snapshots

    func debugAdd(xp amount: Int) { add(amount); save() }
    func debugSetLevel(_ level: Int) {
        xp = Self.levelXP[max(0, min(level, Self.levelXP.count) - 1)]
        save()
    }
    func setDemo(xp: Int, streak: Int) { self.xp = xp; self.streak = streak; lastGoodDay = FocusTimer.dayString(Date()) }

    // MARK: Save / load

    private struct Saved: Codable {
        var xp: Int, streak: Int, lastGoodDay: String?, today: String, todayTasks: Int, todayFocusBlocks: Int
    }

    private func save() {
        guard persist else { return }
        let s = Saved(xp: xp, streak: streak, lastGoodDay: lastGoodDay, today: today,
                      todayTasks: todayTasks, todayFocusBlocks: todayFocusBlocks)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: Self.url, options: .atomic) }
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.url), let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        xp = s.xp; streak = s.streak; lastGoodDay = s.lastGoodDay
        today = s.today; todayTasks = s.todayTasks; todayFocusBlocks = s.todayFocusBlocks
    }
}

/// Small "רמה 2 ▬▬▭ · 🔥 4" line (open island, recap).
struct PetBadge: View {
    let pet: PetStore
    var dark = true

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Color(red: 1, green: 0.84, blue: 0.25)).frame(width: 8, height: 8)
            Text("רמה \(pet.level)")
                .font(.system(size: 12, weight: .semibold))
            ZStack(alignment: .leading) {
                Capsule().fill((dark ? Color.white : .black).opacity(0.12))
                Capsule().fill(Color(red: 1, green: 0.78, blue: 0.2))
                    .frame(width: 54 * pet.progress)
            }
            .frame(width: 54, height: 6)
            .environment(\.layoutDirection, .leftToRight)       // the bar fills from left to right
            let paused = pet.streak > 0 && !pet.streakActive      // a missed day pauses, never resets
            Text(paused ? "🔥 \(pet.streak) (מושהה)" : "🔥 \(pet.streak)")
                .font(.system(size: 12))
                .opacity(paused || pet.streak == 0 ? 0.5 : 1)
        }
        .foregroundStyle(dark ? Color.white.opacity(0.75) : Color.black.opacity(0.7))
        .help(pet.xpToNext.map { "עוד \($0) XP לרמה הבאה" } ?? "רמה מקסימלית!")
    }
}
