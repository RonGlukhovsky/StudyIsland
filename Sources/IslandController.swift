import AppKit
import Observation
import SwiftUI

/// Size of the physical notch on a screen (or a small pill if there is no notch).
struct NotchGeometry: Equatable {
    var width: CGFloat
    var height: CGFloat
    var hasNotch: Bool

    init(screen: NSScreen?) {
        if let screen,
           screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            // The notch is what is left between the two "ear" areas of the menu bar.
            width = screen.frame.width - left.width - right.width
            height = screen.safeAreaInsets.top
            hasNotch = true
        } else {
            width = 180
            height = 26
            hasNotch = false
        }
    }
}

/// Small UI-only state shared between the controller and the SwiftUI view.
@Observable
final class IslandUIState {
    var notch = NotchGeometry(screen: nil)
    var isHovering = false
    /// The island's current size, reported by the view; used for hover detection.
    var islandSize: CGSize = .zero
    /// Files are being dragged over the island (it stays open and shows the shelf's drop zone).
    var dropTargeted = false
}

/// A borderless, transparent panel that floats above everything, on every Space,
/// and never takes keyboard focus from the app you are using.
final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)   // above the menu bar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        // Clicks pass through to the apps below, except while the mouse is on the island
        // (IslandController switches this on/off as you hover), so the island's buttons work.
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Creates the panel, keeps it over the notch, and decides when the mouse is "on" the island.
final class IslandController {
    /// The panel is a fixed transparent box at the top of the screen. The black island
    /// inside it grows and shrinks with SwiftUI animations, so the window never resizes.
    static let panelSize = CGSize(width: 640, height: 560)

    private let store: AgentStore
    private let ui = IslandUIState()
    private let panel: NotchPanel
    private var hoverTimer: Timer?
    private var lastInside = Date.distantPast

    init(store: AgentStore, todo: TodoStore, noodle: NoodleSettings, calendar: CalendarStore,
         approvals: ApprovalCenter, workspaces: WorkspaceManager) {
        self.store = store
        panel = NotchPanel(contentRect: NSRect(origin: .zero, size: Self.panelSize))
        panel.contentView = FirstMouseHostingView(rootView: IslandView(store: store, todo: todo, noodle: noodle, calendar: calendar,
                                                                     approvals: approvals, workspaces: workspaces, ui: ui))

        reposition()
        panel.orderFrontRegardless()

        // Screens can change (lid closed, external monitor plugged in): move with them.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.reposition()
        }

        // Check the mouse 20 times a second. Simple, cheap, and needs no special permissions.
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.checkHover()
        }
    }

    /// Prefer the built-in screen with a notch; otherwise the main screen.
    private var targetScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    private func reposition() {
        guard let screen = targetScreen else { return }
        ui.notch = NotchGeometry(screen: screen)
        let frame = screen.frame
        let size = Self.panelSize
        panel.setFrame(NSRect(x: frame.midX - size.width / 2,
                              y: frame.maxY - size.height,
                              width: size.width, height: size.height),
                       display: true)
    }

    private func checkHover() {
        let mouse = NSEvent.mouseLocation                     // screen coordinates, origin bottom-left
        let frame = panel.frame
        let size = ui.islandSize
        let island = NSRect(x: frame.midX - size.width / 2,
                            y: frame.maxY - size.height,
                            width: size.width, height: size.height)
            .insetBy(dx: -6, dy: -6)                         // a little forgiving around the edges

        let inside = island.contains(mouse)
        // Accept clicks only while the mouse is on the island; everywhere else they go through.
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        if inside {
            lastInside = Date()
            if !ui.isHovering { ui.isHovering = true }
        } else if ui.isHovering, Date().timeIntervalSince(lastInside) > 0.25 {
            // Small delay so it doesn't flicker closed when you brush the edge.
            ui.isHovering = false
        }
    }
}
