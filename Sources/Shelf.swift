import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// "מדף קבצים": drag files onto the notch to keep them handy, drag them out again later
/// (e.g. into a Moodle upload page). Only references are kept (nothing is copied).
/// Saved in ~/.study-island/shelf.json; files that were moved or deleted disappear by themselves.
@Observable
final class ShelfStore {
    static let shared = ShelfStore()
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".study-island/shelf.json")
    static let maxItems = 20

    private(set) var items: [URL] = []
    @ObservationIgnored private let persist: Bool
    @ObservationIgnored private var timer: Timer?

    init(persist: Bool = true) {
        self.persist = persist
        guard persist else { return }
        if let data = try? Data(contentsOf: Self.url), let paths = try? JSONDecoder().decode([String].self, from: data) {
            items = paths.map { URL(fileURLWithPath: $0) }
        }
        pruneMissing()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.pruneMissing() }
    }

    func add(_ urls: [URL]) {
        for url in urls where url.isFileURL && !items.contains(url) {
            items.insert(url, at: 0)                       // newest first
        }
        if items.count > Self.maxItems { items.removeLast(items.count - Self.maxItems) }
        save()
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        save()
    }

    func setDemo(_ urls: [URL]) { items = urls }

    private func pruneMissing() {
        let kept = items.filter { FileManager.default.fileExists(atPath: $0.path) }
        if kept.count != items.count { items = kept; save() }
    }

    private func save() {
        guard persist, let data = try? JSONEncoder().encode(items.map(\.path)) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }

    /// Reads the file URLs out of a drop.
    static func urls(from providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        var found: [URL] = []
        let group = DispatchGroup()
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { DispatchQueue.main.async { found.append(url) } }
                group.leave()
            }
        }
        group.notify(queue: .main) { completion(found) }
    }
}

/// The shelf row in the open island.
struct ShelfRow: View {
    let shelf: ShelfStore
    var dropTargeted = false
    static let visible = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "tray.full").font(.system(size: 10))
                Text("מדף").font(.system(size: 11, weight: .semibold))
                if !shelf.items.isEmpty {
                    Text("· לחץ לפתיחה, גרור החוצה להעלאה").font(.system(size: 10)).opacity(0.7)
                }
            }
            .foregroundStyle(.white.opacity(0.5))

            if shelf.items.isEmpty || dropTargeted {
                // Drop zone
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.doc")
                    Text(dropTargeted ? "שחרר כאן כדי לשים במדף" : "גרור קבצים לאי כדי לשמור אותם כאן")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(dropTargeted ? Color.cyan : .white.opacity(0.45))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(dropTargeted ? Color.cyan : .white.opacity(0.2)))
            }
            if !shelf.items.isEmpty {
                if shelf.items.count > Self.visible {
                    ScrollView(.horizontal, showsIndicators: false) { tiles }
                        .frame(height: 58)
                } else {
                    tiles
                }
            }
        }
    }

    private var tiles: some View {
        HStack(spacing: 6) {
            ForEach(shelf.items, id: \.self) { ShelfTile(url: $0, shelf: shelf) }
        }
    }
}

private struct ShelfTile: View {
    let url: URL
    let shelf: ShelfStore
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 2) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().frame(width: 30, height: 30)
            Text(url.deletingPathExtension().lastPathComponent)
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1).truncationMode(.middle)
        }
        .frame(width: 54, height: 54)
        .background(hovering ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .topLeading) {
            if hovering {
                Button { shelf.remove(url) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.85), .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("הסר מהמדף (הקובץ עצמו לא נמחק)")
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }   // drag out: the real file
        .help(url.path)
    }
}
