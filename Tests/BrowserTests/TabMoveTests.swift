import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct TabMoveTests {
    private func titles(_ window: BrowserController) -> [String] { window.panes.map(\.title) }

    @Test func aTabGetsAWindowOfItsOwn() async {
        let s = await Stage(.ordinary(), at: "Documents", vim: false)
        await s.press("cmd+t cmd+alt+l cmd+f o n e"); let tab = s.pane
        s.window.run(.tab_to_window); await s.settle()
        let new = s.app.windows.last!
        #expect(s.app.windows.count == 2 && titles(s.window) == ["Documents"] && s.folder == "/Documents")
        #expect(titles(new) == ["Downloads"] && new.pane === tab, "the tab itself, with its history and its filter")
        #expect(new.pane.shown.count == 1 && new.pane.history.canGoBack)
        // It works on there, and the old window does not hear of it.
        Press.send("escape", to: new); await s.settle(); Press.send("cmd+[", to: new); await s.settle()
        #expect(new.pane.title == "Documents" && new.pane.shown.count == s.pane.shown.count)
        s.home.file("Documents/late.txt")
        #expect(await s.until { new.pane.shown.count == s.pane.shown.count && s.rows.contains("late.txt") })
        new.run(.tab_to_window)
        #expect(s.app.windows.count == 2 && new.status.content.left.contains("only one tab"))
    }
    @Test func bothSidesGoAlong() async {
        let s = await Stage(.ordinary(), at: "Documents", vim: false)
        await s.press("cmd+t f3"); s.window.run(.tab_to_window); await s.settle()
        let new = s.app.windows.last!
        #expect(new.pane.beside != nil && new.otherArea != nil && s.pane.beside == nil && s.window.otherArea == nil)
        Press.send("tab", to: new); await s.settle(); #expect(new.pane.onRight || new.isInSidebar)
    }
    /// Dragged out of the row and let go: over nothing, and over another window.
    @Test func aTabIsDraggedOut() async throws {
        let s = await Stage(.ordinary(), vim: false)
        await s.press("cmd+t cmd+shift+o")
        let tabs = s.window.tabs, tab = tabs.zones[1].rect
        func event(_ kind: NSEvent.EventType, _ y: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: kind, location: tabs.convert(CGPoint(x: tab.midX, y: y), to: nil), modifierFlags: [], timestamp: 0, windowNumber: tabs.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        tabs.mouseDown(with: try event(.leftMouseDown, tab.midY)); tabs.mouseDragged(with: try event(.leftMouseDragged, 150))
        #expect(s.status == "Release to move “Documents” to a new window")
        s.picture("tab-away")
        // Back in the row nothing happens.
        tabs.mouseDragged(with: try event(.leftMouseDragged, tab.midY)); tabs.mouseUp(with: try event(.leftMouseUp, tab.midY)); await s.settle()
        #expect(s.app.windows.count == 1 && !s.status.contains("Release"))
        tabs.mouseDown(with: try event(.leftMouseDown, tab.midY)); tabs.mouseDragged(with: try event(.leftMouseDragged, 150)); tabs.mouseUp(with: try event(.leftMouseUp, 150)); await s.settle()
        let new = try #require(s.app.windows.last)
        #expect(s.app.windows.count == 2 && titles(new) == ["Documents"] && titles(s.window) == ["Home"])
        // The only tab of a window goes over to the other, and its window closes.
        s.window.window.setFrameOrigin(NSPoint(x: 5000, y: 5000)); new.window.setFrameOrigin(.zero)
        new.letGo(0, at: NSPoint(x: 5100, y: 5100)); await s.settle()
        #expect(s.app.windows.count == 1 && titles(s.window) == ["Home", "Documents"] && s.folder == "/Documents")
        await s.press("cmd+up"); #expect(s.folder == "", "it still works")
    }
    @Test func openOnTheOtherSide() async {
        let s = await Stage(.ordinary(), vim: false)
        await s.press("cmd+alt+return")
        #expect(s.folder == "" && s.pane.beside?.folder == s.home.path + "/Documents")
        await s.press("down cmd+alt+return")
        #expect(s.pane.beside?.folder == s.home.path + "/Downloads")
    }
}

@Suite(.serialized) @MainActor struct RecentFilesTests {
    @Test func filesThatWereOpenedAreOffered() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        await s.press("return down return")
        s.window.go(s.home.path); await s.settle(); s.window.run(.recent_files); await s.settle()
        #expect(s.window.palette?.found.map(\.title) == ["three.jpg", "one.jpg", "Clear Recent Files and Folders"])
        s.picture("recent-files")
        await s.press("o n e return")
        #expect(s.outside.notes.last == "open \(s.home.path)/Downloads/one.jpg" && s.app.recentFiles.first?.hasSuffix("/one.jpg") == true)
        s.home.remove("Downloads/one.jpg"); s.window.run(.recent_files); await s.settle(); await s.press("return")
        #expect(s.status.contains("no longer exists"))
        s.window.run(.recent_files); await s.settle(); await s.press("cmd+return")
        #expect(s.folder == "/Downloads" && s.window.panes.count == 2)
        s.window.run(.recent_files); await s.settle(); await s.press("c l e a r return")
        #expect(s.app.recentFiles.isEmpty && s.app.recent.isEmpty)
    }
    @Test func nothingIsKeptWhenItIsOff() async {
        let s = await Stage(.ordinary(), config: "[general]\nrecent_places = false\n", at: "Downloads", vim: false)
        await s.press("return")
        #expect(s.app.recentFiles.isEmpty)
    }
    @Test func theOriginalOfALink() async {
        let t = TestFolder.ordinary(); t.link("way", to: "Documents/Notes"); t.link("lost", to: "/nowhere/at/all")
        let s = await Stage(t, vim: false)
        s.pane.shown.setCursor(s.rows.firstIndex(of: "way")); s.window.run(.show_original); await s.settle()
        #expect(s.folder == "/Documents" && s.cursor == "Notes")
        s.window.go(t.path); await s.settle(); s.pane.shown.setCursor(s.rows.firstIndex(of: "Empty")); s.window.run(.show_original); await s.settle()
        #expect(s.folder == "" && s.status.contains("not a link or an alias"))
    }
    /// At the next start one of the folders is gone, and there are many of them.
    @Test func manyTabsComeBackAndAFolderThatIsGoneDoesNoHarm() async {
        let home = TestFolder.ordinary(), s = await Stage(home, config: "[general]\nstart_in = \"last\"", vim: false)
        for n in 1...30 { home.folder("many/\(n)"); s.window.openTab(home.path + "/many/\(n)", inFront: false) }
        s.window.selectTab(15)
        await s.settle()
        #expect(s.window.panes.count == 31)
        s.app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        try? FileManager.default.removeItem(atPath: home.path + "/many/15")
        let next = App(Surroundings(["HOME": home.path]), Outside())
        next.openFirstWindow()
        let window = next.windows[0]
        #expect(window.panes.count == 31 && window.panes[1...30].map { Paths.name($0.folder) } == (1...30).map(String.init), "in the order in which they were opened")
        #expect(await s.until { window.pane.state == .failed(.missing) }, "\(window.pane.state)")
        window.run(.next_tab)
        #expect(await s.until { window.pane.folder.hasPrefix(home.path + "/many/") && window.pane.state == .ready })
        while window.panes.count > 1 { window.run(.close_tab) }
        for _ in 1...3 { window.run(.reopen_tab) }
        #expect(window.panes.count == 4)
    }
    /// With its last tab a window closes, and that would stop what it still does.
    @Test func theLastTabStaysWhileItsWindowIsBusy() async {
        let home = TestFolder.ordinary()
        for n in 0..<800 { home.file("Big/\(n).txt", "x") }
        let s = await Stage.changing(home, vim: false); s.window.run(.new_window); await s.settle()
        let other = s.app.windows.last!, there = NSPoint(x: 5100, y: 5100)
        s.window.window.setFrameOrigin(.zero); other.window.setFrameOrigin(NSPoint(x: 5000, y: 5000))
        s.window.start(.move((0..<800).map { home.path + "/Big/\($0).txt" }, to: home.path + "/Empty"))
        #expect(s.app.changes.isBusy)
        s.window.letGo(0, at: there)
        #expect(s.app.windows.count == 2 && s.window.said?.contains("still busy") == true)
        #expect(await s.until { !s.app.changes.isBusy }); await s.settle()
        #expect((try? FileManager.default.contentsOfDirectory(atPath: home.path + "/Empty").count) == 800)
        // A name that is being typed is not lost either.
        s.window.go(home.path + "/Documents"); await s.settle()
        s.pane.shown.setCursor(s.pane.shown.row(named: "plan.txt")!); await s.press("cmd+r n e w")
        s.window.letGo(0, at: there); await s.settle()
        #expect(s.has("Documents/new.txt"))
        s.window.letGo(0, at: there); await s.settle()
        #expect(s.app.windows.count == 1 && other.panes.count == 2)
    }
    /// ".." in a link goes up from where the folder really is, not from the way one came.
    @Test func theOriginalBehindALinkedFolder() async {
        let home = TestFolder.ordinary()
        home.file("data/other/real.txt", "right"); home.folder("data/deep"); home.link("data/deep/up", to: "../other/real.txt")
        home.link("short", to: "data/deep"); home.file("other/real.txt", "wrong")
        let s = await Stage(home, at: "short", vim: false)
        s.pane.shown.setCursor(s.pane.shown.row(named: "up")!); s.window.run(.show_original); await s.settle()
        #expect(s.folder.hasSuffix("/data/other") && s.cursor == "real.txt", "\(s.folder)")
    }
    @Test func onlyAFolderOpensOnTheOtherSide() async {
        let s = await Stage(.ordinary(), at: "Documents", vim: false)
        s.pane.shown.setCursor(s.pane.shown.row(named: "plan.txt")!); s.window.run(.open_on_other_side); await s.settle()
        #expect(s.window.pane.beside == nil && s.status.contains("Only a folder"), "\(s.status)")
    }
}

/// Small things with tabs and the sidebar.
@Suite(.serialized) @MainActor struct SmallThingsTests {
    @Test func aClosedTabIsKeptWhileThereIsNoRoomForIt() async {
        let s = await Stage(.ordinary(), vim: false)
        s.window.openTab(s.home.path + "/Empty"); s.window.closeTab(1)
        for _ in 0..<31 { s.window.openTab(s.home.path + "/Empty") }
        s.window.run(.reopen_tab)
        await s.settle()
        #expect(s.window.panes.count == 32 && s.app.closedTabs.count == 1, "\(s.status)")
    }
    @Test func aClickInTheSidebarTakesTheFrameOfTheKeysAway() async throws {
        let s = await Stage(.ordinary(), vim: false)
        await s.press("tab")
        #expect(s.window.sidebar.cursor != nil)
        s.window.sidebar.onOpen(try #require(s.window.sidebar.rows.last { $0.isFolder }).place)
        #expect(s.window.sidebar.cursor == nil)
    }
    @Test func closingATabBehindLeavesTheListWhereItIs() async {
        let home = TestFolder.ordinary()
        for i in 0..<100 { home.file("Long/file \(i)") }
        let s = await Stage(home, at: "Long", vim: false)
        s.window.openTab(home.path + "/Empty", inFront: false)
        await s.settle()
        let clip = s.window.list.scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: 400))
        s.window.list.scroll.reflectScrolledClipView(clip)
        let y = clip.bounds.minY
        s.window.closeTab(1)
        await s.settle()
        #expect(y > 0 && clip.bounds.minY == y)
    }
}
