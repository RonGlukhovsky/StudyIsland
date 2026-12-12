import AppKit
import SwiftUI

/// A borderless panel that can still take keyboard input (for typing new tasks).
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// A hosting view that reacts to the very first click, even when its window isn't active
/// (otherwise the first click would only "focus" the panel and the button would do nothing).
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows/hides the floating checklist (toggled by the global hotkey).
final class TodoPanelController {
    static let size = CGSize(width: 340, height: 420)
    private let panel: KeyablePanel

    init(store: TodoStore) {
        panel = KeyablePanel(contentRect: NSRect(origin: .zero, size: Self.size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.level = .floating                                   // above normal windows
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true                  // drag it anywhere
        panel.hidesOnDeactivate = false
        panel.contentView = FirstMouseHostingView(rootView: TodoView(store: store) { [weak self] in self?.hide() })

        // Start near the top-right corner, under the menu bar.
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.maxX - Self.size.width - 24, y: f.maxY - Self.size.height - 16))
        }
    }

    func toggle() {
        panel.isVisible ? hide() : show()
    }

    func show() {
        panel.makeKeyAndOrderFront(nil)   // becomes key so you can type right away
    }

    func hide() {
        panel.orderOut(nil)
    }
}

struct TodoView: View {
    let store: TodoStore
    var onClose: () -> Void = {}
    /// Snapshots can't draw ScrollView/TextField, so `--snapshot todo` turns this on.
    var forSnapshot = false

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                Text("היום")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Text("\(store.doneCount)/\(store.total)")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("סגור (Esc)")
            }

            // New task: type and press Enter
            Group {
                if forSnapshot {
                    Text("משימה חדשה… (Enter)").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField("משימה חדשה… (Enter)", text: $draft)
                        .textFieldStyle(.plain)
                        .focused($fieldFocused)
                        .onSubmit {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { store.add(draft) }
                            draft = ""
                        }
                }
            }
                .font(.system(size: 14))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))

            // The list
            if store.items.isEmpty {
                Text("אין משימות להיום ✨")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
            } else {
                let list = VStack(spacing: 2) {
                    ForEach(store.items) { item in
                        TodoRow(item: item, store: store)
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                    removal: .opacity.combined(with: .scale(scale: 0.8))))
                    }
                }
                if forSnapshot { list } else { ScrollView { list }.scrollIndicators(.never) }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: TodoPanelController.size.width, height: TodoPanelController.size.height)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.08)))
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .rightToLeft)
        .onExitCommand(perform: onClose)                    // Esc closes
        .onAppear { fieldFocused = true }
    }
}

private struct TodoRow: View {
    let item: TodoItem
    let store: TodoStore
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            // The check circle: fills green and the ✓ pops in with a bouncy spring.
            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.5)) { store.toggle(item.id) }
            } label: {
                ZStack {
                    Circle().strokeBorder(item.done ? .green : .white.opacity(0.35), lineWidth: 2)
                    Circle().fill(.green).scaleEffect(item.done ? 1 : 0.01)
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.black)
                        .scaleEffect(item.done ? 1 : 0.01)
                        .rotationEffect(.degrees(item.done ? 0 : -60))
                }
                .frame(width: 20, height: 20)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)

            Text(item.title)
                .font(.system(size: 14))
                .strikethrough(item.done, color: .white.opacity(0.5))
                .foregroundStyle(item.done ? .white.opacity(0.4) : .white)
                .lineLimit(2)

            Spacer(minLength: 0)

            Button {
                withAnimation(.easeOut(duration: 0.2)) { store.delete(item.id) }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0)
            .help("מחק")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(hovering ? Color.white.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .onHover { hovering = $0 }
    }
}
