import AppKit
import BrowserCore
import FileWorker

/// Everything the program asks of macOS and of other programs. This one only notes it down, for tests and for pictures
/// of the window: there nothing may open, and the clipboard stays as it is.
@MainActor class Outside {
    private(set) var notes: [String] = []
    var showsWindows: Bool { false }

    func open(_ file: URL, with program: URL?, done: @escaping @Sendable (NSRunningApplication?, Error?) -> Void) { notes.append("open \(file.path)" + (program.map { " with \($0.path)" } ?? "")) }
    func reveal(_ paths: [String]) { notes.append("reveal " + paths.joined(separator: " ")) }
    func copy(_ text: String) { notes.append("copy " + text) }
    func copyFiles(_ paths: [String]) { clipboard = paths; notes.append("copy files " + paths.joined(separator: " ")) }
    func openTerminal(_ folder: String, _ settings: Settings, failed: @escaping @MainActor (String) -> Void) { notes.append("terminal " + folder) }
    func popUp(_ menu: NSMenu, at point: NSPoint, in view: NSView) { notes.append("menu " + menu.items.map(\.title).joined(separator: ",")) }
    /// How long, in seconds, letters are dropped after a question has come up by itself. Tests press at once.
    var patience = 0.0
    /// After so many seconds the user may have gone away, so that what went wrong stays until it was read.
    var isLong = 5.0
    /// How long a drag rests on a folder before it opens.
    var springDelay = 0.7
    /// Whether the button that drags is still down.
    var isDragging: Bool { buttonIsDown }
    var buttonIsDown = true
    /// Tests give their own; without one nothing can be changed.
    var trash: TrashCan = NoTrash()
    var mayTouch: @Sendable (String) -> Bool = { _ in false }
    /// Goes up with every change of the clipboard.
    var clipboardState: Int { notes.filter { $0.hasPrefix("copy") }.count }
    var clipboard: [String] = []
    func pastedFiles() -> [String] { clipboard }
    /// Asked for with every move of the pointer while something is dragged, so the last answer is kept.
    func files(on board: NSPasteboard) -> [String] {
        if let known, known.name == board.name, known.change == board.changeCount { return known.paths }
        let paths = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? []).compactMap { $0.filePathURL?.path }.map(Paths.clean)
        known = (board.name, board.changeCount, paths)
        return paths
    }
    private var known: (name: NSPasteboard.Name, change: Int, paths: [String])?
    func drag(_ paths: [String], _ pictures: [(NSImage, CGRect)], _ event: NSEvent, _ view: RowsView) { notes.append("drag " + paths.joined(separator: " ")) }
    func quit() { notes.append("quit") }
}

private struct NoTrash: TrashCan { func put(_ path: String) throws -> String { throw Trouble.noTrash } }

/// The real one.
@MainActor final class RealOutside: Outside {
    override var showsWindows: Bool { true }
    override init() {
        super.init()
        trash = MacTrash()
        patience = 0.5
        mayTouch = { Worker.belongsToUser($0) }
    }
    override var clipboardState: Int { NSPasteboard.general.changeCount }
    override var isDragging: Bool { NSEvent.pressedMouseButtons != 0 }
    override func pastedFiles() -> [String] { files(on: .general) }
    override func drag(_ paths: [String], _ pictures: [(NSImage, CGRect)], _ event: NSEvent, _ view: RowsView) {
        // More pictures than fit on the screen would only cost time.
        let items = paths.enumerated().map { i, path in
            let item = NSDraggingItem(pasteboardWriter: NSURL(fileURLWithPath: path, isDirectory: false))
            let (image, frame) = pictures.indices.contains(i) ? pictures[i] : (NSImage(size: NSSize(width: 1, height: 1)), pictures.first?.1 ?? .zero)
            item.setDraggingFrame(frame, contents: i < 12 ? image : nil)
            return item
        }
        view.beginDraggingSession(with: items, event: event, source: view)
    }
    override func open(_ file: URL, with program: URL?, done: @escaping @Sendable (NSRunningApplication?, Error?) -> Void) {
        let how = NSWorkspace.OpenConfiguration()
        if let program { NSWorkspace.shared.open([file], withApplicationAt: program, configuration: how, completionHandler: done) } else { NSWorkspace.shared.open(file, configuration: how, completionHandler: done) }
    }
    override func reveal(_ paths: [String]) { NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0, isDirectory: false) }) }
    override func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    /// Other programs can paste the files, or their paths where only text fits.
    override func copyFiles(_ paths: [String]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(paths.map { NSURL(fileURLWithPath: $0, isDirectory: false) })
    }
    override func openTerminal(_ folder: String, _ settings: Settings, failed: @escaping @MainActor (String) -> Void) { Terminal.open(folder, settings, failed: failed) }
    override func popUp(_ menu: NSMenu, at point: NSPoint, in view: NSView) { menu.popUp(positioning: nil, at: point, in: view) }
    override func quit() { NSApp.terminate(nil) }
}
