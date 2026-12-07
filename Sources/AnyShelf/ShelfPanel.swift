import AppKit
import Carbon
import Combine
import SwiftUI

enum Edge: String, Codable { case left, right, bottom
    var isHorizontal: Bool { self == .bottom } // bottom shelves lay items out in a row
}

/// What gets saved for each shelf so they come back after a restart.
struct SavedShelf: Codable {
    var id: UUID
    var edge: Edge
    var anchor: CGFloat      // position along the edge (y for left/right, x for bottom), screen coords
    var screenID: UInt32?
    var hidden: Bool
    var items: [ShelfItem]
}

extension NSScreen {
    var displayID: UInt32? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
    static func containing(_ p: NSPoint) -> NSScreen? { screens.first { NSMouseInRect(p, $0.frame, false) } }
}

/// One floating, non-activating shelf docked at a screen edge. Never steals focus from the app you're in.
@MainActor
final class ShelfPanelController {
    let store: ShelfStore
    let edge: Edge
    private(set) var anchor: CGFloat
    private(set) var screen: NSScreen
    private let panel: NSPanel
    private var cancellables: Set<AnyCancellable> = []
    private(set) var isShown = false
    var shownByDrag = false
    var frame: NSRect { panel.frame }

    init(store: ShelfStore, edge: Edge, anchor: CGFloat, screen: NSScreen, onClose: @escaping (ShelfPanelController) -> Void) {
        self.store = store
        self.edge = edge
        self.anchor = anchor
        self.screen = screen
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar            // above normal and floating app windows
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        if #available(macOS 26, *) { panel.hasShadow = false } // the glass draws its own shadow
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .utilityWindow

        let host = NSHostingView(rootView: ShelfView(store: store, horizontal: edge.isHorizontal,
                                                     onClose: { [weak self] in if let self { onClose(self) } }))
        host.sizingOptions = []
        panel.contentView = host

        store.$items.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { if let self, self.isShown { self.place(animated: true) } }
        }.store(in: &cancellables)
    }

    // MARK: Geometry

    private func size() -> NSSize {
        let n = CGFloat(store.items.count)
        let vf = screen.visibleFrame
        if edge.isHorizontal {
            let w = n == 0 ? ShelfMetrics.emptyWide : 16 + n * ShelfMetrics.tileWide
            return NSSize(width: min(max(w, ShelfMetrics.emptyWide), vf.width * 0.8), height: ShelfMetrics.rowHeight)
        }
        let h = n == 0 ? ShelfMetrics.empty : ShelfMetrics.header + n * ShelfMetrics.tile + 12
        return NSSize(width: ShelfMetrics.width, height: min(h, vf.height * 0.8))
    }

    func targetFrame() -> NSRect {
        let vf = screen.visibleFrame
        let s = size()
        func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(max(v, lo), max(lo, hi)) }
        switch edge {
        case .right:
            return NSRect(x: vf.maxX - s.width - 8, y: clamp(anchor - s.height / 2, vf.minY + 8, vf.maxY - s.height - 8),
                          width: s.width, height: s.height)
        case .left:
            return NSRect(x: vf.minX + 8, y: clamp(anchor - s.height / 2, vf.minY + 8, vf.maxY - s.height - 8),
                          width: s.width, height: s.height)
        case .bottom:
            return NSRect(x: clamp(anchor - s.width / 2, vf.minX + 8, vf.maxX - s.width - 8), y: vf.minY + 8,
                          width: s.width, height: s.height)
        }
    }

    /// Is `p` (a point on this shelf's edge) close enough that dragging there should reuse this shelf?
    func covers(_ p: NSPoint, on s: NSScreen) -> Bool {
        guard s.displayID == screen.displayID else { return false }
        let f = targetFrame()
        switch edge {
        case .left, .right: return p.y >= f.minY - 60 && p.y <= f.maxY + 60
        case .bottom: return p.x >= f.minX - 60 && p.x <= f.maxX + 60
        }
    }

    private func offscreenFrame() -> NSRect {
        var f = targetFrame()
        switch edge {
        case .right: f.origin.x += 40
        case .left: f.origin.x -= 40
        case .bottom: f.origin.y -= 40
        }
        return f
    }

    func place(animated: Bool) {
        let f = targetFrame()
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                panel.animator().setFrame(f, display: true)
            }
        } else {
            panel.setFrame(f, display: true)
        }
        panel.invalidateShadow()
    }

    // MARK: Show / hide

    func show(byDrag: Bool = false) {
        shownByDrag = byDrag
        guard !isShown else { place(animated: true); panel.orderFrontRegardless(); return }
        isShown = true
        panel.setFrame(offscreenFrame(), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(targetFrame(), display: true)
            panel.animator().alphaValue = 1
        }
    }

    func hide(then done: (() -> Void)? = nil) {
        guard isShown else { panel.orderOut(nil); done?(); return }
        isShown = false
        shownByDrag = false
        let p = panel
        let end = offscreenFrame()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            p.animator().setFrame(end, display: true)
            p.animator().alphaValue = 0
        }, completionHandler: { p.orderOut(nil); done?() })
    }

    func saved() -> SavedShelf {
        SavedShelf(id: store.id, edge: edge, anchor: anchor, screenID: screen.displayID, hidden: !isShown, items: store.items)
    }
}

/// Owns every shelf: creates one where a drag hits a screen edge, reuses a nearby one, saves them all.
@MainActor
final class ShelfManager {
    private(set) var shelves: [ShelfPanelController] = []
    private let persist: Bool
    init(persist: Bool = true) { self.persist = persist }
    private var saveURL: URL { ShelfStore.supportDir.appendingPathComponent("shelves.json") }

    var anyShown: Bool { shelves.contains { $0.isShown } }
    var itemCount: Int { shelves.reduce(0) { $0 + $1.store.items.count } }

    // MARK: Edge drags

    func edgeDrag(edge: Edge, point: NSPoint, screen: NSScreen) {
        if let existing = shelves.first(where: { $0.edge == edge && $0.covers(point, on: screen) }) {
            existing.show(byDrag: !existing.isShown || existing.shownByDrag)
            return
        }
        let anchor = edge.isHorizontal ? point.x : point.y
        let shelf = makeShelf(edge: edge, anchor: anchor, screen: screen)
        shelf.show(byDrag: true)
    }

    /// The drag is over: shelves it opened that are still empty go away again.
    func dragEnded() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            for s in self.shelves where s.shownByDrag {
                s.shownByDrag = false
                if s.store.items.isEmpty { self.close(s) }
            }
        }
    }

    // MARK: Commands

    /// ⌃⌥S: hide every shelf, or bring them all back (a fresh one on the right if there are none).
    func toggleAll() {
        if anyShown {
            shelves.forEach { $0.hide() }
        } else if shelves.isEmpty {
            newShelf()
        } else {
            shelves.forEach { $0.show() }
        }
        save()
    }

    func newShelf() {
        let screen = NSScreen.containing(NSEvent.mouseLocation) ?? NSScreen.main ?? NSScreen.screens[0]
        let shelf = makeShelf(edge: .right, anchor: screen.visibleFrame.midY, screen: screen)
        shelf.show()
    }

    /// Closing a shelf removes it and what's on it (files stay where they are; only saved images are deleted).
    func close(_ shelf: ShelfPanelController) {
        shelf.store.clear()
        shelf.hide { [weak self] in
            self?.shelves.removeAll { $0 === shelf }
            self?.save()
        }
    }

    func closeAll() { shelves.forEach { close($0) } }

    // MARK: Building / persistence

    @discardableResult
    private func makeShelf(id: UUID = UUID(), items: [ShelfItem] = [], edge: Edge, anchor: CGFloat,
                           screen: NSScreen) -> ShelfPanelController {
        // Every change on any shelf saves all shelves.
        let store = ShelfStore(id: id, items: items, onChange: { [weak self] in self?.save() })
        let shelf = ShelfPanelController(store: store, edge: edge, anchor: anchor, screen: screen,
                                         onClose: { [weak self] s in self?.close(s) })
        shelves.append(shelf)
        return shelf
    }

    func restore() {
        guard let data = try? Data(contentsOf: saveURL),
              let saved = try? JSONDecoder().decode([SavedShelf].self, from: data) else { return }
        for s in saved where !s.items.isEmpty {
            let screen = NSScreen.screens.first { $0.displayID == s.screenID } ?? NSScreen.main ?? NSScreen.screens[0]
            let shelf = makeShelf(id: s.id, items: s.items, edge: s.edge, anchor: s.anchor, screen: screen)
            if !s.hidden { shelf.show() }
        }
    }

    func save() {
        guard persist else { return }
        let all = shelves.filter { !$0.store.items.isEmpty }.map { $0.saved() }
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: saveURL, options: .atomic) }
    }
}

/// Watches for "something is being dragged and the cursor hit a screen edge" (left, right or bottom).
/// Polls the mouse and the system drag pasteboard, so it needs no Accessibility or Input Monitoring permission.
@MainActor
final class EdgeWatcher {
    var onEdge: (Edge, NSPoint, NSScreen) -> Void = { _, _, _ in }
    var onDragEnd: () -> Void = {}

    private var timer: Timer?
    private var baseline = NSPasteboard(name: .drag).changeCount
    private var dragging = false
    private var lastFire: (edge: Edge, point: NSPoint)?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    static func edge(at p: NSPoint, on s: NSScreen) -> Edge? {
        let f = s.frame
        if p.x >= f.maxX - 2 { return .right }
        if p.x <= f.minX + 1 { return .left }
        if p.y <= f.minY + 1 { return .bottom }
        return nil
    }

    private func tick() {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        let count = NSPasteboard(name: .drag).changeCount
        guard down else {
            if dragging { onDragEnd() }
            baseline = count
            dragging = false
            lastFire = nil
            return
        }
        if count != baseline { dragging = true } // a new drag session wrote to the drag pasteboard
        guard dragging else { return }
        let p = NSEvent.mouseLocation
        guard let screen = NSScreen.containing(p), let edge = Self.edge(at: p, on: screen) else { return }
        // Fire once per spot: again only on another edge or after sliding 150 pt along the same edge.
        if let last = lastFire, last.edge == edge, hypot(last.point.x - p.x, last.point.y - p.y) < 150 { return }
        lastFire = (edge, p)
        onEdge(edge, p, screen)
    }
}

/// Global keyboard shortcut via Carbon (works without Accessibility permission).
final class HotKey {
    private var ref: EventHotKeyRef?
    nonisolated(unsafe) private static var action: (() -> Void)?

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        HotKey.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x5348_4C46), id: 1) // 'SHLF'
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }
}
