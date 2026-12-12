import AppKit
import ApplicationServices

/// One saved window: which app, which window (by title), and where it was.
struct SavedWindow: Codable, Equatable {
    var bundleID: String
    var appName: String
    var title: String
    var frame: CGRect          // screen coordinates, origin top-left (Accessibility style)
}

/// "לחיצה אחת, כל החלונות חוזרים".
/// Saves a project's windows into ~/.study-island/workspaces.json and brings them back:
/// unminimize, move to the saved place, raise, activate.
///
/// Moving/raising other apps' windows needs the Accessibility permission
/// (System Settings → Privacy & Security → Accessibility → StudyIsland).
/// Without it we can only bring the apps to the front.
final class WorkspaceManager {
    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".study-island/workspaces.json")

    /// Apps whose windows we look at automatically (by window title) when restoring a project.
    static let editorBundleIDs = [
        "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92" /* Cursor */, "com.apple.dt.Xcode",
    ]
    static let terminalBundleIDs = ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty"]
    static let claudeDesktopBundleID = "com.anthropic.claudefordesktop"

    private var workspaces: [String: [SavedWindow]] = [:]

    init() { load() }

    // MARK: - Permission

    var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Shows macOS's "StudyIsland would like to control this computer" prompt (once).
    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func savedCount(for project: String) -> Int { workspaces[project]?.count ?? 0 }

    // MARK: - Save

    /// Remember every visible (not minimized) window of the normal apps that are open right now.
    @discardableResult
    func saveVisibleWindows(for project: String) -> Int {
        guard hasAccessibility else {
            requestAccessibility()
            return 0
        }
        var saved: [SavedWindow] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && !app.isHidden && app.bundleIdentifier != Bundle.main.bundleIdentifier {
            guard let bundleID = app.bundleIdentifier else { continue }
            for window in Self.windows(of: app) where !Self.isMinimized(window) {
                guard let frame = Self.frame(of: window), frame.width > 50, frame.height > 50 else { continue }
                saved.append(SavedWindow(bundleID: bundleID, appName: app.localizedName ?? bundleID,
                                         title: Self.title(of: window), frame: frame))
            }
        }
        workspaces[project] = saved
        save()
        return saved.count
    }

    func forget(_ project: String) {
        workspaces[project] = nil
        save()
    }

    // MARK: - Restore

    /// Bring back everything that belongs to a project.
    /// `folderNames`: names to look for in window titles (project + repo folder names).
    /// `fromDesktopApp`: the Claude Code session runs inside the Claude desktop app.
    func restore(project: String, folderNames: [String], fromDesktopApp: Bool) {
        var appsToActivate: [NSRunningApplication] = []

        // 1. Windows you saved for this project.
        for saved in workspaces[project] ?? [] {
            guard let app = runningApp(saved.bundleID) else {
                launch(saved.bundleID)        // not open: just open the app
                continue
            }
            if let window = Self.windows(of: app).first(where: { Self.title(of: $0) == saved.title })
                ?? Self.windows(of: app).first(where: { !saved.title.isEmpty && Self.title(of: $0).contains(saved.title) }) {
                Self.bringBack(window, to: saved.frame)
            }
            appsToActivate.append(app)
        }

        // 2. Editor / terminal windows whose title mentions the project folder.
        let names = folderNames.filter { $0.count >= 2 }
        for bundleID in Self.editorBundleIDs + Self.terminalBundleIDs {
            guard let app = runningApp(bundleID) else { continue }
            let matching = Self.windows(of: app).filter { window in
                let title = Self.title(of: window)
                return names.contains { title.localizedCaseInsensitiveContains($0) }
            }
            for window in matching { Self.bringBack(window, to: nil) }
            if !matching.isEmpty { appsToActivate.append(app) }
        }

        // 3. The iOS Simulator, if it is open.
        if let simulator = runningApp("com.apple.iphonesimulator") {
            for window in Self.windows(of: simulator) { Self.bringBack(window, to: nil) }
            appsToActivate.append(simulator)
        }

        // 4. The Claude app itself, when the session runs there.
        if fromDesktopApp, let claude = runningApp(Self.claudeDesktopBundleID) {
            appsToActivate.append(claude)
        }

        // Activate in order; the last one ends up in front.
        for app in appsToActivate { app.activate() }
    }

    // MARK: - Accessibility helpers

    private static func windows(of app: NSRunningApplication) -> [AXUIElement] {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    private static func title(of window: AXUIElement) -> String {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value)
        return value as? String ?? ""
    }

    private static func isMinimized(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &value)
        return (value as? Bool) ?? false
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        var pos: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &pos) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success
        else { return nil }
        var point = CGPoint.zero, cgSize = CGSize.zero
        AXValueGetValue(pos as! AXValue, .cgPoint, &point)
        AXValueGetValue(size as! AXValue, .cgSize, &cgSize)
        return CGRect(origin: point, size: cgSize)
    }

    /// Unminimize, (optionally) move/resize, and raise one window.
    private static func bringBack(_ window: AXUIElement, to frame: CGRect?) {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        if let frame {
            var origin = frame.origin, size = frame.size
            if let pos = AXValueCreate(.cgPoint, &origin) {
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, pos)
            }
            if let sz = AXValueCreate(.cgSize, &size) {
                AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sz)
            }
        }
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    private func runningApp(_ bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    private func launch(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Disk

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let decoded = try? JSONDecoder().decode([String: [SavedWindow]].self, from: data) else { return }
        workspaces = decoded
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(workspaces) else { return }
        try? FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.fileURL, options: .atomic)
    }
}
