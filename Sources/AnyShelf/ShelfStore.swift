import AppKit
import Foundation
import QuickLookThumbnailing
import UniformTypeIdentifiers

enum ShelfKind: String, Codable { case file, text, link }

struct ShelfItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: ShelfKind
    var path: String?          // .file
    var bookmark: Data?        // .file — follows the file if it is moved or renamed
    var ownedFile = false      // a file Shelf created (dropped image/screenshot); deleted when removed
    var text: String?          // .text, .link
    var added = Date()

    var fileURL: URL? {
        guard kind == .file else { return nil }
        if let bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], bookmarkDataIsStale: &stale) {
                return url
            }
        }
        return path.map { URL(fileURLWithPath: $0) }
    }

    var exists: Bool {
        guard let url = fileURL else { return kind != .file }
        return FileManager.default.fileExists(atPath: url.path)
    }

    var title: String {
        switch kind {
        case .file: return fileURL?.lastPathComponent ?? "（文件不见了）"
        case .link: return URL(string: text ?? "")?.host() ?? text ?? ""
        case .text: return (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// What gets written to the drag pasteboard when this item is dragged out.
    var pasteboardWriter: NSPasteboardWriting? {
        switch kind {
        case .file: return fileURL as NSURL?
        case .link: return URL(string: text ?? "") as NSURL?
        case .text: return (text ?? "") as NSString
        }
    }

    var itemProvider: NSItemProvider {
        switch kind {
        case .file:
            if let url = fileURL { return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL) }
            return NSItemProvider()
        case .link:
            if let url = URL(string: text ?? "") { return NSItemProvider(object: url as NSURL) }
            return NSItemProvider(object: (text ?? "") as NSString)
        case .text:
            return NSItemProvider(object: (text ?? "") as NSString)
        }
    }
}

@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []

    static let supportDir: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AnyShelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("Items"), withIntermediateDirectories: true)
        return dir
    }()

    /// Types the shelf accepts when something is dropped on it.
    static let dropTypes: [UTType] = [.fileURL, .image, .url, .utf8PlainText, .plainText]

    /// Each shelf has its own store; the manager saves all shelves when any of them changes.
    let id: UUID
    private let onChange: () -> Void

    init(id: UUID = UUID(), items: [ShelfItem] = [], onChange: @escaping () -> Void = {}) {
        self.id = id
        self.items = items
        self.onChange = onChange
    }

    // MARK: Adding

    func add(providers: [NSItemProvider]) {
        for p in providers { add(provider: p) }
    }

    private func add(provider p: NSItemProvider) {
        if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            p.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
                let url: URL? = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                guard let url else { return }
                Task { @MainActor in self.addFile(url) }
            }
        } else if let type = p.registeredTypeIdentifiers.compactMap(UTType.init).first(where: { $0.conforms(to: .image) }) {
            // An image that isn't a file yet (from a browser, a screenshot thumbnail…): save it as one.
            p.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                guard let data else { return }
                Task { @MainActor in self.addImageData(data, type: type) }
            }
        } else if p.canLoadObject(ofClass: NSURL.self) {
            _ = p.loadObject(ofClass: NSURL.self) { obj, _ in
                guard let url = obj as? URL else { return }
                Task { @MainActor in url.isFileURL ? self.addFile(url) : self.addLink(url) }
            }
        } else if p.canLoadObject(ofClass: NSString.self) {
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                guard let s = obj as? String else { return }
                Task { @MainActor in self.addText(s) }
            }
        }
    }

    func addFile(_ url: URL, owned: Bool = false) {
        let path = url.standardizedFileURL.path
        if items.contains(where: { $0.kind == .file && $0.fileURL?.standardizedFileURL.path == path }) { return }
        let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        items.append(ShelfItem(kind: .file, path: path, bookmark: bookmark, ownedFile: owned))
        save()
    }

    func addImageData(_ data: Data, type: UTType) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let ext = type.preferredFilenameExtension ?? "png"
        let url = Self.supportDir.appendingPathComponent("Items")
            .appendingPathComponent("Image \(formatter.string(from: Date()))-\(UUID().uuidString.prefix(4)).\(ext)")
        guard (try? data.write(to: url)) != nil else { return }
        addFile(url, owned: true)
    }

    func addText(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let url = URL(string: t), let scheme = url.scheme, ["http", "https"].contains(scheme), !t.contains(" ") {
            addLink(url)
            return
        }
        items.append(ShelfItem(kind: .text, text: s))
        save()
    }

    func addLink(_ url: URL) {
        if items.contains(where: { $0.kind == .link && $0.text == url.absoluteString }) { return }
        items.append(ShelfItem(kind: .link, text: url.absoluteString))
        save()
    }

    // MARK: Removing

    func remove(_ item: ShelfItem) {
        if item.ownedFile, let url = item.fileURL { try? FileManager.default.removeItem(at: url) }
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        for item in items where item.ownedFile { if let url = item.fileURL { try? FileManager.default.removeItem(at: url) } }
        items.removeAll()
        save()
    }

    // MARK: Actions

    func open(_ item: ShelfItem) {
        switch item.kind {
        case .file: if let url = item.fileURL { NSWorkspace.shared.open(url) }
        case .link: if let url = URL(string: item.text ?? "") { NSWorkspace.shared.open(url) }
        case .text: copy(item)
        }
    }

    func reveal(_ item: ShelfItem) {
        if let url = item.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func copy(_ item: ShelfItem) {
        guard let writer = item.pasteboardWriter else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([writer])
    }

    private func save() { onChange() }
}

/// QuickLook thumbnails (real previews of images, PDFs, documents), with the Finder icon as fallback.
@MainActor
final class Thumbnails: ObservableObject {
    static let shared = Thumbnails()
    @Published private var cache: [String: NSImage] = [:]
    private var pending: Set<String> = []

    func image(for item: ShelfItem, size: CGFloat) -> NSImage {
        guard let url = item.fileURL else {
            return NSImage(systemSymbolName: item.kind == .link ? "link" : "text.alignleft", accessibilityDescription: nil) ?? NSImage()
        }
        let key = url.path
        if let img = cache[key] { return img }
        if !pending.contains(key) {
            pending.insert(key)
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                                       scale: scale, representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                guard let cg = rep?.cgImage else { return }
                let img = NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
                Task { @MainActor in self.cache[key] = img }
            }
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
