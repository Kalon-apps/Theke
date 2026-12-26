import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct HeadingTests {
    private func drag(_ s: Stage, from: CGFloat, to: CGFloat) {
        let header = s.window.header, y = header.bounds.midY
        func event(_ kind: NSEvent.EventType, _ x: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: kind, location: header.convert(CGPoint(x: x, y: y), to: nil), modifierFlags: [], timestamp: 0, windowNumber: header.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        header.mouseDown(with: event(.leftMouseDown, from))
        for x in stride(from: from, through: to, by: to > from ? 5 : -5) { header.mouseDragged(with: event(.leftMouseDragged, x)) }
        s.picture("heading-dragged")
        header.mouseUp(with: event(.leftMouseUp, to))
    }
    private func x(_ s: Stage, _ column: Settings.Column) -> CGFloat { s.window.list.layout.others.first { $0.content == .column(column) }.map { $0.x + 4 } ?? 0 }

    @Test func aHeadingIsDraggedToAnotherPlace() async {
        let s = await Stage(.ordinary(), config: "[list]\ncolumns = [\"kind\", \"size\", \"changed\"]\n", at: "Downloads", size: NSSize(width: 1300, height: 600), vim: false)
        let rows = s.rows
        drag(s, from: x(s, .changed), to: x(s, .kind)); await s.settle()
        #expect(s.app.settings.columns == [.changed, .kind, .size] && s.rows == rows, "nothing is sorted by a drag")
        drag(s, from: x(s, .changed), to: x(s, .size) + 60); await s.settle()
        #expect(s.app.settings.columns == [.kind, .size, .changed])
        // A small tremble is still a click.
        drag(s, from: x(s, .size), to: x(s, .size) + 3); await s.settle()
        #expect(s.pane.model.sort.key == .size && s.app.settings.columns == [.kind, .size, .changed])
    }
    @Test(arguments: [true, false]) func moreColumns(dark: Bool) async {
        let t = TestFolder.ordinary(), path = t.file("Documents/tagged.txt", "x"), data = try! PropertyListSerialization.data(fromPropertyList: ["Red\n6", "Work\n0"], format: .binary, options: 0)
        _ = data.withUnsafeBytes { setxattr(path, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, data.count, 0, 0) }
        chmod(path, 0o640)
        let s = await Stage(t, config: "[list]\ncolumns = [\"size\", \"items\", \"tags\", \"permissions\", \"owner\"]\n", at: "Documents", size: NSSize(width: 1300, height: 600), dark: dark, vim: false)
        s.draw(); await s.settle(); s.draw()
        s.picture("more-columns-" + (dark ? "dark" : "light"))
        func asked(_ name: String) -> [Settings.Column: String] { s.window.list.asked.known[name] ?? [:] }
        #expect(asked("Notes")[.items] == "2" && asked("tagged.txt")[.tags] == "Red, Work" && asked("tagged.txt")[.permissions] == "rw-r-----")
        #expect(asked("plan.txt")[.owner] == NSUserName())
        // Hidden files count only when they are shown.
        t.file("Documents/Notes/.hidden"); await s.press("cmd+shift+h")
        s.window.run(.toggle_hidden); s.window.go(t.path + "/Documents"); await s.settle(); s.draw(); await s.settle()
        #expect(asked("Notes")[.items] == "3")
    }
    @Test func theMenuTurnsColumnsOnAndOff() async {
        let s = await Stage(.ordinary(), at: "Documents", size: NSSize(width: 1300, height: 600), vim: false), menu = s.window.header.columnMenu()
        #expect(menu.items.map(\.title) == ["Kind", "Size", "Date Modified", "Date Created", "Date Added", "Items", "Tags", "Permissions", "Owner"])
        let before = s.app.settings.columns
        func press(_ title: String) { let line = s.window.header.columnMenu().items.first { $0.title == title }!; _ = line.target?.perform(line.action) }
        press("Items"); #expect(s.app.settings.columns == before + [.items])
        press("Items"); #expect(s.app.settings.columns == before)
    }
    @Test func theChoiceOfColumnsStaysWhenTheFilesAreReadAgainAndAtTheNextStart() async {
        let home = TestFolder.ordinary()
        let s = await Stage(home, at: "Documents", size: NSSize(width: 1300, height: 600), vim: false)
        s.window.area.header.onSwitch(.tags)
        s.window.area.header.onMove(.size, .kind)
        let chosen = s.app.settings.columns
        #expect(chosen == [.size, .kind, .changed, .tags])
        // As when a pin is added or Kalon changes its colours, right after the click.
        s.app.filesChanged()
        #expect(s.app.settings.columns == chosen)
        s.app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(App(Surroundings(["HOME": home.path]), Outside()).settings.columns == chosen)
        // A new line in config.toml wins again.
        home.file(".config/\(Product.command)/config.toml", "[list]\ncolumns = [\"owner\"]\n")
        s.app.filesChanged()
        #expect(s.app.settings.columns == [.owner])
    }
    @Test func aChoiceMadeAMomentAgoIsNotTakenBackByReadingTheFiles() async {
        let s = await Stage(.ordinary(), at: "Documents", vim: false)
        let before = s.app.settings.sidebarWidth
        s.app.change { $0.sidebarWidth = before + 30 }
        s.app.filesChanged()
        #expect(s.app.settings.sidebarWidth == before + 30)
    }
    /// Without such a column nothing more is asked of the disk than before.
    @Test func nothingIsAskedWithoutThem() async {
        let s = await Stage(.ordinary(), at: "Documents"); s.draw(); await s.settle()
        #expect(s.window.list.asked.known.isEmpty)
    }
    @Test func aColumnWithoutRoomIsSaid() async {
        let s = await Stage(.ordinary(), size: NSSize(width: 760, height: 500), vim: false); s.draw()
        for column in [Settings.Column.owner, .tags, .items] { s.window.area.header.onSwitch(column) }
        #expect(s.app.settings.columns.contains(.items) && s.status.contains("no room for"), "\(s.status)")
    }
}
