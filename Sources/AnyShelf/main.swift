import AppKit
import Carbon
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let manager = ShelfManager()
    let watcher = EdgeWatcher()
    var statusItem: NSStatusItem!
    var hotKey: HotKey?

    /// Which screen edges open a shelf while dragging (all on by default).
    static func edgeEnabled(_ e: Edge) -> Bool { !UserDefaults.standard.bool(forKey: "edgeOff.\(e.rawValue)") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.image
        statusItem.button?.setAccessibilityLabel("AnyShelf")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        watcher.onEdge = { [weak self] edge, point, screen in
            guard AppDelegate.edgeEnabled(edge) else { return }
            self?.manager.edgeDrag(edge: edge, point: point, screen: screen)
        }
        watcher.onDragEnd = { [weak self] in self?.manager.dragEnded() }
        watcher.start()

        // ⌃⌥S hides / shows every shelf.
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            MainActor.assumeIsolated { self?.manager.toggleAll() }
        }

        manager.restore()
    }

    func applicationWillTerminate(_ notification: Notification) { manager.save() }

    // Rebuilt every time it opens so titles and checkmarks are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let n = manager.shelves.count
        let toggle = NSMenuItem(title: manager.anyShown ? "隐藏所有 Shelf" : (n == 0 ? "新建 Shelf" : "显示所有 Shelf（\(n) 个）"),
                                action: #selector(toggleShelves), keyEquivalent: "s")
        toggle.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(toggle)
        if n > 0 { menu.addItem(NSMenuItem(title: "新建 Shelf", action: #selector(newShelf), keyEquivalent: "")) }
        let close = NSMenuItem(title: "关闭所有 Shelf（\(manager.itemCount) 项）", action: #selector(closeAll), keyEquivalent: "")
        close.isEnabled = n > 0
        menu.addItem(close)
        menu.addItem(.separator())

        let edgeItem = NSMenuItem(title: "拖到这些屏幕边缘时弹出", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (title, e) in [("左边缘", Edge.left), ("右边缘", Edge.right), ("下边缘", Edge.bottom)] {
            let it = NSMenuItem(title: title, action: #selector(toggleEdge(_:)), keyEquivalent: "")
            it.representedObject = e.rawValue
            it.state = AppDelegate.edgeEnabled(e) ? .on : .off
            it.target = self
            sub.addItem(it)
        }
        edgeItem.submenu = sub
        menu.addItem(edgeItem)
        let login = NSMenuItem(title: "开机自动启动", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 AnyShelf", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
    }

    @objc func toggleShelves() { manager.toggleAll() }
    @objc func newShelf() { manager.newShelf() }
    @objc func closeAll() { manager.closeAll() }
    @objc func toggleEdge(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let e = Edge(rawValue: raw) else { return }
        UserDefaults.standard.set(AppDelegate.edgeEnabled(e), forKey: "edgeOff.\(e.rawValue)")
    }
    @objc func toggleLogin() {
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        else { try? SMAppService.mainApp.register() }
    }
}

/// Menu-bar icon: the app icon's shelf, simplified — a plank holding a document, a photo and a link.
/// Template image, so macOS tints it for light/dark menu bars and the highlighted state.
enum MenuBarIcon {
    static func draw(size: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            let u = size / 18 // 18 pt grid
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x * u, y: y * u, width: w * u, height: h * u) }
            NSColor.black.setFill()
            // Artwork spans y 1.5…14.2; nudge it up so it sits centred in the 18 pt box.
            let shift = NSAffineTransform()
            shift.translateX(by: 0, yBy: 1.15 * u)
            shift.concat()
            // Plank and brackets.
            NSBezierPath(roundedRect: r(1.5, 4, 15, 1.7), xRadius: 0.85 * u, yRadius: 0.85 * u).fill()
            NSBezierPath(roundedRect: r(3.6, 1.5, 1.3, 3), xRadius: 0.65 * u, yRadius: 0.65 * u).fill()
            NSBezierPath(roundedRect: r(13.1, 1.5, 1.3, 3), xRadius: 0.65 * u, yRadius: 0.65 * u).fill()
            // Document with a clipped (folded) corner.
            let doc = NSBezierPath()
            doc.move(to: NSPoint(x: 2.8 * u, y: 6.4 * u))
            doc.line(to: NSPoint(x: 7.2 * u, y: 6.4 * u))
            doc.line(to: NSPoint(x: 7.2 * u, y: 12.6 * u))
            doc.line(to: NSPoint(x: 5.6 * u, y: 14.2 * u))
            doc.line(to: NSPoint(x: 2.8 * u, y: 14.2 * u))
            doc.close()
            doc.fill()
            // Photo frame (outlined so it reads differently from the document).
            let photo = NSBezierPath(roundedRect: r(8.3, 6.4, 4.4, 4.4), xRadius: 0.9 * u, yRadius: 0.9 * u)
            photo.lineWidth = 1.3 * u
            photo.append(NSBezierPath(roundedRect: r(9.0, 7.1, 3.0, 3.0), xRadius: 0.4 * u, yRadius: 0.4 * u).reversed)
            photo.fill()
            NSBezierPath(ovalIn: r(10.6, 8.6, 1.0, 1.0)).fill() // the "sun"
            // Link badge.
            NSBezierPath(ovalIn: r(13.4, 6.4, 3.0, 3.0)).fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    static let image = draw(size: 18)
}

// MARK: - Command-line helpers (for testing and setup)

let args = CommandLine.arguments
if args.contains("--unregister-login-item") {
    do { try SMAppService.mainApp.unregister(); print("login item: removed") } catch { print("login item unregister FAILED: \(error)") }
    exit(0)
}
if args.contains("--register-login-item") {
    do { try SMAppService.mainApp.register(); print("login item: enabled") } catch { print("login item FAILED: \(error)") }
    exit(0)
}
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    MainActor.assumeIsolated { SelfTest.snapshot(to: args[i + 1]) }
    exit(0)
}
if args.contains("--geometry-test") {
    MainActor.assumeIsolated { SelfTest.geometry() }
    exit(0)
}
if let i = args.firstIndex(of: "--readme-image"), i + 1 < args.count {
    MainActor.assumeIsolated {
        GlassConfig.plainForRendering = true
        // Sample items only: stock macOS files, a generic note and a public link.
        let store = ShelfStore()
        store.addFile(URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails/Big Sur Coastline.heic"))
        store.addFile(URL(fileURLWithPath: "/Applications"))
        store.addText("Grocery list: oat milk, coffee beans, apples, basil, sourdough bread.")
        store.addLink(URL(string: "https://www.apple.com/macos/")!)
        // A mini "desktop": one shelf docked on the right edge, one along the bottom edge.
        let h = ShelfMetrics.header + CGFloat(store.items.count) * ShelfMetrics.tile + 12
        let bottomStore = ShelfStore()
        bottomStore.addFile(URL(fileURLWithPath: "/System/Applications/Music.app"))
        bottomStore.addFile(URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails/Big Sur Aerial.heic"))
        bottomStore.addLink(URL(string: "https://github.com")!)
        let bottomW = ShelfMetrics.sideBar + 16 + CGFloat(bottomStore.items.count) * ShelfMetrics.tileWide
        let deskW: CGFloat = 460, deskH = h + ShelfMetrics.rowHeight + 60
        let panel = NSView(frame: NSRect(x: 0, y: 0, width: deskW, height: deskH))
        let right = NSHostingView(rootView: ShelfView(store: store, onClose: {}))
        right.frame = NSRect(x: deskW - ShelfMetrics.width - 16, y: deskH - h - 16, width: ShelfMetrics.width, height: h)
        let bottom = NSHostingView(rootView: ShelfView(store: bottomStore, horizontal: true, onClose: {}))
        bottom.frame = NSRect(x: 16, y: 16, width: bottomW, height: ShelfMetrics.rowHeight)
        let hint = NSTextField(labelWithString: "drag to an edge →")
        hint.font = .systemFont(ofSize: 15, weight: .medium)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 28, y: deskH - 52, width: 260, height: 22)
        [right, bottom, hint].forEach(panel.addSubview)
        Showcase.render(.init(
            title: "AnyShelf",
            tagline: "A drop shelf for anything — files, images, text and links.",
            bullets: ["Drag to the left, right or bottom screen edge",
                      "The shelf opens right where your cursor is",
                      "As many shelves as you like, floating above every app",
                      "Drag items out one by one, or all at once",
                      "Native on Apple silicon · no permissions needed"],
            colors: (NSColor(red: 0.04, green: 0.37, blue: 0.42, alpha: 1), NSColor(red: 0.37, green: 0.90, blue: 0.69, alpha: 1)),
            icon: NSImage(contentsOfFile: "Icon/icon_1024.png") ?? NSApp.applicationIconImage,
            panel: panel), to: args[i + 1])
    }
    exit(0)
}
if args.contains("--selftest") {
    MainActor.assumeIsolated { SelfTest.run() }
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

@MainActor
enum SelfTest {
    /// Adds a file, an image, text and a link through the same code paths a drop uses.
    static func run() {
        let store = ShelfStore()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-selftest.txt")
        try? "hello".write(to: tmp, atomically: true, encoding: .utf8)
        let providers: [NSItemProvider] = [
            NSItemProvider(contentsOf: tmp)!,
            NSItemProvider(object: tmp as NSURL), // duplicate → ignored
            NSItemProvider(object: "Some copied text" as NSString),
            NSItemProvider(object: URL(string: "https://www.apple.com/macos/")! as NSURL),
            NSItemProvider(object: NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil)!),
        ]
        store.add(providers: providers)
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        for item in store.items {
            print("  \(item.kind.rawValue.padding(toLength: 5, withPad: " ", startingAt: 0)) \(item.title)  exists=\(item.exists) owned=\(item.ownedFile)")
        }
        let kinds = store.items.map(\.kind)
        let ok = store.items.count == 4 && kinds.filter { $0 == .file }.count == 2 && kinds.contains(.text) && kinds.contains(.link)
        let owned = store.items.filter(\.ownedFile)
        store.clear()
        let cleaned = owned.allSatisfy { !FileManager.default.fileExists(atPath: $0.path ?? "") }
        print(ok && cleaned ? "PASS: 4 items (2 files incl. saved image, 1 text, 1 link), duplicate ignored, image file cleaned up"
                            : "FAIL: count=\(store.items.count) kinds=\(kinds) cleaned=\(cleaned)")
        try? FileManager.default.removeItem(at: tmp)
    }

    /// Simulates edge drags through the real ShelfManager (shelves appear on screen for ~2 s).
    static func geometry() {
        _ = NSApplication.shared
        let screen = NSScreen.main!
        let f = screen.frame, vf = screen.visibleFrame
        let m = ShelfManager(persist: false)
        func spin(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        var fails = 0
        func check(_ ok: Bool, _ msg: String) { print((ok ? "  ok   " : "  FAIL ") + msg); if !ok { fails += 1 } }

        m.edgeDrag(edge: .right, point: NSPoint(x: f.maxX - 1, y: vf.midY + 150), screen: screen); spin(0.3)
        m.edgeDrag(edge: .left, point: NSPoint(x: f.minX, y: vf.midY - 100), screen: screen); spin(0.3)
        m.edgeDrag(edge: .bottom, point: NSPoint(x: f.midX + 300, y: f.minY), screen: screen); spin(0.3)
        check(m.shelves.count == 3, "3 shelves after drags to right, left, bottom (got \(m.shelves.count))")
        let r = m.shelves[0].frame, l = m.shelves[1].frame, b = m.shelves[2].frame
        check(abs(r.maxX - (vf.maxX - 8)) < 1 && abs(r.midY - (vf.midY + 150)) < 2, "right shelf hugs right edge, centred on cursor y  \(r)")
        check(abs(l.minX - (vf.minX + 8)) < 1 && abs(l.midY - (vf.midY - 100)) < 2, "left shelf hugs left edge, centred on cursor y  \(l)")
        check(abs(b.minY - (vf.minY + 8)) < 1 && abs(b.midX - (f.midX + 300)) < 2 && b.width > b.height, "bottom shelf sits above the Dock, horizontal, centred on cursor x  \(b)")

        m.edgeDrag(edge: .right, point: NSPoint(x: f.maxX - 1, y: vf.midY + 190), screen: screen); spin(0.3)
        check(m.shelves.count == 3, "drag near the right shelf reuses it")
        m.edgeDrag(edge: .right, point: NSPoint(x: f.maxX - 1, y: vf.minY + 120), screen: screen); spin(0.3)
        check(m.shelves.count == 4, "drag far down the right edge makes a second right shelf")

        m.shelves[0].store.addText("keep me")
        spin(0.3)
        let grown = m.shelves[0].frame
        check(abs(grown.height - (ShelfMetrics.header + ShelfMetrics.tile + 12)) < 1, "shelf resizes to fit 1 item (\(Int(r.height)) → \(Int(grown.height)))")
        m.dragEnded(); spin(1.0)
        check(m.shelves.count == 1 && m.shelves[0].store.items.count == 1, "after the drag ends, empty shelves close and the one with an item stays")
        check(m.shelves.allSatisfy { $0.frame.maxX <= f.maxX && $0.frame.minY >= f.minY }, "everything stays on screen")
        m.closeAll(); spin(0.5)
        print(fails == 0 ? "PASS" : "FAIL (\(fails))")
    }

    static func snapshot(to dir: String) {
        // Menu-bar icon preview at 8× on light and dark bars, plus actual size.
        for (name, bg, fg) in [("menubar-light", NSColor(white: 0.92, alpha: 1), NSColor.black),
                               ("menubar-dark", NSColor(white: 0.15, alpha: 1), NSColor.white)] {
            let big: CGFloat = 144
            let icon = MenuBarIcon.draw(size: big), small = MenuBarIcon.draw(size: 18)
            let out = NSImage(size: NSSize(width: big + 80, height: big + 32), flipped: false) { r in
                bg.setFill(); r.fill()
                for (img, rect) in [(icon, NSRect(x: 16, y: 16, width: big, height: big)),
                                    (small, NSRect(x: big + 40, y: 16, width: 18, height: 18))] {
                    let tinted = NSImage(size: img.size, flipped: false) { ir in
                        img.draw(in: ir); fg.set(); ir.fill(using: .sourceAtop); return true
                    }
                    tinted.draw(in: rect)
                }
                return true
            }
            if let tiff = out.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
            }
        }
        let store = ShelfStore()
        store.addFile(URL(fileURLWithPath: "/Applications/Safari.app"))
        store.addFile(URL(fileURLWithPath: "/System/Library/Desktop Pictures"))
        store.addText("Grocery list: oat milk, coffee beans, apples, basil, sourdough bread.")
        store.addLink(URL(string: "https://www.apple.com/macos/")!)
        // Real AppKit window drawn offscreen (cacheDisplay needs no screen-recording permission).
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
            for (suffix, s) in [("", store), ("-empty", ShelfStore())] {
                let n = s.items.count
                let h = n == 0 ? ShelfMetrics.empty : ShelfMetrics.header + CGFloat(n) * ShelfMetrics.tile + 12
                let bgColor = appearance == .darkAqua ? NSColor(white: 0.22, alpha: 1) : NSColor(white: 0.86, alpha: 1)
                let root = NSView(frame: NSRect(x: 0, y: 0, width: ShelfMetrics.width + 40, height: h + 40))
                root.wantsLayer = true
                root.layer?.backgroundColor = bgColor.cgColor
                let host = NSHostingView(rootView: ShelfView(store: s, onClose: {}))
                host.frame = NSRect(x: 20, y: 20, width: ShelfMetrics.width, height: h)
                root.addSubview(host)
                let win = NSWindow(contentRect: root.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                win.appearance = NSAppearance(named: appearance)
                win.contentView = root
                win.setFrameOrigin(NSPoint(x: -10000, y: -10000))
                win.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(1.2)) // let QuickLook thumbnails arrive
                root.layoutSubtreeIfNeeded()
                if let bmp = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
                    root.cacheDisplay(in: root.bounds, to: bmp)
                    try? bmp.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: dir).appendingPathComponent("shelf-\(name)\(suffix).png"))
                }
                win.orderOut(nil)
            }
        }
        // Bottom-edge (horizontal) shelf.
        let w = ShelfMetrics.sideBar + 16 + CGFloat(store.items.count) * ShelfMetrics.tileWide
        let root = NSView(frame: NSRect(x: 0, y: 0, width: w + 40, height: ShelfMetrics.rowHeight + 40))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.86, alpha: 1).cgColor
        let host = NSHostingView(rootView: ShelfView(store: store, horizontal: true, onClose: {}))
        host.frame = NSRect(x: 20, y: 20, width: w, height: ShelfMetrics.rowHeight)
        root.addSubview(host)
        let win = NSWindow(contentRect: root.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .aqua)
        win.contentView = root
        win.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        win.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        if let bmp = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
            root.cacheDisplay(in: root.bounds, to: bmp)
            try? bmp.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("shelf-bottom.png"))
        }
        print("snapshots written")
    }
}
