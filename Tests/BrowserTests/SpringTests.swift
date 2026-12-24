import AppKit
import TestFolders
import Testing
@testable import Browser

/// Folders that open while something is dragged over them.
@Suite(.serialized) @MainActor struct SpringTests {
    private func stage(at folder: String = "Documents") async -> Stage {
        let s = await Stage.changing(at: folder, vim: false)
        s.outside.springDelay = 0.15
        return s
    }
    private func centre(_ rect: CGRect) -> NSPoint { NSPoint(x: rect.midX, y: rect.midY) }
    /// The drag of a file, held over the row of a folder in the list.
    private func hold(_ s: Stage, _ paths: [String], over name: String) -> (NSDragOperation, FakeDrag) {
        let list = s.window.list, drag = FakeDrag(paths).at(centre(list.rect(s.pane.shown.row(named: name)!)), in: list)
        return (list.draggingUpdated(drag), drag)
    }

    @Test func aFolderOpensAfterAMomentAndOneGetsBack() async {
        let s = await stage()
        let (operation, _) = hold(s, [s.home.path + "/Downloads/one.jpg"], over: "Notes")
        #expect(operation != [] && s.folder == "/Documents")
        #expect(await s.until { s.folder == "/Documents/Notes" })
        // Let go somewhere else.
        s.outside.buttonIsDown = false
        #expect(await s.until { s.folder == "/Documents" })
        await s.settle()
        #expect(s.cursor == "Notes" && s.has("Downloads/one.jpg"))
    }
    @Test func aDropInTheOpenedFolderStays() async {
        let s = await stage()
        let (_, drag) = hold(s, [s.home.path + "/Downloads/one.jpg"], over: "Notes")
        #expect(await s.until { s.folder == "/Documents/Notes" })
        await s.settle()
        let list = s.window.list
        // As macOS does all the time while something is dragged.
        #expect(list.draggingUpdated(drag.at(NSPoint(x: 100, y: 400), in: list)) != [])
        #expect(list.performDragOperation(drag))
        s.outside.buttonIsDown = false
        await s.settle()
        try? await Task.sleep(for: .milliseconds(600))
        #expect(s.folder == "/Documents/Notes" && s.has("Documents/Notes/one.jpg"))
    }
    @Test func goingOnBeforeTheTimeOpensNothing() async {
        let s = await stage()
        let (_, drag) = hold(s, [s.home.path + "/Downloads/one.jpg"], over: "Notes")
        s.window.list.draggingExited(drag)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(s.folder == "/Documents" && s.window.spring.armed == nil)
    }
    @Test func spaceOpensAtOnce() async {
        let s = await stage()
        s.outside.springDelay = 60
        _ = hold(s, [s.home.path + "/Downloads/one.jpg"], over: "Notes")
        #expect(!s.window.spring.press("x") && s.window.spring.press(" "))
        await s.settle()
        #expect(s.folder == "/Documents/Notes" && !s.window.spring.press(" "), "nothing waits any more")
    }
    @Test func notIntoWhatIsDraggedAndNotWithTheSwitchOff() async {
        let s = await stage()
        _ = hold(s, [s.home.path + "/Documents/Notes"], over: "Notes")
        #expect(s.window.spring.armed == nil)
        let off = await Stage(.ordinary(), at: "Documents", vim: false)
        _ = hold(off, [off.home.path + "/Downloads/one.jpg"], over: "Notes")
        #expect(off.window.spring.armed == nil)
    }
    /// Hovering must not make macOS ask about a folder where the user has never been.
    @Test func notWhereMacOSWouldAsk() async {
        let s = await stage(at: "")
        _ = hold(s, [s.home.path + "/Empty/x"], over: "Downloads")
        #expect(s.window.spring.armed == nil)
        s.haveBeen(in: "Downloads")
        _ = hold(s, [s.home.path + "/Empty/x"], over: "Downloads")
        #expect(s.window.spring.armed != nil)
    }
    @Test func aPlaceInTheSidebarAFolderOfThePathAndATab() async {
        let s = await stage(at: "Documents/Notes")
        s.haveBeen(in: "Downloads", "Documents")
        let file = s.home.path + "/Documents/Notes/a.md"

        let sidebar = s.window.sidebar, row = sidebar.zones.first { $0.name == "Downloads" }!
        #expect(sidebar.draggingUpdated(FakeDrag([file]).at(centre(row.rect), in: sidebar)) != [])
        #expect(await s.until { s.folder == "/Downloads" })
        sidebar.draggingExited(nil)
        s.outside.buttonIsDown = false
        #expect(await s.until { s.folder == "/Documents/Notes" })
        await s.settle()

        s.outside.buttonIsDown = true
        let top = s.window.top, crumb = top.zones.first { $0.name == "Documents" }!
        #expect(top.draggingUpdated(FakeDrag([file]).at(centre(crumb.rect), in: top)) != [])
        s.picture("spring-path")
        #expect(await s.until { s.folder == "/Documents" })
        s.outside.buttonIsDown = false
        #expect(await s.until { s.folder == "/Documents/Notes" })
        await s.settle()

        s.outside.buttonIsDown = true
        s.window.openTab(s.home.path + "/Empty", inFront: false)
        await s.settle()
        let tabs = s.window.tabs, tab = tabs.zones.first { $0.name == "Empty" }!
        #expect(tabs.draggingUpdated(FakeDrag([file]).at(centre(tab.rect), in: tabs)) != [])
        s.picture("spring-tab")
        #expect(await s.until { s.window.front == 1 })
        s.outside.buttonIsDown = false
        #expect(await s.until { s.window.front == 0 })
    }
    /// Two folders side by side: a drag ends on the other side, and a folder there opens on that side.
    @Test func theOtherSide() async throws {
        let s = await stage(at: "Documents")
        s.window.run(.two_panes)
        await s.settle()
        let right = try #require(s.pane.beside), area = try #require(s.window.otherArea)
        right.go(s.home.path)
        await s.settle()
        let file = s.home.path + "/Documents/plan.txt", list = area.list
        let row = try #require(right.shown.row(named: "Empty"))
        let drag = FakeDrag([file]).at(centre(list.rect(row)), in: list)
        #expect(list.draggingUpdated(drag) != [])
        s.picture("spring-side")
        #expect(await s.until { right.folder == s.home.path + "/Empty" })
        #expect(s.pane !== right && s.folder == "/Documents", "the side it comes from stays in use")
        s.outside.buttonIsDown = false
        #expect(await s.until { right.folder == s.home.path })
        await s.settle()
        #expect(s.folder == "/Documents")

        s.outside.buttonIsDown = true
        let other = try #require(s.window.otherArea).list
        let drop = FakeDrag([file]).at(centre(other.rect(try #require(right.shown.row(named: "Empty")))), in: other)
        #expect(other.draggingUpdated(drop) != [] && other.performDragOperation(drop))
        await s.settle()
        #expect(s.has("Empty/plan.txt") && !s.has("Documents/plan.txt"))
    }
    @Test func aDropOnATabGoesIntoItsFolder() async {
        let s = await stage(at: "Documents")
        s.window.openTab(s.home.path + "/Empty", inFront: false)
        await s.settle()
        let tabs = s.window.tabs, tab = tabs.zones.first { $0.name == "Empty" }!
        let drag = FakeDrag([s.home.path + "/Documents/plan.txt"]).at(centre(tab.rect), in: tabs)
        #expect(tabs.draggingUpdated(drag) != [] && tabs.performDragOperation(drag))
        await s.settle()
        #expect(s.has("Empty/plan.txt") && !s.has("Documents/plan.txt") && s.window.front == 0)
    }
}
