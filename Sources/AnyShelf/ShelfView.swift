import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ShelfMetrics {
    // Vertical shelves (left / right edge)
    static let width: CGFloat = 132
    static let header: CGFloat = 40
    static let tile: CGFloat = 92
    static let empty: CGFloat = 150
    // Horizontal shelves (bottom edge)
    static let rowHeight: CGFloat = 112
    static let tileWide: CGFloat = 96
    static let emptyWide: CGFloat = 260
    static let sideBar: CGFloat = 40
}

struct ShelfView: View {
    @ObservedObject var store: ShelfStore
    var horizontal = false
    var onClose: () -> Void
    @State private var targeted = false

    var body: some View {
        Group {
            if horizontal { row } else { column }
        }
        .modifier(ShelfSurface(targeted: targeted))
        .onDrop(of: ShelfStore.dropTypes, isTargeted: $targeted) { providers in
            withAnimation(.snappy) { store.add(providers: providers) }
            return true
        }
    }

    // Left / right edge: header on top, items stacked.
    private var column: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                dragAll
                Text(store.items.isEmpty ? "AnyShelf" : "\(store.items.count) 项")
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
                closeButton
            }
            .padding(.horizontal, 10)
            .frame(height: ShelfMetrics.header)
            Divider().opacity(0.6)
            if store.items.isEmpty {
                emptyState.frame(height: ShelfMetrics.empty - ShelfMetrics.header)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(store.items) { ShelfTile(item: $0, store: store, width: ShelfMetrics.width - 12) }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .frame(width: ShelfMetrics.width)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // Bottom edge: controls in a slim side bar, items in a row.
    private var row: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                closeButton
                dragAll
                if !store.items.isEmpty {
                    Text("\(store.items.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            .frame(width: ShelfMetrics.sideBar)
            Divider().opacity(0.6)
            if store.items.isEmpty {
                emptyState
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(store.items) { ShelfTile(item: $0, store: store, width: ShelfMetrics.tileWide - 6) }
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
        .frame(height: ShelfMetrics.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Drag this stack icon to take everything on the shelf at once.
    private var dragAll: some View {
        ZStack {
            Image(systemName: store.items.count > 1 ? "square.stack.3d.up.fill" : "tray.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(store.items.isEmpty ? Color.secondary : Color.accentColor)
            DragAllHandle(writers: { store.items.compactMap(\.pasteboardWriter) })
        }
        .frame(width: 28, height: 28)
        .glassCircle()
        .help("拖动这里，一次拿走全部")
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassCircle(interactive: true)
        .help("关闭这个 Shelf（同时清空）")
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(targeted ? Color.accentColor : Color.secondary)
            Text("拖到这里暂存")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                .foregroundStyle(Color.secondary.opacity(0.5))
                .padding(10)
        )
    }
}

struct ShelfTile: View {
    let item: ShelfItem
    @ObservedObject var store: ShelfStore
    var width: CGFloat = ShelfMetrics.width - 12
    @ObservedObject private var thumbs = Thumbnails.shared
    @State private var hover = false

    var body: some View {
        VStack(spacing: 4) {
            preview
                .frame(width: 56, height: 56)
            Text(item.title)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(item.kind == .file ? .middle : .tail) // keep file extensions visible
                .frame(width: width - 8)
                .foregroundStyle(item.exists ? Color.primary : Color.secondary)
        }
        .padding(.vertical, 6)
        .frame(width: width, height: ShelfMetrics.tile - 4)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hover ? Color.primary.opacity(0.08) : .clear))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button { withAnimation(.snappy) { store.remove(item) } } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white, Color.black.opacity(0.55))
                }
                .buttonStyle(.plain)
                .padding(5)
                .help("从 Shelf 移除")
            }
        }
        .opacity(item.exists ? 1 : 0.5)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { store.open(item) }
        .onDrag { item.itemProvider }
        .contextMenu {
            Button(item.kind == .text ? "拷贝" : "打开") { store.open(item) }
            if item.kind == .file { Button("在访达中显示") { store.reveal(item) } }
            if item.kind != .text { Button("拷贝") { store.copy(item) } }
            Divider()
            Button("移除") { store.remove(item) }
        }
        .help(item.kind == .file ? (item.fileURL?.path ?? "") : (item.text ?? ""))
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .file:
            Image(nsImage: thumbs.image(for: item, size: 56))
                .resizable().aspectRatio(contentMode: .fit)
                .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
        case .link:
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.blue.gradient)
                Image(systemName: "link").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
            }
            .padding(4)
        case .text:
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: .textBackgroundColor))
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                Text(item.text ?? "")
                    .font(.system(size: 6.5))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
            .padding(.horizontal, 6)
            .clipped()
        }
    }
}

/// Native blurred panel background (same material as Control Center / menus).
struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// AppKit drag source that drags every item on the shelf in one go.
struct DragAllHandle: NSViewRepresentable {
    let writers: () -> [NSPasteboardWriting]
    func makeNSView(context: Context) -> DragAllView {
        let v = DragAllView()
        v.writers = writers
        return v
    }
    func updateNSView(_ v: DragAllView, context: Context) { v.writers = writers }
}

final class DragAllView: NSView, NSDraggingSource {
    var writers: () -> [NSPasteboardWriting] = { [] }

    override func mouseDown(with event: NSEvent) {}
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDragged(with event: NSEvent) {
        let ws = writers()
        guard !ws.isEmpty else { return }
        let icon = NSImage(systemSymbolName: "doc.fill", accessibilityDescription: nil) ?? NSImage()
        let start = convert(event.locationInWindow, from: nil)
        let items = ws.enumerated().map { i, w -> NSDraggingItem in
            let d = NSDraggingItem(pasteboardWriter: w)
            d.setDraggingFrame(NSRect(x: start.x - 16 + CGFloat(min(i, 4)) * 3, y: start.y - 16 - CGFloat(min(i, 4)) * 3,
                                      width: 32, height: 32), contents: icon)
            return d
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .generic, .link]
    }
}

// MARK: - Liquid Glass

/// Offscreen renders (README image) can't show glass — the window server draws it live.
enum GlassConfig { nonisolated(unsafe) static var plainForRendering = false }

/// The shelf body: Liquid Glass on macOS 26+ (the desktop refracts through it). While something is
/// dragged over it the glass tints blue and swells slightly. Older macOS: blurred material.
struct ShelfSurface: ViewModifier {
    var targeted: Bool
    private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26, *), !GlassConfig.plainForRendering {
                content.glassEffect(targeted ? .regular.tint(.accentColor.opacity(0.45)).interactive() : .regular.interactive(),
                                    in: shape)
            } else {
                content
                    .background(VisualEffect().clipShape(shape))
                    .overlay(shape.strokeBorder(targeted ? Color.accentColor : Color.primary.opacity(0.08),
                                                lineWidth: targeted ? 2.5 : 0.5))
            }
        }
        .scaleEffect(targeted ? 1.03 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: targeted)
    }
}

extension View {
    /// A small round glass button / badge.
    @ViewBuilder func glassCircle(interactive: Bool = false) -> some View {
        if #available(macOS 26, *), !GlassConfig.plainForRendering {
            glassEffect(interactive ? .regular.interactive() : .regular, in: Circle())
        } else {
            background(Circle().fill(Color.primary.opacity(0.08)))
        }
    }
}
