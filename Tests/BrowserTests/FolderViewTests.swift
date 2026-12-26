import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Each folder keeps its view, order and grouping, if the settings say so.
@Suite(.serialized) @MainActor struct FolderViewTests {
    private func stage(_ home: TestFolder = .ordinary(), on: Bool = true, at folder: String = "Downloads") async -> Stage {
        await Stage(home, config: on ? "[list]\nremember_per_folder = true\n" : nil, at: folder, vim: false)
    }
    private func go(_ s: Stage, _ folder: String) async { s.window.go(s.home.path + "/" + folder); await s.settle() }
    private func run(_ s: Stage, _ commands: Command...) async { for c in commands { s.window.run(c); await s.settle() } }

    @Test func aFolderComesBackAsItWasLeft() async {
        let s = await stage()
        await run(s, .view_grid, .sort_size, .group_kind)
        await go(s, "Documents")
        #expect(s.pane.view == .list && s.pane.shown.sort.key == .name && s.pane.grouping == .none)
        await go(s, "Downloads")
        #expect(s.pane.view == .grid && s.pane.shown.sort.key == .size && s.pane.grouping == .kind && s.rows == ["two.zip", "three.jpg", "one.jpg"], "by kind, then largest first: \(s.rows)")
        #expect(s.window.top.content.view == .grid)
    }
    @Test func offAsItComesAndThenAChoiceIsForAll() async {
        let s = await stage(on: false)
        await run(s, .view_grid, .sort_size)
        await go(s, "Documents")
        #expect(s.pane.view == .grid && s.pane.shown.sort.key == .size)
        await run(s, .forget_view)
        #expect(s.status.hasPrefix("Views are not remembered"), "\(s.status)")
    }
    @Test func itIsThereAfterTheNextStartAndCanBeForgotten() async {
        let home = TestFolder.ordinary()
        let s = await stage(home)
        await run(s, .view_grid)
        s.app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        let again = await stage(home)
        #expect(again.pane.view == .grid)
        #expect(again.window.menuForFolder().items.contains { ($0 as? MenuLine)?.command == .forget_view })
        await run(again, .forget_view)
        #expect(again.pane.view == .list && again.status == "“Downloads” uses the default view again")
        #expect(!again.window.menuForFolder().items.contains { ($0 as? MenuLine)?.command == .forget_view })
        await run(again, .forget_view)
        #expect(again.status == "“Downloads” has no custom view")
    }
    /// Walking through columns must not throw one out of them.
    @Test func columnsStayWhileOneWalksInThem() async {
        let s = await stage(at: "Documents/Notes")
        await run(s, .view_grid)
        await go(s, "Documents")
        await run(s, .view_columns)
        await go(s, "Documents/Notes")
        #expect(s.pane.view == .columns)
        await go(s, "Downloads")
        #expect(s.pane.view == .list)
    }
}

/// A disk of a Linux server can hold "é" as one sign and as e with an accent, side by side. APFS can't, so the list is made up.
@Suite(.serialized) @MainActor struct TwinNameTests {
    @Test func theSizesOfFoldersWithNamesThatReadTheSameAreCalculated() async {
        let s = await Stage(.ordinary(), at: "Empty", vim: false)
        var list = Listing()
        for name in ["\u{e9}", "e\u{301}"] { list.append(Entry(id: UInt64(list.count + 1), size: 0, modified: 0, created: 0, flags: .folder), name: name) }
        s.pane.shown.replace(list)
        s.window.measureFolders()
        await s.settle()
        #expect(s.status.contains("Calculated"), "\(s.status)")
    }
}
