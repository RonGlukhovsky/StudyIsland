import AppKit
import Observation

struct TodoItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var done = false
    var doneAt: Date?
    var created = Date()
}

/// What is saved in ~/.study-island/todo.json (plain JSON, you can open it in any editor).
private struct TodoFile: Codable {
    var day: String
    var items: [TodoItem]
}

/// Today's tasks.
/// New day: unchecked tasks stay, checked ones move to ~/.study-island/todo-log.jsonl
/// (one line per finished task, for the daily recap later).
@Observable
final class TodoStore {
    private(set) var items: [TodoItem] = []
    /// A task was checked (Noodle gets XP).
    @ObservationIgnored var onChecked: ((UUID) -> Void)?
    @ObservationIgnored private var day = ""
    @ObservationIgnored private var dayTimer: Timer?

    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".study-island")
    static let fileURL = folder.appendingPathComponent("todo.json")
    static let logURL = folder.appendingPathComponent("todo-log.jsonl")

    init(load: Bool = true) {
        if load {
            self.load()
            rollOverIfNewDay()
            // Check once a minute in case the Mac stays on past midnight.
            dayTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                self?.rollOverIfNewDay()
            }
        }
    }

    var doneCount: Int { items.filter(\.done).count }
    var total: Int { items.count }

    // MARK: - Editing

    func add(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        items.append(TodoItem(title: title))
        save()
    }

    func toggle(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].done.toggle()
        items[i].doneAt = items[i].done ? Date() : nil
        if items[i].done { NSSound(named: "Pop")?.play(); onChecked?(items[i].id) }
        save()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    // MARK: - New day

    func rollOverIfNewDay() {
        let today = Self.dayString(Date())
        guard day != today else { return }
        let finished = items.filter(\.done)
        if !finished.isEmpty { appendToLog(finished, day: day) }
        items.removeAll(where: \.done)
        day = today
        save()
    }

    private func appendToLog(_ finished: [TodoItem], day: String) {
        var text = ""
        for item in finished {
            let entry: [String: String] = [
                "day": day,
                "title": item.title,
                "doneAt": item.doneAt.map { ISO8601DateFormatter().string(from: $0) } ?? "",
            ]
            if let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]),
               let line = String(data: data, encoding: .utf8) {
                text += line + "\n"
            }
        }
        if let handle = try? FileHandle(forWritingTo: Self.logURL) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? Data(text.utf8).write(to: Self.logURL)   // first time: create the file
        }
    }

    // MARK: - Disk

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let file = try? Self.decoder.decode(TodoFile.self, from: data) else { return }
        day = file.day
        items = file.items
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        guard let data = try? Self.encoder.encode(TodoFile(day: day, items: items)) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// For snapshots/tests only: fill with sample items without touching the disk.
    func setDemoItems(_ demo: [TodoItem]) { items = demo }
}
