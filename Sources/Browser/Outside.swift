import AppKit
import BrowserCore
import FileWorker
import UniformTypeIdentifiers

/// Everything the program asks of macOS and of other programs. This one only notes it down, for tests and for pictures
/// of the window: there nothing may open, and the clipboard stays as it is.
@MainActor class Outside {
    private(set) var notes: [String] = []
    var showsWindows: Bool { false }
    /// The alert sound, for a key that nobody takes. Nothing else in the program makes a sound, and here it is only noted.
    func alert() { notes.append("alert sound") }

    func open(_ file: URL, with program: URL?, done: @escaping @Sendable (NSRunningApplication?, Error?) -> Void) { notes.append("open \(file.isFileURL ? file.path : file.absoluteString)" + (program.map { " with \($0.path)" } ?? "")) }
    /// From now on files of this kind open with that program, everywhere on the Mac.
    func setUsual(_ program: URL, for type: UTType, done: @escaping @MainActor (Bool) -> Void) { notes.append("always \(type.identifier) with \(program.path)"); done(true) }
    /// Where programs are; the first one is the one people know.
    var programFolders = ["/Applications"]
    func share(_ paths: [String], at rect: NSRect, in view: NSView) { notes.append("share " + paths.joined(separator: " ")) }
    func eject(_ disk: String, done: @escaping @MainActor (Bool) -> Void) { notes.append("eject " + disk); done(true) }
    func reveal(_ paths: [String]) { notes.append("reveal " + paths.joined(separator: " ")) }
    func copy(_ text: String) { notes.append("copy " + text) }
    /// What a test has put on the clipboard. The real one is read only when somebody asks for it.
    var clipboardText: String?
    func copyFiles(_ paths: [String]) { clipboard = paths; notes.append("copy files " + paths.joined(separator: " ")) }
    func openTerminal(_ folder: String, _ settings: Settings, failed: @escaping @MainActor (String) -> Void) { notes.append("terminal " + folder) }
    /// The part of a screen where menus may stand.
    func screen(around rect: NSRect) -> NSRect { screenOfTests }
    var screenOfTests = NSRect(x: 0, y: 0, width: 1440, height: 900)
    /// Whether the user has asked macOS for stronger contrast.
    var wantsContrast: Bool { needsContrast }
    var needsContrast = false
    /// Puts the services of other programs for what is selected into the menu.
    func fill(_ services: NSMenu) { fillServices(services) }
    var fillServices: (NSMenu) -> Void = { _ in }
    /// How long, in seconds, letters are dropped after a question has come up by itself. Tests press at once.
    var patience = 0.0
    /// After so many seconds the user may have gone away, so that what went wrong stays until it was read.
    var isLong = 5.0
    /// How long a sentence stays in the line at the bottom, and how long after a letter the next one belongs to the same name; in seconds.
    var readingTime = 60.0, typingTime = 60.0
    /// How long a drag rests on a folder before it opens.
    var springDelay = 0.7
    /// How long a copy runs before its speed and the time left are said; in seconds.
    var paceAfter = 3.0
    /// Whether the button that drags is still down.
    var isDragging: Bool { buttonIsDown }
    var buttonIsDown = true
    /// Tests give their own; without one nothing can be changed.
    var trash: TrashCan = NoTrash()
    var mayTouch: @Sendable (String) -> Bool = { _ in false }
    /// Asks for the administrator. None in tests, unless one that asks nobody.
    var administrator: AdministratorWindow?
    /// Goes up with every change of the clipboard.
    var clipboardState: Int { notes.filter { $0.hasPrefix("copy") }.count }
    var clipboard: [String] = []
    func pastedFiles() -> [String] { clipboard }
    /// A picture or a text on the clipboard.
    var content: Clip?
    /// What was asked to be started. Nothing is, in tests.
    private(set) var started: [(program: String, arguments: [String], folder: String)] = []
    func run(_ program: String, _ arguments: [String], in folder: String, done: @escaping @MainActor @Sendable (String?) -> Void) {
        started.append((program, arguments, folder))
        done(nil)
    }
    func pastedContent() -> Clip? { content }
    /// Asked for with every move of the pointer while something is dragged, so the last answer is kept.
    func files(on board: NSPasteboard) -> [String] {
        if let known, known.name == board.name, known.change == board.changeCount { return known.paths }
        let paths = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? []).compactMap { $0.filePathURL?.path }.map(Paths.clean)
        known = (board.name, board.changeCount, paths)
        return paths
    }
    /// Files that another program would write when it is asked.
    func promises(on board: NSPasteboard) -> [NSFilePromiseReceiver] { board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? [] }
    /// Where they wait until they are copied. Tests give their own.
    var landingPlace = ""
    /// Asks for the files, and tells when the last one is there. The other program writes them. macOS lets that happen only in a real drag, so tests write them here.
    /// The answer tells which are whole by then.
    func receive(_ promises: [NSFilePromiseReceiver], into folder: String, done: @escaping @MainActor @Sendable (_ files: [String], _ isWhole: Bool) -> Void) -> () -> [String] {
        let files = handOver(folder)
        if isHandingOver { DispatchQueue.main.async { MainActor.assumeIsolated { done(files, files.count == promises.count) } } }
        return { files }
    }
    /// How long the other program may write nothing at all before one is told so, in seconds.
    var handingOver = 300.0
    var handOver: (_ folder: String) -> [String] = { _ in [] }
    var isHandingOver = true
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
        administrator = PasswordWindow()
        programFolders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        patience = 0.5
        landingPlace = NSTemporaryDirectory()
        (readingTime, typingTime) = (5, 1)
        mayTouch = { Worker.belongsToUser($0) }
    }
    override func alert() { NSSound.beep() }
    override var clipboardState: Int { NSPasteboard.general.changeCount }
    override var isDragging: Bool { NSEvent.pressedMouseButtons != 0 }
    override func pastedFiles() -> [String] { files(on: .general) }
    override func pastedContent() -> Clip? { Clip(.general) }
    override func run(_ program: String, _ arguments: [String], in folder: String, done: @escaping @MainActor @Sendable (String?) -> Void) {
        Running.start(program, arguments, in: folder, done: done)
    }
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
    override func setUsual(_ program: URL, for type: UTType, done: @escaping @MainActor (Bool) -> Void) {
        NSWorkspace.shared.setDefaultApplication(at: program, toOpen: type) { error in DispatchQueue.main.async { MainActor.assumeIsolated { done(error == nil) } } }
    }
    private var sharing: NSSharingServicePicker?
    override func share(_ paths: [String], at rect: NSRect, in view: NSView) {
        sharing = NSSharingServicePicker(items: paths.map { URL(fileURLWithPath: $0, isDirectory: false) })
        sharing?.show(relativeTo: rect, of: view, preferredEdge: .minY)
    }
    override func eject(_ disk: String, done: @escaping @MainActor (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let isOut = (try? NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: disk))) != nil
            DispatchQueue.main.async { MainActor.assumeIsolated { done(isOut) } }
        }
    }
    override func reveal(_ paths: [String]) { NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0, isDirectory: false) }) }
    override var clipboardText: String? { get { NSPasteboard.general.string(forType: .string) } set {} }
    override func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    override func receive(_ promises: [NSFilePromiseReceiver], into folder: String, done: @escaping @MainActor @Sendable (_ files: [String], _ isWhole: Bool) -> Void) -> () -> [String] {
        Tray.fill(promises, folder, done)
    }
    /// Other programs can paste the files, or their paths where only text fits.
    override func copyFiles(_ paths: [String]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(paths.map { NSURL(fileURLWithPath: $0, isDirectory: false) })
    }
    override func openTerminal(_ folder: String, _ settings: Settings, failed: @escaping @MainActor (String) -> Void) { Terminal.open(folder, settings, failed: failed) }
    override func screen(around rect: NSRect) -> NSRect {
        let middle = NSPoint(x: rect.midX, y: rect.midY)
        return (NSScreen.screens.first { NSMouseInRect(middle, $0.frame, false) } ?? .main)?.visibleFrame ?? screenOfTests
    }
    override var wantsContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    /// macOS fills a menu of services when somebody looks into it: a user, or a screen reader as here. It keeps what it found for a moment,
    /// also when something else is selected by then, so each time a new menu is the one of services, and then the one at the top of the screen again.
    override func fill(_ services: NSMenu) {
        let usual = NSApp.servicesMenu
        NSApp.servicesMenu = services
        _ = services.accessibilityChildren()
        // Meanwhile the menu at the top of the screen may have been made anew.
        if NSApp.servicesMenu === services { NSApp.servicesMenu = usual }
    }
    override func quit() { NSApp.terminate(nil) }
}
