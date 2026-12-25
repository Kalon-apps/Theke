import AppKit
import BrowserCore
import TestFolders
@testable import Browser

/// The whole program with a made-up Home, and windows that are never shown.
@MainActor final class Stage {
    let home: TestFolder
    let app: App
    let outside = Outside()
    private(set) var window: BrowserController!

    init(_ home: TestFolder = TestFolder(), config: String? = nil, at folder: String = "", size: NSSize = NSSize(width: 1000, height: 640), dark: Bool = true, vim: Bool = true) async {
        self.home = home
        if let config = vim ? Stage.withVim(config ?? "") : config { home.file(".config/\(Product.command)/config.toml", config) }
        outside.trash = StandInTrash(home.path + "/.Trash")
        let inside = home.path + "/"
        // As `Worker.belongsToUser` has it for the real one.
        outside.mayTouch = { $0.hasPrefix(inside) && $0 != inside + "Library" }
        app = App(Surroundings(["HOME": home.path]), outside, forcedDark: dark)
        window = app.openWindow([folder.isEmpty ? home.path : home.path + "/" + folder], size: size)
        await settle()
    }
    /// The program and its folder outlive the windows, as in main.swift; what still looks something up for one of them can end.
    deinit {
        nonisolated(unsafe) let all = (app, home)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { _ = all }
    }

    /// Most tests use the short keys of Vim; the others say vim: false.
    private static func withVim(_ config: String) -> String {
        config.contains("[general]\n") ? config.replacingOccurrences(of: "[general]\n", with: "[general]\nkeys = \"vim\"\n") : config + "\n[general]\nkeys = \"vim\"\n"
    }
    /// A window that may change files.
    static func changing(_ home: TestFolder = .ordinary(), config: String = "", at folder: String = "", size: NSSize = NSSize(width: 1000, height: 640), dark: Bool = true, vim: Bool = true) async -> Stage {
        await Stage(home, config: "[general]\nfile_changes = true\n" + config, at: folder, size: size, dark: dark, vim: vim)
    }
    /// Keeps what the window looks like, if somebody wants to look at it.
    /// As if it were seen, for what happens only then.
    func draw() { _ = Snapshot.picture(of: window.window) }
    func picture(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["BROWSER_TEST_PICTURES"] else { return }
        try? Snapshot.picture(of: window.window)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
    }
    /// What the question says, one line each; nil if there is none.
    var question: [String]? { window.question.map { [$0.content.title] + $0.content.lines.map { $0.name.isEmpty ? $0.text : $0.name + ": " + $0.text } } }
    func has(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home.path + "/" + path) }

    /// As if the user had been in these folders of Home before.
    func haveBeen(in folders: String...) { folders.forEach { app.entered(home.path + "/" + $0) } }

    /// Until nothing is under way any more, at most ten seconds.
    func settle() async {
        for _ in 0..<2000 {
            try? await Task.sleep(for: .milliseconds(5))
            if Work.open == 0 { break }
        }
        await Task.yield()
    }
    /// Until something is so, at most five seconds.
    func until(_ isSo: () -> Bool) async -> Bool {
        for _ in 0..<500 where !isSo() { try? await Task.sleep(for: .milliseconds(10)) }
        return isSo()
    }
    func press(_ keys: String) async {
        for key in keys.split(separator: " ") { Press.send(String(key), to: window); await settle() }
    }

    var pane: Pane { window.pane }
    /// The folder of the tab in front, below Home.
    var folder: String { String(pane.folder.dropFirst(home.path.count)) }
    var cursor: String? { pane.shown.cursor.map(pane.shown.name) }
    var selected: [String] { pane.shown.selectedRows.map(pane.shown.name) }
    var rows: [String] { (0..<pane.shown.count).map(pane.shown.name) }
    var status: String { window.status.content.left }
}

extension TestFolder {
    /// A small Home that most tests can use.
    static func ordinary() -> TestFolder {
        let t = TestFolder()
        t.file("Documents/Notes/a.md", "# a\ntext\n")
        t.file("Documents/Notes/b.txt", "b")
        t.file("Documents/plan.txt", "plan")
        t.file("Documents/.secret", "s")
        t.file("Downloads/one.jpg", "1", changed: 100)
        t.file("Downloads/three.jpg", "333", changed: 300)
        t.file("Downloads/two.zip", "22", changed: 200)
        t.folder("Empty")
        return t
    }
}

extension ChoiceView {
    /// The commands in the list, if it is the one of all commands.
    var shown: [Command] { found.compactMap { Command(rawValue: $0.id) } }
}
