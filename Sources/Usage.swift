import Foundation
import SwiftUI

/// "היום" in Claude Code, measured on this Mac only (no guesses):
///  - active time: from the session transcripts (~/.claude/projects/**/*.jsonl), gaps over 5 minutes don't count
///  - tokens: the `usage` numbers in those transcripts (new input = input + cache writes; output)
///  - scheduled / headless runs (entrypoint "sdk-…", or a <scheduled-task> prompt) are counted separately
///  - remaining quota: only if Claude Code's status line wrote it (see statusline.sh), never invented
@Observable
final class UsageStats {
    static let shared = UsageStats()

    struct Day: Equatable {
        var activeSeconds: Double = 0
        var automatedSeconds: Double = 0
        var inputTokens = 0
        var outputTokens = 0
    }
    /// Official numbers from Claude Code's status line (Pro/Max): % of the 5-hour and weekly limits.
    struct Limits: Equatable {
        var fiveHour: Double?
        var weekly: Double?
        var updated: Date            // when a terminal session last reported
    }

    private(set) var today = Day()
    private(set) var limits: Limits?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var limitsTimer: Timer?
    @ObservationIgnored private var computing = false

    static let projectsFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    static let limitsFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".study-island/usage-limits.json")
    static let gap: Double = 5 * 60

    init(start: Bool = true) {
        guard start else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refresh() }
        // The quota file is tiny: re-read it every minute.
        limitsTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.limits = Self.readLimits()
        }
    }

    func setDemo(_ day: Day, limits: Limits?) { today = day; self.limits = limits }

    func refresh() {
        limits = Self.readLimits()
        guard !computing else { return }
        computing = true
        DispatchQueue.global(qos: .utility).async {
            let day = Self.compute(for: Date())
            DispatchQueue.main.async { self.today = day; self.computing = false }
        }
    }

    /// Reads today's lines from the transcripts changed today.
    static func compute(for date: Date) -> Day {
        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: date)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var day = Day()
        var seenMessages = Set<String>()
        guard let walker = FileManager.default.enumerator(at: projectsFolder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return day }

        for case let url as URL in walker where url.pathExtension == "jsonl" {
            guard let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified >= startOfDay, let data = try? Data(contentsOf: url) else { continue }
            var times: [Date] = []
            var automated = false
            var sawFirstPrompt = false
            for line in data.split(separator: UInt8(ascii: "\n")) {
                guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let stamp = obj["timestamp"] as? String, let time = iso.date(from: stamp),
                      time >= startOfDay else { continue }
                times.append(time)
                if let entry = obj["entrypoint"] as? String, entry.hasPrefix("sdk") { automated = true }
                // Scheduled tasks of the Claude app start with a <scheduled-task …> prompt.
                // Only the session's first prompt counts (a later message may just mention the tag).
                if !sawFirstPrompt, obj["type"] as? String == "user" {
                    sawFirstPrompt = true
                    if line.count < 200_000, String(decoding: line, as: UTF8.self).contains("<scheduled-task name=") { automated = true }
                }
                // Token usage, once per API message (a message can be split over several lines).
                if let message = obj["message"] as? [String: Any], let usage = message["usage"] as? [String: Any] {
                    let key = (message["id"] as? String ?? "") + (obj["requestId"] as? String ?? "")
                    guard key.isEmpty || seenMessages.insert(key).inserted else { continue }
                    day.inputTokens += (usage["input_tokens"] as? Int ?? 0) + (usage["cache_creation_input_tokens"] as? Int ?? 0)
                    day.outputTokens += usage["output_tokens"] as? Int ?? 0
                }
            }
            // Active time = the sum of short gaps between lines.
            times.sort()
            var seconds: Double = 0
            for (a, b) in zip(times, times.dropFirst()) where b.timeIntervalSince(a) <= gap {
                seconds += b.timeIntervalSince(a)
            }
            if automated { day.automatedSeconds += seconds } else { day.activeSeconds += seconds }
        }
        return day
    }

    /// usage-limits.json is written by statusline.sh (only if you turned it on). Old data is ignored.
    static func readLimits() -> Limits? {
        guard let data = try? Data(contentsOf: limitsFile),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let updated = try? limitsFile.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        let now = Date().timeIntervalSince1970
        func percent(_ key: String) -> Double? {
            guard let w = obj[key] as? [String: Any], let used = w["used_percentage"] as? Double else { return nil }
            if let resets = w["resets_at"] as? Double, resets < now { return nil }      // that window is over
            return used
        }
        let limits = Limits(fiveHour: percent("five_hour"), weekly: percent("seven_day"), updated: updated)
        return limits.fiveHour == nil && limits.weekly == nil ? nil : limits
    }

    static func age(of date: Date) -> String {
        let minutes = Int(Date().timeIntervalSince(date) / 60)
        if minutes < 1 { return "עכשיו" }
        if minutes < 60 { return "לפני \(minutes) דק׳" }
        return minutes < 24 * 60 ? "לפני \(minutes / 60) ש׳" : "לפני \(minutes / (24 * 60)) ימים"
    }

    static func tokens(_ n: Int) -> String {
        n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1_000_000)
            : n >= 1000 ? "\(n / 1000)K" : "\(n)"
    }
    static func duration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        return minutes < 60 ? "\(minutes) דק׳" : "\(minutes / 60) ש׳ \(minutes % 60) דק׳"
    }
}

/// "היום · 2 ש׳ 14 דק׳ · ↑1.2M ↓85K" (+ limits if Claude Code reported them).
struct UsageLine: View {
    let usage: UsageStats

    var body: some View {
        let day = usage.today
        VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
            Image(systemName: "clock").font(.system(size: 10))
            Text("היום עם קלוד: \(UsageStats.duration(day.activeSeconds))")
            Text("· קלט \(UsageStats.tokens(day.inputTokens)) · פלט \(UsageStats.tokens(day.outputTokens))")
                .opacity(0.8)
            if day.automatedSeconds >= 60 {
                Text("· אוטומטי \(UsageStats.duration(day.automatedSeconds))").opacity(0.6)
            }
        }
        // Quota: only what Claude Code reported (status line, terminal sessions), with its age.
        HStack(spacing: 6) {
            Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 10))
            if let limits = usage.limits {
                Text("מכסה:")
                if let five = limits.fiveHour { Text("5 ש׳ \(Int(five))%").foregroundStyle(five > 80 ? .orange : .white.opacity(0.7)) }
                if let week = limits.weekly { Text("· שבוע \(Int(week))%").foregroundStyle(week > 80 ? .orange : .white.opacity(0.7)) }
                Text("(\(UsageStats.age(of: limits.updated)))").opacity(0.6)
            } else {
                Text("מכסה: לא ידוע (מתעדכן מסשן בטרמינל)").opacity(0.7)
            }
        }
        }
        .font(.system(size: 11))
        .foregroundStyle(.white.opacity(0.55))
        .lineLimit(1)
        .help("נמדד מהתמלילים של Claude Code במחשב הזה. קלט = טוקנים חדשים (בלי קריאות מהמטמון). אחוזי המכסה מופיעים רק אם שורת הסטטוס של Claude Code דיווחה אותם.")
    }
}
