import AppKit
import BrowserCore

/// Everything the program asks of macOS and of other programs. This one only notes it down, for tests and for pictures
/// of the window: there nothing may open, and the clipboard stays as it is.
@MainActor class Outside {
    private(set) var notes: [String] = []
    var showsWindows: Bool { false }

    func open(_ file: URL, with program: URL?, done: @escaping @Sendable (NSRunningApplication?, Error?) -> Void) { notes.append("open \(file.path)" + (program.map { " with \($0.path)" } ?? "")) }
    func reveal(_ paths: [String]) { notes.append("reveal " + paths.joined(separator: " ")) }
    func copy(_ text: String) { notes.append("copy " + text) }
    func copyFiles(_ paths: [String]) { notes.append("copy files " + paths.joined(separator: " ")) }
    func openTerminal(_ folder: String, _ settings: Settings, failed: @escaping @MainActor (String) -> Void) { notes.append("terminal " + folder) }
    func popUp(_ menu: NSMenu, at point: NSPoint, in view: NSView) { notes.append("menu " + menu.items.map(\.title).joined(separator: ",")) }
    func quit() { notes.append("quit") }
}

/// The real one.
@MainActor final class RealOutside: Outside {
    override var showsWindows: Bool { true }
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
