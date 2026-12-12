import AppKit
import EventKit
import ServiceManagement
import SwiftUI

/// Start at login (macOS "Login Items"), via SMAppService. Works best from /Applications.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("StudyIsland: login item change failed: \(error.localizedDescription)")
        }
    }

    /// The first time the app runs: turn it on (you can switch it off in ⛱).
    static func setDefaultOnce() {
        guard !UserDefaults.standard.bool(forKey: "loginItemInitialized") else { return }
        UserDefaults.standard.set(true, forKey: "loginItemInitialized")
        set(true)
    }
}

extension EKCalendar {
    /// Subscribed calendars are often named by their URL (which can hold a private token): never show it.
    var safeTitle: String {
        guard title.hasPrefix("http") || title.hasPrefix("webcal") else { return title }
        let host = URL(string: title.replacingOccurrences(of: "webcal://", with: "https://"))?.host ?? ""
        return "יומן מנוי" + (host.isEmpty ? "" : " (\(host))")
    }
}

/// First-run window: calendars, courses folder, Claude Code hooks, start at login.
/// Shown when ~/.study-island/config.json doesn't exist yet; "סיום" creates it.
final class OnboardingController {
    private var window: NSWindow?

    func show(calendar: CalendarStore) {
        let view = OnboardingView(calendar: calendar) { [weak self] in self?.window?.close() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "ברוכים הבאים ל-StudyIsland"
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

struct OnboardingView: View {
    let calendar: CalendarStore
    var onDone: () -> Void
    @State private var folder = UserConfig.shared.coursesFolder
    @State private var hooksMessage: String?
    @State private var startAtLogin = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("🏝️ StudyIsland").font(.system(size: 26, weight: .bold))
            Text("אי קטן סביב ה-notch: השיעור הבא, הגשות, סוכני Claude Code, טיימר עבודה ונודל. כמה הגדרות ואפשר להתחיל.")
                .foregroundStyle(.secondary)

            step("1", "יומנים") {
                if calendar.hasAccess {
                    calendarMenu("יומני שיעורים", selected: calendar.effectiveClassCalendars.map(\.calendarIdentifier)) { id in
                        var ids = Set(calendar.effectiveClassCalendars.map(\.calendarIdentifier))
                        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
                        calendar.classCalendarIDs = ids
                    }
                    calendarMenu("יומן הגשות", selected: Array(calendar.effectiveDeadlineCalendarIDs)) { id in
                        var ids = calendar.effectiveDeadlineCalendarIDs
                        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
                        calendar.deadlineCalendarIDs = ids
                    }
                } else {
                    Button("אפשר גישה ליומן") { calendar.requestAccess() }
                    Text("אם לא הופיעה בקשה: הגדרות מערכת ← פרטיות ואבטחה ← לוחות שנה.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            step("2", "תיקיית הקורסים") {
                HStack {
                    Text((folder as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("בחר…", action: chooseFolder)
                }
                Text("תיקייה עם תת-תיקייה לכל קורס. משמשת ל\"פתח קורס\" (⌃⌥C) ולמצב שיעור.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            step("3", "Claude Code (לא חובה)") {
                Text("כדי שהאי יראה מתי סוכן עובד, מחכה או סיים, מוסיפים hooks ל-~/.claude/settings.json (נשמר גיבוי, ושום הגדרה אחרת לא משתנה).")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("התקן hooks", action: installHooks)
                    if let hooksMessage { Text(hooksMessage).font(.caption) }
                }
            }

            step("4", "הפעלה") {
                Toggle("הפעל עם הדלקת המחשב", isOn: $startAtLogin)
            }

            Spacer()
            HStack {
                Spacer()
                Button("סיום") { finish() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 600)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func step<Content: View>(_ number: String, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(number). \(title)").font(.headline)
            content()
        }
    }

    private func calendarMenu(_ title: String, selected: [String], toggle: @escaping (String) -> Void) -> some View {
        Menu("\(title): \(selected.isEmpty ? "לא נבחר" : "\(selected.count) נבחרו")") {
            ForEach(calendar.calendars, id: \.calendarIdentifier) { cal in
                Button((selected.contains(cal.calendarIdentifier) ? "✓ " : "") + cal.safeTitle) { toggle(cal.calendarIdentifier) }
            }
        }
        .frame(maxWidth: 320)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
        if panel.runModal() == .OK, let url = panel.url {
            folder = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    /// Runs the bundled scripts/install-hooks.sh (backs up settings.json, only adds entries).
    private func installHooks() {
        guard let script = Bundle.main.path(forResource: "install-hooks", ofType: "sh") else {
            hooksMessage = "לא נמצא הסקריפט. אפשר להריץ ./scripts/install-hooks.sh"
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script]
        do {
            try process.run()
            process.waitUntilExit()
            hooksMessage = process.terminationStatus == 0 ? "הותקן ✓" : "נכשל (קוד \(process.terminationStatus))"
        } catch {
            hooksMessage = "נכשל"
        }
    }

    private func finish() {
        var config = UserConfig.shared
        config.coursesFolder = folder
        UserConfig.save(config)
        UserDefaults.standard.set(true, forKey: "loginItemInitialized")
        LoginItem.set(startAtLogin)
        onDone()
    }
}
