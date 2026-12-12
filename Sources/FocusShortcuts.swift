import Foundation

/// Optional: turn a macOS Focus on/off during class.
/// macOS has no public API for Focus, so we run two Shortcuts you create yourself
/// ("StudyIsland Focus On" / "StudyIsland Focus Off", see README).
/// Off by default (menu ⛱ → "Focus בזמן שיעור"). If a shortcut doesn't exist, nothing happens.
enum FocusShortcuts {
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "classFocusShortcuts") }
        set { UserDefaults.standard.set(newValue, forKey: "classFocusShortcuts") }
    }

    static func classStarted() { if enabled { run(Config.focusOnShortcut) } }
    static func classEnded() { if enabled { run(Config.focusOffShortcut) } }

    /// Runs in the background; silently skips a shortcut that doesn't exist.
    private static func run(_ name: String) {
        DispatchQueue.global(qos: .utility).async {
            guard exists(name) else { return }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            task.arguments = ["run", name]
            try? task.run()
        }
    }

    static func exists(_ name: String) -> Bool {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        task.arguments = ["list"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return false }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let names = String(decoding: data, as: UTF8.self).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return names.contains(name)
    }
}
