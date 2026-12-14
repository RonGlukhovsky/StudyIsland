import Foundation
import SwiftUI

/// Noodle cooks with your focus time: each week starts as a dry noodle and cooks into a bowl of ramen
/// from the hours on the focus timer THIS week (Config.cookStageHours). Never punishes: a weak week
/// is just a smaller bowl. At the week's start (Sunday 05:00) last week's bowl goes on the shelf.
/// Also keeps a small streak of good days (≥1 focus block or ≥3 tasks; a missed day only pauses it).
/// Saved in ~/.study-island/noodle.json.
@Observable
final class PetStore {
    struct Bowl: Codable, Identifiable {
        var weekStart: Date
        var stage: Int
        var minutes: Int
        var id: Date { weekStart }
    }

    private(set) var weekStart = PetStore.weekStart(for: Date())
    /// Focus minutes this week (from the focus log).
    private(set) var weekMinutes = 0
    private(set) var stage = 1
    /// Past weeks, oldest first.
    private(set) var shelf: [Bowl] = []

    private(set) var streak = 0
    private(set) var lastGoodDay: String?
    private(set) var today = ""
    private(set) var todayTasks = 0
    private(set) var todayFocusBlocks = 0

    /// The highest stage we already celebrated this week.
    @ObservationIgnored private var announcedStage = 1
    /// Test minutes added on top of the real ones (/pet-test), this week only.
    @ObservationIgnored private var testMinutes = 0
    @ObservationIgnored var onStageUp: ((Int) -> Void)?
    @ObservationIgnored var onNewWeek: (() -> Void)?
    @ObservationIgnored private let persist: Bool
    @ObservationIgnored private var timer: Timer?

    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".study-island/noodle.json")
    static let shared = PetStore()

    init(persist: Bool = true) {
        self.persist = persist
        guard persist else { return }
        load()
        refresh(announce: false)
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refresh() }
    }

    var stageName: String { NoodleLines.stageNames[stage] }
    var weekHours: Double { Double(weekMinutes) / 60 }
    /// Hours needed for the next stage (nil at full ramen).
    var nextStageHours: Double? { stage < 5 ? Config.cookStageHours[stage] : nil }
    /// "3.5 / 6 ש׳"
    var hoursText: String {
        let h = String(format: weekHours < 10 ? "%.1f" : "%.0f", weekHours)
        return nextStageHours.map { "\(h) / \(Int($0)) ש׳" } ?? "\(h) ש׳"
    }
    /// Streak is "on" if today or yesterday was a good day; otherwise it is paused (not lost).
    var streakActive: Bool {
        guard let lastGoodDay else { return false }
        let yesterday = FocusTimer.dayString(Date().addingTimeInterval(-24 * 3600))
        return lastGoodDay == FocusTimer.dayString(Date()) || lastGoodDay == yesterday
    }

    static func stage(forMinutes minutes: Int) -> Int {
        (Config.cookStageHours.lastIndex { Double(minutes) >= $0 * 60 } ?? 0) + 1
    }

    /// The week starts Sunday 05:00 (so a late Saturday night still counts for the old week).
    static func weekStart(for date: Date) -> Date {
        let cal = Calendar(identifier: .gregorian)
        let shifted = date.addingTimeInterval(-Config.weekStartHour * 3600)
        let day = cal.startOfDay(for: shifted)
        let weekday = cal.component(.weekday, from: day)        // 1 = Sunday
        let sunday = cal.date(byAdding: .day, value: -(weekday - 1), to: day)!
        return sunday.addingTimeInterval(Config.weekStartHour * 3600)
    }

    // MARK: Updates

    /// Re-count this week's focus time; new week → shelf the old bowl; new stage → celebrate.
    func refresh(announce: Bool = true) {
        let now = Date()
        let thisWeek = Self.weekStart(for: now)
        if thisWeek > weekStart {
            let minutes = FocusTimer.minutes(from: weekStart, to: thisWeek) + testMinutes
            shelf.append(Bowl(weekStart: weekStart, stage: Self.stage(forMinutes: minutes), minutes: minutes))
            weekStart = thisWeek
            testMinutes = 0
            announcedStage = 1
            if announce { onNewWeek?() }
        }
        weekMinutes = FocusTimer.minutes(from: weekStart, to: now.addingTimeInterval(60)) + testMinutes
        stage = Self.stage(forMinutes: weekMinutes)
        if stage > announcedStage {
            announcedStage = stage
            if announce { onStageUp?(stage) }
        }
        save()
    }

    func countTask() { countDay(task: true) }
    func countFocusBlock() { countDay(task: false); refresh() }

    private func countDay(task: Bool) {
        let day = FocusTimer.dayString(Date())
        if today != day { today = day; todayTasks = 0; todayFocusBlocks = 0 }
        if task { todayTasks += 1 } else { todayFocusBlocks += 1 }
        if lastGoodDay != day, todayFocusBlocks >= 1 || todayTasks >= 3 {
            streak += 1
            lastGoodDay = day
        }
        save()
    }

    // MARK: Testing / snapshots

    /// /pet-test?minutes=120 adds test minutes this week; ?week=next pretends a new week started.
    func debugAdd(minutes: Int) { testMinutes += minutes; refresh() }
    func debugNewWeek() { weekStart = weekStart.addingTimeInterval(-7 * 24 * 3600); refresh() }
    func debugReset() { testMinutes = 0; refresh() }
    func debugDropShelf(last n: Int) { shelf.removeLast(min(n, shelf.count)); save() }
    func setDemo(minutes: Int, streak: Int, shelf: [Bowl]) {
        weekMinutes = minutes; stage = Self.stage(forMinutes: minutes)
        self.streak = streak; lastGoodDay = FocusTimer.dayString(Date()); self.shelf = shelf
    }

    // MARK: Save / load

    private struct Saved: Codable {
        var weekStart: Date, announcedStage: Int, testMinutes: Int, shelf: [Bowl]
        var streak: Int, lastGoodDay: String?, today: String, todayTasks: Int, todayFocusBlocks: Int
    }

    private func save() {
        guard persist else { return }
        let s = Saved(weekStart: weekStart, announcedStage: announcedStage, testMinutes: testMinutes, shelf: shelf,
                      streak: streak, lastGoodDay: lastGoodDay, today: today,
                      todayTasks: todayTasks, todayFocusBlocks: todayFocusBlocks)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: Self.url, options: .atomic) }
    }

    private func load() {
        if let data = try? Data(contentsOf: Self.url), let s = try? JSONDecoder().decode(Saved.self, from: data) {
            weekStart = s.weekStart; announcedStage = s.announcedStage; testMinutes = s.testMinutes; shelf = s.shelf
            streak = s.streak; lastGoodDay = s.lastGoodDay
            today = s.today; todayTasks = s.todayTasks; todayFocusBlocks = s.todayFocusBlocks
            return
        }
        // First run of the ramen Noodle: keep the streak from the old pet (pet.json), then archive it.
        let old = Self.url.deletingLastPathComponent().appendingPathComponent("pet.json")
        if let data = try? Data(contentsOf: old),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            streak = json["streak"] as? Int ?? 0
            lastGoodDay = json["lastGoodDay"] as? String
            try? FileManager.default.moveItem(at: old, to: old.appendingPathExtension("old"))
        }
        // Whatever stage this week already reached is not news.
        announcedStage = Self.stage(forMinutes: FocusTimer.minutes(from: weekStart, to: Date()))
    }
}

/// "נודל מבושלת ▬▬▭ 3.5 / 6 ש׳ · 🔥 4" (open island, recap).
struct PetBadge: View {
    let pet: PetStore
    var dark = true

    var body: some View {
        HStack(spacing: 6) {
            NoodleArt(stage: pet.stage).frame(width: 16, height: 18)
            Text("נודל \(pet.stageName)").font(.system(size: 12, weight: .semibold))
            if let next = pet.nextStageHours {
                ZStack(alignment: .leading) {
                    Capsule().fill((dark ? Color.white : .black).opacity(0.12))
                    Capsule().fill(NoodleArt.noodle)
                        .frame(width: 54 * max(0, min(1, progress(to: next))))
                }
                .frame(width: 54, height: 6)
                .environment(\.layoutDirection, .leftToRight)
            }
            Text(pet.hoursText).font(.system(size: 11).monospacedDigit())
            if pet.streak > 0 {
                Text("🔥 \(pet.streak)").font(.system(size: 12)).opacity(pet.streakActive ? 1 : 0.5)
            }
        }
        .foregroundStyle(dark ? Color.white.opacity(0.75) : Color.black.opacity(0.7))
        .help("שעות ריכוז השבוע. קערה חדשה מתחילה ביום ראשון")
    }

    private func progress(to next: Double) -> Double {
        let from = Config.cookStageHours[pet.stage - 1]
        return (pet.weekHours - from) / max(0.1, next - from)
    }
}

/// The shelf: a small bowl for each past week (evening recap).
struct ShelfOfBowls: View {
    let bowls: [PetStore.Bowl]
    var dark = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(bowls.suffix(14)) { bowl in
                VStack(spacing: 1) {
                    NoodleArt(stage: bowl.stage).frame(width: 22, height: 24)
                    Text("\(Int((Double(bowl.minutes) / 60).rounded()))ש׳")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle((dark ? Color.white : .black).opacity(0.5))
                }
                .help("\(bowl.weekStart.formatted(.dateTime.day().month())) · \(NoodleLines.stageNames[bowl.stage])")
            }
        }
        .environment(\.layoutDirection, .leftToRight)   // oldest on the left, like a timeline
    }
}
