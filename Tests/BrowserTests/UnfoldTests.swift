import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Folders that are open inside the list.
@MainActor @Suite(.serialized) struct UnfoldTests {
    private func paths(_ s: Stage) -> [String] { (0..<s.pane.shown.count).map(s.pane.shown.relativePath) }
    private func documents(_ config: String = "", dark: Bool = true, vim: Bool = false) async -> Stage {
        let home = TestFolder.ordinary()
        home.file("Documents/Notes/Old/1999.txt", "old")
        return await Stage.changing(home, config: config, at: "Documents", dark: dark, vim: vim)
    }

    @Test func openAndClose() async {
        let s = await documents()
        await s.press("cmd+right")
        #expect(paths(s) == ["Notes", "Notes/Old", "Notes/a.md", "Notes/b.txt", "plan.txt"] && s.cursor == "Notes" && s.folder == "/Documents")
        await s.press("down cmd+right down")
        #expect(s.cursor == "1999.txt")
        s.picture("unfolded-dark")
        // On an item: the folder around it is closed, and the cursor goes there.
        await s.press("cmd+left")
        #expect(s.cursor == "Old" && paths(s).count == 5)
        await s.press("cmd+left")
        #expect(s.cursor == "Notes" && paths(s) == ["Notes", "plan.txt"] && s.selected == ["Notes"])
        await s.press("down cmd+right")
        #expect(s.status == "Only a folder can be opened in the list")
    }
    @Test func inLight() async {
        let s = await documents(dark: false)
        await s.press("cmd+right down cmd+right down down")
        s.picture("unfolded-light")
        #expect(s.cursor == "a.md")
    }
    @Test func itStaysUpToDate() async {
        let s = await documents()
        await s.press("cmd+right")
        s.home.file("Documents/Notes/new.txt", "n")
        #expect(await s.until { paths(s).contains("Notes/new.txt") })
        try? FileManager.default.removeItem(atPath: s.home.path + "/Documents/Notes")
        #expect(await s.until { paths(s) == ["plan.txt"] && s.pane.opened.isEmpty })
        #expect(s.folder == "/Documents")
    }
    /// What is done to an item in an open folder happens there, and the item stays selected.
    @Test func changesWorkInside() async {
        let s = await documents()
        await s.press("cmd+right down down cmd+r cmd+a z return")
        #expect(s.has("Documents/Notes/z.md") && s.cursor == "z.md" && s.pane.cursorPath == s.home.path + "/Documents/Notes/z.md", "\(s.status) \(paths(s)) \(s.cursor ?? "")")
        await s.press("cmd+backspace")
        #expect(!s.has("Documents/Notes/z.md") && paths(s) == ["Notes", "Notes/Old", "Notes/b.txt", "plan.txt"], "\(s.status)")
        await s.press("cmd+z")
        #expect(s.has("Documents/Notes/z.md"))
    }
    /// A folder and what is in it are both chosen: the folder takes it along, once.
    @Test func aChosenFolderTakesItsItemsAlong() async {
        let s = await documents()
        await s.press("cmd+right cmd+a")
        #expect(s.pane.shown.selectedCount == 5 && s.pane.chosenPaths.map(Paths.name) == ["Notes", "plan.txt"])
        await s.press("cmd+backspace")
        #expect(!s.has("Documents/Notes") && !s.has("Documents/plan.txt") && s.has(".Trash/Notes/a.md") && s.question == nil, "\(s.status) \(s.question ?? [])")
        await s.press("cmd+z")
        #expect(s.has("Documents/Notes/a.md") && s.has("Documents/plan.txt"))
    }
    @Test func theSameForFinds() async {
        let s = await documents()
        await s.press("cmd+up cmd+shift+f n o t e s")
        #expect(await s.until { s.pane.found?.count == 1 })
        s.pane.find(.search, "o"); await s.settle()
        s.pane.shown.selectAll()
        let chosen = s.pane.chosenPaths
        #expect(chosen.allSatisfy { path in !chosen.contains { $0 != path && Paths.isInside(path, $0) } }, "\(chosen)")
    }
    @Test func otherViewsAndFoldersCloseIt() async {
        let s = await documents()
        await s.press("cmd+right down")
        s.window.run(.view_grid); await s.settle()
        #expect(paths(s) == ["Notes", "plan.txt"] && s.cursor == "Notes" && s.pane.opened.isEmpty)
        await s.press("cmd+right")
        #expect(s.status == "Folders open inside the list only")
        s.window.run(.view_list); await s.settle()
        await s.press("cmd+right down down return")
        await s.press("cmd+up cmd+down")
        #expect(s.pane.opened.isEmpty)
    }
    @Test func goingBackFindsTheFolder() async {
        let s = await documents()
        await s.press("cmd+right down right")
        #expect(s.folder == "/Documents/Notes/Old")
        await s.press("cmd+[")
        #expect(s.folder == "/Documents" && s.cursor == "Notes")
    }
    @Test func theArrowInFront() async throws {
        let s = await documents(), list = s.window.list
        func click(_ x: CGFloat, _ row: Int) async {
            let at = list.convert(NSPoint(x: x, y: list.rect(row).midY), to: nil)
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let e = NSEvent.mouseEvent(with: kind, location: at, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                if kind == .leftMouseDown { list.mouseDown(with: e) } else { list.mouseUp(with: e) }
            }
            await s.settle()
        }
        await s.press("down")
        let x = list.layout.icon.minX - 8
        await click(x, 0)
        #expect(paths(s).count == 5 && s.cursor == "plan.txt", "a press on it chooses nothing")
        await click(x + RowLayout.step, 1)
        #expect(paths(s).contains("Notes/Old/1999.txt"))
        await click(x, 0)
        #expect(paths(s) == ["Notes", "plan.txt"])
        // In front of a file there is none.
        await click(x, 1)
        #expect(s.cursor == "plan.txt" && paths(s).count == 2)
        #expect(list.accessibilityChildren()?.count == 2)
    }
    @Test func emptyHiddenAndNested() async {
        let s = await documents()
        s.home.folder("Documents/Void"); s.home.file("Documents/Only/.h", "h")
        s.window.go(s.home.path + "/Documents", item: "Void"); await s.settle()
        await s.press("f5")
        s.pane.shown.setCursor(s.pane.shown.row(named: "Void")); await s.press("cmd+right")
        #expect(s.status == "“Void” is empty")
        s.pane.shown.setCursor(s.pane.shown.row(named: "Only")); await s.press("cmd+right")
        #expect(s.status == "“Only” has only hidden items", "\(s.status)")
    }
    /// A drop on a file in an open folder goes into that folder.
    @Test func dropsGoIntoTheOpenFolder() async {
        let s = await documents(), list = s.window.list
        await s.press("cmd+right")
        let held = HeldFiles([s.home.path + "/Downloads/one.jpg"])
        #expect(list.draggingUpdated(held.over(list, 200, list.rect(3).midY)) != [])
        #expect(list.performDragOperation(held)); await s.settle()
        #expect(s.has("Documents/Notes/one.jpg"), "\(s.status)")
        #expect(held.folderIsNotOpened(s))
    }
    @Test func insideAnArchive() async {
        let home = TestFolder.ordinary()
        var zip = MadeZip()
        zip.add("holiday/beach.txt", "sand"); zip.add("list.txt", "1")
        home.data("Documents/photos.zip", zip.bytes)
        let s = await Stage.changing(home, at: "Documents", vim: false)
        s.window.go(home.path + "/Documents", item: "photos.zip"); await s.settle()
        await s.press("return cmd+right")
        #expect(paths(s) == ["holiday", "holiday/beach.txt", "list.txt"])
        await s.press("down cmd+alt+x")
        #expect(s.has("Documents/beach.txt") || s.has("Documents/photos/holiday/beach.txt") || s.has("Documents/holiday/beach.txt"), "\(s.status)")
    }
}
@MainActor private extension HeldFiles {
    func folderIsNotOpened(_ s: Stage) -> Bool { s.folder == "/Documents" }
}
